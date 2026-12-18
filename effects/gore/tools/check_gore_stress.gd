extends SceneTree
## FX-01 budget stress test: 200 mixed-tier triggers through CombatEvents in GoreDemo,
## then settle. Asserts the active emitter, simulated gib and decal counts never exceed
## the budget (high quality, then low quality = half) and records frame times per window.
##   engine-cli check run --project <game dir> --script <game dir>/effects/gore/tools/check_gore_stress.gd --label FX-01 [--realtime]
## Frame times are only meaningful with rendering (no --headless); without --realtime the
## run is fixed-step, so the per-window CPU cost (usec) is the comparable number.

const DEMO := "res://effects/gore/GoreDemo.tscn"
const TRIGGERS := 200
const FRAMES_BETWEEN := 2

var _out: String = OS.get_environment("CHECK_OUT")
var _data: Dictionary = {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	seed(77)
	var demo: Node = (load(DEMO) as PackedScene).instantiate()
	root.add_child(demo)
	current_scene = demo
	for i: int in 3:
		await process_frame
	var gore: GoreFX = demo.get_node(^"EffectsDirector/Gore") as GoreFX
	var director: EffectsDirector = EffectsDirector.find(demo)
	if gore == null or director == null:
		_finish(false, "GoreFX or EffectsDirector missing")
		return
	var ok: bool = true
	var reasons: Array[String] = []
	for quality: StringName in [&"high", &"low"]:
		director.set_quality(quality)
		director.clear()
		await process_frame
		var result: Dictionary = await _burst(demo, gore)
		_data[String(quality)] = result
		if not bool(result["within_budget"]):
			ok = false
			reasons.append("%s: budget exceeded %s" % [quality, str(result["max"])])
		if bool(result["frame_time_rising"]):
			ok = false
			reasons.append("%s: frame time keeps rising %s" % [quality, str(result["window_usec"])])
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		root.get_viewport().get_texture().get_image().save_png(_out.path_join("stress_end_low.png"))
	_finish(ok, "; ".join(reasons))


func _burst(demo: Node, gore: GoreFX) -> Dictionary:
	var limits: Dictionary = gore.stats()
	var max_seen: Dictionary = {"active_emitters": 0, "simulated_gibs": 0, "decals": 0}
	var window_usec: Array[float] = []
	var window_fps: Array[float] = []
	var acc_usec: float = 0.0
	var acc_frames: int = 0
	var last: int = Time.get_ticks_usec()
	var rng := RandomNumberGenerator.new()
	rng.seed = 2026
	var total_frames: int = TRIGGERS * FRAMES_BETWEEN + 240
	for frame: int in total_frames:
		if frame % FRAMES_BETWEEN == 0 and frame / FRAMES_BETWEEN < TRIGGERS:
			var roll: float = rng.randf()
			var tier: int = 1 if roll < 0.35 else (2 if roll < 0.6 else (3 if roll < 0.8 else (4 if roll < 0.93 else 5)))
			demo.call(&"trigger", tier, rng.randf() < 0.3, rng.randi() % 3, 3.0 if rng.randf() < 0.15 else 9.0)
		await process_frame
		var now: int = Time.get_ticks_usec()
		acc_usec += float(now - last)
		last = now
		acc_frames += 1
		var s: Dictionary = gore.stats()
		for key: String in max_seen.keys():
			max_seen[key] = maxi(int(max_seen[key]), int(s[key]))
		if acc_frames == 40:
			window_usec.append(acc_usec / 40.0)
			window_fps.append(Engine.get_frames_per_second())
			acc_usec = 0.0
			acc_frames = 0
	var end_stats: Dictionary = gore.stats()
	var within: bool = int(max_seen["active_emitters"]) <= int(limits["emitter_limit"]) \
		and int(max_seen["simulated_gibs"]) <= int(limits["gib_limit"]) \
		and int(max_seen["decals"]) <= int(limits["decal_limit"])
	# "Continuously rising": the last third of the burst windows is clearly slower than the
	# middle third AND the settle windows did not come back down.
	var rising: bool = false
	var n: int = window_usec.size()
	if n >= 9:
		var third: int = n / 3
		var mid: float = _avg(window_usec.slice(third, 2 * third))
		var tail: float = _avg(window_usec.slice(2 * third, n))
		rising = tail > mid * 1.6 and window_usec[n - 1] > window_usec[third] * 1.6
	return {"limits": {"emitters": limits["emitter_limit"], "gibs": limits["gib_limit"], "decals": limits["decal_limit"]},
		"max": max_seen, "end": end_stats, "window_usec": window_usec, "window_fps": window_fps,
		"within_budget": within, "frame_time_rising": rising}


func _avg(values: Array) -> float:
	if values.is_empty():
		return 0.0
	var total: float = 0.0
	for v: float in values:
		total += v
	return total / float(values.size())


func _finish(ok: bool, reason: String) -> void:
	if not reason.is_empty():
		_data["reason"] = reason
	var file := FileAccess.open(_out.path_join("result.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"ok": ok, "data": _data}))
	file.close()
	quit()
