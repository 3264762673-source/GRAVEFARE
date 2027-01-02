extends "res://tests/seven/through_ticket.gd"
## Rendered, monotonic touch entry probe. Use --max-fps 30 --disable-vsync
## --resolution 1280x720 -- android_audio_test android_loading_test tier=medium. Dummy audio only.
## Pass full_opening route=1 for uninterrupted film timing and serial_loading_test
## to exercise the browser read path without a worker pool.
## Fresh process per run. Excludes screenshot readback from timed segments.

var _last_draw: int
var _last_loop: int
var _draws_us: Array[int] = []
var _loops_us: Array[int] = []
var _optic_draws := 0
var _blade_draws := 0
var _rotary_ready := false


func _track_optic() -> void:
	var lens := root.get_camera_3d()
	if lens == null:
		return
	var blade := lens.get_node_or_null(^"BladeProof")
	if blade != null:
		_blade_draws += 1
		var plate := game.get_node_or_null(^"FieldCover") as CanvasLayer
		u.check(plate != null and plate.visible and paused, "blade behind the chapter cover")
		var valid := blade.get_child_count() >= 2
		for part: MeshInstance3D in blade.get_children():
			valid = valid and part.layers == 2 and part.mesh != null
			for i in part.mesh.get_surface_count():
				var metal := part.get_active_material(i) as BaseMaterial3D
				if metal != null:
					valid = valid and metal.use_z_clip_scale
		u.check(valid and not game.player.weapons.swinging and game.player.weapons.current.id == &"bolter",
			"first-person blade surfaces without an actual swing")
	var proof := lens.get_node_or_null(^"OpticProof")
	if proof == null:
		return
	_optic_draws += 1
	var cover := game.get_node_or_null(^"FieldCover") as CanvasLayer
	u.check(cover != null and cover.visible and paused, "scope behind the chapter cover")
	u.check(proof.get_child_count() == 4 and game.player.weapons.current.id == &"bolter",
		"scope geometry without a live switch")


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
	RenderingServer.frame_pre_draw.connect(_track_optic)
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
	if game._delivery == null:
		var quay: Node = game.menus.menu_backdrop()
		u.check(quay != null and quay.has_node("Marine/AnimationPlayer") and quay._idle.is_playing(),
				"local station keeps the authored actor")
		for weapon: Resource in [game.v2_bolter, game.v2_chainsword]:
			var model: PackedScene = weapon.get(&"model_scene") if weapon != null else null
			u.check(model != null and model.can_instantiate(), "local weapon model bound with player")
	if game._mobile_entry:
		for path: String in [game.induction_path, game.foundry_path, game.mail_path, game.registry_path, game.dawn_path]:
			u.check(not ResourceLoader.has_cached(path), "no chapter mounted or retained at the station: " + path)
		if game.MobileEntry.serial() or OS.get_processor_count() < 4:
			u.check(not game._belfry_data.reading and game._belfry_data.held.is_empty(), "no threaded station reads")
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
	RenderingServer.frame_pre_draw.disconnect(_track_optic)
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
	_optic_draws = 0
	_blade_draws = 0
	_tap(button)
	var click := Time.get_ticks_usec() - start
	var mounted := 0
	var primed := false
	var skipped := false
	var covered := 0
	var safe := true
	var sample := "shots" in OS.get_cmdline_user_args()
	var full_opening := chapter == 1 and "full_opening" in OS.get_cmdline_user_args()
	var last_pose := 0
	var film_frames: Array[Vector2] = []
	var station_pass := false
	var drawn := 0
	var reach_id := 0
	var last_count := -1
	var total := 0
	var meter_valid := true
	var staging: bool = chapter >= 3 or (chapter == 2 and game._mobile_entry)
	# Later chapters include the entire unskipped transit reel. Keep a wall
	# clock watchdog independent of reel duration and the final handoff.
	var timeout := 150000000 if full_opening else (120000000 if chapter >= 2 else 30000000)
	while Time.get_ticks_usec() - start < timeout:
		await RenderingServer.frame_post_draw
		var veil := game.get_node_or_null(^"FieldCover") as CanvasLayer
		if veil != null:
			var meter := veil.get_node(^"%ShaderBar") as TextureProgressBar
			var status := veil.get_node(^"%Status") as Label
			meter_valid = meter_valid and "%" in status.text
			if meter.is_visible_in_tree():
				var counter := veil.get_node(^"%ShaderCount") as Label
				var percent := veil.get_node(^"%ShaderPercent") as Label
				var count := int(meter.value)
				if total == 0:
					total = int(meter.max_value)
				meter_valid = (meter_valid and total > 0 and meter.max_value == total
					and count >= last_count and count <= total and counter.text == "%d / %d" % [count, total]
					and counter.global_position.y >= meter.get_global_rect().end.y
					and percent.text == "%d%%" % floori(count * 100.0 / total)
					and percent.global_position.x >= counter.get_global_rect().end.x
					and is_equal_approx(meter.ratio, float(count) / total))
				last_count = count
		if game.field_chapter() != chapter or game.menus.v2_menu_visible():
			continue
		if mounted == 0:
			mounted = Time.get_ticks_usec() - start
		var orders: Node = game.level.get_node("Orders")
		var proof := game.level.get_node_or_null("SurfaceWarm") as SubViewport
		if is_instance_valid(proof):
			if not station_pass:
				proof.tree_exiting.connect(_verify_pass.bind(proof, chapter), CONNECT_ONE_SHOT)
				station_pass = true
			drawn = maxi(drawn, proof.draws)
			safe = safe and paused and game.has_node("FieldCover")
			if chapter == 1:
				var relay := orders.get_node("RailDrama/Defence/KnockStudy/Reach") as Node3D
				if reach_id == 0:
					reach_id = relay.get_instance_id()
				safe = safe and reach_id == relay.get_instance_id() and orders.preparing
				safe = safe and is_zero_approx(orders.elapsed) and not orders.get_node("Sweep").playing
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
		if orders.active and not orders.preparing:
			if full_opening:
				var now := Time.get_ticks_usec()
				if last_pose == 0:
					primed = orders._priming.is_empty() and not game.has_node("FieldCover")
				else:
					film_frames.append(Vector2(orders.elapsed, (now - last_pose) / 1000.0))
				last_pose = now
			elif orders.elapsed > 0.25 and not skipped:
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
	if game._mobile_entry:
		u.check(not game._belfry_data.reading and game._belfry_data.held.is_empty(), "station references released %d" % chapter)
		u.check(meter_valid and total > 0 and last_count == total, "progress and count agree %d" % chapter)
		u.check(_blade_draws == 1 and game.find_child("BladeProof", true, false) == null,
			"one covered blade draw, retired at handoff %d" % chapter)
		u.check(_optic_draws == 1 and game.find_child("OpticProof", true, false) == null,
			"one covered scope draw, retired at handoff %d" % chapter)
		u.check(station_pass and drawn > 0 and safe, "covered material draws %d" % chapter)
		var rehearsal: Node = game.level.get_node("RuntimeMonsterPrewarm" if chapter == 5 else "MonsterPrewarm")
		var actor_view := rehearsal.get_node("View") as SubViewport
		u.check(actor_view.msaa_3d == root.msaa_3d, "enemy sample count %d" % chapter)
		u.check(not game.level.get_node("Orders").waiting_for_surfaces, "materials ready %d" % chapter)
		_verify_grip(chapter)
		if chapter == 1:
			var study := game.level.get_node("Orders/RailDrama/Defence/KnockStudy") as Node3D
			u.check(study._reach.get_instance_id() == reach_id and not study.visible, "same radio hidden after handoff")
	if full_opening:
		u.check(primed and not skipped and not film_frames.is_empty() and film_frames.back().x > 60.0,
				"opening through the passage")
		# Write timings after the capture so console output does not affect the draw.
		for frame in film_frames:
			print("PV_DRAW ", snappedf(frame.x, 0.001), " ", roundi(frame.y * 1000.0))
	elif chapter == 1:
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


