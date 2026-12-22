extends SkeletonModifier3D
## Viewmodel choreography. The source skeleton still plays its actual clips.
## Movement and hand work run on independent tracks. Each additive pose is
## computed from the authored bone transform for this frame, never integrated
## onto yesterday's pose. Gameplay timing belongs to FpsPlayer and WeaponSystem.

const TO_RAD: float = PI / 180.0
const Surface = preload("res://game/induction/impact_surface.gd")
const HEAVY: Array[StringName] = [&"rail", &"heavy_minigun", &"plasma", &"rocket"]
const HEAVY_RISE: float = 0.061
@export_range(0.0, 1.5, 0.05) var motion_scale: float = 1.0
@export_range(0.0, 45.0) var elbow_drop_degrees: float = 36.0
@export_range(0.0, 1.2, 0.05) var step_weight: float = 1.0
@export_range(0.0, 1.2, 0.05) var confirmation_weight: float = 1.0
@export_range(0.0, 0.05, 0.001) var resistance_seconds: float = 0.035
@export_range(0.0, 0.03, 0.001) var automatic_travel: float = 0.018
@export_range(0.0, 0.07, 0.001) var heavy_travel: float = 0.050
@export_range(0.0, 1.2, 0.05) var shoulder_weight: float = 1.0
@export_range(0.0, 0.08, 0.001) var fracture_drop: float = 0.060
@export var signal_plate: ShaderMaterial

var gait: StringName = &"idle"
var action: StringName = &"ready"
var _player: FpsPlayer
var _weapons: WeaponSystem
var _rig: Skeleton3D
var _left: int
var _right: int
var _wrist: int
var _right_wrist: int
var _fingers: int
var _grip: int
var _gait_time: float = 0.0
var _action_time: float = 0.0
var _step: float = 0.0
var _last_flat: Vector2
var _last_moving_s: float = 1.0
var _last_dashing: bool
var _last_running: bool
var _last_moving: bool
var _dash_side: float
var _evaded: bool = false
var _gather: float = 0.0
var _look_yaw: float
var _turn: float = 0.0
var _at_scope: bool = false
var _scope_release: float = 0.0
var _strike_sign: float = 1.0
var _swing_pose: float = -1.0
var _ouch: float = 0.0
var _ouch_side: float = 0.0
var _fracture_age: float = -1.0
var _fire: float = 0.0
var _swap: float = 0.0
var _swap_duration: float = 0.29
var _interact: float = 0.0
var _shoulder: Vector3
var _support: Vector3
var _curl: float
var _elbow: float
var _reload_lift: float
var _kick: Vector3
var _left_offset: Vector3
var _hand: float
var _grip_curl: float
var _squeeze: float
var _impact: float = 0.0
var _contact: float = 0.0
var _rebound: bool = false
var _heel: float = 0.0
var _step_side: float = 1.0
var _landing: float = 0.0
var _response: float = 0.0
var _confirmation: float = 0.0
var _relay_lift: float = 0.0
var _settings: GameSettings
var _contact_frame: int = -1
var _resisted: bool
var _plated: bool
var _resistance_left: float
var _resistance: float
var _prior_rate: float = 1.0
var _report_age: float
var _report_live: bool
var _clasp: float
var _heavy: bool
var _continuing: bool
var _transfer_side: float
var _optical: bool


func _ready() -> void:
	_rig = get_parent() as Skeleton3D
	_left = _rig.find_bone(&"arm_l")
	_right = _rig.find_bone(&"arm_r")
	_wrist = _rig.find_bone(&"hand_l")
	_right_wrist = _rig.find_bone(&"hand_r")
	_fingers = _rig.find_bone(&"fingers_l")
	_grip = _rig.find_bone(&"fingers_r")
	var parent: Node = _rig
	while parent != null and not (parent is FpsPlayer):
		parent = parent.get_parent()
	_player = parent as FpsPlayer
	if _player == null or not rig_valid():
		active = false
		return
	_weapons = _player.weapons
	_settings = _player.get_node_or_null(^"../GameSettings") as GameSettings
	_look_yaw = _player.rotation.y
	_player.defence_event.connect(_defence)
	_player.view_model.connect(&"motion_reset", _reset_performance)
	CombatEvents.level_started.connect(_level_started)
	CombatEvents.pickup_collected.connect(_collected)
	CombatEvents.weapon_switched.connect(_switched)
	CombatEvents.weapon_fired.connect(_shot)
	CombatEvents.hit_landed.connect(_landed)
	CombatEvents.player_damaged.connect(_damaged)
	CombatEvents.player_footstep.connect(_stepped)
	CombatEvents.player_landed.connect(_touched_down)
	CombatEvents.door_opened.connect(_used)
	CombatEvents.melee_swung.connect(_swung)
	_elbow = elbow_drop_degrees * TO_RAD


func rig_valid() -> bool:
	return mini(mini(_left, _right), mini(_fingers, _wrist)) >= 0 and mini(_right_wrist, _grip) >= 0


func motion_state() -> Dictionary:
	return {"gait": gait, "action": action, "gait_s": _gait_time, "action_s": _action_time,
		"pose": _kick, "support": _left_offset, "elbow": _elbow, "grip": _squeeze,
		"contact": _contact, "confirmation": _confirmation, "resistance": _resistance}


func _detailed() -> bool:
	return _settings == null or _settings.impact_detail


func _clear_action() -> void:
	_fracture_age = -1.0
	_report_live = false
	_set_clasp(0.0)
	_resistance_left = 0.0
	_impact = 0.0
	_response = 0.0
	_fire = 0.0
	_interact = 0.0
	_gather = 0.0
	_at_scope = false
	_scope_release = 0.0


func _switched(_id: StringName) -> void:
	_clear_action()
	# Follow the presentation clock already chosen for this model. The
	# gameplay lock is shorter for some weapons and absent after quick melee.
	_swap_duration = maxf(_player.view_model._raise_len, 0.1)
	_swap = _swap_duration


func _level_started(_id: StringName, _chapter: int) -> void:
	# Retry and Next reuse the rig. A frozen pose can otherwise resume on
	# the first frame after the opening, even with the new weapon at rest.
	_reset_performance()


