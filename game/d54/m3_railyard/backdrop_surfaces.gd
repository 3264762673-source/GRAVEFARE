extends Node3D
## Tags every MeshInstance3D under this node as `scene_surface` on ready (scene contract H1/H2):
## instanced GLB backdrops (cooling tower) keep their own nodes, so the groups are set at run time.

@export var group_name: StringName = &"scene_surface"


func _ready() -> void:
	for mesh in find_children("*", "MeshInstance3D", true, false):
		mesh.add_to_group(group_name)
