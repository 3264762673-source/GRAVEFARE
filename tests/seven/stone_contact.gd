extends "res://tests/seven/keeper.gd"
## Render the same receiving floor three times in one frozen game frame.
## Check the actual material bound to the room, not a loose copy of its asset.
## Run rendered with tier=low or tier=medium. Pass images for paired evidence.

const STATIONS: Array[String] = ["Belfry", "Furnace", "Mail", "Register", "FirstLight"]
const DENSITIES: Array[int] = [12, 14, 10, 18, 18]
const ARCHIVE: String = "Generated/Navigation/Structure/M_v2_wet_flagstone/"
const VIEWS: Array[Vector3] = [
	Vector3(30.15, 1.62, 39.36),
	Vector3(32.85, 0.34, 36.49),
	Vector3(34.24, 1.58, 32.94),
	Vector3(36.20, 0.13, 29.38),
	Vector3(9.84, 1.63, 11.5),
	Vector3(13.63, 0.24, 14.24),
	Vector3(20.6, 1.63, 20.38),
	Vector3(17.94, 0.13, 18.64),
	Vector3(8.02, 1.63, 55.6),
	Vector3(11.07, 0.28, 52.51),
	Vector3(-7.09, 1.63, 66.27),
	Vector3(-9.54, 0.22, 69.56),
	Vector3(1.34, 1.63, 19.8),
	Vector3(4.14, 0.25, 17.15),
	Vector3(-7.12, -3.36, 2.5),
	Vector3(-10.36, -4.8, 2.94),
	Vector3(-9.61, 1.62, 15.72),
	Vector3(-6.99, 0.33, 12.39),
	Vector3(3.2, 1.62, 9.85),
	Vector3(1.73, 0.34, 6.1),
]
var _plates: bool
var _last_pose: Image


func _run() -> void:
	if DisplayServer.get_name() == "headless" or OS.get_environment("CHECK_OUT").is_empty():
		push_error("Run with CHECK_OUT and a rendered viewport")
		quit(2)
		return
	await _enter_phone()
	game.settings.can_save = false
	await load("res://tests/seven/night_ticket.gd").open(game)
	_plates = OS.get_cmdline_user_args().has("images")
	var tier: StringName = _arg("tier", "medium")
	game.graphics.apply(tier)
	u.data["tier"] = tier
	for i in range(STATIONS.size()):
		if not await _arrive(i + 1):
			break
		await u.frames(12)
		var mat: ShaderMaterial = _receiving_surface(i)
		u.check(mat != null, STATIONS[i] + " has live floor")
		if mat != null:
			await _probe_paving(i, mat)
	game.open_main_menu()
	await u.frames(4)
	u.finish("STONE_CONTACT_RESULT")


func _receiving_surface(i: int) -> ShaderMaterial:
	match i:
		0:
			return level.get_node("GlassHall").paving
		1:
			return level.get_node("PressureHall").cladding
		2:
			return level.get_node("Generated/Navigation/Geometry/YardPad").material_override
		3:
			var material: ShaderMaterial = level.get_node(ARCHIVE + "HallFloor").material_override
			for part: String in ["SideFloor", "Bottom"]:
				u.check(
						level.get_node(ARCHIVE + part).material_override == material,
						part + " shares surface"
				)
			return material
		4:
			return level.get_node("Generated/Navigation/Geometry/Ground/Yard").material_override
	return null


func _probe_paving(i: int, floor_mat: ShaderMaterial) -> void:
	var key: String = STATIONS[i]
	var cover: Texture2D = floor_mat.get_shader_parameter(&"station_cover")
	u.check(cover != null, key + " bound cover")
	if cover == null:
		return
	var area: Vector4 = floor_mat.get_shader_parameter(&"station_rect")
	var expected: Vector2i = Vector2i(area.z, area.w) * DENSITIES[i]
	u.check(
			cover.resource_path == "res://assets/client/greyline/lighting/" + key + ".res",
			key + " correct plate"
	)
	u.check(cover.get_size() == Vector2(expected), key + " metre scale")
	var image: Image = cover.get_image()
	u.check(
			image != null and image.has_mipmaps() and image.get_mipmap_count() >= 9,
			key + " filtered distance"
	)
	var depth: float = floor_mat.get_shader_parameter(&"station_shade")
	u.check(depth >= 0.45 and depth < 1.0, key + " leaves shadow detail")
	var camera: Camera3D = game.player.camera
	var start: Transform3D = camera.global_transform
	paused = true
	pad.hide()
	game.v2_hud.hide()
	await process_frame
	_last_pose = null
	for shot in range(2):
		var at: int = i * 4 + shot * 2
		camera.look_at_from_position(VIEWS[at], VIEWS[at + 1])
		camera.force_update_transform()
		await process_frame
		_measure_sky(camera, floor_mat, depth, key + str(shot))
	camera.global_transform = start
	camera.force_update_transform()
	pad.show()
	game.v2_hud.show()
	paused = false
	await process_frame


