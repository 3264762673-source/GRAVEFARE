extends "res://tests/seven/through_ticket.gd"
## Rendered, monotonic touch entry probe. Use --max-fps 30 --disable-vsync
## --resolution 1280x720 -- android_audio_test android_loading_test tier=medium. Dummy audio only.
## Fresh process per run. Excludes screenshot readback from timed segments.

var _last_draw: int
var _last_loop: int
var _draws_us: Array[int] = []
var _loops_us: Array[int] = []


func _track_draw() -> void:
	var now := Time.get_ticks_usec()
	_draws_us.append(now - _last_draw)
	_last_draw = now


func _track_loop() -> void:
	var now := Time.get_ticks_usec()
	_loops_us.append(now - _last_loop)
	_last_loop = now


func _begin() -> int:
	_draws_us.clear()
	_loops_us.clear()
	_last_draw = Time.get_ticks_usec()
	_last_loop = _last_draw
	return _last_draw


func _report(label: String, start: int, extra: Dictionary = {}) -> void:
	var item := {
		"elapsed_ms": (Time.get_ticks_usec() - start) / 1000.0,
		"draw_max_ms": _draws_us.max() / 1000.0,
		"loop_max_ms": _loops_us.max() / 1000.0,
		"draws": _draws_us.size(),
		"lod_px": root.mesh_lod_threshold,
		"nodes": get_node_count(),
		"static_mb": OS.get_static_memory_usage() / 1048576.0,
		"video_mb": Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0,
		"primitives": root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME),
		"calls": root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME),
	}
	item.merge(extra)
	print("LOAD_SAMPLE ", label, " ", JSON.stringify(item))
	item["draw_us"] = _draws_us.duplicate()
	item["loop_us"] = _loops_us.duplicate()
	u.data[label] = item


func _run() -> void:
	u = Util.new(self)
	_draw = DisplayServer.get_name() != "headless"
	if not _draw or not u.out_dir.is_absolute_path() or "--fixed-fps" in OS.get_cmdline_args():
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	var start := _begin()
	process_frame.connect(_track_loop)
	RenderingServer.frame_post_draw.connect(_track_draw)
	await u.enter_main(false)
	while u.game_root() == null and Time.get_ticks_usec() - start < 60000000:
		await process_frame
	game = u.game_root()
	if game == null:
		u.check(false, "single-player scene entered")
		u.finish("MOBILE_LOADING_RESULT")
		return
	game.settings.can_save = false
	game.touch.force_visible = true
	game.graphics.apply(StringName(_arg("tier", "medium")))
	menus = game.menus
	while game.boot_loading() or game.has_node("BootVeil"):
		if Time.get_ticks_usec() - start > 90000000:
			u.check(false, "station timed out")
			u.finish("MOBILE_LOADING_RESULT")
			return
		await process_frame
	await RenderingServer.frame_post_draw
	_report("menu", start, {"engine_ms": Time.get_ticks_msec(), "tier": game.graphics.tier,
		"size": str(root.size), "scale": root.scaling_3d_scale, "fps_cap": Engine.max_fps})
	u.data["boot"] = game.boot_steps.duplicate(true)
	u.check(game.menus.menu_backdrop() != null and paused, "station camera active")
	_menu = menus.v2_main_menu()
	_policy = await load("res://tests/seven/night_ticket.gd").open(game)
	var stops: Array[Button] = [_menu.induction_button, _menu.foundry_button, _menu.yard_button,
		_menu.registry_button, _menu.dawn_button]
	await _draws(3)
	if "shots" in OS.get_cmdline_user_args():
		await u.screenshot("menu")
	for digit in _arg("route", "12345"):
		var chapter := int(digit)
		if not await _visit(stops[chapter - 1], chapter):
			break
	RenderingServer.frame_post_draw.disconnect(_track_draw)
	process_frame.disconnect(_track_loop)
	_menu = null
	stops.clear()
	game.queue_free()
	await preload("res://tests/induction/film_audio.gd").release_mix(self)
	u.finish("MOBILE_LOADING_RESULT")


