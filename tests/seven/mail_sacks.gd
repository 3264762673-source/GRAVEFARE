extends "res://tests/seven/yard_crate.gd"
## Compare five banks against their inherited collision and the original
## khaki material. Use ordinary in-game staging and the actual player camera.

const BANKS: Dictionary = {
	3: {
		"Platforms/HighSand": ["High", Vector3(2.561, 1.29, 1.349)],
		"Cover/Sand_s2a": ["Rail", Vector3(-1.973, 1.2, 2.467)],
		"Cover/Sand_s2b": ["Fork", Vector3(1.472, 1.2, 2.103)],
	},
	5: {
		"Cover/SandbagsLever": ["Gate", Vector3(-2.551, 1.15, 2.813)],
		"Cover/SandbagsEast": ["East", Vector3(-2.774, 1.15, 2.468)],
	},
}


func _run() -> void:
	await _run_covers("MAIL_SACKS_RESULT", 5)


func _sample_item(key: String) -> bool:
	return key.contains("/Sand") or key.contains("/HighSand")


func _triangle_limits() -> Vector3i:
	return Vector3i(7800, 2100, 200)


func _sample_covers(camera: Camera3D, chapter: int, sources: Dictionary) -> void:
	var walls: Dictionary = BANKS[chapter]
	for key: String in walls:
		var path: String = "Generated/Navigation/Geometry/" + key
		var part: MeshInstance3D = level.get_node(path)
		var source: Dictionary = sources[path]
		var label: String = walls[key][0]
		var eye: Vector3 = walls[key][1]
		_check_wall(part, source, sources[path + "/Collision/Shape"], label)
		await _sight(camera, part, eye, Vector3(0.433, 0.02, -0.143))
		_before_after(part, source, label)
		if label == "Rail" or label == "Gate":
			var half: float = part.mesh.get_aabb().size.x * 0.5
			var end := Vector3(-half, 0.0, 0.0)
			(
					await _sight(
							camera,
							part,
							end + Vector3(-1.08, 0.874, 0.844),
							end + Vector3(0.341, 0.093, -0.19)
					)
			)
			_before_after(part, source, label + "_knot")
			await _sight(camera, part, Vector3(0.235, 1.16, 1.32), Vector3(0.421, 0.211, 0.112))
			_before_after(part, source, label + "_seam")
			var side := Vector3(-0.203, 0.132, 0.969).normalized()
			await _cost_at_distance(camera, part, source, side, label)


func _check_wall(part: MeshInstance3D, source: Dictionary, stop: Dictionary, label: String) -> void:
	var old: BoxMesh = source[&"mesh"]
	var wall: Mesh = part.mesh
	var ground: StandardMaterial3D = source[&"material_override"]
	var fabric := part.material_override as ShaderMaterial
	u.check(
			part.is_visible_in_tree() and part.is_in_group(&"scene_surface"),
			label + " staged surface"
	)
	u.check(part.transform.is_equal_approx(source[&"transform"]), label + " original orientation")
	u.check(part.get_child_count() == 1 and part.get_script() == null, label + " no new children")
	var body: StaticBody3D = part.get_node("Collision")
	var collision: CollisionShape3D = body.get_node("Shape")
	var shape := collision.shape as BoxShape3D
	u.check(
			body.collision_mask == 0 and not collision.disabled and shape == stop[&"shape"],
			label + " inherited stop"
	)
	u.check(shape.size.is_equal_approx(old.size), label + " original collision size")
	u.check(wall.get_aabb().is_equal_approx(old.get_aabb()), label + " original bounding box")
	u.check(
			wall.resource_path == FITTINGS_ROOT + "MailSacks" + label + ".tres",
			label + " correct size"
	)
	u.check(
			fabric != null and fabric.resource_path == FITTINGS_ROOT + "MailSacks.tres",
			label + " one finish"
	)
	if fabric == null:
		return
	_geometry[wall.get_instance_id()] = wall
	u.check(
			fabric.get_shader_parameter(&"jute") == ground.albedo_texture,
			label + " inherited colour"
	)
	u.check(
			fabric.get_shader_parameter(&"pores") == ground.normal_texture,
			label + " inherited normal"
	)
	u.check(
			fabric.get_shader_parameter(&"fibre") == ground.roughness_texture,
			label + " inherited roughness"
	)
	u.check(wall.get_surface_count() == 1, label + " one surface")
	var data: Array = wall.surface_get_arrays(0)
	var vertices: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = data[Mesh.ARRAY_NORMAL]
	var grades: PackedVector2Array = data[Mesh.ARRAY_TEX_UV]
	var faces: PackedInt32Array = data[Mesh.ARRAY_INDEX]
	var valid: bool = vertices.size() > 0 and vertices.size() == normals.size()
	var bounds: AABB = old.get_aabb().grow(0.0001)
	var courses: Dictionary = {}
	var ends: Dictionary = {}
	for i in vertices.size():
		var v: Vector3 = vertices[i]
		var uv: Vector2 = grades[i]
		valid = valid and bounds.has_point(v) and normals[i].is_normalized()
		var row: int = clampi(floori((v.y / old.size.y + 0.5) * 4.0), 0, 3)
		if floori(uv.x) == 1:
			var along: float = v.x if old.size.x > old.size.z else v.z
			var depth: float = v.z if old.size.x > old.size.z else v.x
			ends[row * 4 + int(along > 0.0) * 2 + int(depth > 0.0)] = true
		if floori(uv.x) >= 2:
			courses[row] = true
	u.check(valid, label + " fabric fits original collider")
	u.check(courses.size() == 4 and ends.size() == 16, label + " four staggered rows and tied ends")
	u.check(faces.size() > 0 and faces.size() <= _triangle_limits().x * 3, label + " near budget")
