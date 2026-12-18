extends "res://tests/seven/day_sweep.gd"
## Hold the stick through a real quick cut. Add a look drag during contact.
## Stage a loss and a relay pulse around the first draw of the real hit
## test. The two incoming events also run on a miss without faking a hit.

var _motion: Node
var _scan: Node
var _view: Node
var _cinder: Node
var _lens: RefCounted
var _bank: Node
var _exposure: bool
var _order: String
var _lag: int
var _impact_frame: int = -1
var _loss_frame: int = -1
var _turn_start: int = -1
var _lift: int = -1
var _applied: int = -1
var _down: float
var _last_hand: Vector2
var _bursts: int
var _merge: int
var _breaks: int
var _scans: int
var _blast_count: int
var _right_at: Vector3
var _elbow_at: Vector3
var _motion_row: Array[Dictionary] = []


func _walk(rate: int) -> void:
	_exposure = _pixels
	# The parent image brackets add physics waits. Use presented frames only.
	_pixels = false
	_order = _arg("order", "first")
	_lag = _arg("lag", "0").to_int()
	u.check(_order in ["first", "last", "alone"], "known order")
	u.check(_lag >= 0 and float(_lag) / rate < 0.08, "within the optical merge interval")
	u.check(_lag == 0 or (not _quiet and _order != "alone"), "delayed visible pair")
	u.check(_detail, "detailed cut")
	u.data["lag"] = _lag
	_scan = game.get_node("RelayCast")
	_view = game.get_node("HudLayer/ImpactReadout")
	_bank = level.get_node("GreyBlast")
	_motion = player.view_model.hands.get_node("Model/Skeleton3D/Performance")
	_lens = player.camera.field_pulse
	var bus: Node = root.get_node("CombatEvents")
	bus.player_damaged.connect(func(_n: float, _d: Vector3, _s: StringName) -> void: _breaks += 1)
	bus.explosion.connect(func(_at: Vector3, _r: float) -> void: _blast_count += 1)
	_scan.scanned.connect(func(_at: Vector3, _list: Array[Node3D]) -> void: _scans += 1)
	game.settings.set_value(&"camera_strength", 0.0 if _quiet else 1.0)
	game.settings.vibration = false
	u.data["images"] = _exposure
	u.data["order"] = _order
	_motion.modification_processed.connect(_bones)
	process_frame.connect(_pulse_check)
	await super(rate)
	process_frame.disconnect(_pulse_check)
	_motion.modification_processed.disconnect(_bones)


func _bones() -> void:
	var rig: Skeleton3D = _motion._rig
	var to_eye: Transform3D = player.camera.global_transform.affine_inverse() * rig.global_transform
	_right_at = (to_eye * rig.get_bone_global_pose(_motion._right_wrist)).origin
	_elbow_at = (to_eye * rig.get_bone_global_pose(_motion._right)).origin


func _start_swing(id: StringName) -> void:
	super(id)
	_down = player.rotation.y
	_bursts = _lens.bursts
	_merge = _lens.merged


func _pulse_check() -> void:
	if _frame < 0 or not player.weapons.swinging or not player.weapons._swing_hit_done:
		return
	if _applied < 0:
		_applied = _frame
	if _order == "alone":
		return
	var delay: int = _frame - _applied
	if delay == 0:
		if _order == "first":
			_lose_armour()
		else:
			_light_relay()
	if delay == _lag:
		if _order == "last":
			_lose_armour()
		else:
			_light_relay()


func _light_relay() -> void:
	var fx: Node = game.get_node("EffectsDirector/ExplosionFX")
	_impact_frame = _frame
	_cinder = _bank.slots[fx._next]
	fx._rng.seed = 240101
	var blast: Vector3 = Vector3(30.0 if u.data.chapter == 1 else 23.0, 0.31, 31.90)
	_scan._pulse(blast)
	u.check(_cinder.has_pulse(), "one active pulse")


func _lose_armour() -> void:
	_loss_frame = _frame
	var incoming: Vector3 = (
			player.global_position - player.global_basis.x + player.global_basis.z * 0.35
	)
	player.invulnerable = false
	player.take_damage(player.armor + 4.0, incoming, &"test")
	player.invulnerable = true
	u.check(player.shell_broken and _view._hp_loss == 4.0, "one loss")


