extends "res://tests/induction/field_foundry_checkpoint.gd"
## Use the checkpoint rig for placement and forced deaths. All dialogue buttons
## receive viewport touches. Exercise both order=high_low and order=low_high.

const LOG := "Top/Record"
const BACK := "Review/Sheet/Titlebar/Back"
const NEXT := "Advance"
var strip: Control


func _result_marker() -> String:
	return "SEVEN_CONTINUITY_ROUTE_RESULT"


func _journey() -> void:
	player.invulnerable = true
	game.touch.force_visible = true
	game.touch.refresh_layout()
	mission.core_door.finished.connect(_opened)
	strip = orders.get_node("HudLayer/Film/Radio")
	var high: bool = order[0] == &"high"
	var first: String = "vent" if high else "steel"
	var second: String = "down" if high else "above"
	await _opening()
	await _turn(order[0], false)
	await _line(first)
	u.check(orders.index == (21 if high else 22), "correct valve scene")
	u.check(not strip.automatic, "manual mode survives opening skip")
	if not high:
		u.check(mission.deck.is_moving(), "review starts while the ramp rises")
	await _review(first)
	_press(NEXT)
	await _line(second)
	await _check_returns(second)
	u.check(
			mission.deck.is_open() != high and mission.steam_on != high,
			"second line matches route"
	)
	_press(NEXT)
	await u.frames(6)
	_check_first_change()
	await _die_at_station(order[0])
	_check_first_change()
	_transcript(["dark", "heat", first, second])
	await _cross()
	await _turn(order[1], false)
	await _line("cool")
	_press(NEXT)
	await _line("stairs")
	u.check(mission.core_door.is_moving(), "review starts while the service door rises")
	await _review("stairs")
	_press(NEXT)
	await _line("welcome")
	await _check_returns("welcome")
	u.check(mission.core_door.is_open(), "door has reached the platform by invitation")
	_press(NEXT)
	await u.frames(6)
	await _die_at_station(order[1])
	_transcript(["dark", "heat", first, second, "cool", "stairs", "welcome"])
	u.check(mission.shut_order == order and checkpoints.size() == 2, "both saves issued once")
	u.check(orders.index == 23 and not orders.active, "no repeated exchange on recovery")
	u.check(mission.core_door.is_open() and _door_opened == 1, "door kept open exactly once")
	await _teleport(Vector3(18.0, 0.0, 19.5), Vector3(18.0, 1.4, 12.0))
	await _walk_to(Vector3(18.0, 0.0, 16.1), 0.25)
	await _line("returning")
	u.check(victories == 0 and orders.index == 24, "ending before results")
	_press("../Skip")
	await u.frames(5)
	u.check(victories == 1 and game.last_results.get("won", false), "single results handoff")
	u.check(not strip.holding() and not strip.visible, "results clear all dialogue holds")
	u.data["checkpoints"] = checkpoints
	u.data["deaths"] = deaths
	u.data["order"] = order


func _check_returns(line: String) -> void:
	# Compare with the live mission's physical pipes, independently of shot names.
	for tick: int in 440:
		if orders.elapsed >= orders._line_end - 0.5:
			break
		await process_frame
	var high: bool = level.get_node("Pipes/High/Flow").visible
	var low: bool = level.get_node("Pipes/Low/Flow").visible
	var exterior: Node = orders.get_node("RailDrama/Quay")
	var gauge: ShaderMaterial = exterior.get_node("PressureWalk/Regulator").material_override
	var leaks: Node = exterior.get_node("FurnaceAir/Regulator")
	var actual: Vector2 = gauge.get_shader_parameter(&"returns")
	u.check(actual == Vector2(float(low), float(high)), "glass matches live valves " + line)
	u.check(leaks.get_node("High").visible != high, "high vent matches high return " + line)
	u.check(leaks.get_node("Low").visible != low, "low vent matches low return " + line)
	u.check(mission.steam_on != high and mission.deck.is_open() == low, "passages " + line)
	await u.screenshot(line + "_returns")


