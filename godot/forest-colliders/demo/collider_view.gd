extends Node3D
# Only for looking (key C): draws a bright green copy of every live collider,
# right through the leaves, and a ring that shows the radius around the player.
# Your own game does not need this file.

@export var forest: ForestColliders
@export var material: Material

var copies: Array[MeshInstance3D] = []


func _process(_delta: float) -> void:
	if not visible:
		return
	$Ring.global_position = forest.target.global_position

	# All collision shapes that ForestColliders is using right now.
	var used := 0
	for shape_node: CollisionShape3D in forest.find_children("*", "CollisionShape3D", true, false):
		if shape_node.disabled or shape_node.shape == null:
			continue
		if used == copies.size():
			copies.append(new_copy())
		var copy := copies[used]
		copy.mesh = mesh_for(shape_node.shape)
		copy.global_transform = shape_node.global_transform
		copy.show()
		used += 1
	# Hide the copies we did not need this time.
	for i in range(used, copies.size()):
		copies[i].hide()


func new_copy() -> MeshInstance3D:
	var copy := MeshInstance3D.new()
	copy.material_override = material
	copy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(copy)
	return copy


var meshes := {}   # one mesh per shape, made once

func mesh_for(shape: Shape3D) -> Mesh:
	if not meshes.has(shape):
		var mesh := CylinderMesh.new()   # this demo only uses cylinder trunks
		mesh.top_radius = shape.radius
		mesh.bottom_radius = shape.radius
		mesh.height = shape.height
		mesh.radial_segments = 10
		meshes[shape] = mesh
	return meshes[shape]
