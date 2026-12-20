extends "res://tests/induction/field_hall_check.gd"
## Real field scenes and the project's fixed lighting cameras. Save each crop
## before measuring frame intervals so the texture readback is outside them.

const Station = preload("res://tests/induction/field_atrium.gd")
const RESULT: String = "FIELD_GRADE_RESULT"
const FIXTURE := preload("res://tests/induction/field_visual.tscn")
const LEGACY := "res://game/d54/m1_belfry/D54Belfry.tscn"
const PAIR_VIEWS: Array[String] = [
	"m1_entry",
	"m1_bridge",
	"m2_entry",
	"m2_core",
	"m2_tunnel",
]
const AIR_KEYS: Array[StringName] = [&"fog_light_color", &"fog_density", &"tonemap_white"]
const ENV_KEYS: Array[StringName] = [
	&"fog_enabled",
	&"fog_density",
	&"fog_light_color",
	&"fog_light_energy",
	&"ambient_light_color",
	&"ambient_light_energy",
	&"tonemap_mode",
	&"tonemap_exposure",
	&"glow_enabled",
	&"glow_hdr_threshold",
	&"glow_bloom",
	&"glow_intensity",
	&"tonemap_white",
	&"adjustment_enabled",
	&"adjustment_contrast",
	&"adjustment_brightness",
	&"adjustment_saturation",
	&"adjustment_color_correction",
]

var _post: Node
var _air: Environment
var _chapter: int
var _timed: bool
var _paired: bool
var _rid: RID
var _tier: StringName
var _original: Dictionary
var _station: Dictionary


func _run() -> void:
	u = Util.new(self)
	var sandbox: String = ProjectSettings.globalize_path("res://tmp/answer/dawngrade/")
	# Windows stores profiles in APPDATA. A test-specific directory can
	# describe that sandbox without changing the caller's home directory.
	var home := OS.get_environment("FIELD_GRADE_ROOT")
	if home.is_empty():
		home = OS.get_environment("HOME")
	home = home.simplify_path()
	if (
			not home.begins_with(sandbox)
			or not OS.get_user_data_dir().begins_with(home + "/")
			or not u.out_dir.begins_with(sandbox)
	):
		push_error("Use an isolated FIELD_GRADE_ROOT and CHECK_OUT under " + sandbox)
		quit(2)
		return
	if DisplayServer.get_name() == "headless":
		u.check(false, "A rendered window is required")
		u.finish(RESULT)
		return
	_tier = &"high"
	for choice: StringName in [&"low", &"medium"]:
		if String(choice) in OS.get_cmdline_user_args():
			_tier = choice
	_paired = "paired" in OS.get_cmdline_user_args()
	_timed = "timed" in OS.get_cmdline_user_args() or _paired
	u.check(not _timed or not OS.get_cmdline_args().has("--fixed-fps"), "real-time sample")
	await u.enter_main(false)
	game = u.game_root()
	for tick: int in 1800:
		if not game.boot_loading():
			break
		await process_frame
	u.check(not game.boot_loading(), "entry completed")
	if game.boot_loading():
		u.finish(RESULT)
		return
	_rid = root.get_viewport_rid()
	if _timed:
		RenderingServer.viewport_set_measure_render_time(_rid, true)
	game.touch.force_visible = true
	var quality_before: StringName = game.graphics.setting
	game.graphics.apply(_tier)
	u.check(game.graphics.tier == _tier, "requested quality applied")
	u.data["scale_3d"] = root.scaling_3d_scale
	for chapter: int in [1, 2]:
		_chapter = chapter
		await _survey()
	if _timed:
		RenderingServer.viewport_set_measure_render_time(_rid, false)
	game.graphics.apply(quality_before)
	game.v2_intro_enabled = false
	game.start_campaign_mission(0)
	await u.frames(5)
	u.check(game.level_path == LEGACY and not game.is_field_level(), "legacy station reentered")
	u.check(not game._v2_post_fx._field_grade, "legacy profile retained")
	_air = game.level.get_node("WorldEnvironment").environment
	for key: StringName in AIR_KEYS:
		u.check(_air.get(key) == _station[key], "campaign retained " + String(key))
	game.open_main_menu()
	await u.frames(6)
	u.data["views"] = _records
	u.data["size"] = str(root.size)
	u.data["tier"] = _tier
	u.data["renderer"] = RenderingServer.get_current_rendering_method()
	u.data["device"] = RenderingServer.get_video_adapter_name()
	u.finish(RESULT)


