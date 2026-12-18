extends SceneTree
## FX-02 render check on GlitchDemo.tscn (Compatibility renderer, needs rendering):
## head/screen states in both chapters, burst shards, hit flash, overclock / execution / damage
## screen layers (HUD mock stays readable), glitch_shards provider, 20-head stress timing.
##   engine-cli check run --project <game> --script <game>/effects/glitch_head/tools/check_glitch_demo.gd --label FX-02

const DEMO := "res://effects/glitch_head/GlitchDemo.tscn"

var _out: String = OS.get_environment("CHECK_OUT")
var _data: Dictionary = {"shots": [], "failures": []}
var _demo: Node = null


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	seed(20261106)
	_demo = (load(DEMO) as PackedScene).instantiate()
	root.add_child(_demo)
	current_scene = _demo
	await _frames(20)
	var director: Node = _demo.get_node(^"EffectsDirector")
	var heads: Array[Node] = _demo.call(&"heads")
	_check(heads.size() == 4, "4 heads/screens in demo (got %d)" % heads.size())
	_check(bool(director.call(&"has_provider", &"glitch_shards")), "glitch_shards provider registered")
	for h: Node in heads:
		if h is ScreenGlitch:
			var top: Node = h
			while top.get_parent() != _demo.get_node(^"Enemies"):
				top = top.get_parent()
			_data["kind_" + String(top.name)] = String(h.get(&"resolved_kind"))
	_check(_data.get("kind_KeyboardWarrior", "") == "keyboard", "keyboard screen kind auto")
	_check(_data.get("kind_TrafficColossus", "") == "colossus", "colossus screen kind auto")
	# Sibling Screen planes hidden.
	var kb_screen: Node3D = _demo.get_node(^"Enemies/KeyboardWarrior/Model/Model/Armature/Skeleton3D/HeadAttach/ScreenAnchor/Screen")
	_check(not kb_screen.visible, "keyboard original Screen hidden")
	for chapter: int in [1, 2]:
		if chapter == 2:
			_demo.call(&"toggle_chapter")
			await _frames(4)
		for state: StringName in [&"normal", &"alert", &"wounded", &"executable"]:
			_demo.call(&"set_all_states", state)
			await _frames(14)
			await _shot("c%d_%s" % [chapter, state])
	# Chapter follows the director.
	var head: GlitchHead = heads[0] as GlitchHead
	_check(head.chapter == 2, "head follows director chapter_changed")
	_demo.call(&"toggle_chapter")
	_demo.call(&"set_all_states", &"normal")
	await _frames(6)
	# Close-up of one head and the two screens.
	var cam: Camera3D = _demo.get_node(^"Camera3D")
	var cam_home: Transform3D = cam.transform
	cam.global_transform = Transform3D(Basis(), Vector3(-2.6, 1.95, 1.3))
	await _frames(6)
	await _shot("closeup_scroller_c1")
	cam.global_transform = Transform3D(Basis(), Vector3(0.75, 1.75, 1.2))
	await _frames(6)
	await _shot("closeup_keyboard")
	var col_face: Node3D = _demo.get_node(^"Enemies/TrafficColossus/Model/Model/Armature/Skeleton3D/HeadAttach/ScreenAnchor/ScreenGlitch/Face")
	var face_pos: Vector3 = col_face.global_position
	var face_fwd: Vector3 = col_face.global_basis.z.normalized()
	cam.global_position = face_pos + face_fwd * 1.3
	cam.look_at(face_pos, Vector3.UP)
	await _frames(6)
	await _shot("closeup_colossus")
	cam.transform = cam_home
	# Hit flash.
	_demo.call(&"hit_flash_all", 0.3)
	await _frames(3)
	await _shot("hit_flash")
	await _frames(30)
	# Burst shards (headshot), chapter 1.
	var shards: GlitchShards = _demo.get_node(^"GlitchShards")
	var before: int = shards.fired_count
	_demo.call(&"burst_all")
	await _frames(5)
	await _shot("burst_c1_early")
	await _frames(12)
	await _shot("burst_c1_spread")
	_check(shards.fired_count - before == 4, "burst fired 4 shard bursts (got %d)" % (shards.fired_count - before))
	_check(not (heads[0] as GlitchHead).get_node(^"Board").visible, "head hidden after burst")
	await _frames(60)
	# Provider call as FX-01 does (T4 gibs).
	director.call(&"call_provider", &"glitch_shards", [Vector3(0, 1.2, 0.5), Vector3(0, 0.3, 1), 1.0])
	await _frames(8)
	await _shot("provider_burst")
	_check(shards.fired_count - before == 5, "provider fired one burst")
	_demo.call(&"restore_all")
	await _frames(60)
	# Overclock: start flash, active, end.
	_demo.call(&"toggle_overclock")
	await _frames(2)
	await _shot("overclock_flash")
	await _frames(10)
	await _shot("overclock_wave")
	await _frames(50)
	await _shot("overclock_active")
	var oc: OverclockScreen = _demo.get_node(^"OverclockScreen")
	_check(oc.level > 0.9, "overclock level up while active")
	_demo.call(&"toggle_overclock")
	await _frames(45)
	_check(not (oc.get_node(^"Effect") as CanvasItem).visible, "overclock layer hidden after end")
	await _shot("overclock_after")
	# Execution grade.
	_demo.call(&"execution")
	await _frames(6)
	await _shot("execution_peak")
	await _frames(45)
	var ex: ExecutionScreen = _demo.get_node(^"ExecutionScreen")
	_check(not (ex.get_node(^"Effect") as CanvasItem).visible, "execution layer ends in 0.6 s")
	# Damage edge and low health.
	_demo.call(&"damage", 30.0)
	await _frames(3)
	await _shot("damage_hit")
	await _frames(60)
	_demo.call(&"toggle_low_health")
	await _frames(30)
	await _shot("low_health")
	_demo.call(&"toggle_low_health")
	await _frames(5)
	# Keyboard broken + colossus windup via real events.
	_demo.call(&"keyboard_broken")
	var bus: Node = root.get_node(^"CombatEvents")
	var col: Node = _demo.get_node(^"Enemies/TrafficColossus")
	bus.emit_signal(&"enemy_state_changed", col, &"windup")
	await _frames(10)
	await _shot("kb_broken_colossus_windup")
	bus.emit_signal(&"enemy_state_changed", col, &"stunned")
	await _frames(6)
	await _shot("colossus_stunned")
	bus.emit_signal(&"enemy_state_changed", col, &"idle")
	# Stress: 20 extra heads, all alert, frame time.
	_data["baseline_process_ms"] = await _process_ms()
	_demo.call(&"spawn_stress_row")
	await _frames(10)
	_demo.call(&"set_all_states", &"alert")
	var t0: int = Time.get_ticks_usec()
	var samples: Array[float] = []
	for i: int in 120:
		var a: int = Time.get_ticks_usec()
		await process_frame
		samples.append(float(Time.get_ticks_usec() - a) / 1000.0)
	_data["stress_heads"] = _demo.call(&"heads").size()
	_data["stress_frame_ms_avg"] = (Time.get_ticks_usec() - t0) / 120000.0
	samples.sort()
	_data["stress_frame_ms_p95"] = samples[int(samples.size() * 0.95)]
	_data["stress_process_ms"] = Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
	_data["stress_process_ms_avg"] = await _process_ms()
	# Direct CPU cost of the head scripts: 600 simulated frames of all heads' _process.
	var all_heads: Array[Node] = _demo.call(&"heads")
	var c0: int = Time.get_ticks_usec()
	for f: int in 600:
		for h: Node in all_heads:
			h.call(&"_process", 1.0 / 60.0)
	_data["heads_script_ms_per_frame"] = float(Time.get_ticks_usec() - c0) / 600.0 / 1000.0
	await _shot("stress_20_heads")
	_finish()


## Average Performance TIME_PROCESS over 60 frames, in ms.
func _process_ms() -> float:
	var total: float = 0.0
	for i: int in 60:
		await process_frame
		total += Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
	return total / 60.0


func _check(ok: bool, what: String) -> void:
	if not ok:
		(_data["failures"] as Array).append(what)


func _frames(n: int) -> void:
	for i: int in n:
		await process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = root.get_viewport().get_texture().get_image()
	var path: String = _out.path_join(name + ".png")
	img.save_png(path)
	(_data["shots"] as Array).append(name)


func _finish() -> void:
	var ok: bool = (_data["failures"] as Array).is_empty()
	print("FX02_GLITCH_DEMO_RESULT failures=%d" % (_data["failures"] as Array).size())
	var f := FileAccess.open(_out.path_join("result.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify({"ok": ok, "data": _data}))
	f.close()
	quit()
