extends SceneTree
## D40-MENUFIX boot load probe (performance.md 加载实测): cold launch of the real entry scene
## (scenes/Main.tscn) frame by frame until the main menu is usable, rendered and in real time.
## Records every frame gap from the scene change on, the frame the loading veil first draws, the
## frame the menu becomes usable (menus.v2_menu_visible() and the backdrop camera current, veil
## gone), the per-step synchronous timings the game root reports (GameRoot.boot_steps, empty on
## builds without the staged boot), frames over 500 ms, then presses Start mission and records the
## first frame gaps after it. Screenshot boot_first_frame.png = the first drawn frame.
## Prints V2_BOOT_RESULT.
##   engine-cli check run --project <game> --script <game>/tests/v2/v2_boot_load_probe.gd --resolution 1280x720 --realtime --label D40-BOOT

const Util = preload("res://tests/doom/check_util.gd")

var u: Util


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	var t0 := Time.get_ticks_usec()
	change_scene_to_file(ProjectSettings.get_setting("application/run/main_scene"))
	var gaps: Array[float] = []
	var last := t0
	var veil_frame := -1
	var usable_frame := -1
	# Draw timestamps (post-draw) separate the render/compile share of each frame; the first
	# drawn frame after the game root exists is saved as boot_first_frame.png.
	var draws: Array[float] = []
	var shot := {"taken": false}
	var on_draw := func() -> void:
		draws.append(snappedf(float(Time.get_ticks_usec() - t0) / 1000.0, 0.1))
		if not shot["taken"] and u.game_root() != null and DisplayServer.get_name() != "headless":
			shot["taken"] = true
			var path := u.out_dir.path_join("boot_first_frame.png")
			root.get_viewport().get_texture().get_image().save_png(path)
			u.data["first_frame_shot"] = path
	RenderingServer.frame_post_draw.connect(on_draw)
	var process_at: Array[float] = []
	for i in 600:
		await process_frame
		var now := Time.get_ticks_usec()
		gaps.append(snappedf(float(now - last) / 1000.0, 0.1))
		process_at.append(snappedf(float(now - t0) / 1000.0, 0.1))
		last = now
		var game: Node = u.game_root() if current_scene != null else null
		if game == null:
			continue
		var menus: Node = game.get_node("MenuLayer/Menus")
		var veil := game.get_node_or_null("BootVeil/Veil") as CanvasItem
		if veil_frame < 0 and veil != null and veil.is_visible_in_tree():
			veil_frame = i
		var backdrop: Node3D = menus.call(&"menu_backdrop")
		var ready := (
				bool(menus.call(&"v2_menu_visible"))
				and backdrop != null
				and root.get_camera_3d() == backdrop.get_node("Camera")
				and not (game.has_method(&"boot_loading") and bool(game.call(&"boot_loading")))
		)
		if ready and usable_frame < 0:
			usable_frame = i
			u.data["usable_ms"] = snappedf(float(now - t0) / 1000.0, 0.1)
		if usable_frame >= 0 and i >= usable_frame + 90:
			break
	RenderingServer.frame_post_draw.disconnect(on_draw)
	var n := usable_frame + 4 if usable_frame >= 0 else 40
	u.data["boot_gaps_ms"] = gaps.slice(0, n)
	u.data["process_at_ms"] = process_at.slice(0, n)
	u.data["draw_at_ms"] = draws.slice(0, n)
	u.data["t0_ms"] = snappedf(float(t0) / 1000.0, 0.1)
	u.data["veil_frame"] = veil_frame
	u.data["usable_frame"] = usable_frame
	var loading: Array = gaps.slice(1, usable_frame + 1) if usable_frame >= 0 else gaps
	var idle: Array = gaps.slice(usable_frame + 1) if usable_frame >= 0 else []
	# Frame 0 is the scene change itself (main scene load before anything can draw).
	u.data["scene_change_ms"] = gaps[0]
	u.data["loading_max_gap_ms"] = loading.max() if not loading.is_empty() else -1.0
	u.data["loading_over_500ms"] = loading.filter(func(g: float) -> bool: return g > 500.0).size()
	u.data["menu_idle_max_gap_ms"] = idle.max() if not idle.is_empty() else -1.0
	var game: Node = u.game_root()
	if game != null and "boot_steps" in game:
		u.data["boot_steps"] = game.get(&"boot_steps")
	if game != null and "boot_frames" in game:
		u.data["boot_frames"] = game.get(&"boot_frames")
	# Displayed-frame intervals from the first drawn frame (the veil) to the usable menu; the time
	# before the first draw is the engine boot + main scene load (boot splash in a real launch).
	var draw_gaps: Array[float] = []
	var usable_at: float = float(u.data.get("usable_ms", 1e9))
	for k in range(1, draws.size()):
		if draws[k] > usable_at + 50.0:
			break
		draw_gaps.append(snappedf(draws[k] - draws[k - 1], 0.1))
	u.data["first_draw_ms"] = draws[0] if not draws.is_empty() else -1.0
	u.data["draw_gaps_ms"] = draw_gaps
	u.data["loading_max_draw_gap_ms"] = draw_gaps.max() if not draw_gaps.is_empty() else -1.0
	u.data["loading_draw_over_500ms"] = draw_gaps.filter(func(g: float) -> bool: return g > 500.0).size()
	u.check(usable_frame >= 0, "the menu becomes usable")
	u.check(veil_frame >= 0 and veil_frame <= 1, "the loading veil shows on the first frames (%d)" % veil_frame)
	# Accepted exception (D40-MENUFIX, lead decision): the intro prewarm's xeno first draws (skinned
	# body, eye material) are single driver shader compiles of ~0.6-0.8 s behind the veil. They are
	# reported, not passed: `loading_draw_over_500ms` and the frames over 500 ms stay in the data;
	# the check fails if any frame over 500 ms is not one of those prewarm frames or exceeds 1.2 s.
	var unexpected := 0
	var game_now: Node = u.game_root()
	var frames: Array = game_now.get(&"boot_frames") if game_now != null and "boot_frames" in game_now else []
	var accepted := 0
	for f: Array in frames:
		if f.size() < 2 or not (f[1] is float) or float(f[1]) <= 500.0:
			continue
		if String(f[0]).begins_with("prewarm") and float(f[1]) <= 1200.0:
			accepted += 1
		else:
			unexpected += 1
	u.data["accepted_prewarm_over_500ms"] = accepted
	u.check(unexpected == 0, "no loading frame over 500 ms outside the accepted xeno prewarm compiles (%d)" % unexpected)
	# Start mission: first frames after the press.
	if game != null and usable_frame >= 0:
		var menus: Node = game.get_node("MenuLayer/Menus")
		var start: Button = menus.call(&"start_mission_button")
		var t_press := Time.get_ticks_usec()
		menus.call(&"start_mission")
		var start_gaps: Array[float] = []
		var s_last := t_press
		for i in 20:
			await process_frame
			var now := Time.get_ticks_usec()
			start_gaps.append(snappedf(float(now - s_last) / 1000.0, 0.1))
			s_last = now
		u.data["start_gaps_ms"] = start_gaps
		u.data["start_first_frame_ms"] = start_gaps[0]
		u.check(start != null, "start button exists")
	current_scene.queue_free()
	await process_frame
	u.finish("V2_BOOT_RESULT")
	quit()
