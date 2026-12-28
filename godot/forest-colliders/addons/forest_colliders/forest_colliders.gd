class_name ForestColliders
extends Node3D
## Collision for trees drawn with MultiMeshInstance3D.
##
## Add this node to your scene, set [member target] to the player and put your
## MultiMeshInstance3D nodes in [member sources]. Only trees near the target get
## a StaticBody3D, and those bodies are reused as the target walks.
## [method chop] takes one tree away, [method restore] brings it back.
##
## Your MultiMesh resource is never changed: at the first chop the
## MultiMeshInstance3D gets its own copy. So a level that is loaded again starts
## with all its trees. Do you change trees from code? Then always ask the node
## for them ([code]trees.multimesh[/code]) instead of keeping the old resource.
##
## Free, CC0. By Okki, https://okkigoesout.itch.io

## A tree was chopped with this node. [param tree_transform] is where it stood, in world space.
signal tree_chopped(source: MultiMeshInstance3D, index: int, tree_transform: Transform3D)
## A chopped tree was brought back with this node.
signal tree_restored(source: MultiMeshInstance3D, index: int)

const CELL := 16.0  # metres, size of one square of the lookup grid
const META := &"_forest_colliders"
const HIDDEN_BASIS := Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO)

## Trees around this node get colliders. Usually the player.
@export var target: Node3D:
	set(value):
		target = value
		_dirty = true
## The MultiMeshInstance3D nodes that draw your trees.
@export var sources: Array[MultiMeshInstance3D] = []:
	set(value):
		var before := sources
		sources = value
		if is_node_ready():
			for mmi in before:
				if is_instance_valid(mmi) and not value.has(mmi):
					remove_source(mmi)
			_add_listed_sources()
## Trunk shape for a tree of scale 1. Cylinder, capsule, box, sphere or convex.
## Empty means a cylinder with radius 0.3 and height 3.
@export var shape: Shape3D:
	set(value):
		if shape != null:
			shape.changed.disconnect(_reset_shapes)
		shape = value
		if shape != null:
			shape.changed.connect(_reset_shapes)
		_reset_shapes()
## Where the middle of the shape sits, measured from the tree's origin.
## Scales and turns with the tree.
@export var shape_offset := Vector3(0, 1.5, 0):
	set(value):
		shape_offset = value
		_reset_shapes()
## Trees closer than this get a collider. Metres, measured on the ground (x and z).
@export var radius := 20.0:
	set(value):
		radius = maxf(value, 0.0)
		_dirty = true
## A collider is dropped only beyond radius + keep_margin, so trees on the
## edge do not flicker on and off.
@export var keep_margin := 4.0:
	set(value):
		keep_margin = maxf(value, 0.0)
		_dirty = true
## The target must move this far before the trees are checked again. Metres.
@export var update_step := 1.0
@export_flags_3d_physics var collision_layer := 1:
	set(value):
		collision_layer = value
		for body: StaticBody3D in _body_info:
			body.collision_layer = value
@export_flags_3d_physics var collision_mask := 0:
	set(value):
		collision_mask = value
		for body: StaticBody3D in _body_info:
			body.collision_mask = value


# The chopped trees of one MultiMeshInstance3D, with the place where each stood.
# It is kept on that node, so every ForestColliders node that uses those trees
# knows about every chop.
class Chops extends RefCounted:
	signal hidden(index: int)
	signal shown(index: int)
	var node_id := 0
	var mm: MultiMesh               # what the node draws now
	var is_copy := false            # true once mm is a copy that we may change
	var originals: Dictionary = {}  # chopped tree number -> Transform3D


# Everything one node remembers about one MultiMeshInstance3D.
class Forest:
	var node: MultiMeshInstance3D
	var mm: MultiMesh  # the one we read the trees from
	var counts := Vector2i.ZERO  # instance_count and visible_instance_count then
	var chops: Chops
	var own_shape: Shape3D
	var own_offset: Variant
	var worlds: Array[Transform3D] = []  # where every tree stands, chopped ones too
	var cells: Dictionary = {}    # Vector2i -> PackedInt32Array of tree numbers
	var active: Dictionary = {}   # tree number -> StaticBody3D
	var on_hidden: Callable
	var on_shown: Callable


var _forests: Array[Forest] = []
var _pool: Array[StaticBody3D] = []
var _body_info: Dictionary = {}    # StaticBody3D in use -> [Forest, tree number]
var _scaled_shapes: Dictionary = {}
var _default_shape: CylinderShape3D
var _last_position := Vector3.INF
var _dirty := true
var _own_step := false
var _steps_to_second_look := 0
var _late_state: Dictionary = {}