func _reset_performance() -> void:
	_clear_action()
	_set_action(&"ready")
	_swap = 0.0
	_report_age = 0.0
	_prior_rate = Engine.time_scale
	_optical = false
	_continuing = false
	_confirmation = 0.0
	_contact = 0.0
	_resistance = 0.0
	_contact_frame = -1
	_resisted = false
	_plated = false
	_swing_pose = -1.0
	_rebound = false
	_ouch = 0.0
	_relay_lift = 0.0
	_kick = Vector3.ZERO
	_left_offset = Vector3.ZERO
	_hand = 0.0
	_squeeze = 0.0
	_elbow = elbow_drop_degrees * TO_RAD
	_set_gait(&"idle")
	_look_yaw = _player.rotation.y
	_turn = 0.0
	_heel = 0.0
	_landing = 0.0
	_last_moving_s = 1.0
	_last_moving = false
	_last_running = false
	_last_dashing = false
	_evaded = false


func _defence(result: StringName, _actor: Node3D) -> void:
	if result == &"perfect_dodge" and _player.is_dodging():
		_evaded = true


func _collected(_kind: StringName, amount: int) -> void:
	if amount > 0:
		_gather = 0.31


func _shot(id: StringName, _muzzle: Transform3D) -> void:
	# A held trigger can resume on the very tick quick melee gives back the
	# previous model. Let the first accepted shot take the hands immediately.
	_swap = 0.0
	_set_clasp(0.0)
	_impact = 0.0
	_response = 0.0
	_interact = 0.0
	_gather = 0.0
	_scope_release = 0.0
	_resistance_left = 0.0
	_heavy = id in HEAVY
	_optical = float(_player.camera.call(&"aim_amount")) >= 0.45
	# Turning detail back on cannot replay an earlier report or its contact.
	_report_live = _detailed() and not _optical
	_continuing = _weapons.burst_shots > 0
	# Sample the transfer once. Lifting the thumb cannot flip a loaded elbow.
	_transfer_side = 0.0
	if _continuing and not _heavy:
		_transfer_side = -1.0 if _weapons.burst_shots % 2 == 1 else 1.0
	# A sustained heavy burst loads one shoulder. Repeated events retain
	# the pressure instead of starting a full throw every few frames.
	_report_age = minf(_report_age, HEAVY_RISE) if _heavy and _continuing and _fire > 0.0 else 0.0
	_fire = 0.32 if id == &"rail" or (_heavy and _detailed()) else 0.125


func _swung(_id: StringName) -> void:
	_report_live = false
	_set_clasp(0.0)
	_strike_sign *= -1.0
	_swing_pose = -1.0
	_contact_frame = -1
	_resisted = false
	_plated = false
	_resistance_left = 0.0
	_swap = 0.0
	_fire = 0.0
	_impact = 0.0
	_response = 0.0
	_gather = 0.0
	_interact = 0.0
	_scope_release = 0.0


func _landed(hit: HitInfo) -> void:
	if hit.attacker != _player or hit.damage <= 0.0:
		return
	# Read the resolved outcome. Multiple victims in a single shot share
	# one bounded squeeze, leaving the centre of the sight undisturbed.
	if not hit.is_melee:
		if _fire > 0.0 and _report_live and _weapons.current != null and hit.weapon_id == _weapons.current.id:
			var weight: float = 0.96 if hit.killed else (0.80 if hit.is_weakpoint else 0.61)
			_response = maxf(_response, weight)
		return
	if _weapons.swinging:
		if _weapons.current == null or hit.weapon_id != _weapons.current.id:
			return
		# Resolve the strongest result in the initial batch. A later
		# report from this sweep cannot reload the forearm on its way out.
		var frame: int = Engine.get_process_frames()
		if _contact_frame < 0:
			_contact_frame = frame
			_resisted = _detailed()
			if _resisted:
				_resistance_left = resistance_seconds
		elif frame != _contact_frame:
			return
		# Receivers arrive nearest first. A second body can supply the
		# hard stop even when the opening contact caused the stronger hit.
		if _resisted and not _plated:
			_plated = Surface.for_hit(hit) == &"metal"
		_rebound = false
		_impact = maxf(_impact, 0.94 if hit.killed else 0.75)
	elif hit.tier == HitInfo.TIER_EXECUTION and action in [&"execute", &"clamp", &"withdraw"]:
		_rebound = true
		_impact = 1.0


func _damaged(amount: float, direction: Vector3, _source: StringName) -> void:
	_ouch = minf(0.25, 0.13 + 0.003 * amount)
	_ouch_side = -1.0 if _player.global_basis.x.dot(direction) < 0.0 else 1.0
	if (
			_player.field_mode and _player.shell_broken and _player.armor_loss > 0.0
			and _detailed() and fracture_drop > 0.0 and not get_tree().paused
			and _player.camera.current and _weapons.current != null
			and _weapons.current.kind == WeaponData.Kind.FIREARM
	):
		_fracture_age = 0.0


func _notification(what: int) -> void:
	if what in [
		NOTIFICATION_PAUSED, NOTIFICATION_APPLICATION_PAUSED,
		NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_APPLICATION_FOCUS_OUT,
	]:
		_fracture_age = -1.0
		_report_live = false
		_response = 0.0
		_confirmation = 0.0
		_set_clasp(0.0)


func _set_clasp(value: float) -> void:
	if _clasp != value and signal_plate != null:
		_clasp = value
		signal_plate.set_shader_parameter(&"clasp", value)


func _carry_signal(step: float, scoped: float) -> void:
	# The metal catch follows the strongest confirmed squeeze. Its return
	# takes slightly longer than the fingers. A miss starts with open jaws.
	if _confirmation == 0.0 and _clasp == 0.0:
		return
	if not _report_live or scoped > 0.01 or _relay_lift > 0.0 or action not in [&"burst", &"precision"]:
		_set_clasp(0.0)
		return
	var strength: float = minf(_settings.camera_strength, _settings.flash_strength) if _settings else 1.0
	var contact: float = sqrt(clampf(_confirmation, 0.0, 1.0))
	_set_clasp(clampf(maxf(contact * strength, _clasp - step / 0.21), 0.0, strength))


## Let both elbows yield on a broken plate. Hold the opening between the
## hands and the reticle through the first step in the smoke. A new action
## owns the pose immediately and can never pick up the old recovery.
func _brace(dt: float, detail: bool, scoped: float) -> void:
	_fracture_age += dt
	if (
			_fracture_age >= 0.84 or not detail or not _player.camera.current
			or action not in [&"ready", &"flinch"] or _relay_lift > 0.0
			or scoped > 0.01 or _player.is_dodging()
	):
		_fracture_age = -1.0
		return
	var t: float = _fracture_age
	var pressure: float = smoothstep(0.0, 0.110, t) * (1.0 - 0.145 * smoothstep(0.115, 0.29, t))
	var sink: float = fracture_drop * pressure * (1.0 - smoothstep(0.54, 0.84, t))
	_shift_grip(Vector3(0.48, -1.0, 0.14) * sink * clampf(motion_scale, 0.0, 1.0))


