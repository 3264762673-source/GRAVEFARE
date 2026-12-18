extends SceneTree
## V2 load probe (performance.md 加载实测): times the Start-mission path frame by frame on a cold
## process: menu button -> first frames. User args: `noprewarm` disables the intro prewarm,
## `nointro` disables the intro. Prints V2_LOAD_RESULT with per-frame gaps of the first 20 frames.
##   engine-cli check run --project <game> --script <game>/tests/v2/v2_load_probe.gd --realtime --label V2-LOAD [-- noprewarm|nointro]

const Util = preload("res://tests/doom/check_util.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	var args := OS.get_cmdline_user_args()
	var t_boot := Time.get_ticks_usec()
	await u.enter_main(false)
	# Boot: main scene change until 3 frames after it exists (the menu-time prewarm starts here).
	u.data["boot_ms"] = snappedf(float(Time.get_ticks_usec() - t_boot) / 1000.0, 0.1)
	var game: Node = u.game_root()
	var menus: Node = game.get_node("MenuLayer/Menus")
	if args.has("nointro"):
		game.set("v2_intro_enabled", false)
	# Menu phase: the menu-time offscreen prewarm runs here (its compile stall moved off Start).
	var menu_gaps: Array[float] = []
	var menu_last := Time.get_ticks_usec()
	# `faststart`: press Start 3 frames after the menu (interrupts the menu-time prewarm).
	for i in (3 if args.has("faststart") else 90):
		await process_frame
		var menu_now := Time.get_ticks_usec()
		menu_gaps.append(snappedf(float(menu_now - menu_last) / 1000.0, 0.1))
		menu_last = menu_now
	u.data["menu_max_gap_ms"] = menu_gaps.max()
	u.data["menu_over_100ms"] = menu_gaps.filter(func(g: float) -> bool: return g > 100.0).size()
	var gaps: Array[float] = []
	if args.has("trace"):
		if args.has("noprewarm"):
			var lvl4: Node = game.get("level")
			var intro4: Node = lvl4.get_node_or_null("IntroShot") if lvl4 != null else null
			if intro4 != null:
				intro4.set("prewarm_enabled", false)
		if args.has("nointro"):
			game.set("v2_intro_enabled", false)
		# Split the first frame: time spent inside start_mission (script), then process, then draw.
		var t_a := Time.get_ticks_usec()
		menus.call(&"start_mission")
		var t_b := Time.get_ticks_usec()
		await process_frame
		var t_c := Time.get_ticks_usec()
		await RenderingServer.frame_post_draw
		var t_d := Time.get_ticks_usec()
		u.data["trace_ms"] = {"start_mission_call": (t_b - t_a) / 1000.0, "to_process": (t_c - t_b) / 1000.0, "to_post_draw": (t_d - t_c) / 1000.0}
		await process_frame
		await RenderingServer.frame_post_draw
		u.data["trace_ms"]["second_frame"] = (Time.get_ticks_usec() - t_d) / 1000.0
		u.check(true, "traced")
		current_scene.queue_free()
		await process_frame
		u.finish("V2_LOAD_RESULT")
		return
	var t_click := Time.get_ticks_usec()
	if args.has("noprewarm"):
		var lvl: Node = game.get("level")
		var intro: Node = lvl.get_node_or_null("IntroShot") if lvl != null else null
		if intro != null:
			intro.set("prewarm_enabled", false)
	if args.has("nomarine"):
		var lvl2: Node = game.get("level")
		var intro2: Node = lvl2.get_node_or_null("IntroShot") if lvl2 != null else null
		if intro2 != null:
			intro2.set("marine_scene", null)
	# Start builds a fresh level instance: patch that one (the menu-time instance is discarded).
	# `newnoprewarm` turns the intro prewarm off; `newdummymarine` gives play() an empty body so
	# no marine model is drawn.
	var world_node: Node = game.get_node("World")
	world_node.child_entered_tree.connect(func(lvl5: Node) -> void:
		var intro5: Node = lvl5.get_node_or_null("IntroShot")
		if intro5 == null:
			return
		if args.has("newnoprewarm"):
			intro5.set("prewarm_enabled", false)
		if args.has("newdummymarine"):
			var empty := PackedScene.new()
			empty.pack(Node3D.new())
			intro5.set("marine_scene", empty), CONNECT_ONE_SHOT)
	if args.has("menuwarm"):
		# Draw the hall from the intro camera behind the menu first (what a loading prewarm would do).
		var lvl3: Node = game.get("level")
		var cam3: Camera3D = lvl3.get_node_or_null("IntroShot/Camera") if lvl3 != null else null
		if cam3 != null:
			var was_paused := paused
			cam3.current = true
			for k in 3:
				await process_frame
				await RenderingServer.frame_post_draw
			cam3.current = false
			t_click = Time.get_ticks_usec()
	menus.call(&"start_mission")
	var sync_ms := float(Time.get_ticks_usec() - t_click) / 1000.0
	var last := Time.get_ticks_usec()
	for i in 40:
		await process_frame
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		gaps.append(snappedf(float(now - last) / 1000.0, 0.1))
		last = now
	u.data["args"] = str(args)
	u.data["sync_ms"] = snappedf(sync_ms, 0.1)
	u.data["gaps_ms"] = gaps
	u.data["max_gap_ms"] = gaps.max()
	u.check(true, "measured")
	current_scene.queue_free()
	await process_frame
	await process_frame
	u.finish("V2_LOAD_RESULT")
