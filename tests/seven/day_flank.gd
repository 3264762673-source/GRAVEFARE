extends "res://tests/seven/day_wake.gd"
## Two sources, one turn and one pulse. The optional clean pass hides only
## the bearing layer. Keep the real thumb contacts and every loss in it.

var _strikes: int
var _gap: float
var _silent_layer: bool
var _start: Vector2
var _sweep: float


func _subscribe() -> void:
	var bus: Node = root.get_node("CombatEvents")
	bus.player_damaged.connect(_incoming)
	bus.explosion.connect(func(_p: Vector3, _r: float) -> void: _releases += 1)
	_relay.scanned.connect(func(_p: Vector3, _t: Array[Node3D]) -> void: _scans += 1)
	_gap = _arg("gap", "0").to_float()
	_start = Vector2(_arg("span", "200").to_float(), _arg("line", "85").to_float())
	_sweep = _arg("sweep", "80").to_float()
	_silent_layer = OS.get_cmdline_user_args().has("clean")
	u.check(_gap == -1.0 or (_gap >= 0.0 and _gap <= 0.12), "single hit or close pair")
	u.data["pad"] = str(pad.size)
	u.data["blank"] = _silent_layer
	u.data["gap"] = _gap
	u.data["buttons"] = {}
	for id: StringName in pad.SLOTS:
		u.data.buttons[id] = str(pad.button(id).get_global_rect())
	u.data["limits"] = [_hud._bearing_clearance, _hud._stick_clearance]
	u.data["grip"] = str(pad._resting_stick_center())
	u.data["occlusion"] = pad._overlay.OCCLUSION


func _incoming(_amount: float, _direction: Vector3, source: StringName) -> void:
	if source == &"flank":
		_strikes += 1
	else:
		_receipts += 1


func _follow(tag: String, first: bool) -> void:
	for side: float in [-1.0, 1.0]:
		await _track(tag + ("_L" if side < 0.0 else "_R"), first, side)
	u.data["strikes"] = _strikes
	_hud.damage_layer.show()


