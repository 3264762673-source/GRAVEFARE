extends "res://tests/d54/m1_check.gd"
## Run rendered from a fresh HOME with CHECK_OUT. Pass tier=medium or
## tier=low and optionally images. Keep the same paused view and gameplay
## objects for each pair. Changes in draw count are measured, not estimated.

const FITTINGS_MARKER: String = "LINE_FITTINGS_RESULT"
const FITTINGS_ROOT: String = "res://assets/client/greyline/fittings/"
const HALLS: Dictionary[int, String] = {
	3: "NightStation",
	4: "ArchiveVault",
	5: "SignalHouse",
}

var _record: bool
var _grade: StringName
var _last: Image


func _run() -> void:
	u = Util.new(self)
	if DisplayServer.get_name() == "headless" or u.out_dir.is_empty():
		push_error("A rendered viewport with CHECK_OUT is required")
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
	u.check(not game.boot_loading(), "boot completed")
	if not game.boot_loading():
		game.settings.can_save = false
		game.graphics.apply(_grade)
		game.touch.force_visible = true
		game.touch.safe_insets_override = Vector4(68, 0, 68, 24)
		await load("res://tests/seven/night_ticket.gd").open(game)
		u.data["tier"] = _grade
		u.data["viewport"] = str(root.size)
		for number: int in HALLS:
			await game.start_induction(number)
			level = game.level
			var live: bool = is_instance_valid(level) and game.field_chapter() == number
			u.check(live, HALLS[number] + " level loaded")
			if live:
				await _inspect_hall(number)
			game.open_main_menu()
			await u.frames(6)
	u.finish(FITTINGS_MARKER)


func _inspect_hall(number: int) -> void:
	var title: String = HALLS[number]
	var orders: Node = level.get_node("Orders")
	for frame in 600:
		await process_frame
		if orders.active and not orders.preparing:
			break
	u.check(orders.active and not orders.preparing, title + " opening story")
	for frame in 360:
		orders.skip()
		if not orders.active:
			break
		await process_frame
	await u.frames(12)
	var stager: Node = level.get_node("LoadStager")
	for frame in 240:
		if stager.is_done():
			break
		await process_frame
	u.check(stager.is_done(), title + " static scenery ready")
	var camera: Camera3D = game.player.camera
	var released: bool = camera.is_current() and not orders.active and not paused
	u.check(released and game.graphics.tier == _grade, title + " live handover")
	var iron: Node3D = level.get_node_or_null(title + "/Ironwork")
	u.check(is_instance_valid(iron) and iron.is_visible_in_tree(), title + " iron visible")
	if not released or not is_instance_valid(iron):
		return
	var count: int = iron.get_child_count()
	u.check(count == (2 if number == 3 else 3), title + " mesh budget")
	var triangles: int = 0
	for part: Node in iron.get_children():
		triangles += _check_batch(part)
	u.check(triangles > 0 and triangles <= 12000, title + " triangle budget")
	u.data[title] = { "batches": count, "triangles": triangles }
	var original: Transform3D = camera.global_transform
	paused = true
	_last = null
	await process_frame
	await _pair(iron, camera, title + "_entry")
	match number:
		3:
			camera.look_at_from_position(Vector3(-1.5, 1.69, 54.82), Vector3(-4.6, 2.11, 51.37))
			await _pair(iron, camera, title + "_track")
		4:
			camera.look_at_from_position(Vector3(0, -3.36, 3.1), Vector3(0, -3.04, 9.83))
			await _pair(iron, camera, title + "_lift")
			camera.look_at_from_position(
					Vector3(-7.35, -3.22, -2.07),
					Vector3(-9.785, -3.085, -2.68)
			)
			await _pair(iron, camera, title + "_brake")
			camera.look_at_from_position(Vector3(0.46, 1.704, 11.76), Vector3(-2.079, 1.752, 11.58))
			await _pair(iron, camera, title + "_gate")
		5:
			camera.look_at_from_position(Vector3(-17.6, 5.72, 20.56), Vector3(-19.26, 6.37, 8.09))
			await _pair(iron, camera, title + "_gallery")
			camera.look_at_from_position(Vector3(-6.92, 1.66, 13.52), Vector3(-13.784, 2.22, 9.44))
			await _pair(iron, camera, title + "_vents")
			camera.look_at_from_position(
					Vector3(-2.19, 1.667, -1.74),
					Vector3(-10.57, 1.552, -11.428)
			)
			await _pair(iron, camera, title + "_incline")
	camera.global_transform = original
	camera.reset_physics_interpolation()
	_last = null
	paused = false
	u.check(iron.is_visible_in_tree() and camera.is_current(), title + " restored")


