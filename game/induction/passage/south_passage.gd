extends Node3D
## Stretch the two vestibule triangles on this instance only. The campaign
## belfry shares the baked mesh and still ends at the original wall.

func _ready() -> void:
	var region := get_parent() as NavigationRegion3D
	if region == null or region.navigation_mesh == null:
		return
	var vertices := region.navigation_mesh.get_vertices()
	var left := vertices.find(Vector3(27.65, 0.4, 50.4))
	var right := vertices.find(Vector3(32.4, 0.4, 50.4))
	if left < 0 or right < 0:
		# A later full bake may already include the passage.
		return
	vertices[left].z = 62.4
	vertices[right].z = 62.4
	var extended := region.navigation_mesh.duplicate() as NavigationMesh
	extended.set_vertices(vertices)
	region.navigation_mesh = extended