func _ready() -> void:
	_add_listed_sources()
	_warn_if_not_set_up.call_deferred()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for forest in _forests:
			_let_go(forest)


func _physics_process(_delta: float) -> void:
	if not is_instance_valid(target) or not target.is_inside_tree():
		if not _body_info.is_empty():
			_release_all()
		_dirty = true
		return
	if _steps_to_second_look > 0:
		_steps_to_second_look -= 1
		if _steps_to_second_look == 0:
			_read_all_trees()
			if not _late_state.is_empty():
				var state := _late_state
				_late_state = {}
				set_chopped(state)
	_read_new_multimeshes()
	var moved := target.global_position - _last_position
	if _dirty or Vector2(moved.x, moved.z).length() >= update_step:
		_own_step = true
		update_now()
		_own_step = false


## Adds a MultiMeshInstance3D from code. Give it its own trunk shape and offset
## if its trees differ from the others.
func add_source(mmi: MultiMeshInstance3D, own_shape: Shape3D = null, own_offset: Variant = null) -> void:
	if not is_instance_valid(mmi):
		return
	_drop_freed_sources()
	var forest := _find(mmi)
	if forest == null:
		forest = Forest.new()
		forest.node = mmi
		_join(forest)
		_switch_off_interpolation(mmi)
		_forests.append(forest)
		mmi.tree_exited.connect(_on_source_left.bind(forest))
		mmi.tree_entered.connect(_on_source_back.bind(forest))
	if own_shape != null:
		forest.own_shape = own_shape
		if not own_shape.changed.is_connected(_reset_shapes):
			own_shape.changed.connect(_reset_shapes)
	if own_offset is Vector3:
		forest.own_offset = own_offset
	_release_forest(forest)
	_read_trees(forest)
	_dirty = true


## Forgets a MultiMeshInstance3D and removes its colliders. Chopped trees stay
## chopped; add the source again to restore them.
func remove_source(mmi: MultiMeshInstance3D) -> void:
	var forest := _find(mmi)
	if forest == null:
		return
	_release_forest(forest)
	_let_go(forest)
	mmi.tree_exited.disconnect(_on_source_left)
	mmi.tree_entered.disconnect(_on_source_back)
	_forests.erase(forest)
	if sources.has(mmi):
		var left: Array[MultiMeshInstance3D] = sources.duplicate()
		left.erase(mmi)
		sources = left


## Call this after you change trees inside a MultiMesh, move a MultiMeshInstance3D,
## or append to [member sources]. A new MultiMesh, or another number of trees, is
## noticed by itself. You may call this every frame, but it reads every tree.
## Chopped trees stay chopped, unless you gave that number a new place yourself.
func rebuild() -> void:
	_drop_freed_sources()
	_scaled_shapes.clear()
	_add_listed_sources()
	_read_all_trees()
	update_now()


## Gives out colliders for where the target is now, instead of on the next physics
## step. Rays and bodies notice them from the next physics step on.
func update_now() -> void:
	_drop_freed_sources()
	if not is_inside_tree() or not is_instance_valid(target) or not target.is_inside_tree():
		_release_all()
		return
	var here := target.global_position
	_read_new_multimeshes()
	_last_position = here
	_dirty = false
	var near := radius * radius
	var far := (radius + keep_margin) * (radius + keep_margin)
	# First give back what is too far, so those bodies can be used again below.
	for forest in _forests:
		for index: int in forest.active.keys():
			if _ground_distance_squared(forest.worlds[index].origin, here) > far:
				_release(forest, index)
	var low := _cell_of(here - Vector3(radius, 0, radius))
	var high := _cell_of(here + Vector3(radius, 0, radius))
	for forest in _forests:
		if not forest.node.is_inside_tree():
			continue
		for x in range(low.x, high.x + 1):
			for z in range(low.y, high.y + 1):
				for index: int in forest.cells.get(Vector2i(x, z), PackedInt32Array()):
					if forest.active.has(index) or forest.chops.originals.has(index):
						continue
					if _ground_distance_squared(forest.worlds[index].origin, here) <= near:
						_acquire(forest, index)


## Hides one tree and removes its collider. Returns false if there is no such
## tree or it was chopped already.
func chop(source: MultiMeshInstance3D, index: int) -> bool:
	_read_new_multimeshes()
	var forest := _find(source)
	if forest == null or not _hide(forest, index):
		return false
	tree_chopped.emit(source, index, forest.worlds[index])
	return true


## Puts a chopped tree back exactly where it was.
func restore(source: MultiMeshInstance3D, index: int) -> bool:
	var forest := _find(source)
	if forest == null or not _unhide(forest, index):
		return false
	tree_restored.emit(source, index)
	return true