func _shift_grip(offset: Vector3) -> void:
	var travel: Vector3 = _reference_to_rig().basis * offset
	_rig.set_bone_pose_position(_right, _rig.get_bone_pose_position(_right) + travel)
	_rig.set_bone_pose_position(_left, _rig.get_bone_pose_position(_left) + travel)


func _used(_door: Node3D) -> void:
	_interact = 0.42


func _stepped(_surface: StringName) -> void:
	_step_side *= -1.0
	_landing = 0.0
	_heel = 0.136


func _touched_down(impact: float) -> void:
	_landing = clampf(impact, 0.0, 1.3)
	_heel = 0.136


func _set_gait(next: StringName) -> void:
	if gait != next:
		gait = next
		_gait_time = 0.0


func _set_action(next: StringName) -> void:
	if action != next:
		action = next
		_action_time = 0.0


func _footwork(dt: float) -> void:
	var v: Vector3 = _player.global_basis.transposed() * _player.velocity
	var flat := Vector2(v.x, -v.z)
	var speed: float = flat.length()
	var moving: bool = speed > (0.66 if _last_moving else 1.08)
	var running: bool = moving and _player.intent.sprint and flat.y > 7.6
	var dashing: bool = _player.is_dodging()
	var yaw: float = angle_difference(_look_yaw, _player.rotation.y)
	_look_yaw = _player.rotation.y
	var rate: float = yaw / maxf(dt, 0.001) if absf(yaw) < 0.55 else 0.0
	_turn = lerpf(_turn, clampf(rate, -5.0, 5.0), 1.0 - exp(-dt * 17.0))
	_step += dt * clampf(speed, 0.0, 10.0) * 1.6
	if dashing:
		if not _last_dashing:
			_dash_side = signf(flat.x) if absf(flat.x) > 1.0 else 0.0
		_set_gait(&"evade" if _evaded else &"dash")
	elif _last_dashing:
		_evaded = false
		_set_gait(&"plant")
	elif gait == &"plant" and _gait_time < 0.13:
		pass
	elif not _player.is_on_floor():
		_set_gait(&"drop")
	elif not moving and _last_moving:
		_set_gait(&"brake")
	elif moving and _last_moving_s < 0.105 and flat.normalized().dot(_last_flat) < -0.65:
		_set_gait(&"pivot")
	elif moving and not _last_moving:
		_set_gait(&"launch")
	elif gait == &"launch" and _gait_time < (0.085 if absf(flat.x) > absf(flat.y) else 0.14):
		pass
	elif _gait_time < 0.14 and gait in [&"brake", &"pivot"]:
		pass
	elif running:
		_set_gait(&"sprint")
	elif _last_running:
		_set_gait(&"brake")
	elif not moving:
		_set_gait(&"turn" if absf(_turn) > (0.55 if gait == &"turn" else 1.45) else &"idle")
	elif absf(flat.x) > absf(flat.y):
		_set_gait(&"strafe")
	else:
		_set_gait(&"walk" if flat.y > 0.0 else &"backpedal")
	_last_dashing = dashing
	_last_moving_s += dt
	if moving:
		_last_flat = flat.normalized()
		_last_moving_s = 0.0
	_last_moving = moving
	_last_running = running
	var cycle: float = sin(_step * 0.5)
	# Sample the middle of the current exposure. A new launch, pivot or
	# plant no longer spends its first frame on a zero-valued key.
	var time: float = _gait_time + dt * 0.5
	var arc: float = sin(PI * clampf(time / 0.14, 0.0, 1.0))
	var run_pose := Vector3(-3.0 + 1.45 * cos(_step), 3.4 + 1.6 * cycle, -6.0 + 3.0 * cycle)
	var lowered := Vector3(0.0, -0.027, 0.032)
	match gait:
		&"launch":
			if absf(flat.x) > absf(flat.y):
				var lateral: float = sin(PI * clampf(time / 0.085, 0.0, 1.0))
				_shoulder = Vector3(-0.9, 0, -2.5 * signf(flat.x)) * lateral
				_support = Vector3(-0.011 * signf(flat.x), -0.006, 0.0) * lateral
			else:
				var carry: float = smoothstep(0.044, 0.138, time) if running else 0.0
				_shoulder = (Vector3(-1.8, 0, -2.8) * arc).lerp(run_pose, carry)
				_support = (Vector3(0, -0.012, 0.017) * arc).lerp(lowered, carry)
		&"turn":
			_shoulder = Vector3(-0.22 * absf(_turn), -0.43 * _turn, 0.68 * _turn)
			_support.x = _turn * 0.0023
		&"brake":
			# Catch the moving mass early. Keep the small settling rotation
			# in the upper arm so the support hand never pulls backwards.
			var coast: float = sin(0.5 * PI * clampf(time / 0.044, 0.0, 1.0))
			coast *= 1.0 - smoothstep(0.044, 0.123, time)
			var settle: float = sin(PI * clampf((time - 0.076) / 0.064, 0.0, 1.0))
			_shoulder = Vector3(2.15, 0.5, 2.0) * coast - Vector3(0.75, 0.0, 0.53) * settle
			_support = Vector3(0.003, 0.009, -0.025) * coast
		&"pivot":
			_shoulder = Vector3(1.85 * signf(flat.y), 0.0, -signf(flat.x) * 3.4) * arc
			_support = Vector3(-0.017 * signf(flat.x), -0.008, -0.012 * signf(flat.y)) * arc
		&"strafe":
			_shoulder.z = clampf(-flat.x * 0.33, -2.3, 2.3)
		&"backpedal":
			_shoulder = Vector3(0.5, 0.4 * cycle, 0.72 * cycle)
		&"walk":
			_shoulder = Vector3(0.45 * cos(_step), 0.6 * cycle, -0.93 * cycle)
		&"sprint":
			_shoulder = run_pose
			_support = lowered
		&"drop":
			_shoulder.x = clampf(v.y * 0.24, -3.0, 3.0)
		&"dash":
			var drive: float = 1.0 - smoothstep(0.11, 0.31, _gait_time)
			_shoulder = Vector3(-4.0, 3.0 * _dash_side, 9.0 * _dash_side) * drive
			_support = Vector3(-0.017 * _dash_side, -0.046, 0.05) * drive
		&"evade":
			# Lead the reversal with the shoulder, then recover into the plant.
			var recoil: float = smoothstep(0.0, 0.15, _gait_time)
			_shoulder = Vector3(-4.0 + 3.5 * recoil, (3.0 - 4.0 * recoil) * _dash_side,
					(9.0 - 13.5 * recoil) * _dash_side)
			_support = Vector3(-0.015 * _dash_side, -0.046 + 0.056 * recoil, 0.049 - 0.032 * recoil)
		&"plant":
			var catch: float = sin(PI * clampf(time / 0.13, 0.0, 1.0))
			_shoulder = Vector3(0.16, -0.4, -2.6 * _dash_side) * catch
			_support = Vector3(0.012 * _dash_side, 0.008, -0.02) * catch
	if _heel > 0.0:
		var phase: float = 1.0 - _heel / 0.136
		_heel = maxf(0.0, _heel - dt)
		if gait in [&"walk", &"sprint", &"strafe", &"backpedal", &"brake", &"idle"]:
			var press: float = cos(phase * PI * 1.45) * pow(1.0 - phase, 2)
			var side: float = _step_side if _landing == 0.0 else 0.0
			press *= step_weight * (_landing if _landing > 0.0 else (1.0 if running else 0.58))
			_shoulder += Vector3(-1.35, 0.24 * side, 0.9 * side) * press
			# A foot can land on the same tick as a stop. Keep the vertical
			# compression while the forward momentum belongs to the brake.
			var depth: float = 0.0 if gait == &"brake" else 0.006
			_support += Vector3(0.003 * side, -0.012, depth) * press
	if _fire > 0.0:
		# The shoulder takes the load without interrupting the stride.
		var brace: float = 1.0 - 0.72 * smoothstep(0.0, 0.046, _fire)
		_shoulder *= brace
		_support *= brace


