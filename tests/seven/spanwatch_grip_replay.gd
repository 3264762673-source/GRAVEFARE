extends "res://tests/induction/field_phone.gd"
## Optional silent hand study. Save the rendered game view directly after
## each scripted contact packet. A desktop replay is not a phone recording.

var _held: Dictionary[int, Vector2] = {}
var _release_count: int = 0


func _run() -> void:
	if DisplayServer.get_name() == "headless" or OS.get_environment("CHECK_OUT").is_empty():
		push_error("Use a rendered client with a fresh CHECK_OUT")
		quit(2)
		return
	await _enter_phone()
	var old: String = game.settings.path
	game.settings.path = u.out_dir.path_join("replay.cfg")
	game.settings.set_value(&"touch_layout", { "trace": true })
	game.settings.set_value(&"easy_fire", false)
	var relay: Node = game.get_node("RelayCast")
	relay.released.connect(func(_at: Vector3) -> void: _release_count += 1)
	await u.frames(5)
	var left: Vector2 = pad._resting_stick_center()
	var fire: Vector2 = _point(&"fire")
	var blade: Vector2 = _point(&"melee")
	var origin: Vector2 = _point(&"throw")
	var cancel: Vector2 = pad._grip.cancel_center
	var yaw: float
	for frame: int in 300:
		if frame >= 6 and frame < 125:
			var angle: float = frame * TAU / 135.0
			var swing := Vector2(sin(angle), -0.7 * cos(angle))
			_contact(0, left + swing * smoothstep(6.0, 22.0, frame) * 70.0)
		else:
			_lift(0)
		if frame >= 21 and frame < 58:
			_contact(1, fire + Vector2.LEFT * 100.0 * smoothstep(21.0, 55.0, frame))
		elif frame >= 70 and frame < 99:
			_contact(1, blade + Vector2.RIGHT * 100.0 * smoothstep(70.0, 96.0, frame))
		elif frame >= 141 and frame < 195:
			var t: float = smoothstep(148.0, 168.0, frame)
			_contact(1, origin.lerp(cancel, t))
		elif frame >= 211 and frame < 241:
			_contact(1, origin + Vector2.LEFT * 37.0 * smoothstep(214.0, 240.0, frame))
		else:
			_lift(1)
		await RenderingServer.frame_post_draw
		var file: String = u.out_dir.path_join("hands_%03d.jpg" % frame)
		var ok: Error = root.get_texture().get_image().save_jpg(file, 0.93)
		if ok != OK:
			push_error("Unable to write replay")
			quit(2)
			return
		if frame == 145:
			yaw = player.rotation.y
		if frame == 187:
			u.check(
					pad._capsule_cancelled and absf(player.rotation.y - yaw) < 0.01,
					"cancel pad holds the same bearing"
			)
		if frame == 205:
			u.check(_release_count == 0 and relay.cooldown == 0.0, "cancel leaves the lamp charged")
	u.check(_release_count == 1 and relay.cooldown > 0.0, "one committed release")
	u.check(pad._contacts.is_empty(), "no residual contacts")
	game.settings.path = old
	game.open_main_menu()
	await u.frames(3)
	u.finish("SPANWATCH_GRIP_REPLAY_RESULT")


func _contact(finger: int, point: Vector2) -> void:
	if _held.has(finger):
		_drag(finger, point, point - _held[finger])
	else:
		_tap(finger, point, true)
	_held[finger] = point


func _lift(finger: int) -> void:
	if _held.has(finger):
		_tap(finger, _held[finger], false)
		_held.erase(finger)
