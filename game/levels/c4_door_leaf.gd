extends Node3D
## C4 door leaves are one-sided relief panels. A closed door must read from both approaches, so
## each surface draws its back faces too. Presentation only: collision and sliding stay in Door.


func _ready() -> void:
	var cache := {}
	for candidate in find_children("*", "MeshInstance3D", true, false):
		var mesh := candidate as MeshInstance3D
		for surface in mesh.mesh.get_surface_count():
			var base := mesh.get_active_material(surface) as StandardMaterial3D
			if base == null:
				continue
			var key := base.get_instance_id()
			var two_sided: StandardMaterial3D = cache.get(key)
			if two_sided == null:
				two_sided = base.duplicate() as StandardMaterial3D
				two_sided.cull_mode = BaseMaterial3D.CULL_DISABLED
				cache[key] = two_sided
			mesh.set_surface_override_material(surface, two_sided)