func _draw(held: WeaponData, dt: float) -> void:
	var t: float = clampf(1.0 - (_swap - 0.5 * dt) / _swap_duration, 0.0, 1.0)
	# Midpoint sampling can skip the entire catch between two long draws.
	# Use the weight-bearing pose once if a final settle still fits.
	if action == &"draw" and t >= 0.7 and _swap > dt:
		t = 0.64
	var lead: float = smoothstep(0.0, 0.26, t) - smoothstep(0.28, 0.64, t)
	var catch: float = smoothstep(0.39, 0.64, t) - smoothstep(0.64, 1.0, t)
	_set_action(&"draw" if t < 0.45 else (&"brace" if t < 0.7 else &"settle"))
	# The blade stays outside the sight line. The heavier glass rolls in
	# slowly, while the rifle has a short forward catch from the support hand.
	if held.kind == WeaponData.Kind.MELEE:
		_shoulder += Vector3(-1.8, -1.2, -5.4) * lead + Vector3(1.4, 0.6, 2.6) * catch
		_support += Vector3(-0.035, -0.03, 0.01) * lead
	elif held.sniper_scope:
		_shoulder += Vector3(-1.8, 1.2, -8.5) * lead + Vector3(0.7, -0.5, 2.2) * catch
		_support += Vector3(-0.038, -0.055, 0.024) * lead + Vector3(0.003, 0.008, -0.01) * catch
	else:
		_shoulder += Vector3(-1.3, -0.8, -4.2) * lead + Vector3(1.6, 0.6, 1.5) * catch
		_support += Vector3(-0.018, -0.039, 0.045) * lead + Vector3(0.006, 0.01, -0.019) * catch
	_curl = -0.25 * lead + 0.24 * catch
	_grip_curl = -0.06 * lead + 0.15 * catch


func _finish_gesture(t: float) -> void:
	var close: float = smoothstep(0.17, 0.41, t) - smoothstep(0.69, 0.94, t)
	var pressure: float = smoothstep(0.43, 0.53, t) - smoothstep(0.59, 0.71, t)
	_set_action(&"seize" if t < 0.3 else (&"execute" if t < 0.53 else (&"clamp" if t < 0.7 else &"withdraw")))
	_curl = 0.66 * close + 0.14 * pressure
	_grip_curl = 0.16 * close + 0.09 * pressure
	_support += Vector3(-0.08, 0.052, -0.115) * close
	_shoulder += Vector3(-2.8, -3.7, 8.5) * close


# Place the wrist before rotating the forearm. This keeps its length constant
# while both the generic swing and lunge transform their parent nodes.
func _anchor(to_rig: Transform3D, arm: int, wrist: int, at: Vector3, angles: Vector3, weight: float,
		grip_angles: Vector3 = Vector3.INF) -> void:
	var upper: Transform3D = _rig.get_bone_pose(arm)
	var joint: Vector3 = _rig.get_bone_pose_position(wrist)
	var anchor: Vector3 = (upper * joint).lerp(to_rig * at, weight)
	var facing: Basis = (to_rig.basis * Basis.from_euler(angles)).orthonormalized()
	var turn: Basis = upper.basis.slerp(facing, weight)
	_rig.set_bone_pose_rotation(arm, turn.get_rotation_quaternion())
	_rig.set_bone_pose_position(arm, anchor - turn * joint)
	# The grip can roll through a larger arc than the elbow. Counter-rotate
	# the palm so the cuff stays below the screen during the follow-through.
	if grip_angles.is_finite():
		var grip: Basis = (to_rig.basis * Basis.from_euler(grip_angles)).orthonormalized()
		var hand: Basis = _rig.get_bone_pose(wrist).basis
		var desired: Basis = (upper.basis * hand).slerp(grip, weight)
		_rig.set_bone_pose_rotation(wrist, (turn.transposed() * desired).get_rotation_quaternion())


func _reference_to_rig() -> Transform3D:
	var transform_in_rig: Transform3D = _rig.global_transform.affine_inverse() * _player.camera.global_transform
	transform_in_rig.basis *= Basis.from_scale(_player.view_model.scale)
	return transform_in_rig


