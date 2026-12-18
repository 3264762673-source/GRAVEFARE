extends "res://tests/squad/sq_m1_loop.gd"
## D-36 damage-cue coverage (rendered): real map 1 through the menu, then the pilot walks the
## player to the teleporter and starts it with a real F press (guardian + doubled spawns) and
## holds still in the circle without firing, so the player really takes hits; every rendered frame
## records whether the damage direction indicator shows a wedge.
##   engine-cli check run --project <root> --script <root>/tests/squad/sq_dmgcue_check.gd --label sq-dmgcue --timeout 600
## Prints SQ_DMGCUE_RESULT checks=N failures=M with the share of frames inside a "being hurt"
## window (a hero_damaged on the player within the last 1 s) that showed a wedge.
## Rules as sq_m1_loop.gd: menu clicks are real; the pilot only writes HeroIntent and presses F,
## and the check never edits health or emits events.

const WATCH_SECONDS: float = 60.0

var _hits: Array[float] = []
var _frames_hurt: int = 0
var _frames_hurt_wedge: int = 0
var _frames_total: int = 0
var _frames_wedge: int = 0
var _max_gap: float = 0.0
var _watching: bool = false
var _clock: float = 0.0
var _shot_wedge: bool = false


func _run() -> void:
	events = root.get_node("/root/SquadEvents")
	combat_events = root.get_node("/root/CombatEvents")
	events.connect(&"map_started", func(i: int, id: StringName) -> void: map_starts.append([i, String(id)]))
	events.connect(&"hero_damaged", _on_hurt)
	change_scene_to_file(str(ProjectSettings.get_setting("application/run/main_scene")))
	while current_scene == null:
		await process_frame
	await _frames(6)
	if not await _enter_and_select():
		_finish_cue()
		return
	await _landing()
	if hero == null:
		_finish_cue()
		return
	# Walk to the node, start it (real F) and stand in the circle without firing.
	var tp: Node3D = run.get(&"teleporter") as Node3D
	if tp != null:
		goal = tp.global_position
		goal_radius = 2.5
		var reach: float = float(tp.get(&"interact_radius")) - 0.5
		await _until(func() -> bool: return _flat(hero.global_position - tp.global_position).length() <= reach, 150.0)
		goal = Vector3.INF
		await _press_interact()
		await _seconds(0.3)
		_check(int(tp.get(&"state")) == 1, "F starts the node (guardian and doubled spawns)")
	pilot_on = false
	hero.call(&"set_input_owner", &"pilot")
	var intent: Object = hero.get(&"intent")
	intent.set(&"move", Vector2.ZERO)
	intent.set(&"primary", false)
	var ind: Node = get_first_node_in_group(&"squad_damage_indicator")
	_check(ind != null, "damage indicator present under the HUD")
	_watching = true
	var t: float = 0.0
	while t < WATCH_SECONDS and not _run_over():
		await process_frame
		var dt: float = 1.0 / 60.0
		t += dt
		_clock += dt
		_frames_total += 1
		var shown: bool = ind != null and float(ind.call(&"max_alpha")) > 0.25
		if shown:
			_frames_wedge += 1
		var hurt: bool = not _hits.is_empty() and _clock - _hits[_hits.size() - 1] <= 1.0
		if hurt:
			_frames_hurt += 1
			if shown:
				_frames_hurt_wedge += 1
		if shown and not _shot_wedge:
			_shot_wedge = true
			await _shot("dmgcue_wedge_real")
	_watching = false
	_finish_cue()


func _on_hurt(h: Node3D, amount: float, _from: Vector3) -> void:
	if not _watching or h != hero or amount <= 0.0:
		return
	if not _hits.is_empty():
		_max_gap = maxf(_max_gap, _clock - _hits[_hits.size() - 1])
	_hits.append(_clock)


func _finish_cue() -> void:
	var share: float = float(_frames_hurt_wedge) / float(maxi(_frames_hurt, 1))
	_data["hits"] = _hits.size()
	_data["frames_total"] = _frames_total
	_data["frames_with_wedge"] = _frames_wedge
	_data["frames_hurt_window"] = _frames_hurt
	_data["frames_hurt_window_with_wedge"] = _frames_hurt_wedge
	_data["hurt_window_wedge_share"] = snappedf(share, 0.001)
	_data["health_end"] = float(hero.get(&"health")) if hero != null and is_instance_valid(hero) else -1.0
	_check(_hits.size() >= 3, "the player really took hits while standing (%d)" % _hits.size())
	_check(_hits.is_empty() or _frames_hurt_wedge > 0, "the wedge shows during real hits")
	print("SQ_DMGCUE_INFO hits=%d hurt_frames=%d wedge_in_hurt=%d share=%.3f total_wedge_frames=%d" % [
			_hits.size(), _frames_hurt, _frames_hurt_wedge, share, _frames_wedge])
	_data["checks"] = _checks
	_data["failures"] = _failures
	_data["screenshots"] = _shots
	print("SQ_DMGCUE_RESULT checks=%d failures=%d" % [_checks, _failures.size()])
	if not _out.is_empty():
		var file := FileAccess.open(_out.path_join("result.json"), FileAccess.WRITE)
		file.store_string(JSON.stringify({"ok": _failures.is_empty(), "data": _data}))
		file.close()
	for bus in [events, combat_events]:
		if bus == null:
			continue
		for sig in bus.get_signal_list():
			for conn in bus.get_signal_connection_list(String(sig["name"])):
				var callable: Callable = conn["callable"]
				if callable.get_object() == self or callable.is_custom():
					bus.disconnect(String(sig["name"]), callable)
	if current_scene != null:
		current_scene.queue_free()
	load("res://game/squad/run/upgrade_catalog.gd").call(&"set_table", null)
	for i in 4:
		await process_frame
	quit(0 if _failures.is_empty() else 1)