func _opening() -> void:
	await _line("dark")
	_touch("Top/Auto", 4, true)
	strip.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	_press(LOG)
	_touch("Top/Auto", 4, false)
	u.check(strip.reviewing() and strip.automatic, "new touch after app switch")
	if strip.reviewing():
		_press(BACK)
	var end: float = orders._line_end
	for frame: int in 720:
		if orders.elapsed > end - 0.28:
			break
		await process_frame
	_touch(NEXT, 4, true)
	for frame: int in 150:
		if orders.elapsed > end + 0.34:
			break
		await process_frame
	_touch(NEXT, 4, false)
	await _line("heat")
	_press("Top/Auto")
	u.check(not strip.automatic, "choose manual mode")
	_press("../Skip")
	await u.frames(6)
	u.check(
			not paused and not orders.active and player.camera.current,
			"opening hands back control"
	)
	u.check(not intent.fire and not intent.interact, "opening release leaves no pending action")


func _review(line: String) -> void:
	var t: float = orders.elapsed
	var clock: float = mission.stats.time
	var text: Label = orders.get_node("HudLayer/Film/Caption/Line")
	var sentence: String = text.text
	var pressure: AudioStreamPlayer3D
	if line in ["vent", "steel"]:
		pressure = level.get_node("FieldSound/Machines/Water")
		u.check(pressure.playing, "valve sound before review " + line)
	_press(LOG)
	await u.frames(4)
	u.check(strip.reviewing() and orders.dialogue_held(), "review holds " + line)
	var ramp: Vector3 = mission.deck.position
	var gate: Vector3 = mission.core_door.position
	u.check(not mission.event_sound.can_process(), "machine audio obeys review " + line)
	u.check(not mission.steam_wall.can_process(), "steam obeys review " + line)
	u.check(not mission.core_plume.can_process(), "coolant obeys review " + line)
	u.check(orders.get_node("Dialogue").stream_paused, "main voice suspended " + line)
	_press("Review/Sheet/Takes/First")
	await u.frames(8)
	var memory: AudioStreamPlayer = strip.get_node("Memory")
	var entry: int = strip._page * strip.PAGE
	u.check(memory.playing and memory.stream == strip._history[entry].stream, "replay " + line)
	if pressure != null:
		u.check(pressure.stream_paused and not pressure.playing, "valve paused for replay " + line)
	u.check(orders.elapsed == t and mission.stats.time == clock, "frozen clocks " + line)
	u.check(mission.deck.position == ramp and mission.core_door.position == gate, "frozen movers")
	await u.screenshot(line + "_review")
	_press(BACK)
	if pressure != null:
		u.check(pressure.playing and not pressure.stream_paused, "valve resumes " + line)
	await u.frames(16)
	u.check(not strip.reviewing() and not strip.automatic, "resume in manual mode " + line)
	u.check(mission.event_sound.can_process(), "machine resumes " + line)
	u.check(not strip.get_node("Memory").playing, "replay ended " + line)
	u.check(orders.elapsed > t and text.text == sentence, "same line resumes " + line)
	await u.screenshot(line + "_resume")


func _line(expected: String) -> void:
	for frame: int in 180:
		if orders.active and not orders.preparing and orders._beat != null:
			break
		await process_frame
	await u.frames(20)
	u.check(orders.active and orders._beat != null and orders._beat.id == expected, expected)
	u.check(
			paused and not player.camera.current and not intent.fire,
			"only scene active " + expected
	)


func _transcript(expected: Array[String]) -> void:
	var actual: Array[String] = []
	for line: RefCounted in strip._history:
		actual.append(line.id)
	u.check(actual == expected, "only visited lines kept after restoring %s" % checkpoints.back())
	u.data[String(checkpoints.back())] = actual


func _press(path: String) -> void:
	_touch(path, 7, true)
	_touch(path, 7, false)


func _touch(path: String, finger: int, down: bool) -> void:
	var event: InputEventScreenTouch = InputEventScreenTouch.new()
	event.index = finger
	event.pressed = down
	event.position = strip.get_node(path).get_global_rect().get_center()
	root.push_input(event, true)
