extends "res://tests/seven/grade_check.gd"
## Follow the actual cab cut and seek backwards through the radio call.
## The separate image reader measures coverage against the actor-hidden set.
const SIZES: Array[Vector2i] = [
	Vector2i(844, 390),
	Vector2i(960, 540),
	Vector2i(800, 600),
	Vector2i(960, 400),
]
const PERCENT: Array[int] = [42, 53, 54, 62, 69, 81, 90, 95, 42, 81]


func _take(shot: Node, id: StringName, start: float, duration: float) -> void:
	if not TAKES.has(id):
		return
	pairs += 1
	if id != &"flood":
		return
	var lens: Camera3D = shot.get_node("Camera")
	var body: Node3D = shot.get_node("Stage/Marine")
	var coach: MeshInstance3D = shot._station.get_node("Coach")
	var mirror: MeshInstance3D = coach.get_node("Mirror")
	var surface: ShaderMaterial = coach.material_override
	var reflection: ShaderMaterial = mirror.material_override
	var rows: Array[Dictionary] = []
	for size: Vector2i in SIZES:
		root.size = size
		await u.frames(5)
		u.check(root.size == size and root.scaling_3d_scale == u.data["scale"], "resize and scale")
		var first: Dictionary[int, Dictionary] = {}
		for n: int in PERCENT.size():
			var mark: int = PERCENT[n]
			shot.elapsed = start + duration * mark / 100.0
			shot._sample_timeline(shot.elapsed, false)
			await u.frames(2)
			var name: String = "%dx%d_%02d" % [size.x, size.y, n]
			var mouth: float = surface.get_shader_parameter(&"jaw")
			var glass_mouth: float = reflection.get_shader_parameter(&"jaw")
			var stage: Node3D = shot.get_node("Stage")
			u.check(
					body.is_visible_in_tree() and coach.is_visible_in_tree() and lens.current,
					"performers " + name
			)
			u.check(
					(mark >= 54) == (stage.scale.x < 1.0) and (mark >= 54) == (lens.fov < 30.0),
					"shared cut " + name
			)
			u.check(is_equal_approx(mouth, glass_mouth), "reflection " + name)
			var pixel_scale: Vector2 = Vector2(size) / root.get_visible_rect().size
			var driver: Vector2 = (
					lens.unproject_position(coach.to_global(Vector3(0.71, 3.136, 0.236)))
					* pixel_scale
			)
			var row: Dictionary = {
				"frame": name,
				"percent": mark,
				"fov": lens.fov,
				"lens": str(lens.global_transform),
				"pose": str(body.global_transform),
				"jaw": mouth,
				"face": [driver.x, driver.y],
			}
			if first.has(mark):
				var home: Dictionary = first[mark]
				u.check(
						row["lens"] == home["lens"]
						and row["pose"] == home["pose"]
						and row["jaw"] == home["jaw"],
						"repeat seek " + name
				)
			else:
				first[mark] = row
			RenderingServer.force_draw(false)
			_save(&"cab", name)
			body.hide()
			RenderingServer.force_draw(false)
			_save(&"bare", name)
			body.show()
			rows.append(row)
	root.size = SIZES[0]
	await u.frames(5)
	u.data["frames"] = rows