func _visible_work() -> Vector2i:
	var visible: int = Viewport.RENDER_INFO_TYPE_VISIBLE
	return Vector2i(
			root.get_render_info(visible, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME),
			root.get_render_info(visible, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)
	)


func _measure_sky(camera: Camera3D, mat: ShaderMaterial, depth: float, tag: String) -> void:
	var pose: Transform3D = camera.global_transform
	mat.set_shader_parameter(&"station_shade", 0.0)
	RenderingServer.force_draw(false)
	var off: Vector2i = _visible_work()
	var baseline: Image = root.get_texture().get_image()
	mat.set_shader_parameter(&"station_shade", depth)
	RenderingServer.force_draw(false)
	var on: Vector2i = _visible_work()
	var actual: Image = root.get_texture().get_image()
	RenderingServer.force_draw(false)
	var repeat: Image = root.get_texture().get_image()
	u.check(
			pose.is_equal_approx(camera.global_transform) and camera.is_current(),
			tag + " player lens locked"
	)
	u.check(off == on and on.x > 0 and on.y > 0, tag + " same batches and triangle count")
	if actual.get_data() != repeat.get_data():
		var stamps: Array[Vector2i] = []
		var mismatch: int = 0
		var peak: float = 0.0
		for y in range(actual.get_height()):
			for x in range(actual.get_width()):
				var a: Color = actual.get_pixel(x, y)
				var b: Color = repeat.get_pixel(x, y)
				if a != b:
					peak = maxf(peak, absf(a.get_luminance() - b.get_luminance()))
					mismatch += 1
					if stamps.size() < 8:
						stamps.append(Vector2i(x, y))
		print("STONE_DIFFERENCE ", tag, " ", mismatch, " ", peak, " ", stamps)
		actual.save_png(u.out_dir.path_join(tag + "_a.png"))
		repeat.save_png(u.out_dir.path_join(tag + "_b.png"))
	u.check(actual.get_data() == repeat.get_data(), tag + " static result")
	if _last_pose != null:
		u.check(_last_pose.get_data() != actual.get_data(), tag + " distinct camera")
	_last_pose = actual
	var affected: int = 0
	var clipped: int = 0
	var brightest: float = 0.0
	var total: float = 0.0
	var full: float = 0.0
	for y in range(0, actual.get_height(), 2):
		for x in range(0, actual.get_width(), 2):
			var old: float = baseline.get_pixel(x, y).get_luminance()
			var light: float = actual.get_pixel(x, y).get_luminance()
			if old - light > 0.012:
				affected += 1
				brightest = maxf(brightest, old - light)
				if old > 0.043 and light < 0.016:
					clipped += 1
			total += light
			full += old
	var ratio: float = total / maxf(full, 1.0)
	print(
			"STONE_FRAME ",
			tag,
			" changed=",
			affected,
			" clipped=",
			clipped,
			" brightness=",
			ratio,
			" draw=",
			on,
			" diff=",
			on - off
	)
	u.check(affected >= 60 and brightest > 0.022, tag + " visible base contact")
	u.check(ratio > 0.83 and ratio < 1.0, tag + " retain route contrast")
	u.check(clipped <= maxi(1, affected / 32), tag + " no crushed shadows")
	(
			u.data[tag]
	) = {
		"samples": affected,
		"clipped": clipped,
		"retained": ratio,
		"peak": brightest,
		"draws": on.x,
		"triangles": on.y,
	}
	if _plates:
		var file: String = u.out_dir.path_join(tag)
		u.check(baseline.save_jpg(file + "_off.jpg", 0.955) == OK, tag + " off plate")
		u.check(actual.save_jpg(file + "_on.jpg", 0.955) == OK, tag + " on plate")
