extends "res://tests/seven/quest_check.gd"
## Skip the announcement before the child speaks. Read the live quest
## sheet through the HUD tab and repeat after the evacuation bell.


func _run() -> void:
	await _enter_phone()
	player.invulnerable = true
	game.settings.can_save = false
	var pause_menu: Control = game.pause_menu
	_tab = game.get_node("HudLayer/QuestTab")
	_log = pause_menu._pause.root.get_node("QuestLog")
	_sheet = _log.get_node("Sheet")
	_menu = pause_menu._pause.panel
	_resume = pause_menu._pause.body.get_child(1)
	mission._on_lever_pulled()
	await _wait_for(&"relay")
	await _clear_north()
	await _skip_and_read(mission.Step.RELAY, "window")
	await _teleport(RELAY_STAND, mission.relay.aim_point())
	_press(&"interact")
	for tick: int in 1800:
		await physics_frame
		if mission.bell_rung:
			break
		if film.active:
			film.skip()
		elif tick % 12 == 0:
			_kill_segment(&"hold")
	u.check(mission.bell_rung and mission.checkpoint_id == &"relay", "evacuation checkpoint")
	await _skip_and_read(mission.Step.BELL, "cover")
	game.open_main_menu()
	await u.frames(4)
	u.finish("BELFRY_JOURNAL_RESULT")


func _skip_and_read(step: int, key: String) -> void:
	var skipped_at: float = -1.0
	for tick: int in 480:
		await physics_frame
		if film.active:
			var at: float = film.elapsed
			var index: int = film.index
			film.skip()
			if not film.active and index == step:
				skipped_at = at
		elif mission.step == step and not paused:
			break
	u.check(skipped_at >= 0.0 and skipped_at < 2.4, "skipped first line " + key)
	await u.frames(5)
	var goal: Dictionary = mission.objective_info()
	var ammo: int = player.weapons.rounds()
	_touch_button(_tab)
	await u.frames(6)
	_check_reading(key)
	var note: Label = _sheet.get_node("Page/Note")
	u.check(note.is_visible_in_tree() and not note.text.is_empty(), "note visible " + key)
	u.data[key] = {"at": skipped_at, "note": note.text, "goal": goal.id, "aim": goal.text}
	_touch_button(_resume)
	await u.frames(4)
	u.check(not paused and pad.visible and not _sheet.visible, "resumed " + key)
	u.check(mission.objective_info().id == goal.id and mission.step == step, "same goal " + key)
	u.check(not intent.fire and player.weapons.rounds() == ammo, "no input leak " + key)