func _verify_grip(chapter: int) -> void:
	var grip: Node = game.player.view_model.find_child("Engraver", true, false)
	u.check(grip != null, "field grip present %d" % chapter)
	if grip == null:
		return
	# The same grip survives transfers. Only the yard and bridge issue the
	# rotary gun, and the old hall's minigun is never part of this campaign.
	_rotary_ready = _rotary_ready or chapter in [3, 5]
	u.check(not grip._issued.has(&"heavy_minigun"), "hall weapon skipped %d" % chapter)
	u.check(grip._issued.has(&"chaingun") == _rotary_ready, "rotary gun timing %d" % chapter)
	for id: StringName in grip.FITTINGS:
		if id == &"heavy_minigun" or (id == &"chaingun" and not _rotary_ready):
			continue
		var model := grip._issued.get(id) as PackedScene
		var expected := "res://assets/client/greyline/armory/%s.tscn" % grip.FITTINGS[id]
		u.check(model != null and model.resource_path == expected and model.can_instantiate(),
			"grip loaded %d %s" % [chapter, id])


func _verify_pass(view: SubViewport, chapter: int) -> void:
	u.check(view.msaa_3d == root.msaa_3d, "surface sample count %d" % chapter)
	u.check(view.cached > 0 and view.pending == 0, "resident shader modes %d" % chapter)
	# A second chapter reuses previously submitted HUD and sky programs.
	# Require every planned pipeline, and actual draws for new submissions.
	var plan := load("res://game/greyline/quality/field_shaders.gd") as Script
	var warm: Script = view.get_script()
	var missing: Array[String] = []
	var canvas := 0
	var sky := 0
	for group: String in plan.CHAPTERS:
		if str(chapter) not in group:
			continue
		for path: String in plan.CHAPTERS[group]:
			var bits := 3 if path in plan.INSTANCED else 1
			var shader: Shader = warm._resident.get(path)
			if shader == null or (int(warm._warmed.get(path, 0)) & bits) != bits:
				missing.append(path)
			elif view._submitted.has(shader):
				if shader.get_mode() == Shader.MODE_CANVAS_ITEM:
					canvas += 1
				elif shader.get_mode() == Shader.MODE_SKY:
					sky += 1
	u.check(view._remaining() == 0 and missing.is_empty(), "submitted programs %d %s" % [chapter, missing])
	u.check(view.canvas_draws >= canvas, "HUD and post effects %d" % chapter)
	u.check(view.sky_draws >= sky, "sky submitted %d" % chapter)
	u.data["warm%d" % chapter] = {
		"resident": view.cached, "materials": view.variants,
		"geometry": view.draws, "canvas": view.canvas_draws, "sky": view.sky_draws,
	}