func _sweep_arc(held: WeaponData, dt: float) -> void:
	# The shared body clip is still at its highest point when the field
	# resolves contact. Guide the wrist through that instant from opposite
	# diagonals. Leave both the clip and its gameplay clock running.
	# Render the in-between poses on high-refresh phones. The visible arc
	# stays within half a physics tick even during hit stop or a frame hitch.
	var actual: float = held.swing_time - _weapons.swing_left
	var bound: float = 0.5 * Engine.time_scale / float(Engine.physics_ticks_per_second)
	if _swing_pose < 0.0:
		_swing_pose = maxf(actual, minf(bound, dt * 0.5))
	else:
		_swing_pose = clampf(_swing_pose + dt, actual - bound, actual + bound)
	var approach: float = _swing_pose / maxf(0.01, held.hit_time)
	var exit: float = (_swing_pose - held.hit_time) / maxf(0.01, held.swing_time - held.hit_time)
	var weight: float = smoothstep(0.0, 0.65, approach) - smoothstep(0.57, 0.99, exit)
	weight *= clampf(motion_scale, 0.0, 1.0)
	if weight <= 0.0:
		return
	# Load the elbow first. The hilt starts forward as the tip hangs at the
	# far side, then the edge catches up at contact. Even a 30 Hz draw gets
	# the gathered silhouette and a separate travel pose.
	var draw: float = smoothstep(0.0, 0.46, approach) - smoothstep(0.46, 0.89, approach)
	var reach: float = smoothstep(0.44, 1.0, approach)
	var snap: float = smoothstep(0.52, 1.0, approach)
	# Travel is shallow near the centre, then faster as the edge clears.
	# This keeps the crossing legible on a frame containing three ticks.
	var rising: bool = _strike_sign < 0.0
	var turn: float = smoothstep(0.0, 0.43 if rising else 0.49, exit)
	var through: float = turn * (0.47 + 0.53 * turn)
	# A confirmed impact briefly checks the travel. Missing continues along
	# the arc without any compression, rebound or pause.
	var load: float = clampf(_contact, 0.0, 1.0)
	through *= (1.0 - load) * (1.0 - 0.78 * _resistance)
	var grip: Vector3 = Vector3(0.263, -0.323, -0.319) if rising else Vector3(0.225, -0.221, -0.335)
	var edge: Vector3 = Vector3(-0.74, -0.19, -0.29) if rising else Vector3(-0.68, 0.28, 0.66)
	grip += (Vector3(0.013, 0.009, 0.009) if rising else Vector3(-0.012, -0.011, 0.009)) * draw
	edge.z += 0.095 * _strike_sign * draw
	grip = grip.lerp(Vector3(0.123, -0.247, -0.445), reach)
	edge = edge.lerp(Vector3(-0.91, 0.167, 0.01), snap)
	if rising:
		grip = grip.lerp(Vector3(0.08, -0.238, -0.405), through)
		edge = edge.lerp(Vector3(-0.57, 0.36, 0.50), through)
	else:
		grip = grip.lerp(Vector3(0.26, -0.395, -0.35), through)
		edge = edge.lerp(Vector3(-0.98, -0.17, -0.60), through)
	var recover: float = smoothstep(0.46, 0.94, exit)
	grip = grip.lerp(Vector3(0.22, -0.51, -0.26), recover)
	edge = edge.lerp(Vector3(-0.31, 0.22, -0.41), recover)
	if rising:
		# Lower the hand first so the edge does not cross the reticle again.
		var clear: float = sin(PI * recover)
		grip.y -= 0.084 * clear
		edge.x -= 0.46 * clear
		# The long tip follows the wrist through the middle of the return.
		# Fold it below the sight line before the source pose takes over.
		var dip: float = smoothstep(0.35, 0.77, exit) - smoothstep(0.77, 1.0, exit)
		grip.y -= 0.032 * dip
		edge.x -= 0.74 * dip
	grip += Vector3(0.004 * _strike_sign, 0.009, 0.026) * load
	edge += Vector3(0.02, -0.031 * _strike_sign, 0.042 * _strike_sign) * load
	# The first contact compresses at the wrist. Physical input, the clip
	# and all other targets continue while this brief check relaxes.
	grip.z += (0.015 if _plated else 0.009) * _resistance
	edge.z += (0.036 if _plated else 0.014) * _strike_sign * _resistance
	var arm := Vector3(0.34, 0.42, -0.10)
	# Roll the cuff outward on the load. Return the forearm before the tip
	# so the release follows a different line without a second strike.
	arm += Vector3(0.055, -0.073 * _strike_sign, 0.11 * _strike_sign) * draw
	arm += Vector3(0.045, 0.08 * _strike_sign, -0.095 * _strike_sign) * turn * (1.0 - recover)
	if _resisted and resistance_seconds > 0.0 and load > 0.0:
		# The full wrist constraint replaces the arm's general feedback
		# rotation here. Let the elbow take the load as the wrist lets go.
		# Both follow the original contact, so another target adds no stop.
		var carry: float = smoothstep(0.006, 0.24, load)
		var strain: float = carry * (1.0 - 0.56 * smoothstep(0.22, 0.59, load))
		var bend := Vector3(0.048, 0.074 * _strike_sign, -0.04 * _strike_sign)
		arm += bend * strain * (1.0 if _plated else 0.42)
		if _plated:
			var release: float = (1.0 - _resistance) * carry
			grip += Vector3(-0.010 * _strike_sign, 0.005, 0.007) * release
			edge += Vector3(-0.015, -0.008 * _strike_sign, 0.012 * _strike_sign) * release
	_anchor(_reference_to_rig(), _right, _right_wrist, grip, arm, weight, edge)


