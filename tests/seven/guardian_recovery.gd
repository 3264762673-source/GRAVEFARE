extends "res://tests/seven/guardian_turn.gd"
## Track the current objective from before the warning to the end of
## recovery. Keep the look contact down over the entire stick release.
## Try 640x360 and 844x390, each at 30 and 60 Hz.

enum BreakAt {
	NONE,
	WINDUP,
	RUSH,
}


func _run() -> void:
	if await _hall():
		await _pass("coast", -0.54, BreakAt.NONE)
		await _pass("windup", -0.54, BreakAt.WINDUP)
		await _pass("rush", -0.54, BreakAt.RUSH)
		await _pass("low", -1.65, BreakAt.NONE)
		await _pass("high", 0.40, BreakAt.NONE)
		await _thumb()
		await _plain_thumb()
		u.check(pad._contacts.is_empty() and player.alive, "released with player active")
		game.open_main_menu()
		await u.frames(4)
	u.finish("GUARDIAN_RECOVERY_RESULT")


func _pass(label: String, tilt: float, interrupt: BreakAt) -> void:
	await _engage(0.0, false)
	_face(_fighter.global_position + Vector3.UP * (1.0 + tilt))
	_tap(3, _free, true)
	await _next_view()
	var trail := Trail.new()
	_trace(trail)
	var at: Vector2 = _start_charge(0.64)
	var seen := Sight.new()
	var warmup: float = 0.0
	var run: float = 0.0
	var interrupted: bool = false
	for tick in 180:
		if seen.rush == 0:
			_face(_fighter.global_position + Vector3.UP * (1.0 + tilt))
		await _next_view()
		_trace(trail)
		if _fighter.state not in [&"charge_windup", &"charge"]:
			if seen.wind == 0 and seen.rush == 0:
				continue
			break
		_sample_sight(seen)
		var dt: float = _hud.get_process_delta_time()
		if _fighter.state == &"charge":
			run += dt
		else:
			warmup += dt
		if (
				(interrupt == BreakAt.WINDUP and warmup >= 0.36)
				or (interrupt == BreakAt.RUSH and run >= 0.10)
		):
			_fighter.apply_disarm(0.60)
			interrupted = true
			await _next_view()
			_trace(trail)
			break
	u.check(seen.wind > 0 and (seen.rush > 0) == (interrupt != BreakAt.WINDUP), label + " phase")
	u.check(
			interrupted == (interrupt != BreakAt.NONE)
			and _fighter.state == (&"stagger" if interrupted else &"recover")
			and not _fighter.warning().is_visible_in_tree(),
			label + " warning ended"
	)
	u.check(
			seen.blocked == 0 and seen.gaps == 0 and seen.wings > 0 and seen.stripes > 0,
			label + " mask, lamp and warnings"
	)
	u.check(pad._contacts.has(5) and pad._stick_index == 5, label + " held sidestep")
	_tap(5, at, false)
	await _settle(label, trail)
	_report(label, trail)
	_fighter.queue_free()
	await u.frames(6)


func _settle(label: String, trail: Trail) -> void:
	var elapsed: float = 0.0
	var finger: Vector2 = _free
	var first: int = trail.steps
	# A cancelled charge starts a new pursuit at the end of the stagger.
	# Check both returns, including every frame between them. At 60 Hz the
	# newly moving helmet crosses the old route near the 0.65 s mark.
	var interrupted: bool = _fighter.state == &"stagger"
	var duration: float = 0.98 if interrupted else 0.65
	var aligned: int = 0
	while elapsed < duration:
		if label == "high" and elapsed < 0.24:
			var drag := Vector2(1.5 if elapsed < 0.12 else -1.5, 0.4)
			finger += drag
			_drag(3, finger, drag)
		await _next_view()
		_trace(trail)
		elapsed += maxf(0.008, _hud.get_process_delta_time())
		trail.finish = _offset_from_direct(trail.last)
		aligned = aligned + 1 if trail.finish < 1.0 else 0
		if aligned >= 2:
			if trail.restored < 0.0:
				trail.restored = elapsed
			if _fighter.state == &"chase" and elapsed >= 0.70 and trail.pursuit < 0.0:
				trail.pursuit = elapsed
	_tap(3, finger, false)
	u.check(trail.restored > 0.0 and trail.restored <= 0.65, label + " timely return")
	if interrupted:
		u.check(trail.pursuit > 0.0 and trail.pursuit <= 0.98, label + " resumed pursuit")
	u.check(
			trail.steps >= first + 7 and trail.finish < 1.0 and _hud.objective.target == _guide,
			label + " normal guide restored"
	)


func _offset_from_direct(at: Vector2) -> float:
	var state: Dictionary = _hud.objective_screen_state()
	var kind: StringName = Route.symbol(_guide, _hud.objective.step_id)
	return at.distance_to(Route.direct_anchor(_hud, state, state.point, kind))


func _thumb() -> void:
	await _engage(0.0, true)
	await _push_thumb("thumb")
	_fighter.queue_free()