func _observe() -> void:
	super()
	var rate: int = u.data.rate
	if _frame == 1:
		_last_hand = _free
		_tap(3, _last_hand, true)
		_turn_start = _frame
		u.check(pad._look_index == 3 and pad._stick_index == 0, "both thumbs")
	if _turn_start >= 0 and _lift < 0:
		var t: float = (_frame - _turn_start + 1.0) / maxf(1.0, roundf(rate * 0.36))
		var at: Vector2 = _free + Vector2(48.0 * minf(t, 1.0), 0.0)
		if t > 1.0:
			_tap(3, _last_hand, false)
			_lift = _frame
		else:
			_drag(3, at, at - _last_hand)
			_last_hand = at
	var r: Vector3 = player.camera.rotation
	var kick: float = rad_to_deg(Vector2(r.x, r.y).length())
	var yaw: float = rad_to_deg(angle_difference(_down, player.rotation.y))
	var cloud: bool = _cinder != null and _cinder.has_pulse()
	var drawn: Vector4 = _cinder.cloud.get_shader_parameter(&"burst") if cloud else Vector4.ZERO
	_motion_row.append({
		"draw": _frame, "yaw": yaw, "kick": kick, "roll": rad_to_deg(r.z),
		"bursts": _lens.bursts - _bursts, "merges": _lens.merged - _merge,
		"wrist": [_right_at.x, _right_at.y, _right_at.z],
		"elbow": [_elbow_at.x, _elbow_at.y, _elbow_at.z],
		"hold": _motion._resistance, "touch": _motion._contact, "brace": _motion._fracture_age,
		"hand": _motion._swing_pose, "halo": _cinder._halo if cloud else -1.0,
		"lamp": _cinder._pulse.visible if cloud else false, "cloud": cloud,
		"speed": _cinder._speed if cloud else -1.0, "display": drawn.x if cloud else -1.0,
		"age": _cinder._age if cloud else -1.0, "energy": _cinder._pulse.light_energy if cloud else 0.0,
		"shield": _view._shield_loss, "life": _view._hp_loss,
	})
	if _exposure and _frame <= roundi(rate * 0.45):
		var key: String = "f%02d.png" % _frame
		u.check(root.get_texture().get_image().save_png(u.out_dir.path_join(key)) == OK, key)


func _review() -> void:
	super()
	u.data["motion"] = _motion_row
	u.data["control"] = {
		"press": _turn_start, "lift": _lift, "paired": _applied, "receipts": _breaks,
		"shots": _blast_count, "scans": _scans, "loss": _loss_frame, "pulse": _impact_frame,
	}
	var pair: bool = _order != "alone"
	var hit: bool = _mode != "miss"
	var count: int = 1 if pair else 0
	u.check(_breaks == count and _blast_count == count and _scans == count, "one of each")
	u.check(_turn_start < _applied and _applied < _lift, "touch active through resolution")
	u.check(_arrival == (_applied if hit else -1), "same draw as the real contact or a miss")
	if _turn_start < 0 or _applied < 0 or _lift < 0:
		return
	if pair:
		u.check(_loss_frame == _applied + (_lag if _order == "last" else 0), "break draw")
		u.check(_impact_frame == _applied + (_lag if _order == "first" else 0), "relay draw")
	var events: int = count * 2 + int(hit)
	var turn: float = _motion_row[_lift].yaw
	var peak: float = 0.0
	var holds: int = 0
	var check_time: float = _motion.resistance_seconds
	var aim: float = 0.0
	for i: int in _motion_row.size():
		var row: Dictionary = _motion_row[i]
		peak = maxf(peak, row.kick)
		if row.hold > 0.0:
			holds += 1
		var stop: bool = hit and i >= _applied and (i - _applied) / float(u.data.rate) < check_time
		u.check((row.hold > 0.0) == stop, "contact resistance on the expected draws")
		u.check(is_zero_approx(row.roll) and row.brace < 0.0, "no roll or ranged brace")
		u.check(is_equal_approx(_steps[i].scale, 1.0), "simulation still running")
		if not hit or i < _applied:
			u.check(is_zero_approx(row.touch), "no early or missed contact")
		if i > _turn_start and i <= _lift:
			u.check(row.yaw < aim, "turn continues through the impact")
		elif i > _lift:
			u.check(absf(row.yaw - turn) < 0.0001, "no drift after lift")
		aim = row.yaw
	var bursts: int = 1 if events else 0
	u.check(_lens.bursts - _bursts == bursts, "one response at most")
	u.check(_lens.merged - _merge == events - bursts, "shared camera response")
	u.check(peak <= 0.6001 and is_zero_approx(_motion_row.back().kick), "bounded and settled")
	if _quiet or events == 0:
		u.check(is_zero_approx(peak), "quiet view")
	elif _lag == 0:
		u.check(is_equal_approx(peak, 0.6 if pair else 0.34), "strongest contact")
	if pair and _loss_frame >= 0 and _impact_frame >= 0:
		var loss: Dictionary = _motion_row[_loss_frame]
		var flash: Dictionary = _motion_row[_impact_frame]
		u.check(loss.shield == 100.0 and loss.life == 4.0, "exact armour and health loss")
		u.check(flash.lamp == (not _quiet and u.data.tier != "low"), "lamp budget")
		u.check(flash.halo == (1.0 if _quiet or _lag > 0 else 0.25), "same-draw halo")
	u.data["outcome"] = {"yaw": turn, "peak": peak, "holds": holds, "seconds": check_time}
	print("CRUSH ", JSON.stringify(u.data.outcome))
