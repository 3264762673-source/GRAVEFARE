extends "res://tests/seven/guardian_ticket.gd"
## Use 60 Hz and a fresh profile. Try both 640x360 and 844x390. Only the
## initial facing is staged. One real touch steers each entire pass.


func _run() -> void:
	if await _hall():
		await _engage(0.0, true)
		await u.frames(12)
		for pitch: float in [0.0, 9.0, -9.0]:
			await _turn(pitch)
		u.check(
				pad._contacts.is_empty() and _bar.visible,
				"released without interrupting encounter"
		)
		game.open_main_menu()
		await u.frames(4)
	u.finish("GUARDIAN_TURN_RESULT")


func _turn(degrees: float) -> void:
	_face(_hud.objective.target_position())
	await u.frames(5)
	var label: String = "%d degrees" % roundi(degrees)
	var aim: float = player.pitch + deg_to_rad(degrees)
	var finger: Vector2 = _free
	_tap(3, finger, true)
	# Use camera feedback instead of reimplementing the gesture gain ramp.
	for tick in 20:
		var err: float = player.pitch - aim
		if absf(err) < deg_to_rad(0.08):
			break
		var by: Vector2 = Vector2.DOWN * clampf(err / pad.look_sensitivity, -6.0, 6.0)
		finger += by
		_drag(3, finger, by)
		await u.frames(2)
	u.check(absf(player.pitch - aim) < deg_to_rad(0.2), label + " actual pitch")
	# Reverse at the buttons, then continue across the edge and back.
	var sweep := Sweep.new()
	var start: float = player.pitch
	var rise: float = signf(degrees) * deg_to_rad(4.2)
	var step: float = 1.45 * pad._grip.safe.size.x / 1144.0
	var offset: float = 0.0
	for reach: float in [185.0, 72.0, 390.0, 4.0]:
		var direction: float = signf(reach - offset)
		for tick in 120:
			if direction * (reach - offset) <= 0.0:
				break
			var target: float = start + rise * smoothstep(50.0, 172.0, offset)
			var dy: float = clampf((player.pitch - target) / pad.look_sensitivity, -0.8, 0.8)
			var drag := Vector2(-step * direction, dy)
			finger += drag
			_drag(3, finger, drag)
			await _next_view()
			var state: Dictionary = _hud.objective_screen_state()
			offset = state.point.x - _hud.size.x * 0.5
			_observe(sweep, state)
		u.check(direction * (reach - offset) <= 0.0 and pad._contacts.has(3), label + " held turn")
	_tap(3, finger, false)
	u.check(sweep.steps > 80 and sweep.changes >= 2, label + " passed both indicators")
	u.check(sweep.missing == 0 and sweep.blocked == 0, label + " clear on every sample")
	# Even at the handoff the guide must travel less than its number plate
	# plus its outline. The previous jump exceeded 330 reference units.
	u.check(sweep.peak < 80.0, label + " no abrupt crossing")
	u.check(sweep.wrong == 0, label + " correct turn direction")
	if _drawn:
		u.check(sweep.reads >= 12 and sweep.dim == 0, label + " visible pointer in bearing")
	u.data[label] = {
		"samples": sweep.steps,
		"crossings": sweep.changes,
		"peak": sweep.peak,
		"missing": sweep.missing,
		"covered": sweep.blocked,
		"wrong": sweep.wrong,
		"read": sweep.reads,
		"dim": sweep.dim,
	}
	print("GUARD_TURN ", label, " ", JSON.stringify(u.data[label]))
	await u.frames(4)


func _observe(sweep: Sweep, state: Dictionary) -> void:
	var goal: Vector2 = state.point
	var at: Vector2 = _ticket_position(state)
	if not at.is_finite() or not pad._contacts.has(3):
		sweep.missing += 1
		return
	var from: Vector2 = at if state.on_screen else _hud.size * 0.5
	var axis: Vector2 = from.direction_to(goal)
	if not state.on_screen:
		var bearing: Vector2 = state.dir
		if _drawn:
			bearing = _hud.edge_arrow.get_meta(&"direction", Vector2.ZERO)
		sweep.wrong += int(axis.dot(bearing) < 0.999)
	var changed: bool = sweep.steps > 0 and sweep.front != state.on_screen
	if sweep.steps > 0:
		sweep.peak = maxf(sweep.peak, at.distance_to(sweep.last))
	sweep.changes += int(changed)
	sweep.steps += 1
	sweep.front = state.on_screen
	sweep.last = at
	var rect := Rect2(at, Vector2.ZERO).grow(Route.REACH - 1.0)
	(
			sweep.blocked
	) += int(not pad._grip.safe.encloses(rect) or rect.intersects(_bar.get_global_rect()))
	for box: Rect2 in Route.keep_clear(_hud):
		sweep.blocked += int(box.intersects(rect))
	if _drawn and (changed or sweep.steps % 8 == 0):
		sweep.reads += 1
		sweep.dim += int(_pointer_ink(at, axis) < 4)


func _pointer_ink(at: Vector2, axis: Vector2) -> int:
	# The cyan point lies beyond the diamond's body. Sample its expected
	# direction in actual output pixels, including the first frame on either side.
	var image: Image = root.get_texture().get_image()
	var scale: Vector2 = Vector2(image.get_size()) / _hud.size
	var center := Vector2i(((at + axis * 50.0) * scale).round())
	var room := Vector2i((Vector2.ONE * 18.0 * scale).ceil())
	var box := Rect2i(center - room, room * 2).intersection(Rect2i(Vector2i.ZERO, image.get_size()))
	var count: int = 0
	for x in range(box.position.x, box.end.x):
		for y in range(box.position.y, box.end.y):
			var d: Vector2 = Vector2(x + 0.5, y + 0.5) / scale - at
			if d.dot(axis) < 44 or d.dot(axis) > 63 or absf(d.cross(axis)) > 12:
				continue
			var ink: Color = image.get_pixel(x, y)
			count += int(ink.b > 0.7 and ink.g > 0.65 and ink.b > ink.r + 0.14)
	return count


class Sweep:
	var last := Vector2.INF
	var front: bool
	var changes: int
	var steps: int
	var missing: int
	var blocked: int
	var wrong: int
	var peak: float
	var reads: int
	var dim: int