func is_chopped(source: MultiMeshInstance3D, index: int) -> bool:
	var forest := _find(source)
	return forest != null and forest.chops.originals.has(index)


## Which tree did I hit? Pass the collider from a ray or a KinematicCollision3D.
## Gives {source, index, transform}, or an empty Dictionary if it is not a tree.
## Ask at once and keep the source and index: bodies move on to other trees.
func tree_at(collider: Object) -> Dictionary:
	if not is_instance_valid(collider):
		return {}
	if not _body_info.has(collider):
		# Perhaps a trunk of another ForestColliders node.
		var other := (collider as Node).get_parent() if collider is StaticBody3D else null
		return other.tree_at(collider) if other is ForestColliders and other != self else {}
	var forest: Forest = _body_info[collider][0]
	var index: int = _body_info[collider][1]
	return {"source": forest.node, "index": index, "transform": forest.worlds[index]}


## Trees that have a collider now.
func get_active_count() -> int:
	return _body_info.size()


## All trees in all sources, chopped ones included.
func get_total_count() -> int:
	_drop_freed_sources()
	_read_new_multimeshes()
	var total := 0
	for forest in _forests:
		total += forest.worlds.size()
	return total


## The chopped trees, ready for a save game (store it with var_to_str or
## FileAccess.store_var). Keys are node paths, so keep your scene tree the same.
func get_chopped() -> Dictionary:
	if not _late_state.is_empty():
		return _late_state.duplicate()
	var state := {}
	for forest in _forests:
		if not is_instance_valid(forest.node) or not forest.node.is_inside_tree():
			continue
		if not forest.chops.originals.is_empty():
			var numbers := PackedInt32Array(forest.chops.originals.keys())
			numbers.sort()
			state[String(get_path_to(forest.node))] = numbers
	return state


## Loads what [method get_chopped] gave: those trees are gone, all others stand.
## If you plant trees from code, plant them first. Sends no signals, so nothing falls over
## again when a game is loaded.
func set_chopped(state: Dictionary) -> void:
	if _steps_to_second_look > 0:
		_late_state = state  # see _switch_off_interpolation
		return
	_read_new_multimeshes()
	for forest in _forests:
		if not is_instance_valid(forest.node) or not forest.node.is_inside_tree():
			continue
		var wanted := {}
		for index: int in state.get(String(get_path_to(forest.node)), []):
			wanted[index] = true
		for index: int in forest.chops.originals.keys():
			if not wanted.has(index):
				_unhide(forest, index)
		var unknown := 0
		for index: int in wanted:
			if index < 0 or index >= forest.worlds.size():
				unknown += 1
			else:
				_hide(forest, index)
		if unknown > 0:
			push_warning("ForestColliders: %d trees in this save are not in %s. Plant the trees before set_chopped()." % [unknown, forest.node.name])


# ---------------------------------------------------------------- reading trees

func _find(mmi: MultiMeshInstance3D) -> Forest:
	if is_instance_valid(mmi):
		for forest in _forests:
			if is_instance_valid(forest.node) and forest.node == mmi:
				return forest
	return null


func _add_listed_sources() -> void:
	for mmi in sources:
		if is_instance_valid(mmi) and _find(mmi) == null:
			add_source(mmi)


func _read_trees(forest: Forest) -> void:
	forest.worlds = []
	forest.cells = {}
	var mm := forest.node.multimesh
	forest.mm = mm
	forest.counts = _counts_of(mm)
	if mm != forest.chops.mm:
		# You gave the node another MultiMesh: a new forest, nothing is chopped.
		forest.chops.mm = mm
		forest.chops.is_copy = false
		forest.chops.originals.clear()
	if mm == null or not forest.node.is_inside_tree():
		return
	if mm.transform_format != MultiMesh.TRANSFORM_3D:
		push_warning("ForestColliders: %s uses 2D transforms and is skipped." % forest.node.name)
		return
	var originals := forest.chops.originals
	for index: int in originals.keys():
		if index >= mm.instance_count:
			originals.erase(index)
			continue
		var now := mm.get_instance_transform(index)
		if now == originals[index]:
			_draw_nothing(mm, index, now)  # planted again on the same spot: still chopped
		elif now != Transform3D(HIDDEN_BASIS, originals[index].origin):
			originals.erase(index)  # you gave this number a new place: a new tree
	var count := mm.instance_count
	if mm.visible_instance_count >= 0:
		count = mini(count, mm.visible_instance_count)
	var node_transform := forest.node.global_transform
	for index in count:
		var local: Transform3D = originals[index] if originals.has(index) else mm.get_instance_transform(index)
		var world := node_transform * local
		forest.worlds.append(world)
		if absf(world.basis.determinant()) < 1e-9:
			continue  # scaled to nothing: not a tree you can bump into
		var cell := _cell_of(world.origin)
		if not forest.cells.has(cell):
			forest.cells[cell] = PackedInt32Array()
		forest.cells[cell].append(index)