func _survey() -> void:
	var prefix: String = "m%d_" % _chapter
	var start: int = Time.get_ticks_usec()
	game.start_induction(_chapter)
	_room = game.level
	_mission = _room.get_node("Mission")
	_orders = _room.get_node("Orders")
	_post = game._v2_post_fx
	_air = _room.get_node("WorldEnvironment").environment
	_original = _snapshot()
	if _chapter == 1:
		_station = _original
	var handoff: int = Time.get_ticks_usec()
	await RenderingServer.frame_post_draw
	u.data[prefix + "first_ms"] = [
		snappedf((handoff - start) * 0.001, 0.01),
		snappedf((Time.get_ticks_usec() - handoff) * 0.001, 0.01),
	]
	for i: int in 180:
		if not _orders.preparing and (not _orders.active or _orders.elapsed > 0.52):
			break
		await process_frame
	u.check(_post._field_grade and _post._env == _air, prefix + "field profile bound")
	if _orders.active:
		u.check(_orders.get_node("Camera").current, prefix + "opening framed")
		await u.screenshot(prefix + "film")
		_orders.skip()
	else:
		u.check(game.player.camera.current and not paused, prefix + "direct camera")
	await u.frames(6)
	u.check(game.player.camera.current and not _orders.active, prefix + "gameplay framed")
	await u.screenshot(prefix + "play")
	game._set_gameplay_hud_visible(false)
	game._set_gameplay_blocked(true)
	paused = true
	var rig: Node3D = FIXTURE.instantiate() as Node3D
	_room.add_child(rig)
	_lens = rig.get_node("Camera")
	_lens.make_current()
	var views: Array[String] = []
	if _chapter == 1:
		views.assign(["entry", "bridge", "aisle", "bell", "gauge", "turn", "east"])
	else:
		_hall = _room.get_node("PressureHall")
		views.assign(["entry", "low", "high", "pump", "inlet", "tunnel", "hero", "core"])
	for key: String in views:
		await _frame_at(key)
	if _chapter == 2:
		await _cooling()
	await _switch()
	game.open_main_menu()
	await u.frames(9)
	u.check(game._v2_post_fx == null, prefix + "retired")
	u.check(_snapshot() == _original, prefix + "environment restored after return")


func _snapshot() -> Dictionary:
	var values: Dictionary = {}
	for key: StringName in ENV_KEYS:
		values[key] = _air.get(key)
	return values


func _cooling() -> void:
	for id: StringName in [&"low", &"high"]:
		_mission.valves[id].mark_open()
		_mission._apply_valve_effect(id, true)
	# The live radio and the door now advance on the physics clock. Wait
	# for normal chapter admission before measuring the actual light state.
	game.player.invulnerable = true
	_mission._start_core()
	for i in 180:
		await process_frame
		if _mission.core_state == &"cooling":
			break
	u.check(_mission.core_state == &"cooling", "cooling admitted")
	if _mission.core_state != &"cooling":
		return
	_lens.make_current()
	game._set_gameplay_hud_visible(false)
	game._set_gameplay_blocked(true)
	paused = false
	for i in 360:
		await physics_frame
		if _mission._core_t >= _mission.core_cool_seconds * 0.5 - 0.001:
			break
	paused = true
	await _frame_at("core", "_mid")
	u.check(absf(_hall._heat - 0.5) < 0.02, "halfway through cooling")
	paused = false
	for i in 600:
		await physics_frame
		if _mission.core_door.is_open():
			break
	paused = true
	await _frame_at("core", "_cold")
	await _frame_at("gate", "_cold")
	await _frame_at("entry", "_cold")
	u.check(_hall._heat > 0.99 and _mission.core_door.is_open(), "hatch open")
	var hot: float = _records["m2_core"].exposure.red_minus_blue
	var cold: float = _records["m2_core_cold"].exposure.red_minus_blue
	u.check(hot > 8.0 and cold < -3.0, "hot and cold furnace remain distinct")