func _plain_thumb() -> void:
	# Repeat with the same control, this time without the heavy in view.
	player.global_transform = _spawn
	player.velocity = Vector3.ZERO
	await u.frames(10)
	_face(_hud.objective.target_position())
	await _next_view()
	u.check(not _bar.visible, "clear lane without a keeper")
	await _push_thumb("plain")


func _push_thumb(label: String) -> void:
	# Start from a real marker. A full horizontal throw almost touches its
	# left side, then comes back twice without moving the joystick origin.
	_tap(3, _free, true)
	await _next_view()
	var trail := Trail.new()
	_trace(trail)
	if not trail.last.is_finite():
		u.check(false, label + " reference")
		_tap(3, _free, false)
		return
	var radius: float = pad.stick_radius
	var origin: Vector2 = trail.last - Vector2.RIGHT * (Route.REACH + 1.4 * radius)
	var at: Vector2 = origin
	_tap(5, origin, true)
	for reach: float in [0.45, 0.80, 1.0, 0.64, 1.0]:
		var next: Vector2 = origin + Vector2.RIGHT * radius * reach
		_drag(5, next, next - at)
		at = next
		for tick in 3:
			await _next_view()
			_trace(trail)
	u.check(
			pad._stick_index == 5 and pad._stick_vec.x > 0.98 and trail.cap < 24.0,
			label + " reaches guide"
	)
	_tap(5, at, false)
	var elapsed: float = 0.0
	while elapsed < 0.50:
		await _next_view()
		_trace(trail)
		elapsed += maxf(0.008, _hud.get_process_delta_time())
	trail.finish = _offset_from_direct(trail.last)
	u.check(trail.finish < 1.0 and pad._stick_index < 0, label + " release restored")
	_tap(3, _free, false)
	_report(label, trail)


func _trace(trail: Trail) -> void:
	var state: Dictionary = _hud.objective_screen_state()
	var before: Vector2 = trail.last
	var count: int = trail.steps
	_observe(trail, state)
	if count == trail.steps:
		return
	var at: Vector2 = trail.last
	trail.inconsistent += int(at.distance_to(_ticket_position(state)) > 0.1)
	if before.is_finite():
		var dt: float = _hud.get_process_delta_time()
		var limit: float = clampf(2.0 * _hud.size.x * dt, 28.0, 80.0)
		trail.relative = maxf(trail.relative, before.distance_to(at) / limit)
	if pad._stick_index >= 0:
		trail.cap = minf(trail.cap, _dial_gap(at, true))
		trail.bezel = minf(trail.bezel, _dial_gap(at, false))
	if _drawn and trail.steps % 11 == 0:
		trail.letters = mini(trail.letters, _caption_ink(at))


func _caption_ink(at: Vector2) -> int:
	# Read the ivory distance text inside the plate, away from its trim.
	var image: Image = root.get_texture().get_image()
	var scale: Vector2 = Vector2(image.get_size()) / _hud.size
	var start := Vector2i(((at + Vector2(-30, 8)) * scale).ceil())
	var end := Vector2i(((at + Vector2(30, 31)) * scale).floor())
	var box := Rect2i(start, end - start).intersection(Rect2i(Vector2i.ZERO, image.get_size()))
	var count: int = 0
	for x in range(box.position.x, box.end.x):
		for y in range(box.position.y, box.end.y):
			var ink: Color = image.get_pixel(x, y)
			count += int(ink.r > 0.65 and ink.g > 0.60 and ink.b > 0.49)
	return count


func _report(label: String, trail: Trail) -> void:
	u.check(trail.missing == 0 and trail.blocked == 0, label + " full ticket clear")
	u.check(trail.wrong == 0 and trail.inconsistent == 0, label + " true bearing and anchor")
	u.check(trail.relative <= 1.0, label + " bounded motion")
	u.check(
			is_finite(trail.cap) and trail.cap >= 0.0 and trail.bezel >= 0.0,
			label + " visible dial and thumb"
	)
	if _drawn:
		u.check(trail.reads > 0 and trail.dim == 0, label + " visible pointer")
		u.check(trail.letters >= 10 and trail.letters < 999, label + " visible distance")
	u.data[label] = {
		"samples": trail.steps,
		"peak": trail.peak,
		"relative": trail.relative,
		"exit": trail.finish,
		"restored": trail.restored,
		"pursuit": trail.pursuit,
		"covered": trail.blocked,
		"cap": trail.cap,
		"bezel": trail.bezel,
		"reads": trail.reads,
		"dim": trail.dim,
		"letters": trail.letters if _drawn else -1,
	}
	print("GUARD_RECOVERY ", label, " ", JSON.stringify(u.data[label]))


class Trail extends Sweep:
	var cap: float = INF
	var bezel: float = INF
	var finish: float
	var inconsistent: int
	var relative: float
	var letters: int = 999
	var restored: float = -1.0
	var pursuit: float = -1.0