func _counts_of(mm: MultiMesh) -> Vector2i:
	return Vector2i(mm.instance_count, mm.visible_instance_count) if mm != null else Vector2i.ZERO


func _read_all_trees() -> void:
	_release_all()
	for forest in _forests:
		if is_instance_valid(forest.node):
			_read_trees(forest)
	_dirty = true


func _read_new_multimeshes() -> void:
	for forest in _forests:
		if not is_instance_valid(forest.node):
			continue
		var mm := forest.node.multimesh
		if mm != forest.mm or _counts_of(mm) != forest.counts:
			_release_forest(forest)
			_read_trees(forest)
			_dirty = true


func _cell_of(point: Vector3) -> Vector2i:
	return Vector2i(floori(point.x / CELL), floori(point.z / CELL))


func _ground_distance_squared(a: Vector3, b: Vector3) -> float:
	return (a.x - b.x) * (a.x - b.x) + (a.z - b.z) * (a.z - b.z)


func _on_source_left(forest: Forest) -> void:
	_release_forest(forest)


func _on_source_back(forest: Forest) -> void:
	_read_trees(forest)
	_dirty = true


func _drop_freed_sources() -> void:
	for i in range(_forests.size() - 1, -1, -1):
		if not is_instance_valid(_forests[i].node):
			_release_forest(_forests[i])
			_let_go(_forests[i])
			_forests.remove_at(i)


func _warn_if_not_set_up() -> void:
	if target == null:
		push_warning("ForestColliders: no Target yet, so no tree gets a collider.")
	if _forests.is_empty():
		push_warning("ForestColliders: no Sources yet, so there are no trees.")
	_read_new_multimeshes()
	for forest in _forests:
		if is_instance_valid(forest.node) and forest.worlds.is_empty():
			push_warning("ForestColliders: %s has no trees yet." % forest.node.name)
	if DisplayServer.get_name() == "headless":
		push_warning("ForestColliders: Godot gives no MultiMesh transforms with --headless, so the trees cannot be found.")


# Finds or makes the shared list of chopped trees on the MultiMeshInstance3D.
func _join(forest: Forest) -> void:
	var node := forest.node
	var found: Variant = node.get_meta(META) if node.has_meta(META) else null
	# A duplicated node still carries the list of the first one, hence the id.
	if found is Chops and found.node_id == node.get_instance_id():
		forest.chops = found
	else:
		forest.chops = Chops.new()
		forest.chops.node_id = node.get_instance_id()
		node.set_meta(META, forest.chops)
	forest.on_hidden = func(index: int) -> void:
		forest.mm = forest.chops.mm
		_release(forest, index)
	forest.on_shown = func(_index: int) -> void: _dirty = true
	forest.chops.hidden.connect(forest.on_hidden)
	forest.chops.shown.connect(forest.on_shown)


# Trees stand still, so they need no physics interpolation. With it, Godot 4.6
# gives old or half-way places for two steps after a tree was planted. So we
# switch it off, and look once more at trees that were planted just before.
func _switch_off_interpolation(node: MultiMeshInstance3D) -> void:
	if is_inside_tree() and get_tree().physics_interpolation and node.physics_interpolation_mode != PHYSICS_INTERPOLATION_MODE_OFF:
		_steps_to_second_look = 4
	node.physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF


func _let_go(forest: Forest) -> void:
	forest.chops.hidden.disconnect(forest.on_hidden)
	forest.chops.shown.disconnect(forest.on_shown)
	forest.on_hidden = Callable()  # they hold the forest, so clear them to free it
	forest.on_shown = Callable()


# ---------------------------------------------------------- hiding and showing

func _hide(forest: Forest, index: int) -> bool:
	var chops := forest.chops
	if chops.mm == null or forest.node.multimesh != chops.mm:
		return false
	if index < 0 or index >= forest.worlds.size() or index >= chops.mm.instance_count:
		return false
	if chops.originals.has(index):
		return false
	if not chops.is_copy:
		# Godot shares resources between levels, so never change the first one.
		chops.mm = chops.mm.duplicate()
		chops.is_copy = true
		forest.node.multimesh = chops.mm
	var place := chops.mm.get_instance_transform(index)
	chops.originals[index] = place
	_draw_nothing(chops.mm, index, place)
	chops.hidden.emit(index)
	return true


