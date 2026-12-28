FOREST COLLIDERS v1.0 - collision for MultiMesh trees (Godot 4.3 or newer)
Made by Okki, https://okkigoesout.itch.io   Free, CC0 (see LICENSE.txt)

Trees drawn with a MultiMeshInstance3D have no collision. This script gives
the trees near your player a solid trunk and reuses those bodies as the player
walks. It can also take one tree away (chop) and put it back.

TRY THE DEMO
  Godot: Import > pick project.godot > Import, then press F5.
  WASD walk, Shift run, Space jump, mouse look, Esc frees the mouse
  Left click  chop the tree you look at (stand close)
  R           bring all trees back
  C           show the live colliders in green, then walk and watch them follow

USE IT IN YOUR GAME (4 steps)
  1. Copy the folder addons/forest_colliders into your project.
  2. Add a ForestColliders node to your scene (Add Node, search the name).
     There is no plugin to switch on.
  3. Inspector: set Target to your player, and add your MultiMeshInstance3D
     nodes to Sources.
  4. Set Shape to fit your trunk (empty = a cylinder, radius 0.3, height 3).
     Shape Offset is where the middle of that shape sits, seen from the tree's
     origin: half the height if the origin is at the foot of the tree.
     Bigger trees get a bigger shape by themselves.

  See if the trunk fits: switch on Debug > Visible Collision Shapes and play.

  Trees with different trunks? Leave the other kind out of Sources and give it
  its own shape and offset from code:

func _ready() -> void:
	var small_shape := CylinderShape3D.new()
	small_shape.radius = 0.15
	small_shape.height = 1.6
	$ForestColliders.add_source($SmallTrees, small_shape, Vector3(0, 0.8, 0))

  Planting from code works too: a new MultiMesh or another number of trees is
  noticed by itself. Call rebuild() yourself in two cases: after moving trees
  (or their node), and after planting one forest over several frames.

CHOP A TREE
  Put this in the script of your level (extends Node3D). Change the three paths
  to where your player, camera and ForestColliders node are. The code uses tabs,
  so you can paste it as it is.

@onready var player: CollisionObject3D = $Player
@onready var camera: Camera3D = $Player/Camera3D
@onready var forest: ForestColliders = $ForestColliders

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT:
		chop_what_i_look_at()

func chop_what_i_look_at() -> void:
	var from := camera.global_position
	var to := from - camera.global_basis.z * 3.5   # 3.5 metres ahead
	var ray := PhysicsRayQueryParameters3D.create(from, to)
	ray.exclude = [player.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	if hit:
		var tree := forest.tree_at(hit.collider)
		if tree:
			forest.chop(tree.source, tree.index)

  The signal tree_chopped tells you where it stood, so you can drop wood or
  let a copy fall over (see demo/demo.gd).
  restore(source, index) brings a tree back exactly where it was.
  Chopping later, after an axe swing? Keep tree.source and tree.index, not the
  collider: a collider moves on to another tree when you walk away.

SAVE GAMES AND RESTARTS
  Load a level again and all its trees are back, ready for a fresh start.
  To keep them chopped:

func save_trees() -> void:
	var file := FileAccess.open("user://trees.save", FileAccess.WRITE)
	file.store_var(forest.get_chopped())

func load_trees() -> void:   # call it in _ready(), after planting
	if FileAccess.file_exists("user://trees.save"):
		var file := FileAccess.open("user://trees.save", FileAccess.READ)
		forest.set_chopped(file.get_var())

  The save uses node paths, so give your MultiMeshInstance3D nodes a fixed name.
  Add all your sources before you load. Unknown ones are skipped.
  Only trees that are in the scene are saved. If your game unloads pieces of the
  world, call get_chopped() before a piece goes and keep that list yourself;
  set_chopped() replaces the whole list each time.
  Duplicating or packing a level with chopped trees loses the list of what was
  chopped. Use the save above instead.

  Every setting and function is explained in the script and in Godot's help (F1).

WHAT IT SAVES, MEASURED
  Against one StaticBody3D per tree. Median of 5 runs, Godot 4.6, radius 20.
    trees     setup             extra nodes         extra memory
    1,000     2 ms / 6 ms       191 / 2,001         0.6 / 5.6 MiB
    10,000    7 ms / 73 ms      157 / 20,001        1.4 / 56 MiB
    50,000    32 ms / 398 ms    129 / 100,001       5 / 279 MiB
  (this script / one body per tree; a denser forest needs more nodes)
  It does NOT give you more frames per second: standing bodies are cheap in
  Godot, and both ways cost about the same per frame. With only a few hundred
  trees that never disappear, plain StaticBody3D nodes are fine too.
  Bodies made straight in PhysicsServer3D are also much lighter than nodes. If
  you like writing that yourself, you may not need this.

GOOD TO KNOW
  - Only things near the target meet solid trees. For a few enemies far away,
    add a second ForestColliders node with that enemy as target, on its own layer.
    Nodes that use the same trees know about each other's chops.
    Each one reads the whole forest (about 7 ms for 10,000 trees), so don't
    give one to every enemy.
  - Distance is measured on the ground (x and z), to the tree's origin.
  - Your MultiMesh resource is never changed. At the first chop the node gets
    its own copy (8 ms for 50,000 trees), so in code ask the node for it
    (trees.multimesh).
  - Trees stand still, so the script switches physics interpolation off on your
    MultiMeshInstance3D nodes. Godot 4.6 reports wrong places with it on.
    With it on, set_chopped() can take 4 physics steps to show.
  - A MultiMeshInstance3D with visible off keeps its trunks. Use remove_source().
  - Dedicated servers: with --headless, Godot 4.3 and 4.6 return no MultiMesh
    transforms, so this script cannot find the trees there.

TESTED
  Godot 4.3 and 4.6 on Linux, Compatibility renderer, with Godot Physics and
  (4.6) Jolt, with and without physics interpolation. My own tests are not in
  this zip. They cover restarts, saves, two nodes on one forest, and random
  forests checked tree by tree.
  Not tested: Windows, macOS, web, phones, other renderers.

HOW IT WAS MADE
  Code and texts were made with AI. The numbers above come from real runs.

MORE FROM OKKI
  Free low-poly forest props: https://okkigoesout.itch.io/free-psx-forest-props-sample
  Free retro skies:           https://okkigoesout.itch.io/psx-skyboxes-8-free-retro-skies
  Press Follow on https://okkigoesout.itch.io to hear about the next free file.
  Found a bug? Leave a comment on the page you got this from.