func _track(tag: String, first: bool, side: float) -> void:
	await _stand(false)
	for anim: AnimationPlayer in _motion:
		anim.seek(0.0, true)
	_elapsed = -0.14
	_pose(0.0)
	_wanted = 1
	_presented = 0
	var grip: Vector2 = pad._resting_stick_center()
	var down: Vector2 = pad.size * 0.5 + _start
	var finger: Vector2 = down
	await RenderingServer.frame_post_draw
	await process_frame
	_tap(0, grip, true)
	_tap(3, down, true)
	u.check(
			pad._contacts.size() == 2 and pad._look_index == 3 and pad._stick_index == 0,
			"both thumbs on the player"
	)
	var hit: Vector3 = player.global_basis * Vector3(side, 0, 0.55)
	var second: Vector3 = player.global_basis * Vector3(-side, 0, 0.25)
	var yaw: float = player.rotation.y
	var armor: float = player.armor
	var hp: float = player.health
	var lens: RefCounted = player.camera.field_pulse
	var bumps: int = lens.bursts
	var merges: int = lens.merged
	var initial: int = _receipts
	var prior: int = _strikes
	_slot = _bank.slots[_fx._next]
	_fx._rng.seed = 240101
	if not first:
		_relay._pulse(_signal_at)
	player.take_damage(armor + 4.0, player.global_position + hit, &"break")
	if first:
		_relay._pulse(_signal_at)
	u.check(player.shell_broken and _readout._shield_loss == armor, "confirmed break")
	u.check(_slot.has_pulse() and _slot._halo == (0.25 if _weight > 0.0 else 1.0), "halo")
	_hud.damage_layer.visible = not _silent_layer
	_taking = true
	var follow: bool = _gap == 0.0
	var delay: float = 0.0
	if follow:
		player.take_damage(19.0, player.global_position + second, &"flank")
	var end: float = 0.0
	var peak: float = 0.0
	var frames: Array[Dictionary] = []
	var released: bool = false
	var next: int = 0
	for i: int in 300:
		await RenderingServer.frame_post_draw
		_presented += 1
		if not _slot.has_pulse():
			break
		var ink: Vector4 = _slot.cloud.get_shader_parameter(&"burst")
		var age: float = ink.x
		var offset: Vector3 = player.camera.rotation
		var angle: float = angle_difference(yaw, player.rotation.y)
		peak = maxf(peak, rad_to_deg(Vector2(offset.x, offset.y).length()))
		u.check(is_zero_approx(offset.z), "no extra roll")
		if released:
			u.check(absf(angle - end) < 0.0001, "no pull after lift")
		var mark: bool = next < LOOK.size() and age + STEP >= LOOK[next] * 0.001
		if mark:
			next += 1
		if age < 0.30 or mark:
			var key: String = "%s_%03d" % [tag, i]
			var cues: Array[Dictionary] = _directions(hit, second, grip, finger)
			if not _timed:
				var image: Image = root.get_texture().get_image()
				u.check(image.save_png(u.out_dir.path_join(key + ".png")) == OK, key)
				if mark:
					_aim_and_rim(image, key)
			if age <= 0.17:
				u.check(cues.size() == (2 if follow else 1), "one cue per incoming side")
				u.check(_readout._hp_loss == (23.0 if follow else 4.0), "combined loss")
			frames.append({
				"name": key,
				"age": age,
				"yaw": angle,
				"kick": [offset.x, offset.y],
				"hand": [finger.x, finger.y],
				"arcs": cues,
				"life": _readout._hp_loss,
				"plate": _readout._shield_loss,
				"mark": _readout._crack,
				"halo": _slot._halo,
			})
		if not follow and _gap > 0.0 and age + STEP >= _gap:
			delay = lens._age
			player.take_damage(19.0, player.global_position + second, &"flank")
			follow = true
		if age < 0.23:
			var shift := Vector2(side * _sweep * smoothstep(0.0, 0.16, age), 0.0)
			var motion: Vector2 = down + shift - finger
			finger = down + shift
			if not motion.is_zero_approx():
				_drag(3, finger, motion)
		elif not released:
			end = angle
			_tap(3, finger, false)
			_tap(0, grip, false)
			released = true
	_taking = false
	var bursts: int = lens.bursts - bumps
	var merged: int = lens.merged - merges
	_samples_by_tag[tag] = {
		"frames": frames,
		"yaw": end,
		"peak": peak,
		"bursts": bursts,
		"merged": merged,
		"health": hp - player.health,
		"plate": armor - player.armor,
		"draws": _presented,
	}
	u.check(_wanted == _presented and next == LOOK.size(), "every update presented")
	u.check(_receipts == initial + 1 and _strikes == prior + int(_gap >= 0.0), "exact receipts")
	u.check(player.armor == 0.0 and hp - player.health == (23.0 if follow else 4.0), "actual losses")
	if _weight > 0.0:
		var split: bool = follow and delay + 0.00001 >= lens.MERGE_SECONDS
		u.check(bursts == 1 + int(split) and merged == 1 + int(follow and not split), "80 ms")
		u.check(peak >= 0.59 and peak <= 0.60001, "one capped optical peak")
	else:
		u.check(peak < 0.0001, "no camera response")
	u.check(pad._contacts.is_empty() and end * side < -0.12, "released turn")
	u.check(_hud._arcs.is_empty() and _readout._crack == 0.0, "clean end")
	u.check(_fx.stats().active == 0 and _slot._halo == 1.0, "plume retired")


## Keep the natural tip in both passes. The independent comparison locates
## the pixels actually painted, including any shift away from a thumb.
func _directions(
		hit: Vector3, second: Vector3, grip: Vector2, finger: Vector2
) -> Array[Dictionary]:
	var arcs: Array[Dictionary] = []
	for arc: Dictionary in _hud._arcs:
		var initial: bool = arc.dir.dot(hit.normalized()) > 0.999
		u.check(initial or arc.dir.dot(second.normalized()) > 0.999, "world direction")
		u.check(initial or arc.crack == 0.0, "no copied split")
		var theta: float = Bearing.bearing(player.camera.global_basis.z, arc.dir)
		var reach: float = Bearing.radius_for(
				pad.size, theta, _hud._bearing_clearance, _hud._stick_clearance
		)
		var drift: float = (1.0 - arc.left / arc.duration) * 18.0 * _hud._motion_scale
		var tip: Vector2 = pad.size * 0.5 + (reach - drift) * Vector2.from_angle(theta)
		arcs.append({
			"xy": [tip.x, tip.y],
			"theta": theta,
			"r": reach,
			"gap": minf(tip.distance_to(finger), tip.distance_to(grip)),
			"crack": arc.crack,
			"life": arc.left,
		})
	return arcs