func _switch() -> void:
	var prefix: String = "m%d_" % _chapter
	var applied: Dictionary = _snapshot()
	u.check(_air.fog_light_color != _original[&"fog_light_color"], prefix + "distance colour")
	u.check(_air.tonemap_white > _original[&"tonemap_white"], prefix + "filmic headroom")
	var elapsed: float = _post._hit_grade_t
	_post._hit_grade_t = 0.0
	_post._apply_grade()
	for key: StringName in AIR_KEYS:
		u.check(_air.get(key) == applied[key], prefix + "stable on impact " + String(key))
	u.check(_air.adjustment_contrast > applied[&"adjustment_contrast"], prefix + "impact cue")
	_post._hit_grade_t = elapsed
	_post._apply_grade()
	_post.grade_env_adjust = false
	_post._apply_grade()
	u.check(_snapshot() == _original, prefix + "environment disabled")
	_post.grade_env_adjust = true
	_post._apply_grade()
	u.check(_snapshot() == applied, prefix + "environment enabled")
	var intensity: float = _post.intensity
	_post.intensity = 0.0
	_post._apply_grade()
	u.check(_snapshot() == _original, prefix + "master disabled")
	_post.intensity = intensity
	_post._apply_grade()
	u.check(_snapshot() == applied, prefix + "master restored")
	_post.grade_enabled = false
	_post._apply_grade()
	await u.frames(3)
	u.check(not _post._grade_rect.visible, prefix + "grade disabled")
	u.check(_snapshot() == _original, prefix + "grade reset")
	u.check(
			is_equal_approx(_air.adjustment_contrast, _original[&"adjustment_contrast"]),
			prefix + "contrast reset"
	)
	u.check(
			is_equal_approx(_air.adjustment_saturation, _original[&"adjustment_saturation"]),
			prefix + "saturation reset"
	)
	await u.screenshot(prefix + "off")
	_post.grade_enabled = true
	_post._apply_grade()
	await u.frames(3)
	u.check(_post._grade_rect.visible, prefix + "grade back")
	u.check(_snapshot() == applied, prefix + "reapplied")
	await u.screenshot(prefix + "back")


func _frame_at(place: String, suffix: String = "") -> void:
	var eye: Array = Station.SIGHTS[place] if _chapter == 1 else EYES[place]
	_lens.look_at_from_position(eye[0], eye[1], Vector3.UP)
	if _chapter == 2 and eye.size() > 2:
		_lens.rotate_object_local(Vector3.UP, 0.115)
	_lens.fov = float(eye[2]) if eye.size() > 2 else 63.0
	var tag: String = "m%d_%s%s" % [_chapter, place, suffix]
	await u.frames(5)
	await _shoot(tag, _timed and place in ["bridge", "core", "entry"])


func _shoot(tag: String, timed: bool) -> void:
	await RenderingServer.frame_post_draw
	var image: Image = root.get_texture().get_image()
	u.check(image.save_png(u.out_dir.path_join(tag + ".png")) == OK, "recorded " + tag)
	var lamps: Array = _lights_in_view(_lens)
	var grey: Array = _grey(image)
	var row: Dictionary = {
		"lamps": lamps,
		"mean": grey[0],
		"centre": grey[1],
		"exposure": _exposure(image),
		"calls": root.get_render_info(
				Viewport.RENDER_INFO_TYPE_VISIBLE,
				Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME
		),
		"triangles": root.get_render_info(
				Viewport.RENDER_INFO_TYPE_VISIBLE,
				Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME
		),
		"fog": str(_air.fog_light_color),
		"density": _air.fog_density,
		"white_point": _air.tonemap_white,
		"ambient": str(_air.ambient_light_color),
		"contrast": _air.adjustment_contrast,
		"saturation": _air.adjustment_saturation,
	}
	u.check(grey[0] > 11.0 and grey[0] < 175.0, tag + " exposure")
	u.check(lamps[0] < lamps[2], tag + " light budget")
	u.check(row.exposure.crushed < 0.30, tag + " near-black coverage")
	u.check(row.exposure.clipped < 0.05, tag + " near-white coverage")
	if tag in ["m1_entry", "m1_bell"]:
		u.check(row.exposure.clipped < 0.012, tag + " window headroom")
	if tag in ["m2_tunnel", "m2_pump"]:
		u.check(row.exposure.dim < 0.18, tag + " wall texture above near-black")
	if _paired:
		await _compare(tag, row)
	elif timed:
		row.merge(await _sample_window(90))
	_records[tag] = row


