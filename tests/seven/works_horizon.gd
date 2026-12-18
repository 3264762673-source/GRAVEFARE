extends "res://tests/seven/line_fittings.gd"
## Compare the actual old backing geometry and the opaque clinker banks
## along the final run. Paired views share one camera, time and environment.

const LENSES: Dictionary = {
	"platform": [Vector3(-2.58, 1.25, -2.12), Vector3(0.6, 1.06, -7.68), 54.0],
	"leaf": [Vector3(-1.23, 1.02, -33.5), Vector3(0.52, 1.41, -39.67), 57.0],
	"bank": [Vector3(1.02, 3.38, -48.07), Vector3(0.0, 3.02, -63), 61.0],
	"freight": [Vector3(0.74, 3.14, -39.69), Vector3(-11.64, 9.34, -77.1), 43.0],
	"tram": [Vector3(4.13, 3.05, -49.66), Vector3(-3.62, 6.63, -87.4), 48.0],
	"bell": [Vector3(1.31, 3.15, -46.22), Vector3(-12, 16.3, -80), 56.0],
	"under": [Vector3(6.7, 3.01, -49.8), Vector3(-6.11, 7.3, -68.1), 62.0],
	"birth": [Vector3(12.24, 2.93, -50.1), Vector3(-5.49, 7.82, -91.0), 32.0],
	"clocks": [Vector3(27.0, 2.9, -48.75), Vector3(77.22, 4.5, -11.29), 53.0],
	"rim": [Vector3(-5.7, 1.65, -18.0), Vector3(-53.2, 11.71, -48.3), 56.0],
	"corner": [Vector3(3.54, 5.69, 26), Vector3(50, 11, 49), 63.0],
	"west": [Vector3(-13.04, 5.78, 24.67), Vector3(-41.0, 9.05, 55.0), 54.0],
}

var _backdrop: Node3D
var _bank: Node3D
var _old_bank: Array[MeshInstance3D]


func _run() -> void:
	u = Util.new(self)
	if DisplayServer.get_name() == "headless" or u.out_dir.is_empty():
		push_error("Use a rendered viewport and CHECK_OUT to inspect the outer banks.")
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
		root.size = Vector2i(_arg("width", "844").to_int(), _arg("height", "390").to_int())
		game.settings.can_save = false
		game.graphics.apply(_grade)
		game.touch.force_visible = true
		await load("res://tests/seven/night_ticket.gd").open(game)
		await game.start_induction(5)
		level = game.level
		u.check(game.field_chapter() == 5, "dawn loaded")
		await _inspect()
		game.open_main_menu()
		await u.frames(6)
	u.finish("WORKS_HORIZON_RESULT")


func _inspect() -> void:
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
	await u.frames(8)
	u.check(stager.is_done() and not paused and not orders.active, "active platform")
	_backdrop = level.get_node("Backdrop")
	_bank = _backdrop.get_node("ClinkerWorks")
	for part: Node in _backdrop.get_children():
		var label: String = part.name
		if not label.begins_with("Block_") and not label.begins_with("Hill_"):
			continue
		u.check(not part.visible, label + " retired casting")
		if label != "Block_0" and label != "Block_6":
			_old_bank.append(part)
	u.check(_old_bank.size() == 16, "whole old bank")
	var triangles: int = 0
	for item: MeshInstance3D in _bank.get_children():
		var model: ArrayMesh = item.mesh
		u.check(model != null and model.get_surface_count() == 1, "one surface " + str(item.name))
		u.check(
				item.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
				"silent backdrop"
		)
		var box: AABB = item.global_transform * model.get_aabb()
		var route := AABB(Vector3(-23.0, -2, -54), Vector3(46, 36, 84))
		u.check(not box.intersects(route), "clear of the playable yard " + str(item.name))
		triangles += model.surface_get_array_index_len(0) / 3
	u.check(triangles > 5000 and triangles <= 13500, "silhouette geometry budget")
	u.data["triangles"] = triangles
	u.data["tier"] = _grade
	u.data["viewport"] = str(root.size)
	var lens_rig: Node3D = load("res://tests/induction/field_visual.tscn").instantiate()
	level.add_child(lens_rig)
	var camera: Camera3D = lens_rig.get_node("Camera")
	camera.make_current()
	game._set_gameplay_hud_visible(false)
	paused = true
	await process_frame
	var changed: int = 0
	for tag: String in LENSES:
		var shot: Array = LENSES[tag]
		camera.fov = shot[2]
		camera.look_at_from_position(shot[0], shot[1])
		camera.force_update_transform()
		camera.reset_physics_interpolation()
		await process_frame
		changed += _same_view(tag, camera)
	u.check(changed >= 5, "seen from both sides of the crossing")
	paused = false
	game.player.camera.make_current()
	lens_rig.queue_free()
	await u.frames(5)


func _same_view(tag: String, eye: Camera3D) -> int:
	var pose: Transform3D = eye.global_transform
	_bank.hide()
	for old: MeshInstance3D in _old_bank:
		old.show()
	RenderingServer.force_draw(false)
	RenderingServer.force_draw(false)
	var off: Vector2i = _counts()
	var old_plate: Image = root.get_texture().get_image()
	for old: MeshInstance3D in _old_bank:
		old.hide()
	_bank.show()
	RenderingServer.force_draw(false)
	RenderingServer.force_draw(false)
	var on: Vector2i = _counts()
	var plate: Image = root.get_texture().get_image()
	var samples: int = 0
	var retained: int = 0
	var darkened: int = 0
	for y in range(0, plate.get_height(), 2):
		for x in range(0, plate.get_width(), 2):
			var day: Color = plate.get_pixel(x, y)
			var raw: Color = old_plate.get_pixel(x, y)
			if absf(raw.r - day.r) + absf(raw.g - day.g) + absf(raw.b - day.b) > 0.062:
				samples += 1
				if day.get_luminance() > 0.075:
					retained += 1
				if raw.get_luminance() > day.get_luminance() + 0.43:
					darkened += 1
	print(
			"WORKS_FRAME ",
			tag,
			" changed=",
			samples,
			" extra=",
			on - off,
			" crushing=",
			samples - retained,
			" black=",
			darkened
	)
	(
			u.data[tag]
	) = {
		"samples": samples,
		"draws": on.x,
		"extra": on.x - off.x,
		"faces": on.y - off.y,
		"readable": retained,
	}
	u.check(eye.is_current() and pose.is_equal_approx(eye.global_transform), tag + " still frame")
	u.check(on.x - off.x <= 3 and on.y - off.y <= 10800, tag + " far terrain budget")
	u.check(retained >= 0.94 * samples, tag + " atmosphere retained")
	if _record:
		var save: String = u.out_dir.path_join(tag)
		u.check(plate.save_jpg(save + "_now.jpg", 0.955) == OK, tag + " image saved")
		u.check(old_plate.save_jpg(save + "_then.jpg", 0.955) == OK, tag + " old saved")
	return int(samples >= 140)
