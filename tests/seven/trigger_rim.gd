extends "res://tests/induction/field_phone.gd"
## Press through the viewport in whole screen pixels, including at 2:1
## shrink. Keep a moving left thumb while probing the right-hand dials.

const ACTIONS: Array[StringName] = [&"fire", &"melee", &"dodge"]


func _run() -> void:
	await _enter_phone()
	for viewport: Vector2i in [Vector2i(640, 360), Vector2i(1280, 720)]:
		root.size = viewport
		await u.frames(5)
		for notch: Vector4 in [Vector4.ZERO, Vector4(0, 0, 72, 20)]:
			pad.safe_insets_override = notch
			pad.refresh_layout()
			await u.frames(3)
			var left: Vector2 = pad._resting_stick_center()
			_tap(0, left, true)
			_drag(0, left + Vector2.UP * 96.0, Vector2.UP * 96.0)
			await u.frames(2)
			var label: String = "%d_%d" % [viewport.x, int(notch.z)]
			u.check(root.size == viewport and intent.move.y > 0.8, label + " live walk")
			_probe(label)
			_tap(0, left, false)
			await u.frames(2)
		await _shoot(viewport.x)
	game.open_main_menu()
	await u.frames(3)
	u.finish("TRIGGER_RIM_RESULT")


func _down(at: Vector2) -> void:
	var event := InputEventScreenTouch.new()
	event.index = 3
	event.pressed = true
	event.position = (root.get_final_transform() * at).round()
	root.push_input(event, false)


func _probe(label: String) -> void:
	for action: StringName in ACTIONS:
		var rect: Rect2 = pad.button(action).get_global_rect()
		var center: Vector2 = rect.get_center()
		var radius: float = rect.size.x * 0.5
		var hits: int = 0
		var clear: int = 0
		for i in 16:
			var axis: Vector2 = Vector2.from_angle(i * TAU / 16.0)
			for offset: float in [-0.5, 2.0]:
				var point: Vector2 = center + axis * (radius + offset)
				_down(point)
				if intent.get(action) and pad._fingers.get(3) == action:
					hits += 1
				_tap(3, point, false, true)
			# Halfway through the authored 16-unit gap must still turn.
			var gap: Vector2 = center + axis * (radius + 8.0)
			_down(gap)
			if pad._look_index == 3 and not intent.fire and not intent.dodge and not intent.melee:
				clear += 1
			_tap(3, gap, false, true)
		var key: String = label + "_" + action
		u.data[key] = [hits, clear]
		u.check(hits == 32, key + " edge contacts %d/32" % hits)
		u.check(clear == 16, key + " open gaps %d/16" % clear)
		u.check(not intent.fire_pressed and pad._stick_index == 0, key + " clean cancel")
	var fire: Vector2 = _point(&"fire")
	var edge: Vector2 = fire + Vector2.DOWN * (pad.button(&"fire").size.y * 0.5 + 2.0)
	_down(edge)
	_drag(3, _point(&"melee"), _point(&"melee") - edge)
	u.check(intent.fire and not intent.melee and intent.look.x < 0.0, label + " fire and track")
	_tap(3, _point(&"melee"), false, true)
	u.check(intent.look.is_zero_approx() and not intent.fire, label + " discard pending drag")


func _shoot(width: int) -> void:
	var fire: Vector2 = _point(&"fire")
	var radius: float = pad.button(&"fire").size.y * 0.5
	var start: Vector2 = fire + Vector2.DOWN * (radius + 8.0)
	_down(start)
	_drag(3, fire, fire - start)
	u.check(not intent.fire and intent.look.y < 0.0, "%d pan across trigger" % width)
	_tap(3, fire, false, true)
	var rounds: int = player.weapons.rounds()
	var rim: Vector2 = fire + Vector2.DOWN * (radius + 2.0)
	_down(rim)
	_tap(3, rim, false)
	# A tap shorter than a simulation step must produce exactly one shot.
	for tick in 18:
		await physics_frame
	u.check(player.weapons.rounds() == rounds - 1 and not intent.fire, "%d single shot" % width)