func _finish_arc(t: float) -> void:
	# The classic presentation layers throw the wrists behind the near plane
	# midway through a glory lunge. Keep these arcs in reference-FOV space,
	# then solve back into the local rig. Never drive the camera or held item.
	var weight: float = smoothstep(0.0, 0.135, t) - smoothstep(0.835, 1.0, t)
	weight *= clampf(motion_scale, 0.0, 1.0)
	var to_rig: Transform3D = _reference_to_rig()
	# The shoulder sets first. Sustain the high silhouette across the
	# lunge, then let the wrist yield into the clamp before pulling through.
	# Keep movement in the cuff on held poses, including high refresh draws.
	var raise: float = smoothstep(0.06, 0.29, t)
	var draw: float = smoothstep(0.15, 0.34, t) - smoothstep(0.34, 0.48, t)
	var strike: float = smoothstep(0.36, FpsPlayer.FIELD_GLORY_CONTACT, t)
	var press: float = smoothstep(0.50, 0.56, t) - smoothstep(0.56, 0.64, t)
	var drive: float = smoothstep(0.58, 0.72, t)
	var exit: float = smoothstep(0.71, 0.97, t)
	if _weapons.current != null and _weapons.current.kind == WeaponData.Kind.MELEE:
		# Carry up the open side, cross the centre only on the downswing and
		# return below the contact instead of reversing through the same arc.
		var hilt: Vector3 = Vector3(0.26, -0.32, -0.34).lerp(Vector3(0.28, -0.065, -0.38), raise)
		hilt = hilt.lerp(Vector3(0.125, -0.20, -0.52), strike)
		hilt = hilt.lerp(Vector3(0.10, -0.31, -0.48), drive)
		hilt = hilt.lerp(Vector3(0.24, -0.49, -0.27), exit)
		hilt += Vector3(0.032, 0.016, 0.028) * draw + Vector3(0.006, 0.008, 0.018) * press
		var edge: Vector3 = Vector3(-0.36, -0.1, -0.13).lerp(Vector3(-0.08, 0.08, 0.16), raise)
		edge = edge.lerp(Vector3(-1.35, 0.08, 0.06), strike)
		edge = edge.lerp(Vector3(-1.50, 0.05, 0.02), drive)
		edge = edge.lerp(Vector3(-0.36, 0.14, -0.43), exit)
		edge += Vector3(-0.21, 0.035, -0.24) * draw + Vector3(0.058, 0.01, -0.03) * press
		var arm: Vector3 = Vector3(0.31, 0.48, -0.14) + Vector3(0.06, 0.09, -0.13) * draw
		arm += Vector3(0.055, -0.044, 0.094) * press
		_anchor(to_rig, _right, _right_wrist, hilt, arm, weight, edge)
		_anchor(to_rig, _left, _wrist, Vector3(-0.48, -0.59, -0.24), Vector3.ZERO, weight)
	else:
		# A ranged model stays in the right hand. The unoccupied gauntlet
		# pulls back, reaches the target and slips underneath on the return.
		var fist: Vector3 = Vector3(-0.12, -0.19, -0.54).lerp(Vector3(-0.21, -0.16, -0.37), raise)
		fist = fist.lerp(Vector3(-0.038, -0.09, -0.56), strike)
		fist = fist.lerp(Vector3(-0.084, -0.14, -0.51), drive)
		fist = fist.lerp(Vector3(0.01, -0.27, -0.60), exit)
		fist += Vector3(-0.036, 0.026, 0.032) * draw + Vector3(-0.011, 0.004, 0.018) * press
		var guard: Vector3 = Vector3(0.25, -0.26, -0.30).lerp(Vector3(0.32, -0.30, -0.28), raise)
		guard += Vector3(0.022, -0.03, -0.06) * (strike - exit)
		var bend: Vector3 = Vector3(0.39, -0.58, -0.21).lerp(Vector3(0.86, -0.38, -0.21), strike - exit)
		bend += Vector3(0.016, -0.062, 0.28) * draw + Vector3(0.04, 0.05, -0.135) * press
		_anchor(to_rig, _left, _wrist, fist, bend, weight)
		_anchor(to_rig, _right, _right_wrist, guard, Vector3(-0.14, -0.04, -0.29), weight)


func _hands(scope_mix: float, dt: float) -> void:
	_reload_lift = 0.0
	var held: WeaponData = _weapons.current
	var scope: bool = held != null and held.sniper_scope and _player.intent.aim
	if _at_scope and not scope:
		_scope_release = 0.23
	_at_scope = scope
	if not _player.alive:
		_set_action(&"down")
		_support += Vector3(-0.07, -0.15, 0.04)
	elif _player.locked:
		var t: float = 1.0 - _player._execution_left / maxf(_player._execution_total, 0.01)
		_finish_gesture(t)
	elif _weapons.swinging:
		var fraction: float = _weapons.swing_left / maxf(held.swing_time, 0.01)
		var strike: StringName = &"cut" if _strike_sign < 0.0 else &"backhand"
		_set_action(&"windup" if fraction > 0.72 else (strike if fraction > 0.42 else &"recover"))
		var swing: float = sin(PI * clampf(fraction, 0.0, 1.0))
		_grip_curl = 0.18 * swing
		_shoulder.z += 8.0 * _strike_sign * swing
		if _strike_sign > 0.0:
			_shoulder += Vector3(3.4, -2.1, 0.0) * swing * swing
			_support += Vector3(0.028, 0.025, 0.007) * swing
		_support += Vector3(-0.04, -0.07, 0.05) * swing
	elif _weapons.reloading:
		var phase: float = 1.0 - _weapons.reload_left / maxf(_weapons._reload_total, 0.01)
		# Roll onto the socket while releasing the grip. Start carrying
		# the weight again just after the catch, before held fire resumes.
		_reload_lift = smoothstep(0.0, 0.12, phase) * (1.0 - smoothstep(0.84, 0.975, phase))
		var reach: float = smoothstep(0.03, 0.37, phase) - smoothstep(0.60, 0.94, phase)
		var work: StringName = &"release" if phase < 0.32 else (&"seat" if phase < 0.65 else &"regrip")
		_support += Vector3(0.035, -0.048, 0.044) * reach
		_curl = -0.28 * reach
		_shoulder.z += 4.4 * reach
		if _weapons.reload_empty and phase >= 0.70 and phase < 0.93:
			# The contact peaks at the existing empty-reload sound at 82%.
			var snap: float = smoothstep(0.70, 0.82, phase) - smoothstep(0.82, 0.93, phase)
			work = &"latch"
			_support += Vector3(-0.023, 0.017, 0.035) * snap
			_shoulder += Vector3(2.6, 1.6, -3.8) * snap
			_curl += 0.27 * snap
		_set_action(work)
	elif _swap > 0.0 and held != null:
		_draw(held, dt)
	elif _fire > 0.0:
		_set_action(&"precision" if held != null and held.sniper_scope else &"burst")
		var pulse: float = minf(_fire * 8.0, 1.0)
		_support += Vector3(0.008, -0.008, 0.007 if _detailed() else 0.018) * pulse
		_curl = 0.11 * pulse
		_grip_curl = 0.17 * pulse
	elif _impact > 0.0 and _rebound and not scope:
		_set_action(&"rebound")
	elif _interact > 0.0:
		_set_action(&"reach")
		var touch: float = sin(PI * _interact / 0.42)
		_support += Vector3(-0.034, 0.046, -0.072) * touch
		_curl = -0.48 * touch
	elif scope and scope_mix < 0.86:
		_set_action(&"raise")
		var tuck: float = sin(PI * clampf(scope_mix / 0.86, 0.0, 1.0))
		_shoulder += Vector3(-1.8, 0.4, 2.5) * tuck
		_support += Vector3(0.008, 0.009, 0.01) * tuck
	elif scope:
		_set_action(&"focus")
	elif _ouch > 0.0:
		_set_action(&"flinch")
	elif _scope_release > 0.0:
		_set_action(&"lower")
		var ease: float = sin(PI * _scope_release / 0.23)
		_shoulder += Vector3(-1.9, -1.5, -3.5) * ease
		_support += Vector3(-0.012, -0.01, 0.02) * ease
	elif _gather > 0.0:
		_set_action(&"gather")
		var grab: float = sin(PI * _gather / 0.31)
		_support += Vector3(-0.043, -0.031, -0.047) * grab
		_curl = 0.45 * grab if _gather < 0.16 else -0.34 * grab
		_shoulder.z -= 3.7 * grab
	else:
		_set_action(&"ready")
	if _ouch > 0.0 and not _player.locked:
		_shoulder.z += 3.7 * _ouch_side * smoothstep(0.0, 0.19, _ouch)


