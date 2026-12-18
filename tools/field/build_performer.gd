extends SceneTree
## Bake the two closed glove poses in the imported rest mesh. Only the ends of
## the mitts change. Preserve skin weights, skeleton, texture and animation.

const SOURCE := "res://assets/models/V2-MARINE/V2-MARINE.tscn"
const TARGET := "res://assets/models/FieldRegalia/performer.res"


func _initialize() -> void:
	var actor: Node = load(SOURCE).instantiate()
	var body: MeshInstance3D = actor.get_node("Model/Armature/Skeleton3D/char1")
	var original: ArrayMesh = body.mesh
	var arrays: Array = original.surface_get_arrays(0)
	var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var tangents: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT]
	var changed: int = 0
	for i in positions.size():
		var p: Vector3 = positions[i]
		var side: float = signf(p.x)
		var reach: float = absf(p.x) - 0.798
		if reach <= 0.0:
			continue
		# Bend along the knuckle line. A smaller curl across the thumb side
		# keeps the thumbs opposed to the other fingers.
		var angle: float = minf(3.30, reach / 0.037) * (1.0 - 0.12 * smoothstep(0.12, 0.16, p.z))
		var radius: float = maxf(0.016, p.y - 1.333)
		var x: float = side * (0.798 + radius * sin(angle))
		var y: float = p.y - radius * (1.0 - cos(angle))
		var z: float = lerpf(p.z, 0.086, 0.28 * smoothstep(0.0, 0.065, reach))
		positions[i] = Vector3(x, y, z)
		var bend := Basis(Vector3.BACK, -angle * side)
		normals[i] = (bend * normals[i]).normalized()
		if tangents.size() > 4 * i + 2:
			var tangent := Vector3(tangents[4 * i], tangents[4 * i + 1], tangents[4 * i + 2])
			var rotated: Vector3 = bend * tangent
			for k in 3:
				tangents[4 * i + k] = rotated[k]
		changed += 1
	arrays[Mesh.ARRAY_VERTEX] = positions
	arrays[Mesh.ARRAY_NORMAL] = normals
	if not tangents.is_empty():
		arrays[Mesh.ARRAY_TANGENT] = tangents
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var surface: StandardMaterial3D = original.surface_get_material(0).duplicate() as StandardMaterial3D
	surface.metallic = 0.22
	surface.roughness = 0.43
	surface.rim_enabled = true
	surface.rim = 0.19
	surface.rim_tint = 0.45
	mesh.surface_set_material(0, surface)
	var saved: Error = ResourceSaver.save(mesh, TARGET, ResourceSaver.FLAG_COMPRESS)
	print("FIELD_PERFORMER_RESULT changed=", changed, " vertices=", positions.size(), " saved=", saved)
	actor.free()
	quit(0 if saved == OK and changed > 500 and changed < 1000 else 1)
