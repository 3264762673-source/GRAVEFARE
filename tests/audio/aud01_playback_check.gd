extends SceneTree
## AUD-01 playback routing check: fires the M0 event sequence through CombatEvents and
## verifies voices start in the emitting frame, use the intended bus, and pause with
## the tree while UI cues keep playing. The check runner only offers Godot's Dummy
## audio driver, so the director is forced active (allow_dummy_driver) and nothing is
## audible; this proves routing and timing, not sound.
##   engine-cli check run --project <game> --script <game>/tests/audio/aud01_playback_check.gd --label AUD-01
## Prints AUD01_PLAYBACK_RESULT checks=N failures=M. Cannot judge audibility.

var _checks: int = 0
var _failures: PackedStringArray = []
var _data: Dictionary = {}


func _initialize() -> void:
	_run.call_deferred()


func _expect(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(what)


func _run() -> void:
	_data["display"] = DisplayServer.get_name()
	_data["audio_driver"] = AudioServer.get_driver_name()
	var scene: Node3D = Node3D.new()
	root.add_child(scene)
	var camera := Camera3D.new()
	scene.add_child(camera)
	camera.position = Vector3(0, 1.6, 0)
	camera.make_current()
	var director: AudioDirector = (load("res://audio/AudioDirector.tscn") as PackedScene).instantiate() as AudioDirector
	director.allow_dummy_driver = true
	scene.add_child(director)
	await process_frame
	_expect(not director._inert, "director active (driver %s, forced for test)" % AudioServer.get_driver_name())
	var bus: Node = root.get_node(^"CombatEvents")
	var started: Dictionary = {}
	director.cue_played.connect(func(id: StringName, _p: Vector3, _s: bool) -> void: started[id] = true)
	var sequence: Array = [
		[&"glock_shot", "Weapons", func() -> void: bus.emit_signal(&"weapon_fired", &"glock17", Transform3D.IDENTITY)],
		[&"axe_swing", "Weapons", func() -> void: bus.emit_signal(&"melee_swung", &"axe")],
		[&"axe_hit", "Impacts", func() -> void: bus.emit_signal(&"hit_landed", _hit(&"axe", 2, true))],
		[&"hit_flesh_light", "Impacts", func() -> void: bus.emit_signal(&"hit_landed", _hit(&"glock17", 1, false))],
		[&"kill_confirm", "Impacts", func() -> void: bus.emit_signal(&"enemy_killed", null, _hit(&"glock17", 3, false))],
		[&"player_hurt", "Impacts", func() -> void: bus.emit_signal(&"player_damaged", 12.0, Vector3.FORWARD, &"scroller")],
	]
	var playing: Dictionary = {}
	for step: Array in sequence:
		var fire: Callable = step[2]
		fire.call()
		var voices: Array = director._active.get(step[0], [])
		var ok: bool = false
		var bus_used: String = ""
		for entry: Array in voices:
			var player: Node = entry[0]
			if bool(player.get(&"playing")):
				ok = true
				bus_used = String(player.get(&"bus"))
		_expect(ok, "%s voice playing in the emitting frame" % step[0])
		_expect(bus_used == step[1], "%s on bus %s (got %s)" % [step[0], step[1], bus_used])
		playing[String(step[0])] = bus_used
		await process_frame
	_data["playing"] = playing
	# Pause: world voices pause, UI voices keep running.
	director.play_ui(&"confirm")
	paused = true
	await process_frame
	await process_frame
	var world_voice: Node = (director._active.get(&"player_hurt", [])[0] as Array)[0] if not director._active.get(&"player_hurt", []).is_empty() else null
	_expect(world_voice != null and world_voice.can_process() == false, "world voice does not process while paused")
	var ui_voice: Node = (director._active.get(&"ui_confirm", [])[0] as Array)[0] if not director._active.get(&"ui_confirm", []).is_empty() else null
	_expect(ui_voice != null and ui_voice.can_process(), "UI voice keeps processing while paused")
	paused = false
	# Peak meter sanity: something reached the Master bus during the sequence.
	var master_peak: float = maxf(AudioServer.get_bus_peak_volume_left_db(0, 0), AudioServer.get_bus_peak_volume_right_db(0, 0))
	_data["master_peak_db_after"] = master_peak
	director.stop_all()
	await process_frame
	scene.queue_free()
	await process_frame
	_data["failures"] = _failures
	print("AUD01_PLAYBACK_RESULT checks=%d failures=%d" % [_checks, _failures.size()])
	for f: String in _failures:
		print("  FAIL ", f)
	var out_dir: String = OS.get_environment("CHECK_OUT")
	if not out_dir.is_empty():
		var file := FileAccess.open(out_dir.path_join("result.json"), FileAccess.WRITE)
		file.store_string(JSON.stringify({"ok": _failures.is_empty(), "data": _data}))
		file.close()
	quit()


func _hit(weapon: StringName, tier: int, melee: bool) -> HitInfo:
	var info := HitInfo.new()
	info.weapon_id = weapon
	info.tier = tier
	info.is_melee = melee
	info.position = Vector3(0, 1.4, -3)
	info.killed = tier >= HitInfo.TIER_KILL
	return info