func _visit(button: Button, chapter: int) -> bool:
	u.check(button.is_visible_in_tree() and paused, "chapter button %d" % chapter)
	await process_frame
	var original_scale: float = root.scaling_3d_scale
	var start := _begin()
	_tap(button)
	var click := Time.get_ticks_usec() - start
	var mounted := 0
	var primed := false
	var skipped := false
	var covered := 0
	var safe := true
	var sample := "shots" in OS.get_cmdline_user_args()
	var staging: bool = chapter >= 3 or (chapter == 2 and game._mobile_entry)
	while Time.get_ticks_usec() - start < 30000000:
		await RenderingServer.frame_post_draw
		if game.field_chapter() != chapter or game.menus.v2_menu_visible():
			continue
		if mounted == 0:
			mounted = Time.get_ticks_usec() - start
		var orders: Node = game.level.get_node("Orders")
		if staging:
			var stager: Node = game.level.get_node("LoadStager")
			var warm: Node = game.level.get_node("RuntimeMonsterPrewarm" if chapter == 5 else "MonsterPrewarm")
			var ready: bool = stager.is_done() and not warm.is_processing()
			var cover: CanvasLayer = game.get_node_or_null("FieldCover")
			if cover != null and cover.visible:
				covered += 1
				safe = safe and paused and game.desktop_input.blocked and not game.gameplay_hud_visible()
				safe = safe and is_zero_approx(game.level.get_node("Mission").stats.time)
				safe = safe and not orders.transmission.visible and not game.touch.visible
				if sample and covered == 1:
					_capture_draw("cover%d" % chapter)
			else:
				safe = safe and ready
		if orders.active and not orders.preparing and orders.elapsed > 0.25 and not skipped:
			primed = orders._priming.is_empty() and not game.has_node("FieldCover")
			skipped = true
			orders.skip()
			continue
		if not paused and game.gameplay_hud_visible() and not game.player.locked:
			break
	var live: bool = mounted > 0 and not paused and game.gameplay_hud_visible() and not game.player.locked
	u.check(live and game.player.camera.current and game.touch.visible, "touch handoff %d" % chapter)
	_report("entry%d" % chapter, start, {"click_ms": click / 1000.0, "mount_draw_ms": mounted / 1000.0,
		"skipped": skipped, "covered_draws": covered})
	if not live:
		return false
	if chapter == 1:
		u.check(primed and skipped, "all prologue groups restored before skip")
	if staging:
		u.check(safe and covered > 0, "opaque staging with frozen simulation %d" % chapter)
		u.check(not game.desktop_input.blocked, "unlocked input %d" % chapter)
		if sample:
			_capture_draw("first%d" % chapter)
	u.check(not game.has_node("FieldCover") and not menus.field_loading, "uncovered input")
	u.check(is_equal_approx(original_scale, root.scaling_3d_scale), "full resolution at handoff %d" % chapter)
	u.check(game.graphics._covered_scale == 0.0, "no covered resolution leaked %d" % chapter)
	start = _begin()
	for frame in 30:
		await RenderingServer.frame_post_draw
	var quality: Node = game.level.get_node("FieldQuality")
	var geometry: Dictionary = {}
	if "android_loading_test" in OS.get_cmdline_user_args():
		var reduced := 0
		for pair in quality._details:
			if pair.reduced:
				reduced += 1
		geometry = {"models": quality._details.size(), "reduced": reduced, "occlusion": root.use_occlusion_culling}
		u.check(not quality._details.is_empty(), "mobile models %d" % chapter)
	_report("play%d" % chapter, start, geometry)
	if "shots" in OS.get_cmdline_user_args():
		await u.screenshot("play%d" % chapter)
	if "verify_detail" in OS.get_cmdline_user_args():
		_check_detail(quality)
	await process_frame
	game.open_main_menu()
	await _draws(12)
	u.check(paused and game.menus.v2_menu_visible(), "station reopened %d" % chapter)
	var warmup: Node = game.get_node("EntryWarmup")
	u.check(not warmup.is_running() and not warmup.is_background_running(), "previous warmup retired %d" % chapter)
	return true


func _capture_draw(label: String) -> void:
	root.get_texture().get_image().save_png(u.out_dir.path_join(label + ".png"))


## Diagnostic only, outside timing windows. Move the lens without a simulation
## step and put it back before the next draw. Do not move the player.
func _check_detail(quality: Node) -> void:
	var camera := root.get_camera_3d()
	var saved := camera.global_transform
	for pair in quality._details:
		if not is_instance_valid(pair.node):
			continue
		var box: AABB = pair.node.global_transform * pair.near.get_aabb()
		var material: Material = pair.node.material_override
		camera.global_position = box.end + Vector3.RIGHT * 55.0
		quality._refresh_detail()
		u.check(pair.node.mesh == pair.far, "far " + pair.near.resource_path)
		camera.global_position = box.get_center()
		quality._refresh_detail()
		u.check(pair.node.mesh == pair.near and pair.node.material_override == material, "close " + pair.near.resource_path)
	camera.global_transform = saved
	quality._refresh_detail()
