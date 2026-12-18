extends SceneTree
## V2 quick performance sample (real time, rendered): mission load time from the menu button and
## frame times through the defence peak (relay started, waves on both sides). Run with --realtime.
##   engine-cli check run --project <game> --script <game>/tests/v2/v2_perf.gd --label V2-PERF --realtime

const Util = preload("res://tests/doom/check_util.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	await u.enter_main(false)
	var game: Node = u.game_root()
	var menus: Node = game.get_node("MenuLayer/Menus")
	var t0 := Time.get_ticks_usec()
	menus.call(&"start_mission")
	var load_sync_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	var max_gap := 0.0
	var last := Time.get_ticks_usec()
	for i in 20:
		await process_frame
		var now := Time.get_ticks_usec()
		max_gap = maxf(max_gap, float(now - last) / 1000.0)
		last = now
	u.data["load_sync_ms"] = load_sync_ms
	u.data["load_max_frame_gap_ms"] = max_gap
	var player: CharacterBody3D = game.get("player")
	var level: Node3D = game.get("level")
	player.call(&"set_input_owner", &"script")
	player.set(&"invulnerable", true)
	var mission: Node = level.get_node("Mission")
	var relay: Node3D = mission.get("relay")
	player.global_position = relay.global_position + Vector3(0, 0.05, 4.0)
	player.rotation.y = PI
	relay.call(&"interact", player)
	var frames: Array[float] = []
	last = Time.get_ticks_usec()
	var start := last
	var peak := 0
	while float(Time.get_ticks_usec() - start) / 1000000.0 < 26.0:
		await process_frame
		var now := Time.get_ticks_usec()
		frames.append(float(now - last) / 1000.0)
		last = now
		peak = maxi(peak, int(mission.call(&"alive_count")))
		# Keep turning slowly so swarms from both gates come into view.
		player.rotation.y += 0.004
	frames.sort()
	var n := frames.size()
	var sum := 0.0
	for f in frames:
		sum += f
	u.data["frames"] = n
	u.data["avg_ms"] = sum / maxf(float(n), 1.0)
	u.data["p95_ms"] = frames[int(n * 0.95)]
	u.data["p99_ms"] = frames[int(n * 0.99)]
	u.data["max_ms"] = frames[n - 1]
	u.data["over_50ms"] = frames.filter(func(f: float) -> bool: return f > 50.0).size()
	u.data["peak_alive"] = peak
	u.check(n > 100, "sampled frames")
	current_scene.queue_free()
	await process_frame
	await process_frame
	u.finish("V2_PERF_RESULT")
