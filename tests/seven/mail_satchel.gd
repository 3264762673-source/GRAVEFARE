extends "res://tests/seven/line_fittings.gd"
## Inspect the moving case on the real mail cart. The first three lenses
## use the camera poses relative to LetterBox in the opening performance.

const LENSES: Dictionary = {
	"hitch": [
		Vector3(-4.511416, 0.468569, 3.079712),
		Vector3(-3.942739, 0.228775, 2.292877),
		49.759,
	],
	"mail": [
		Vector3(-3.098419, -0.134345, -2.086426),
		Vector3(-2.558032, -0.152984, -1.245216),
		42.420,
	],
	"crayon": [
		Vector3(-2.208749, -0.135139, -1.363358),
		Vector3(-2.144212, -0.146602, -0.365509),
		42.429,
	],
	"west": [Vector3(-2.19, 0.68, 3.08), Vector3(-0.59, 0.02, 0.91), 49.3],
	"east": [Vector3(2.39, 0.94, 2.37), Vector3(0.58, 0.03, 0.77), 52.5],
	"rear": [Vector3(-0.44, 0.33, 3.04), Vector3(0.0, -0.06, 1.25), 52.5],
	"closed": [Vector3(-0.59, 1.81, 1.48), Vector3(-0.08, 0.21, 0.59), 65.1],
}


func _run() -> void:
	await _run_mail("MAIL_SATCHEL_RESULT")


func _run_mail(marker: String) -> void:
	u = Util.new(self)
	if DisplayServer.get_name() == "headless" or u.out_dir.is_empty():
		push_error("Run the mail cart check with CHECK_OUT and a rendered viewport")
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	_record = OS.get_cmdline_user_args().has("images")
	_grade = StringName(_arg("tier", "medium"))
	await u.enter_main(false)
	game = u.game_root()
	for frame in 1500:
		if not game.boot_loading():
			break
		await process_frame
	u.check(not game.boot_loading(), "boot complete")
	if not game.boot_loading():
		game.settings.can_save = false
		game.graphics.apply(_grade)
		game.touch.force_visible = true
		game.touch.safe_insets_override = Vector4(68, 0, 68, 24)
		await load("res://tests/seven/night_ticket.gd").open(game)
		u.data["tier"] = _grade
		u.data["viewport"] = str(root.size)
		await game.start_induction(3)
		level = game.level
		var live: bool = is_instance_valid(level) and game.field_chapter() == 3
		u.check(live, "mail chapter entered")
		if live:
			await _wait_for_yard()
		game.open_main_menu()
		await u.frames(6)
	u.finish(marker)


func _wait_for_yard() -> void:
	var orders: Node = level.get_node("Orders")
	for frame in 600:
		await process_frame
		if orders.active and not orders.preparing:
			orders.skip()
			if not orders.active:
				break
	var stager: Node = level.get_node("LoadStager")
	for frame in 420:
		if stager.is_done():
			break
		await process_frame
	await u.frames(12)
	var camera: Camera3D = game.player.camera
	var ready: bool = camera.is_current() and not orders.active and not paused
	u.check(ready and game.graphics.tier == _grade, "correct quality after opening")
	u.check(stager.is_done(), "yard fully staged")
	if ready:
		await _check_case()


func _check_case() -> void:
	var camera: Camera3D = game.player.camera
	var press: Node3D = level.get_node("Track/Cart/LetterBox")
	var detail: Node3D = press.get_node_or_null("Coach/Satchel")
	u.check(is_instance_valid(detail) and detail.is_visible_in_tree(), "registered post attached")
	if not is_instance_valid(detail):
		return
	_surface(detail)
	var eye: Transform3D = camera.global_transform
	var fov: float = camera.fov
	paused = true
	for label: String in LENSES:
		var west: bool = label in ["west", "closed"]
		var east: bool = label in ["east", "closed"]
		press.set_points(west, east, true)
		var left: Node3D = press.get_node("West")
		var right: Node3D = press.get_node("East")
		u.check(is_equal_approx(left.position.x, -0.162 if west else -0.498), label + " left die")
		u.check(is_equal_approx(right.position.x, 0.162 if east else 0.498), label + " right die")
		var ink: ShaderMaterial = press.get_node("Body").material_override
		var lamp: Vector2 = ink.get_shader_parameter(&"points")
		u.check(lamp == Vector2(float(west), float(east)), label + " state reaches signal")
		var view: Array = LENSES[label]
		camera.fov = view[2]
		camera.look_at_from_position(press.to_global(view[0]), press.to_global(view[1]))
		await _pair(detail, camera, label)
	press.set_points(false, false, true)
	camera.global_transform = eye
	camera.fov = fov
	camera.reset_physics_interpolation()
	_last = null
	paused = false
	var start: Vector3 = detail.global_position
	for tick in 240:
		if detail.global_position.distance_to(start) > 0.45:
			break
		await physics_frame
	u.check(detail.global_position.distance_to(start) > 0.45, "travels with cart")
	u.check(detail.global_transform.is_equal_approx(press.global_transform), "stays on case")
	u.check(camera.is_current() and detail.is_visible_in_tree(), "play restored")


func _surface(detail: Node3D) -> void:
	u.check(detail.get_child_count() == 1 and detail.get_script() == null, "one static batch")
	var visual: MeshInstance3D = detail.get_node("RegisteredPost")
	u.check(visual.get_child_count() == 0 and visual.get_script() == null, "no new gameplay")
	u.check(visual.material_override.resource_path == FITTINGS_ROOT + "Livery.tres", "same livery")
	u.check(visual.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "unshadowed")
	u.check(visual.gi_mode == GeometryInstance3D.GI_MODE_DISABLED, "no GI")
	u.check(
			visual.visibility_range_end == 11.5 and visual.visibility_range_end_margin == 1.5,
			"carriage range and hysteresis"
	)
	u.check(visual.mesh.resource_path == FITTINGS_ROOT + "Satchel.tres", "authored cargo model")
	u.check(visual.mesh.get_surface_count() == 1, "one opaque surface")
	var arrays: Array = visual.mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var faces: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var finishes: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var triangles: int = roundi(float(faces.size()) / 3.0)
	u.check(triangles > 0 and triangles <= 12000, "mobile mesh budget")
	u.check(normals.size() == points.size() and finishes.size() == points.size(), "vertex data")
	var free: bool = true
	var valid: bool = true
	var nearest: float = 1.0
	for i in range(0, faces.size(), 3):
		var a: int = faces[i]
		var b: int = faces[i + 1]
		var c: int = faces[i + 2]
		var n: Vector3 = (points[c] - points[a]).cross(points[b] - points[a]).normalized()
		nearest = minf(nearest, minf(n.dot(normals[a]), minf(n.dot(normals[b]), n.dot(normals[c]))))
		valid = valid and finishes[a].x == finishes[b].x and finishes[b].x == finishes[c].x
		var low: Vector3 = points[a].min(points[b]).min(points[c])
		var high: Vector3 = points[a].max(points[b]).max(points[c])
		# The widest end of each die reaches 0.628 m at full travel.
		if low.x < 0.636 and high.x > -0.636 and high.z >= 0.853 and low.z < 1.16 and high.y > 0.49:
			free = false
	u.check(nearest > 0.1 and valid, "normals and finish indices")
	u.check(free, "both dies clear through their full stroke")
	u.data["satchel"] = { "triangles": triangles, "vertices": points.size(), "normal": nearest }