func _unhide(forest: Forest, index: int) -> bool:
	var chops := forest.chops
	if not chops.originals.has(index) or forest.node.multimesh != chops.mm:
		return false
	if index >= chops.mm.instance_count:
		return false
	chops.mm.set_instance_transform(index, chops.originals[index])
	chops.originals.erase(index)
	chops.shown.emit(index)  # the collider comes back on the next physics step
	return true


func _draw_nothing(mm: MultiMesh, index: int, place: Transform3D) -> void:
	mm.set_instance_transform(index, Transform3D(HIDDEN_BASIS, place.origin))


# ------------------------------------------------------------------- colliders

func _acquire(forest: Forest, index: int) -> void:
	var body: StaticBody3D
	if _pool.is_empty():
		body = StaticBody3D.new()
		body.top_level = true  # moving this node must not move the colliders
		body.add_child(CollisionShape3D.new())
		add_child(body)
	else:
		body = _pool.pop_back()
	var tree := forest.worlds[index]
	var size := tree.basis.get_scale().abs()
	var turn := tree.basis.orthonormalized()
	if turn.determinant() < 0.0:
		turn.x = -turn.x  # mirrored tree: a body cannot be mirrored
	var offset: Vector3 = forest.own_offset if forest.own_offset is Vector3 else shape_offset
	body.global_transform = Transform3D(turn, tree * offset)
	(body.get_child(0) as CollisionShape3D).shape = _shape_for(forest, size)
	_body_info[body] = [forest, index]
	forest.active[index] = body
	_sync_body(body)


func _release(forest: Forest, index: int) -> void:
	if not forest.active.has(index):
		return
	var body: StaticBody3D = forest.active[index]
	forest.active.erase(index)
	_body_info.erase(body)
	_pool.append(body)
	_sync_body(body)


func _release_forest(forest: Forest) -> void:
	for index: int in forest.active.keys():
		_release(forest, index)


func _release_all() -> void:
	for forest in _forests:
		_release_forest(forest)


# Layers may change at any moment, but Godot refuses to switch a shape on or off
# inside a physics signal such as body_entered. There we do it a moment later.
func _sync_body(body: StaticBody3D) -> void:
	var used := _body_info.has(body)
	body.collision_layer = collision_layer if used else 0
	body.collision_mask = collision_mask if used else 0
	if Engine.is_in_physics_frame() and not _own_step:
		_sync_shape.call_deferred(body)
	else:
		_sync_shape(body)


func _sync_shape(body: StaticBody3D) -> void:
	if is_instance_valid(body):
		(body.get_child(0) as CollisionShape3D).disabled = not _body_info.has(body)


func _reset_shapes() -> void:
	_scaled_shapes.clear()
	_release_all()
	_dirty = true


# Physics bodies must not be scaled, so a bigger tree gets a bigger shape.
# Sizes are rounded to 1% and shared between trees.
func _shape_for(forest: Forest, size: Vector3) -> Shape3D:
	var base: Shape3D = forest.own_shape if forest.own_shape != null else shape
	if base == null:
		if _default_shape == null:
			_default_shape = CylinderShape3D.new()
			_default_shape.radius = 0.3
			_default_shape.height = 3.0
		base = _default_shape
	size = size.snapped(Vector3.ONE * 0.01).max(Vector3.ONE * 0.01)
	if size == Vector3.ONE:
		return base
	var key := [base, size]
	if _scaled_shapes.size() > 500:
		_scaled_shapes.clear()  # shapes in use stay alive on their bodies
	if not _scaled_shapes.has(key):
		_scaled_shapes[key] = _scaled(base, size)
	return _scaled_shapes[key]


func _scaled(base: Shape3D, size: Vector3) -> Shape3D:
	var copy: Shape3D = base.duplicate()
	var wide := maxf(size.x, size.z)
	if copy is CylinderShape3D:
		copy.radius = base.radius * wide
		copy.height = base.height * size.y
	elif copy is CapsuleShape3D:
		copy.height = maxf(base.height * size.y, base.radius * wide * 2.0)
		copy.radius = base.radius * wide
	elif copy is BoxShape3D:
		copy.size = base.size * size
	elif copy is SphereShape3D:
		copy.radius = base.radius * maxf(wide, size.y)
	elif copy is ConvexPolygonShape3D:
		var points := PackedVector3Array()
		for point: Vector3 in base.points:
			points.append(point * size)
		copy.points = points
	else:
		push_warning("ForestColliders: %s cannot be scaled, it keeps its size." % base.get_class())
	return copy