## Carry both palms through the same arc, then hinge the sleeve around its
## own wrist. Undo the hinge at the hand so the grip and its socket agree.
func _fold_arm(arm: int, wrist: int, carry: Transform3D, hinge: Basis) -> void:
	var upper: Transform3D = _rig.get_bone_pose(arm)
	var hand: Transform3D = _rig.get_bone_pose(wrist)
	var palm: Transform3D = carry * upper * hand
	var sleeve: Basis = hinge * carry.basis * upper.basis
	_rig.set_bone_pose_position(arm, palm.origin - sleeve * hand.origin)
	_rig.set_bone_pose_rotation(arm, sleeve.get_rotation_quaternion())
	_rig.set_bone_pose_rotation(wrist, (sleeve.transposed() * palm.basis).get_rotation_quaternion())


func _seat_rotary(heavy: bool) -> void:
	# The rear drive is wide. Keep the barrel cluster in view by bringing
	# both hands forward together and turning them about the right wrist.
	var to_rig := _reference_to_rig().basis
	var axes := to_rig.orthonormalized()
	var turn := axes * Basis(Vector3.UP, 0.083) * axes.transposed()
	var pivot: Vector3 = _rig.get_bone_pose(_right) * _rig.get_bone_pose_position(_right_wrist)
	var travel := Vector3(0.063, 0.007 if heavy else 0.024, -0.053)
	var carry := Transform3D(turn, pivot + to_rig * travel - turn * pivot)
	_fold_arm(_right, _right_wrist, carry, Basis.IDENTITY)
	_fold_arm(_left, _wrist, carry, Basis.IDENTITY)


func _report_pose(dt: float, scope: float) -> void:
	_report_age += dt
	# The parent spring is still gaining depth as the heavy wrist peaks.
	# Lead it by four milliseconds so the visible crest stays near 65 ms.
	var speed: float = HEAVY_RISE if _heavy else 0.035
	var end: float = 0.225 if _heavy else 0.115
	var rise: float = smoothstep(0.0, speed, _report_age)
	var release: float = 1.0 - smoothstep(speed, end, _report_age)
	if _heavy:
		release *= 0.43 + 0.57 * release
	var depth: float = heavy_travel if _heavy else automatic_travel
	if _continuing and not _heavy:
		depth *= 0.82
	# The source rig already moves on a shared spring. Only supply the
	# distance missing from this pose, fading back to that spring at rest.
	var correction: float = depth * rise - _player.view_model._kick_pos.z
	var weight: float = motion_scale * (1.0 - scope) * release
	var sink: float = 0.0
	if _heavy:
		sink = sin(PI * clampf((_report_age - 0.127) / 0.16, 0.0, 1.0))
	var push: Vector3 = Vector3(0.0, -0.006 * rise, correction) * weight
	push.y -= 0.008 * sink * motion_scale * (1.0 - scope)
	# The leading arm yields first. The other elbow takes the weight as the
	# wrist is already returning, with both hands settled before the next beat.
	var settle: float = smoothstep(0.27, 1.0, _report_age / (0.114 if _heavy else 0.065))
	settle *= 1.0 - smoothstep(0.114 if _heavy else 0.065, 0.296 if _heavy else 0.123, _report_age)
	var amount: float = shoulder_weight * clampf(motion_scale * (1.0 - scope), 0.0, 1.0)
	var drive: float = rise * release * amount
	if _continuing and not _heavy:
		drive *= 0.78
	settle *= amount
	if drive + settle <= 0.0001:
		_shift_grip(push)
		return
	var side: float = 1.0 + _transfer_side * 0.26
	push.x += (0.012 if _heavy else 0.008) * drive * side + 0.002 * settle
	push.y -= (0.007 if _heavy else 0.004) * settle
	var tilt := Vector3(1.25, -0.63, -2.1) if _heavy else Vector3(0.72, -0.40, -1.35)
	tilt.z *= side
	tilt = tilt * drive + Vector3(-0.36, 0.08, 0.51) * settle
	var to_rig: Basis = _reference_to_rig().basis
	var axes: Basis = to_rig.orthonormalized()
	var turn: Basis = axes * Basis.from_euler(tilt * TO_RAD) * axes.transposed()
	var pivot: Vector3 = _rig.get_bone_pose(_right) * _rig.get_bone_pose_position(_right_wrist)
	var carry := Transform3D(turn, pivot + to_rig * push - turn * pivot)
	var main: float = (3.8 if _heavy else 2.5) * drive
	var support: float = (5.4 if _heavy else 3.6) * settle
	_fold_arm(_right, _right_wrist, carry, Basis(axes * Vector3(0.8, 0.6, 0.0), main * TO_RAD))
	_fold_arm(_left, _wrist, carry, Basis(axes * Vector3(0.8, -0.6, 0.0), support * TO_RAD))


