extends "res://tests/induction/field_phone.gd"
## Replay one real dash, then isolate lens motion at different display rates.

var _lens: Camera3D
var _hip: float


func _run() -> void:
	await _enter_phone()
	game.settings.can_save = false
	game.settings.set_value(&"camera_strength", 1.0)
	_lens = player.camera
	_hip = _lens.fov
	var origin: Vector2 = Vector2(220, 420)
	var travel: Vector2 = Vector2(120, 0)
	_tap(0, origin, true)
	_drag(0, origin + travel, travel)
	_press(&"dodge")
	await u.frames(5)
	u.check(player.is_dodging() and _lens.rotation.z < -0.002, "touch dash banks right")
	u.check(_lens.fov > _hip + 2.0, "dash opens the view")
	_tap(0, origin + travel, false)
	await u.frames(23)
	_press(&"dodge")
	await u.frames(4)
	u.check(is_equal_approx(_lens.fov, _hip) and _lens.rotation.is_zero_approx(),
			"cooldown tap cannot retrigger the camera")
	var neutral: Vector2 = Vector2(player.rotation.y, player.pitch)
	for rate: int in [15, 30, 60, 120]:
		_traverse(rate)
	_scope()
	_contact()
	_burst()
	u.check(Vector2(player.rotation.y, player.pitch).is_equal_approx(neutral), "no aim drift")
	game.open_main_menu()
	await u.frames(3)
	u.finish("FIELD_LENS_RESULT")


func _traverse(hz: int) -> void:
	_lens.reset_view()
	var axis: Vector3 = _lens.global_basis.z
	_lens.start_field_dodge(0.32, Vector3.LEFT)
	var peak: float = 0.0
	var highest: float = 0.0
	var stable: bool = true
	for tick: int in hz:
		_lens._process(1.0 / hz)
		peak = maxf(peak, _lens.rotation_degrees.z)
		highest = maxf(highest, _lens.fov)
		stable = stable and _lens.global_basis.z.is_equal_approx(axis)
		if float(tick + 1) / hz > 0.32:
			stable = stable and is_equal_approx(_lens.fov, _hip) and _lens.rotation.is_zero_approx()
	u.check(stable, "no drift or tail at %d Hz" % hz)
	u.check(peak > 0.43 and peak <= 0.481, "left bank at %d Hz" % hz)
	u.check(highest > _hip + 5.0 and highest < _hip + 5.8, "one lens crest at %d Hz" % hz)
	print("DASH hz=", hz, " fov=", highest, " roll=", peak)


func _scope() -> void:
	_lens.reset_view()
	var rifle: Resource = player.weapons.current
	var sniper: Resource = game.induction_sniper
	_lens.set_aim(true, sniper.aim_fov_degrees, sniper.aim_time)
	_lens._process(sniper.aim_time + 0.01)
	var focused: float = _lens.fov
	_lens.start_field_dodge(0.32, Vector3.RIGHT)
	_lens.add_landing(1.5)
	_lens.field_shot(Vector2.DOWN, true)
	_lens._process(0.08)
	u.check(is_equal_approx(_lens.fov, focused) and _lens.position.is_zero_approx()
			and is_zero_approx(_lens.rotation.z), "landing and dash cannot disturb scope")
	var projected: float = tan(_lens.rotation.x) / tan(deg_to_rad(focused) * 0.5)
	var unscoped: float = tan(deg_to_rad(0.45)) / tan(deg_to_rad(_hip) * 0.5)
	u.check(absf(projected - unscoped) < 0.00001, "identical visible recoil under magnification")
	_lens.set_aim(false, rifle.aim_fov_degrees, rifle.aim_time)
	var previous: float = focused
	var continuous: bool = true
	for tick: int in 18:
		_lens._process(1.0 / 60.0)
		continuous = continuous and _lens.fov >= previous and _lens.fov - previous < 4.5
		previous = _lens.fov
	u.check(continuous and is_equal_approx(previous, _hip), "zoom eases out through a weapon swap")


func _contact() -> void:
	_lens.reset_view()
	_lens.set_sprint(true)
	_lens._process(0.8)
	_lens.start_field_dodge(0.32, Vector3.RIGHT)
	_lens.field_pulse.request(Vector2.DOWN, 0.6, 0.18)
	_lens._process(0.0768)
	u.check(_lens.fov < _hip + 5.8, "sprint and dash do not stack")
	u.check(absf(_lens.rotation_degrees.length() - 0.6) < 0.0001, "hard contact wins")
	game.settings.set_value(&"camera_strength", 0.25)
	_lens._process(0.025)
	u.check(_lens.rotation_degrees.length() <= 0.1501 and _lens.fov < _hip + 1.45, "reduced motion")
	game.settings.set_value(&"camera_strength", 0.0)
	game.settings.set_value(&"camera_strength", 1.0)
	_lens.set_sprint(false)
	_lens._process(0.016)
	u.check(_lens.rotation.is_zero_approx() and is_equal_approx(_lens.fov, _hip), "no replay")
	_lens.start_field_dodge(0.32, Vector3.BACK)
	_lens._process(0.0768)
	u.check(_lens.rotation.is_zero_approx() and _lens.fov > _hip + 2.5
			and _lens.fov < _hip + 3.0, "backstep stays level")
	mission.staging.emit(true)
	mission.staging.emit(false)
	_lens._process(0.016)
	u.check(is_equal_approx(_lens.fov, _hip), "film discards the dash")


func _burst() -> void:
	_lens.reset_view()
	var velocity: Vector3 = player.velocity
	player.velocity = Vector3(0, 0, -7.5)
	var before: float = 0.0
	var during: float = 0.0
	for tick: int in 120:
		if tick >= 60 and tick % 6 == 0:
			_lens.field_shot(Vector2.DOWN, false)
		_lens._process(1.0 / 60.0)
		if tick >= 72:
			during = maxf(during, absf(_lens.position.y))
		elif tick >= 12 and tick < 60:
			before = maxf(before, absf(_lens.position.y))
	player.velocity = velocity
	u.check(before > 0.01 and during < before * 0.26 and during > before * 0.2, "brace moving fire")
	u.check(is_equal_approx(_lens.fov, _hip), "no zoom pumping during fire")
