extends SceneTree
## FX-01 render check: loads GoreDemo, fires T1-T5, a melee heavy hit and a close kill
## through the real CombatEvents -> EffectsDirector -> GoreFX path and screenshots each.
##   engine-cli check run --project <game dir> --script <game dir>/effects/gore/tools/check_gore_tiers.gd --label FX-01
## Optional: "-- --chapter 2" renders the chapter 2 palette.

const DEMO := "res://effects/gore/GoreDemo.tscn"

var _out: String = OS.get_environment("CHECK_OUT")
var _data: Dictionary = {"shots": []}
var _demo: Node = null
var _gore: GoreFX = null


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	seed(20261106)
	var scene: PackedScene = load(DEMO)
	_demo = scene.instantiate()
	root.add_child(_demo)
	current_scene = _demo
	await _frames(3)
	_gore = _demo.get_node(^"EffectsDirector/Gore") as GoreFX
	if _gore == null:
		_finish(false, "GoreFX not found under EffectsDirector")
		return
	var director: EffectsDirector = EffectsDirector.find(_demo)
	_data["handlers_hit_landed"] = director.handler_count(&"hit_landed") if director != null else -1
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var chapter: int = 2 if args.has("2") else 1
	if chapter == 2:
		_demo.call(&"toggle_chapter")
		await _frames(2)
	_data["chapter"] = chapter
	var plays: Array[Dictionary] = []
	_gore.gore_played.connect(func(tier: int, _p: Vector3) -> void: plays.append({"tier": tier}))
	# FXT-01: hit star on the first rendered frame after a T1 hit, T2 weak-point hit.
	_demo.call(&"trigger", 1, false, 0)
	await _frames(1)
	await _shot("t1_star")
	await _frames(30)
	_demo.call(&"trigger", 2, false, 0)
	await _frames(1)
	await _shot("t2_star")
	await _frames(40)
	# T1 x3 (rapid pistol hits), screenshot at the mist peak.
	for i: int in 3:
		_demo.call(&"trigger", 1, false, 1)
		await _frames(4)
	await _frames(4)
	await _shot("t1_peak")
	await _frames(40)
	await _shot("t1_after")
	# T2: weak-point hit, then a melee heavy hit with the blood arc.
	_demo.call(&"trigger", 2, false, 0)
	await _frames(6)
	await _shot("t2_peak")
	_demo.call(&"trigger", 2, true, 2)
	await _frames(7)
	await _shot("t2_melee_arc")
	await _frames(50)
	await _shot("t2_after")
	# T3 kill: spray, fallen body, pool spreading.
	_demo.call(&"trigger", 3, false, 1)
	await _frames(2)
	await _shot("t3_star_cloud")
	await _frames(6)
	await _shot("t3_peak")
	await _frames(200)
	await _shot("t3_pool")
	_demo.call(&"_pick_dummy", 1)
	# T4 execution burst.
	var stats_before: Dictionary = _gore.stats()
	_demo.call(&"trigger", 4, false, 0)
	await _frames(2)
	await _shot("t4_flash")
	await _frames(3)
	await _shot("t4_peak")
	await _frames(25)
	await _shot("t4_gibs_flying")
	await _frames(150)
	await _shot("t4_after")
	_data["t4_stats"] = _gore.stats()
	# T5 overclock burst.
	_demo.call(&"trigger", 5, false, 2)
	await _frames(2)
	await _shot("t5_flash")
	await _frames(3)
	await _shot("t5_peak")
	await _frames(150)
	await _shot("t5_after")
	_data["t5_stats"] = _gore.stats()
	# Close kill: blood flies at the camera and splashes the screen edge.
	_demo.call(&"trigger_close_kill")
	await _frames(12)
	await _shot("close_kill_flying")
	var splash_seen: int = 0
	for i: int in 12:
		await process_frame
		splash_seen = maxi(splash_seen, int(_gore.stats()["screen_splash_sprites"]))
	await _shot("close_kill_splash")
	_data["close_kill_splash_sprites"] = splash_seen
	_data["plays"] = plays
	_data["stats_before_t4"] = stats_before
	var tiers_played: Dictionary = {}
	for p: Dictionary in plays:
		tiers_played[int(p["tier"])] = true
	var ok: bool = tiers_played.has(1) and tiers_played.has(2) and tiers_played.has(3) and tiers_played.has(4) and tiers_played.has(5)
	var reason: String = "" if ok else "not every tier played: %s" % str(tiers_played.keys())
	var t4: Dictionary = _data["t4_stats"]
	if ok and int(t4["gibs_in_use"]) < 5:
		ok = false
		reason = "T4 burst launched too few gibs"
	if ok and int(t4["decals"]) < 5:
		ok = false
		reason = "T4 burst left too few splats"
	if ok and splash_seen < 1:
		ok = false
		reason = "close kill showed no screen splash"
	_finish(ok, reason)


func _frames(n: int) -> void:
	for i: int in n:
		await process_frame


func _shot(name: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var path: String = _out.path_join("%s.png" % name)
	root.get_viewport().get_texture().get_image().save_png(path)
	(_data["shots"] as Array).append(name)


func _finish(ok: bool, reason: String) -> void:
	if not reason.is_empty():
		_data["reason"] = reason
	var file := FileAccess.open(_out.path_join("result.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"ok": ok, "data": _data}))
	file.close()
	quit()
