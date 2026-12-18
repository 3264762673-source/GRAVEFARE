extends "res://tests/d54/m1_check.gd"
## Check the active WorldEnvironment at the cinematic handover, after
## reducing flash and upon leaving. Use a rendered window, a fresh HOME
## and CHECK_OUT. "images" keeps a small pair for each chapter.

var _tier: StringName
var _record: bool
var _quiet: bool


func _run() -> void:
	u = Util.new(self)
	if DisplayServer.get_name() == "headless" or u.out_dir.is_empty():
		u.check(false, "rendered check with CHECK_OUT required")
		u.finish("SHIFT_AIR_RESULT")
		return
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	_tier = StringName(_arg("tier", "medium"))
	_record = "images" in OS.get_cmdline_user_args()
	_quiet = "quiet" in OS.get_cmdline_user_args()
	root.size = Vector2i(_arg("width", "844").to_int(), _arg("height", "390").to_int())
	await u.enter_main(false)
	game = u.game_root()
	for frame in 1500:
		if not game.boot_loading():
			break
		await process_frame
	game.settings.can_save = false
	game.settings.set_value(&"camera_strength", 0.0 if _quiet else 1.0)
	game.settings.set_value(&"impact_detail", not _quiet)
	game.graphics.apply(_tier)
	game.touch.force_visible = true
	game.touch.safe_insets_override = Vector4(68, 0, 68, 24)
	await load("res://tests/seven/night_ticket.gd").open(game)
	u.data["tier"] = _tier
	u.data["quiet"] = _quiet
	u.data["view"] = str(root.size)
	for index in range(1, 6):
		await _transfer(index)
	u.finish("SHIFT_AIR_RESULT")


func _transfer(index: int) -> void:
	var tag: String = "m%d" % index
	game.settings.set_value(&"flash_strength", 0.0 if _quiet else 1.0)
	await game.start_induction(index)
	level = game.level
	var admitted: bool = is_instance_valid(level) and game.field_chapter() == index
	u.check(admitted, tag + " live level")
	if not admitted:
		return
	var air: Environment = level.get_node("WorldEnvironment").environment
	var orders: Node = level.get_node("Orders")
	for frame in 600:
		await process_frame
		if orders.active and not orders.preparing and orders.elapsed > 0.42:
			break
	var post: Node = game._v2_post_fx
	var bound: bool = is_instance_valid(post) and post._field_grade and post._env == air
	u.check(bound, tag + " scene environment bound")
	if not bound:
		game.open_main_menu()
		await u.frames(6)
		return
	var saved: Dictionary = post._env_saved.duplicate()
	var native_color: Color = saved.haze
	var film: Camera3D = orders.get_node("Camera")
	u.check(orders.active and not orders.preparing and film.is_current(), tag + " story view")
	u.check(game.graphics.tier == _tier, tag + " graphics retained")
	await _image(tag + "_film")
	var original: Dictionary = _values(air)
	var expected: Color = native_color
	var density: float = saved.density
	var gain: float = 1.0
	var white: float = post.through_white
	var sat: float
	match index:
		1:
			expected = post.station_haze
			density = post.station_density
			white = post.station_white
			sat = post.station_saturation
		2:
			expected = post.foundry_haze
			density = post.foundry_density
			white = post.foundry_white
			sat = post.foundry_saturation
		3:
			gain = post.yard_scatter
			sat = post.yard_saturation
		4:
			gain = post.registry_scatter
			sat = post.registry_saturation
		5:
			gain = post.dawn_scatter
			sat = post.dawn_saturation
	u.check(air.fog_enabled and air.fog_light_color.is_equal_approx(expected), tag + " local tint")
	u.check(is_equal_approx(air.fog_density, density), tag + " distance response")
	u.check(is_equal_approx(air.fog_light_energy, saved.scatter * gain), tag + " light in fog")
	u.check(is_equal_approx(air.tonemap_white, white), tag + " highlight shoulder")
	u.check(is_equal_approx(air.adjustment_saturation, sat), tag + " saturation")
	for frame in 240:
		orders.skip()
		if not orders.active:
			break
		await process_frame
	await u.frames(8)
	await _image(tag + "_play")
	var lens: Camera3D = game.player.camera
	u.check(lens.is_current() and not orders.active and not paused, tag + " control returned")
	u.check(lens.environment == null or lens.environment == air, tag + " live air")
	u.check(_values(air) == original, tag + " no air jump at cut")
	var lights: Array = _lights_in_view(lens)
	u.check(lights[0] <= 32, tag + " light budget")
	var fire: Button = game.touch.button(&"fire")
	var zone: Control = game.v2_hud.get_node("ObjectiveZone")
	var at: Rect2 = fire.get_global_rect()
	var text: String = game.v2_hud.objective_text()
	u.check(fire.is_visible_in_tree() and zone.is_visible_in_tree() and not text.is_empty(), tag + " field UI visible")
	u.check(not at.intersects(zone.get_global_rect()), tag + " clear touch and heading")
	game.settings.set_value(&"flash_strength", 0.0)
	post._on_player_damaged(6.0, Vector3.LEFT, &"test")
	post._update_grade(0.0)
	u.check(_values(air) == original and post.flash_level() == 0.0, tag + " muted grade stays steady")
	game.settings.set_value(&"flash_strength", 1.0)
	post._update_grade(0.0)
	u.check(_values(air) == original, tag + " silent hit cannot relight")
	u.check(at == fire.get_global_rect() and text == game.v2_hud.objective_text(), tag + " UI unchanged")
	post.grade_env_adjust = false
	post._apply_grade()
	u.check(_matches(air, saved), tag + " grade release")
	post.grade_env_adjust = true
	post._apply_grade()
	u.check(_values(air) == original, tag + " grade return")
	var strength: float = post.intensity
	post.intensity = strength * 0.5
	post._apply_grade()
	var half: float = saved.scatter * lerpf(1.0, gain, 0.5)
	u.check(is_equal_approx(air.fog_light_energy, half), tag + " half intensity")
	if index >= 3:
		u.check(air.fog_light_color.is_equal_approx(native_color), tag + " unchanged tint")
		u.check(is_equal_approx(air.fog_density, density), tag + " unchanged density")
	post.intensity = strength
	post._apply_grade()
	u.check(_values(air) == original, tag + " no cumulative gain")
	u.data[tag] = {
		"level": level.level_id, "live": original, "authored": native_color.to_html(false),
		"authored_density": saved.density, "authored_scatter": saved.scatter,
		"lights": lights, "objective": text,
	}
	game.open_main_menu()
	await u.frames(6)
	u.check(_matches(air, saved), tag + " menu restores original")