func _capture_draw(label: String) -> void:
	root.get_texture().get_image().save_png(u.out_dir.path_join(label + ".png"))


## Diagnostic only, outside timing windows. Move the lens without a simulation
## step and put it back before the next draw. Do not move the player.
func _check_detail(quality: Node) -> void:
	var camera := root.get_camera_3d()
	var saved := camera.global_transform
	var requested := StringName(_arg("tier", "medium"))
	var tier: StringName = game.graphics.tier
	u.check(requested == &"auto" or tier == requested, "requested graphics tier " + String(requested))
	u.check(quality._tier == tier, "field and graphics tiers agree " + String(tier))
	# The high preset keeps the authored mesh at every distance. Only low
	# and medium substitute the reduced mesh when leaving the dead band.
	var should_reduce := tier != &"high"
	var observed := 0
	for pair in quality._details:
		if not is_instance_valid(pair.node):
			continue
		observed += 1
		var box: AABB = pair.node.global_transform * pair.near.get_aabb()
		var material: Material = pair.node.material_override
		camera.global_position = box.end + Vector3.RIGHT * 55.0
		quality._refresh_detail()
		var expected: Mesh = pair.far if should_reduce else pair.near
		u.check(pair.node.mesh == expected and pair.reduced == should_reduce, "far " + pair.near.resource_path)
		u.check(pair.node.material_override == material, "far material " + pair.near.resource_path)
		camera.global_position = box.get_center()
		quality._refresh_detail()
		u.check(pair.node.mesh == pair.near and not pair.reduced, "close " + pair.near.resource_path)
		u.check(pair.node.material_override == material, "close material " + pair.near.resource_path)
	camera.global_transform = saved
	quality._refresh_detail()
	u.check(observed > 0, "checked live detail pairs")
