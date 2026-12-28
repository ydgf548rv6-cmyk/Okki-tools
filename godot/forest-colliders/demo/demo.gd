extends Node3D
# Forest Colliders demo: plants about 2,000 trees, lets you chop them, shows the numbers.
# The trees are drawn by two MultiMeshInstance3D nodes, which have no collision.
# The ForestColliders node gives the trees near the player a solid trunk.

const TREES_PER_SIDE := 45   # 45 x 45 grid = about 2,000 trees
const TREE_SPACING := 3.6    # metres between grid points
const CLEARING := 4.0        # no trees this close to the start point
const REACH := 3.5           # how far away you can chop, in metres

@onready var player: CharacterBody3D = $Player
@onready var camera: Camera3D = $Player/Camera3D
@onready var pines: MultiMeshInstance3D = $Pines
@onready var round_trees: MultiMeshInstance3D = $RoundTrees
@onready var forest: ForestColliders = $ForestColliders
@onready var info: Label = $HUD/Info
@onready var crosshair: Label = $HUD/Crosshair


func _ready() -> void:
	plant_forest()
	forest.tree_chopped.connect(_on_tree_chopped)

	# The pines are set in the inspector (ForestColliders > Sources) and use its shape.
	# The round trees have a shorter trunk, so they are added here with their own shape.
	var short_trunk := CylinderShape3D.new()
	short_trunk.radius = 0.19
	short_trunk.height = 1.6
	forest.add_source(round_trees, short_trunk, Vector3(0, 0.8, 0))


func _process(_delta: float) -> void:
	info.text = "active colliders: %d / %d trees\n%d FPS" % [
		forest.get_active_count(), forest.get_total_count(), Engine.get_frames_per_second()]
	# A yellow cross means: this tree is close enough to chop.
	crosshair.modulate = Color.WHITE if tree_i_look_at().is_empty() else Color(1, 0.85, 0.2)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		# The first click only catches the mouse (see player.gd), the next ones chop.
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			chop_what_i_look_at()
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_R:
			restore_all()
		elif event.physical_keycode == KEY_C:
			$ColliderView.visible = not $ColliderView.visible


# --- chopping -----------------------------------------------------------------

func tree_i_look_at() -> Dictionary:
	# Shoot a ray from the camera, straight ahead.
	var from := camera.global_position
	var to := from - camera.global_basis.z * REACH
	var ray := PhysicsRayQueryParameters3D.create(from, to)
	ray.exclude = [player.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	# Which tree does this collider belong to? {} means: not a tree.
	return forest.tree_at(hit.collider) if hit else {}


func chop_what_i_look_at() -> void:
	var tree := tree_i_look_at()
	if tree:
		forest.chop(tree.source, tree.index)


func restore_all() -> void:
	get_tree().call_group("falling_trees", "queue_free")
	get_tree().call_group("stumps", "queue_free")
	for source in [pines, round_trees]:
		for i in source.multimesh.instance_count:
			if forest.is_chopped(source, i):
				forest.restore(source, i)


# The addon has hidden the tree. We put a loose copy in its place and let it fall.
func _on_tree_chopped(source: MultiMeshInstance3D, _index: int, tree_transform: Transform3D) -> void:
	var copy := MeshInstance3D.new()
	copy.mesh = source.multimesh.mesh
	copy.add_to_group("falling_trees")
	add_child(copy)
	copy.global_transform = tree_transform
	leave_stump(tree_transform)

	# Fall away from the player and to the side, so you can see it go down.
	var away := tree_transform.origin - player.global_position
	away.y = 0.0
	away = away.rotated(Vector3.UP, deg_to_rad(-60))
	var axis := Vector3.UP.cross(away).normalized()
	var fall := func(angle: float) -> void:
		copy.global_basis = Basis(axis, angle) * tree_transform.basis

	var tween := copy.create_tween()
	tween.tween_method(fall, 0.0, deg_to_rad(86), 1.3).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	tween.tween_interval(0.7)
	tween.tween_property(copy, "position:y", -2.5, 1.2)   # sink into the ground
	tween.tween_callback(copy.queue_free)


func leave_stump(tree_transform: Transform3D) -> void:
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.42, 0.31, 0.22)
	wood.roughness = 1.0
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.19
	mesh.bottom_radius = 0.23
	mesh.height = 0.35
	mesh.radial_segments = 7
	mesh.material = wood
	var stump := MeshInstance3D.new()
	stump.mesh = mesh
	stump.add_to_group("stumps")
	add_child(stump)
	stump.global_transform = tree_transform.translated_local(Vector3(0, 0.17, 0))


# --- planting -----------------------------------------------------------------

func plant_forest() -> void:
	var random := RandomNumberGenerator.new()
	random.seed = 7   # same forest every time
	var pine_spots: Array[Transform3D] = []
	var round_spots: Array[Transform3D] = []

	for x in TREES_PER_SIDE:
		for z in TREES_PER_SIDE:
			var spot := Vector3(x, 0, z) * TREE_SPACING
			spot -= Vector3(1, 0, 1) * (TREES_PER_SIDE - 1) * TREE_SPACING / 2.0
			spot.x += random.randf_range(-1.2, 1.2)
			spot.z += random.randf_range(-1.2, 1.2)
			if spot.length() < CLEARING:
				continue
			var turn := Basis(Vector3.UP, random.randf_range(0, TAU))
			if random.randf() < 0.7:
				var size := random.randf_range(0.9, 1.4)
				pine_spots.append(Transform3D(turn.scaled(Vector3.ONE * size), spot))
			else:
				# Bigger, so you can stand under the leaves.
				var size := random.randf_range(2.2, 2.8)
				round_spots.append(Transform3D(turn.scaled(Vector3.ONE * size), spot))

	fill(pines, preload("res://models/PineTall.glb"), pine_spots)
	fill(round_trees, preload("res://models/RoundTree.glb"), round_spots)


# Puts one tree model on many spots with a single MultiMesh.
func fill(node: MultiMeshInstance3D, model: PackedScene, spots: Array[Transform3D]) -> void:
	var scene := model.instantiate()
	var mesh_node: MeshInstance3D = scene.find_children("*", "MeshInstance3D", true, false)[0]
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = mesh_node.mesh
	multimesh.instance_count = spots.size()
	for i in spots.size():
		multimesh.set_instance_transform(i, spots[i])
	node.multimesh = multimesh
	scene.free()