func _matches(air: Environment, saved: Dictionary) -> bool:
	return (
		air.fog_light_color.is_equal_approx(saved.haze)
		and is_equal_approx(air.fog_density, saved.density)
		and is_equal_approx(air.fog_light_energy, saved.scatter)
		and is_equal_approx(air.tonemap_white, saved.white)
		and air.adjustment_enabled == saved.enabled
		and is_equal_approx(air.adjustment_contrast, saved.contrast)
		and is_equal_approx(air.adjustment_saturation, saved.saturation)
	)


func _values(air: Environment) -> Dictionary:
	return {
		"haze": air.fog_light_color.to_html(false), "density": air.fog_density,
		"scatter": air.fog_light_energy,
		"white": air.tonemap_white, "enabled": air.adjustment_enabled,
		"contrast": air.adjustment_contrast, "saturation": air.adjustment_saturation,
	}


func _image(tag: String) -> void:
	await RenderingServer.frame_post_draw
	if _record:
		var path: String = u.out_dir.path_join(tag + ".jpg")
		var frame: Image = root.get_texture().get_image()
		u.check(frame.save_jpg(path, 0.93) == OK, tag + " saved")
		if frame.get_size() == Vector2i(844, 390):
			match tag:
				"m3_play":
					_read(frame, "workshop", Rect2i(258, 165, 68, 47), 19, 40, false)
				"m4_play":
					_read(frame, "under stairs", Rect2i(277, 186, 74, 52), 16, 32, false)
				"m5_play":
					_read(frame, "far gallery", Rect2i(602, 124, 72, 26), 46, 89, true)


## Broad bounds on displayed 8-bit RGB at the standard landscape entry.
## Sample static architecture away from the actor, lamps and touch controls.
func _read(frame: Image, key: String, area: Rect2i, lo: int, hi: int, warm: bool) -> void:
	var values: PackedFloat32Array = []
	var tint: float = 0.0
	for y in range(area.position.y, area.end.y, 2):
		for x in range(area.position.x, area.end.x, 2):
			var pixel: Color = frame.get_pixel(x, y)
			values.append(pixel.get_luminance() * 255.0)
			tint += pixel.r - pixel.b
	values.sort()
	var median: float = values[values.size() >> 1]
	tint *= 255.0 / values.size()
	u.data[key] = {"median": median, "red_minus_blue": tint}
	u.check(median >= lo and median <= hi, key + " shadow separation")
	u.check(tint > 4.0 if warm else tint < -3.0, key + " temperature")