## The old profile kept the scene fog and white point, with a small contrast
## and saturation lift. Recreate those values on a paused, undamaged camera.
## Both sides keep the original grade quad. No profile changes while sampling.
func _compare(tag: String, row: Dictionary) -> void:
	var current: Dictionary = _snapshot()
	var master: float = _post.intensity
	var amount: float = master * _post.grade_amount
	u.check(is_equal_approx(amount, _post.grade_amount_now), tag + " steady reference")
	var old: Dictionary = {}
	for key: StringName in AIR_KEYS:
		old[key] = _original[key]
	var boost: float = master * _post.grade_contrast * _post.field_contrast_scale
	old[&"adjustment_contrast"] = 1.0 + boost * amount
	old[&"adjustment_saturation"] = 1.0 + master * _post.grade_saturation * amount
	for key: StringName in old:
		_air.set(key, old[key])
	await u.frames(4)
	await RenderingServer.frame_post_draw
	var image: Image = root.get_texture().get_image()
	var saved: Error = image.save_png(u.out_dir.path_join(tag + "_before.png"))
	u.check(saved == OK, tag + " saved previous profile")
	var grey: Array = _grey(image)
	row["before"] = {
		"exposure": _exposure(image),
		"mean": grey[0],
		"centre": grey[1],
		"calls": root.get_render_info(
				Viewport.RENDER_INFO_TYPE_VISIBLE,
				Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME
		),
		"triangles": root.get_render_info(
				Viewport.RENDER_INFO_TYPE_VISIBLE,
				Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME
		),
	}
	u.check(row.before.calls == row.calls, tag + " unchanged draw count")
	u.check(row.before.triangles == row.triangles, tag + " unchanged geometry")
	if tag in PAIR_VIEWS:
		row["pairs"] = await _benchmark(tag, old, current, row.calls)
	for key: StringName in old:
		_air.set(key, current[key])
	u.check(_snapshot() == current, tag + " profile restored")


func _benchmark(tag: String, old: Dictionary, current: Dictionary, calls: int) -> Array[Dictionary]:
	var previous_cap: int = Engine.max_fps
	Engine.max_fps = 0
	u.data["pair_max_fps"] = Engine.max_fps
	u.data["pair_vsync"] = DisplayServer.window_get_vsync_mode()
	var pairs: Array[Dictionary] = []
	for step: int in 6:
		var pair: Dictionary = {}
		for side: int in 2:
			var before: bool = (side + step) % 2 == 0
			var profile: Dictionary = old if before else current
			for key: StringName in old:
				_air.set(key, profile[key])
			var sample: Dictionary = await _sample_window(24)
			var draws: int = root.get_render_info(
					Viewport.RENDER_INFO_TYPE_VISIBLE,
					Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME
			)
			u.check(draws == calls, tag + " same draws " + str(draws))
			pair["before" if before else "after"] = sample
		pairs.append(pair)
	Engine.max_fps = previous_cap
	return pairs


func _sample_window(count: int) -> Dictionary:
	var totals: Array[float] = []
	var cpu: Array[float] = []
	var gpu: Array[float] = []
	for frame: int in 8:
		await RenderingServer.frame_post_draw
	var cpu_total: float = 0.0
	var start: int = Time.get_ticks_usec()
	var last: int = start
	for frame: int in count:
		await RenderingServer.frame_post_draw
		var now: int = Time.get_ticks_usec()
		totals.append((now - last) * 0.001)
		last = now
		var render_ms: float = RenderingServer.viewport_get_measured_render_time_cpu(_rid)
		cpu.append(render_ms)
		cpu_total += render_ms
		gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(_rid))
	return {
		"mean_ms": (last - start) * 0.001 / count,
		"mean_cpu_ms": cpu_total / count,
		"display_ms": _quantiles(totals),
		"cpu_ms": _quantiles(cpu),
		"gpu_ms": _quantiles(gpu),
	}


## Sample display-space code values on a three-pixel grid. Keep the dim
## threshold separate so a dark but textured wall is not counted as black.
func _exposure(image: Image) -> Dictionary:
	var samples: int = 0
	var dim: int = 0
	var black: int = 0
	var white: int = 0
	var warm: float = 0.0
	for y: int in range(0, image.get_height(), 3):
		for x: int in range(0, image.get_width(), 3):
			var pixel: Color = image.get_pixel(x, y)
			var luma: float = 0.299 * pixel.r + 0.587 * pixel.g + 0.114 * pixel.b
			black += int(luma < 0.02)
			white += int(luma > 0.98)
			dim += int(luma < 12.0 / 255.0)
			warm += pixel.r - pixel.b
			samples += 1
	var n: float = maxf(1.0, samples)
	return {
		"crushed": black / n,
		"clipped": white / n,
		"dim": dim / n,
		"red_minus_blue": warm * 255.0 / n,
	}


func _quantiles(values: Array[float]) -> Array:
	values.sort()
	var result: Array[float] = []
	for percentile: float in [0.5, 0.95, 0.99]:
		result.append(snappedf(values[ceili(percentile * values.size()) - 1], 0.01))
	return result
