extends "res://tests/induction/field_foundry_checkpoint.gd"
## Use the checkpoint fixture to stand at each station. All journal taps run
## through the live viewport while the original movers and clock are running.
## Run once with order=high_low and once with order=low_high.


func _result_marker() -> String:
	return "SEVEN_QUEST_ROUTE_RESULT"


func _journey() -> void:
	player.invulnerable = true
	var pad: Control = game.touch
	pad.force_visible = true
	pad.refresh_layout()
	await _skip_cut(20)
	await u.frames(10)
	await _page("fork")
	await _turn(order[0], false)
	await _skip_cut(21 if order[0] == &"high" else 22)
	if order[0] == &"low":
		u.check(not mission.deck.is_open(), "the living map tracks the lift")
		await _page("rising")
		for tick in 300:
			if mission.deck.is_open():
				break
			await physics_frame
	await _page("first")
	_check_first_change()
	await _die_at_station(order[0])
	await _page("checkpoint")
	u.check(u.data.first == u.data.checkpoint, "same route after the checkpoint")
	await _cross()
	await _turn(order[1], false)
	await _skip_cut(23)
	await _page("cooling")
	for tick in 320:
		if mission.core_door.is_moving():
			break
		await physics_frame
	u.check(mission.core_door.is_moving(), "central door still moving")
	await _page("door")
	for tick in 320:
		if mission.core_door.is_open():
			break
		await physics_frame
	u.check(mission.core_door.is_open(), "central door passable")
	await _page("exit")
	u.check(u.data.cooling != u.data.door and u.data.exit != u.data.door, "distinct stages")
	if order[0] == &"low":
		u.check(u.data.rising != u.data.first, "lift reaches the gantry before announcing access")
	u.check(mission.shut_order == order and checkpoints.size() == 2, "no extra interaction")


func _engage(id: StringName) -> void:
	await super._engage(id)
	await u.frames(4)
	await _page("turn_" + String(id))


func _page(tag: String) -> void:
	await u.frames(3)
	var tab: Button = game.get_node("HudLayer/QuestTab")
	var plate: Control = game.pause_menu._pause.root.get_node("QuestLog/Sheet")
	var moment: float = mission.stats.time
	var hand: float = mission.valves[&"low"].progress
	var lift: Vector3 = mission.deck.position
	var door: Vector3 = mission.core_door.position
	var water: AudioStreamPlayer3D = level.get_node("FieldSound/Machines/Water")
	var source: AudioStream = water.stream
	var pressure := tag in ["rising", "cooling"]
	if pressure:
		u.check(water.playing and not water.stream_paused, "machine starts " + tag)
	u.check(tab.is_visible_in_tree(), "available " + tag)
	_press_log(tab)
	await u.frames(6)
	u.check(plate.is_visible_in_tree() and paused and game.is_paused(), "journal " + tag)
	u.check(
			moment == mission.stats.time
			and hand == mission.valves[&"low"].progress
			and lift == mission.deck.position
			and door == mission.core_door.position,
			"real pause " + tag
	)
	if pressure:
		u.check(not water.can_process() and water.stream_paused, "machine pauses with the map " + tag)
	var page: Node = plate.get_node("Page")
	u.check(page.get_node("Aim").text == mission.objective_info().text, "same destination " + tag)
	var rows: Node = page.get_node("Line/Stops")
	for id: StringName in [&"high", &"low"]:
		var row: String = "A" if id == &"low" else "B"
		var value: String = rows.get_node(row + "/Label/State").text
		if id == mission.active_valve:
			u.check(
					value == "%d%%" % floori(100 * mission.valves[id].progress),
					"live valve " + tag
			)
		elif id in mission.shut_order:
			u.check(value in ["已关闭", "Shut"], "shut valve " + tag)
		else:
			u.check(value in ["待关闭", "Open"], "open valve " + tag)
	var track: String = page.get_node("Plan/Route").text
	u.data[tag] = track
	u.check(
			not track.is_empty()
			and not plate.get_global_rect().intersects(
					game.pause_menu._pause.panel.get_global_rect()
			),
			"readable " + tag
	)
	if DisplayServer.get_name() != "headless" and tag in ["first", "turn_low", "exit"]:
		await u.screenshot(tag)
	_press_log(game.pause_menu._pause.body.get_child(1))
	await u.frames(2)
	u.check(not paused and not plate.is_visible_in_tree(), "resume " + tag)
	if pressure:
		u.check(
				water.can_process() and water.playing and not water.stream_paused and water.stream == source,
				"machine resumes the same sound after the map " + tag
		)


func _press_log(button: Button) -> void:
	for down: bool in [true, false]:
		var touch := InputEventScreenTouch.new()
		touch.position = button.get_global_rect().get_center()
		touch.pressed = down
		root.push_input(touch, true)