func _process_modification_with_delta(delta: float) -> void:
	if not is_instance_valid(_player) or not _player.field_mode or _weapons == null:
		return
	var dt: float = clampf(delta, 0.0, 0.08)
	_shoulder = Vector3.ZERO
	_support = Vector3.ZERO
	_curl = 0.0
	_grip_curl = 0.0
	_gait_time += dt
	_action_time += dt
	_footwork(dt)
	var scoped: float = _player.camera.call(&"aim_amount")
	_hands(scoped, dt)
	_fire = maxf(0.0, _fire - dt)
	_swap = maxf(0.0, _swap - dt)
	_interact = maxf(0.0, _interact - dt)
	_scope_release = maxf(0.0, _scope_release - dt)
	_gather = maxf(0.0, _gather - dt)
	_ouch = maxf(0.0, _ouch - dt)
	var gain: float = 1.0 - exp(-dt * 26.0)
	_kick = _kick.lerp(_shoulder * motion_scale * TO_RAD * (1.0 - scoped), gain)
	_left_offset = _left_offset.lerp(_support * motion_scale * (1.0 - scoped), gain)
	_hand = lerpf(_hand, _curl * motion_scale, gain)
	_squeeze = lerpf(_squeeze, _grip_curl * motion_scale, gain)
	# An impulse is visible on the first sampled pose, even during hit stop.
	# Keep its tail independent of simulation slowdown and bounded on a hitch.
	var real_dt: float = minf(0.05, dt / maxf(Engine.time_scale, 0.001))
	# The interval just completed can precede a change of rate on contact.
	var elapsed: float = dt / maxf(_prior_rate, 0.001)
	var contact_step: float = minf(0.05, elapsed)
	_prior_rate = Engine.time_scale
	var detail: bool = _detailed()
	if _fracture_age >= 0.0:
		_brace(minf(0.08, elapsed), detail, scoped)
	if not _rebound and (not _weapons.swinging or not _player.alive or _player.locked):
		_impact = 0.0
	if _resisted and (not detail or _impact <= 0.0):
		_resistance_left = 0.0
		_resisted = false
	_contact = _impact * _impact * motion_scale * (1.0 - scoped)
	_impact = maxf(0.0, _impact - (real_dt if _rebound else contact_step) / 0.16)
	_resistance = 0.0
	if detail and _resistance_left > 0.0 and _weapons.swinging:
		_resistance = smoothstep(0.0, maxf(0.001, resistance_seconds * 0.45), _resistance_left)
	_resistance_left = maxf(0.0, _resistance_left - contact_step)
	if not detail:
		_report_live = false
	_confirmation = _response * _response * confirmation_weight * motion_scale * (1.0 - scoped) if _report_live else 0.0
	_response = maxf(0.0, _response - contact_step / 0.132)
	_carry_signal(contact_step, scoped)
	var impact_twist: Vector3 = Vector3(2.1, -0.55, 4.0 if _rebound else -4.0 * _strike_sign) * TO_RAD * _contact
	var impact_push: Vector3 = Vector3(-0.015, 0.012, 0.025) * _contact
	impact_twist += Vector3(1.25, 0.22, -1.72) * TO_RAD * _confirmation
	impact_push += Vector3(0.005, -0.01, 0.022) * _confirmation
	# Rotate around the wrist and counter-rotate the hand. This drops the
	# visible elbow out of the camera cone without sliding the grip.
	var dropped: float = elbow_drop_degrees * (1.0 - _reload_lift)
	_elbow = lerpf(_elbow, dropped * TO_RAD, gain)
	var upper: Transform3D = _rig.get_bone_pose(_left)
	var palm: Transform3D = _rig.get_bone_pose(_wrist)
	var pivot: Vector3 = upper * palm.origin
	var correction := Basis(Vector3.RIGHT, _elbow)
	var forearm: Basis = correction * upper.basis
	# Both straight stocks sit lower in the palm than a pistol grip. Lift
	# the firing wrist so the glove cups the underside of the wooden rest.
	if _weapons.current != null and _weapons.current.id in [&"mp133", &"dbs"]:
		var lift := 0.043 if _weapons.current.id == &"mp133" else 0.034
		var shift := _reference_to_rig().basis * (Vector3.UP * lift)
		_rig.set_bone_pose_position(_right, _rig.get_bone_pose_position(_right) + shift)
	# Follow the visible pump rather than starting a second stroke timer.
	var pull := Vector3.ZERO
	if _weapons.current != null and _weapons.current.id == &"mp133":
		var carriage: Node3D = _player.view_model._pump
		if is_instance_valid(carriage):
			var travel: Vector3 = carriage.position - _player.view_model._pump_rest
			pull = _rig.global_basis.inverse() * carriage.global_basis * travel
	_rig.set_bone_pose_position(_left, pivot - forearm * palm.origin + _left_offset + impact_push + pull)
	_rig.set_bone_pose_rotation(_left, forearm.get_rotation_quaternion())
	_rig.set_bone_pose_rotation(_wrist, (forearm.transposed() * upper.basis * palm.basis).get_rotation_quaternion())
	_rig.set_bone_pose_rotation(_right, _rig.get_bone_pose_rotation(_right) * Quaternion.from_euler(_kick + impact_twist))
	_rig.set_bone_pose_rotation(_fingers, _rig.get_bone_pose_rotation(_fingers) * Quaternion(Vector3.RIGHT, _hand))
	var clutch: float = _squeeze + 0.1 * _contact + 0.18 * _confirmation
	_rig.set_bone_pose_rotation(_grip, _rig.get_bone_pose_rotation(_grip) * Quaternion(Vector3.RIGHT, clutch))
	if _weapons.current != null and _weapons.current.id in [&"chaingun", &"heavy_minigun"]:
		_seat_rotary(_weapons.current.id == &"heavy_minigun")
	if _player.locked and _player.execution_kind == &"glory":
		_finish_arc(1.0 - _player._execution_left / maxf(_player._execution_total, 0.01))
	elif _weapons.swinging and _weapons.current != null and _weapons.current.id == &"chainsword":
		_sweep_arc(_weapons.current, dt)
	elif _report_live and action in [&"burst", &"precision"]:
		_report_pose(contact_step, scoped)
	if _relay_lift > 0.0:
		# The relay prop carries its own glove. Move the entire support
		# chain below the lower edge before the second glove enters.
		var drop: float = 0.92 * smoothstep(0.0, 0.5, _relay_lift)
		var shift: Vector3 = _reference_to_rig().basis * (Vector3.DOWN * drop)
		_rig.set_bone_pose_position(_left, _rig.get_bone_pose_position(_left) + shift)


func set_relay_lift(weight: float) -> void:
	_relay_lift = clampf(weight, 0.0, 1.0)