func _check_batch(part: Node) -> int:
	var label := String(part.name)
	var visual: GeometryInstance3D = part as GeometryInstance3D
	u.check(visual != null and part.get_child_count() == 0, label + " static visual only")
	if visual == null:
		return 0
	u.check(visual.get_script() == null and visual.is_visible_in_tree(), label + " no process")
	u.check(
			visual.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
			label + " no shadow"
	)
	u.check(visual.gi_mode == GeometryInstance3D.GI_MODE_DISABLED, label + " no GI")
	var paint: ShaderMaterial = visual.material_override as ShaderMaterial
	u.check(
			paint != null and paint.shader.resource_path == FITTINGS_ROOT + "fittings.gdshader",
			label + " enamel"
	)
	var copies: int = 1
	var model: Mesh
	if visual is MultiMeshInstance3D:
		var batch: MultiMesh = (visual as MultiMeshInstance3D).multimesh
		copies = batch.instance_count
		model = batch.mesh
	elif visual is MeshInstance3D:
		model = (visual as MeshInstance3D).mesh
	u.check(model != null and model.get_surface_count() == 1, label + " one surface")
	if model == null or model.get_surface_count() != 1:
		return 0
	u.check(model.resource_path.begins_with(FITTINGS_ROOT), label + " authored model")
	var arrays: Array = model.surface_get_arrays(0)
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var finishes: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var valid: bool = vertices.size() == normals.size() and finishes.size() == normals.size()
	u.check(valid and indices.size() % 3 == 0, label + " complete surface")
	if not valid:
		return 0
	var minimum: float = 1.0
	for i in range(0, indices.size(), 3):
		var a: int = indices[i]
		var b: int = indices[i + 1]
		var c: int = indices[i + 2]
		var face: Vector3 = (
				vertices[c]
				- vertices[a]
		).cross(vertices[b] - vertices[a]).normalized()
		minimum = minf(minimum, face.dot(normals[a]))
		valid = valid and finishes[a].x == finishes[b].x and finishes[a].x == finishes[c].x
	u.check(minimum > 0.999 and valid, label + " flat normals and separate finishes")
	return roundi(float(indices.size()) / 3.0) * copies


func _pair(iron: Node3D, camera: Camera3D, tag: String) -> void:
	var pose: Transform3D = camera.global_transform
	# A forced draw alone reuses the last submitted camera during pause.
	camera.force_update_transform()
	camera.reset_physics_interpolation()
	await process_frame
	iron.hide()
	RenderingServer.force_draw(false)
	var off: Vector2i = _counts()
	var before: Image = root.get_texture().get_image()
	iron.show()
	RenderingServer.force_draw(false)
	var on: Vector2i = _counts()
	var after: Image = root.get_texture().get_image()
	var cost: Vector2i = on - off
	u.check(pose.is_equal_approx(camera.global_transform), tag + " same view")
	u.check(cost.x > 0 and cost.x <= iron.get_child_count(), tag + " visible draw budget")
	u.check(cost.y > 0 and cost.y <= 12000, tag + " visible primitive budget")
	var lights: Array = _lights_in_view(camera)
	u.check(lights[0] <= 32, tag + " local light limit")
	var different: int = 0
	var moved: int = 0
	for y in range(0, after.get_height(), 2):
		for x in range(0, after.get_width(), 2):
			var d: Color = after.get_pixel(x, y) - before.get_pixel(x, y)
			if absf(d.r) + absf(d.g) + absf(d.b) > 0.048:
				different += 1
			if _last != null:
				var shift: Color = after.get_pixel(x, y) - _last.get_pixel(x, y)
				if absf(shift.r) + absf(shift.g) + absf(shift.b) > 0.12:
					moved += 1
	if _last != null:
		u.check(moved > 1500, tag + " distinct rendered angle")
	_last = after
	u.check(different > 40, tag + " visible casting")
	u.data[tag] = {
		"calls": [off.x, on.x],
		"primitives": [off.y, on.y],
		"changed_samples": different,
		"angle_samples": moved,
		"lights": lights,
	}
	if _record:
		var dest: String = u.out_dir.path_join(tag)
		u.check(before.save_jpg(dest + "_off.jpg", 0.94) == OK, tag + " baseline saved")
		u.check(after.save_jpg(dest + "_on.jpg", 0.94) == OK, tag + " result saved")


func _counts() -> Vector2i:
	var visible: int = Viewport.RENDER_INFO_TYPE_VISIBLE
	return Vector2i(
			root.get_render_info(visible, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME),
			root.get_render_info(visible, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)
	)
