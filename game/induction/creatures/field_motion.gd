extends SkeletonModifier3D
## The enemy owns all animation clocks and contact windows. This last layer
## adds body language to the current clip without moving the hips or feet.

enum Body {
	HUNTER,
	SPITTER,
	BLOATER,
	ELITE,
}

const ShellMotion = preload("res://game/induction/creatures/shell_motion.gd")

@export var profile: Body = Body.HUNTER
@export var shell: ShellMotion
@export_range(0.0, 1.25, 0.05) var expression: float = 1.0
@export_range(12.0, 48.0) var fade_distance: float = 28.0
@export_range(4.0, 24.0) var forearm_distance: float = 15.0
@export_range(0.0, 1.3, 0.05) var claw_expression: float = 1.0

var _chest: int
var _head: int
var _left: int
var _right: int
var _left_elbow: int
var _right_elbow: int
var _left_wrist: int
var _right_wrist: int
var _axes: Quaternion
var _phase_offset: float
var _pose: StringName = &"watch"
var _phase: float
var _torso: Vector3
var _gaze: Vector3
var _wings: Vector3
var _lean: Vector3
var _look: Vector3
var _spread: Vector3
var _hit_age: float = 1.0
var _hit_gain: float
var _hit_side: float
var _impact: float
var _weight: float
var _gesture: StringName = &"watch"
var _reaction: StringName
var _hit_kind: StringName
var _detail: float
var _crest_bias: float
var _left_goal: Vector3
var _right_goal: Vector3
var _left_carry: Vector3
var _right_carry: Vector3
var _left_bend: Vector3
var _right_bend: Vector3
var _left_grip: Vector3
var _right_grip: Vector3
var _air: Vector4 = Vector4(0.0, 0.0, 0.0, 1.0)
var _rim: bool = false
# The skeleton restores its input after modifiers. Retain just the rotations
# the live layers changed, without copying the whole rig every frame.
var _strike_joints: Array[int] = []
var _turned: Dictionary[int, Quaternion] = {}

@onready var _actor: Enemy = $"../../../../.."
@onready var _rig: Skeleton3D = get_parent() as Skeleton3D
@onready var _valve: ShaderMaterial = $"../../../../PressureMask/Valve".material_override


func _ready() -> void:
	_chest = _rig.find_bone(&"Spine01")
	_head = _rig.find_bone(&"Head")
	var strike: XenoStrikePose = _rig.get_node_or_null(^"StrikePose") as XenoStrikePose
	if strike != null:
		for joint: StringName in [strike.spine_bone, strike.chest_bone, strike.arm_bone]:
			var bone: int = _rig.find_bone(joint)
			if bone >= 0:
				_strike_joints.append(bone)
	_left = _rig.find_bone(&"LeftShoulder")
	_right = _rig.find_bone(&"RightShoulder")
	_left_elbow = _rig.find_bone(&"LeftForeArm")
	_right_elbow = _rig.find_bone(&"RightForeArm")
	_left_wrist = _rig.find_bone(&"LeftHand")
	_right_wrist = _rig.find_bone(&"RightHand")
	var to_skeleton: Basis = _rig.global_basis.orthonormalized().transposed()
	_axes = (to_skeleton * _actor.global_basis.orthonormalized()).get_rotation_quaternion()
	_phase_offset = float(hash(_actor.name) % 61) * 0.1
	CombatEvents.hit_landed.connect(_on_hit)
	_actor.corpse_launched.connect(_release_pose)


func _release_pose(body: Node3D) -> void:
	var release: SkeletonModifier3D = body.get_node_or_null(^"Model/Model/Armature/Skeleton3D/ReleasePose")
	if release != null:
		release.catch_pose(_rig, _turned)


## The diagnostics report the last sampled pose, never a gameplay decision.
func rig_valid() -> bool:
	return (
		_chest >= 0 and _head >= 0 and _left >= 0 and _right >= 0
		and _left_elbow >= 0 and _right_elbow >= 0
		and _left_wrist >= 0 and _right_wrist >= 0
	)


func motion_state() -> StringName:
	return _pose


func motion_phase() -> float:
	return _phase


## Articulation can change within a tell. Never replace the tell or its clock.
func gesture_state() -> StringName:
	return _gesture


func reaction_state() -> StringName:
	return _reaction


func impact_weight() -> float:
	return _impact


func impact_side() -> float:
	return _hit_side


func pose_strength() -> float:
	var spread: float = Vector3(_wings.x, _wings.y, absf(_wings.z) + absf(_torso.z)).length()
	if profile == Body.SPITTER:
		return _weight * spread
	if profile == Body.HUNTER:
		spread = Vector3(_wings.x, _wings.y, _wings.z + _torso.z).length()
	return _weight * maxf(_torso.length(), maxf(_gaze.length(), spread))


func _on_hit(info: HitInfo) -> void:
	if info.target != _actor or info.killed or info.damage <= 0.0:
		return
	# A lateral blow bends the body with the impulse. A head-on hit twists
	# the struck shoulder back instead. Repeated hits replace, never stack.
	var axis: Vector3 = _actor.global_basis.x.normalized()
	var side: float = axis.dot(info.direction)
	if absf(side) < 0.18:
		side = axis.dot(info.position - _actor.global_position) * 4.0
	_hit_side = clampf(side, -1.0, 1.0)
	_hit_gain = 1.0 if info.is_melee or info.is_weakpoint else 0.68
	if profile == Body.ELITE or profile == Body.BLOATER:
		_hit_gain *= 0.66
	_hit_kind = &"rattle" if info.is_weakpoint else (&"fold" if info.is_melee else &"flinch")
	_hit_age = 0.0


func _process_modification_with_delta(delta: float) -> void:
	if (
			not is_node_ready()
			or not rig_valid()
			or not is_instance_valid(_actor)
	):
		return
	if not _actor.is_alive():
		_gesture = &"dead"
		_reaction = &""
		_set_mask(Vector4.ZERO, false)
		if shell != null:
			shell.rest()
			shell.mark_ready(false)
		return
	var executable: bool = _actor.state != &"executed" and _actor.is_executable()
	if shell != null:
		shell.mark_ready(executable)
	if _rim != executable:
		# A finisher can start during hit-stop. Only the informational
		# outline changes while the rest of the body holds its pose.
		_set_mask(_air, executable)
	if delta > 0.0 and not get_tree().paused and _actor._freeze_left <= 0.0:
		# Freeze the LOD blend too. A dash during hit-stop must not pull
		# the elbow out of the pose held by the rest of the rig.
		var camera: Camera3D = get_viewport().get_camera_3d()
		var distance: float = (
				camera.global_position.distance_to(_actor.global_position) if camera != null
				else 0.0
		)
		_weight = expression * (1.0 - smoothstep(fade_distance * 0.72, fade_distance, distance))
		_detail = 1.0 - smoothstep(forearm_distance * 0.7, forearm_distance, distance)
		_sample(delta, executable)
		if shell != null:
			shell.articulate(_pose, _phase, delta, _weight, _impact, _hit_side, _crest_bias)
			_vent(delta, executable)
	_turned.clear()
	# The hunter's strike runs first, even beyond the fine motion cutoff.
	# A lethal hit must preserve the coil, the sweep and the recovery.
	for joint: int in _strike_joints:
		_turned[joint] = _rig.get_bone_pose_rotation(joint)
	if _weight <= 0.001:
		return
	# MouthBone is a gameplay launch point on the spitter. Neither Head nor
	# any of its ancestors may be changed there. Keep its entire layer lateral.
	if profile != Body.SPITTER:
		# Ease out the hunter's running lean before the claw locks. The
		# chest is also an ancestor of the arm authored by StrikePose.
		if profile == Body.HUNTER and _pose == &"coil":
			var lock: float = (_actor as XenoEnemy).strike_lock_fraction
			_turn(_chest, _torso * (1.0 - smoothstep(0.0, maxf(lock, 0.01), _phase)))
		elif profile != Body.HUNTER or (_pose != &"strike" and _pose != &"recover"):
			_turn(_chest, _torso)
		_turn(_head, _gaze)
	_turn(_left, Vector3(_wings.x, -_wings.y, -_wings.z - _torso.z))
	# The hunter's existing StrikePose controls the right blade and its arc.
	if profile != Body.HUNTER:
		_turn(_right, Vector3(_wings.x, _wings.y, _wings.z - _torso.z))
	if _detail > 0.001:
		_turn(_left_elbow, _left_bend * _detail)
		_turn(_left_wrist, _left_grip * (_detail * claw_expression))
		if profile != Body.HUNTER:
			_turn(_right_elbow, _right_bend * _detail)
			_turn(_right_wrist, _right_grip * (_detail * claw_expression))


## Drive the gill valves with the actual warning, never a free-running loop.
## On a cancelled attack the light goes out before the hardware coasts shut.
func _vent(delta: float, executable: bool) -> void:
	if _weight <= 0.001:
		_set_mask(Vector4(0, 0, 0, 1), executable)
		return
	var bend: Vector4 = shell.current_hinge()
	var pressure: float = bend.w
	var open: float = 0.0
	match _pose:
		&"watch":
			open = 0.061 * sin(_phase * TAU - 0.41)
		&"coil", &"load_sweep", &"brace", &"rush":
			open = pressure * 0.35
		&"draw_spit":
			open = 0.44 * smoothstep(0.12, 0.82, _phase)
		&"inflate":
			open = _phase * (0.34 + 0.12 * sin(_phase * _phase * 40.0))
		&"strike", &"release":
			open = -0.18
		&"combo":
			open = 0.27 * pressure + absf(bend.y)
		&"spent", &"stagger", &"execution":
			open = -0.14
	var light: float = 0.34 if executable else 1.0
	if _pose == &"execution":
		light = 0.0
	var target: float = (open - _impact * 0.18) * _weight
	var drag: float = 32.0 if _impact > 0.05 or profile <= Body.SPITTER else 15.0
	var angle: float = lerpf(_air.y, target, 1.0 - exp(-delta * drag))
	_set_mask(Vector4(pressure, angle, _impact * _detail, light), executable)


func _set_mask(value: Vector4, executable: bool) -> void:
	if _air.x != value.x or _air.distance_squared_to(value) > 0.000001:
		_air = value
		_valve.set_shader_parameter(&"bellows", _air)
	if _rim != executable:
		_rim = executable
		_valve.set_shader_parameter(&"finishable", _rim)


## Rotate in actor axes despite each imported rig's different basis and scale.
func _turn(joint: int, degrees: Vector3) -> void:
	if degrees.length_squared() < 0.0001:
		return
	var parent: int = _rig.get_bone_parent(joint)
	var basis_in_parent: Quaternion = (
			_rig.get_bone_global_pose(parent).basis.get_rotation_quaternion().inverse()
			* _axes
	)
	var offset: Quaternion = Quaternion.from_euler(degrees * (PI / 180.0) * _weight)
	var local: Quaternion = basis_in_parent * offset * basis_in_parent.inverse()
	var result: Quaternion = (local * _rig.get_bone_pose_rotation(joint)).normalized()
	_rig.set_bone_pose_rotation(joint, result)
	_turned[joint] = result


func _sample(delta: float, executable: bool) -> void:
	var t: float = _actor._state_time
	_phase = 0.0
	_lean = Vector3.ZERO
	_look = Vector3.ZERO
	_spread = Vector3.ZERO
	if _actor.state == &"executed":
		_pose = &"execution"
		_hit_age = 1.0
	elif _actor.state in [&"windup", &"charge_windup", &"sweep", &"slam"]:
		_windup(t)
	elif _actor.state in [&"attack", &"charge", &"lunge", &"combo", &"recover"]:
		_release(t)
	elif executable:
		_pose = &"spent"
		_phase = smoothstep(0.0, 0.18, t)
		_lean = Vector3(-9.0, 0.0, -3.5)
		_look = Vector3(-14.0, 4.0, 6.0)
		_spread = Vector3(9.0, 5.0, -14.0)
	elif _actor.state == &"stagger":
		_pose = &"stagger"
		_phase = smoothstep(0.0, 0.3, t)
		_lean = Vector3(-6.0, 0.0, 0.0)
		_spread = Vector3(-3.0, -6.0, -6.0)
	else:
		_locomotion(t)
	_gesture = _pose
	_crest_bias = 0.0
	_left_goal = Vector3.ZERO
	_right_goal = Vector3.ZERO
	if _detail > 0.001:
		_phrasing(t)
	# The same brief snap and longer return ride over any surviving pose.
	_hit_age = minf(1.0, _hit_age + delta)
	var falloff: float = 1.0 - smoothstep(0.044, 0.23, _hit_age)
	_impact = _hit_gain * smoothstep(0.0, 0.034, _hit_age) * falloff
	_lean += Vector3(8.0, -8.0 * _hit_side, -7.0 * _hit_side) * _impact
	_look += Vector3(12.0, -10.0 * _hit_side, 0.0) * _impact
	_spread += Vector3(9.0, -13.0, 7.0) * _impact
	_reaction = &""
	if _hit_age < 0.36:
		_recoil()
	_follow(delta)
	if _detail > 0.001:
		_grip(t, delta)
	var blend: float = 1.0 - exp(-delta * (45.0 if _impact > 0.05 or _pose == &"release" else 19.0))
	_torso = _torso.lerp(_lean, blend)
	_gaze = _gaze.lerp(_look, maxf(blend, 1.0 - exp(-delta * 32.0)))
	_wings = _wings.lerp(_spread, blend)


## Follow the lead joint with a second, heavier catch at the elbow. The
## critically damped response is integrated analytically at any frame rate.
func _follow(delta: float) -> void:
	if _detail <= 0.001:
		_left_bend = Vector3.ZERO
		_right_bend = Vector3.ZERO
		_left_carry = Vector3.ZERO
		_right_carry = Vector3.ZERO
		_left_grip = Vector3.ZERO
		_right_grip = Vector3.ZERO
		return
	var fast: bool = _impact > 0.05
	match _pose:
		&"strike", &"release", &"rush", &"combo", &"execution":
			fast = true
	var rate: float = 48.0 if fast else (19.0 if profile >= Body.BLOATER else 28.0)
	var decay: float = exp(-rate * delta)
	var error: Vector3 = _left_bend - _left_goal
	var drift: Vector3 = (_left_carry + rate * error) * delta
	_left_bend = _left_goal + (error + drift) * decay
	_left_carry = (_left_carry - rate * drift) * decay
	if profile != Body.HUNTER:
		error = _right_bend - _right_goal
		drift = (_right_carry + rate * error) * delta
		_right_bend = _right_goal + (error + drift) * decay
		_right_carry = (_right_carry - rate * drift) * decay


## The wrist opens against the pull of the shoulder, then trails the elbow.
## The right hand of the hunter is entirely reserved for StrikePose.
func _grip(t: float, delta: float) -> void:
	var curl: float = 0.0
	var fan: float = 0.0
	var roll: float = 0.0
	var bank: float = 0.0
	match _pose:
		&"watch":
			curl = -4.0 + 5.0 * sin(TAU * _phase - 0.75)
			bank = 3.5 * _bearing()
		&"coil":
			fan = 18.0 * smoothstep(0.23, 0.81, _phase)
			curl = -0.83 * fan
			roll = -9.0 * _phase
		&"strike":
			curl = lerpf(-15.0, 24.0, smoothstep(0.13, 0.84, _phase))
			fan = lerpf(18.0, -11.0, _phase)
		&"draw_spit":
			var cup: float = _beat(_phase, 0.02, 0.3, 0.4, 0.72)
			var bloom: float = smoothstep(0.47, 0.91, _phase)
			curl = 18.0 * cup - 17.0 * bloom
			fan = 22.0 * bloom - 9.0 * cup
			roll = 7.0 * bloom
		&"inflate":
			var swell: float = smoothstep(0.18, 0.89, _phase)
			curl = lerpf(15.0, -19.0, swell)
			fan = 6.0 + 9.0 * swell
			roll = 9.0 * sin(_phase * _phase * 40.0 - 0.45) * swell
		&"brace", &"rush":
			curl = 19.0 * _phase
			fan = -9.0 * _phase
		&"load_sweep":
			var draw: float = smoothstep(0.12, 0.78, _phase)
			curl = -14.0 * draw
			bank = 16.0 * draw if _actor.state == &"sweep" else 0.0
			roll = 12.0 * draw
		&"combo":
			var brute: XenoBrute = _actor as XenoBrute
			for i in 3:
				var local: float = t - brute.combo_hit_time(i)
				var catch: float = _beat(local, -0.08, 0.04, 0.09, 0.28)
				var load: float = _beat(local, -0.27, -0.11, -0.08, 0.0)
				if i == 2:
					curl += 21.0 * (catch - load)
				else:
					bank += (19.0 if i == 0 else -19.0) * (catch - load)
		&"release":
			if profile == Body.SPITTER:
				var snap: float = smoothstep(0.0, 0.084, t)
				curl = lerpf(-17.0, 22.0, snap)
				fan = lerpf(22.0, -9.0, snap)
			else:
				var plant: float = _beat(t - _actor.windup_time, 0.0, 0.07, 0.14, 0.43)
				curl = 20.0 * plant
				bank = -15.0 * plant if _actor.state == &"sweep" else 0.0
		&"recover":
			curl = 22.0 * (1.0 - smoothstep(0.1, 0.66, _phase))
			roll = -12.0 * _beat(_phase, 0.06, 0.31, 0.44, 0.88)
		&"stagger", &"spent":
			curl = -19.0 * smoothstep(0.04, 0.3, t)
			fan = -12.0 if profile == Body.BLOATER else 9.0
			bank = -9.0 if profile == Body.ELITE else 0.0
	# A side blow opens the nearer claw first. The far one catches it after
	# a short delay. Do not accumulate impulses during rapid repeated hits.
	if _hit_age < 0.36:
		var lead: float = _beat(_hit_age, 0.0, 0.036, 0.072, 0.19)
		var echo: float = _beat(_hit_age, 0.066, 0.15, 0.18, 0.34)
		var gain: float = _hit_gain * (lead - 0.67 * echo)
		fan += 14.0 * gain
		bank += 18.0 * gain * _hit_side
		curl += (-17.0 if _hit_kind == &"fold" else 12.0) * gain
		roll += (18.0 if _hit_kind == &"rattle" else 5.0) * gain
	var rate: float = 32.0 if profile <= Body.SPITTER else 21.0
	var blend: float = 1.0 - exp(-delta * (55.0 if _impact > 0.05 else rate))
	var drag: float = 0.008 if profile <= Body.SPITTER else 0.014
	var left: Vector3 = Vector3(curl + bank, -fan, -roll) - _left_carry * drag
	_left_grip = _left_grip.lerp(left.limit_length(43.0), blend)
	if profile != Body.HUNTER:
		var right: Vector3 = Vector3(curl - bank, fan, roll) - _right_carry * drag
		_right_grip = _right_grip.lerp(right.limit_length(43.0), blend)


func _recoil() -> void:
	_reaction = _hit_kind if _hit_age < 0.135 else &"rebound"
	# The far arm counters the blow, then the near arm overshoots slightly.
	var rebound: float = _beat(_hit_age, 0.115, 0.20, 0.23, 0.36) * _hit_gain
	var impulse: float = _impact - rebound * 0.42
	var twist: float = impulse * _hit_side
	_left_goal += Vector3(14.0 * impulse - 9.0 * twist, 8.0 * twist, -6.0 * impulse)
	_right_goal += Vector3(14.0 * impulse + 9.0 * twist, 8.0 * twist, 6.0 * impulse)
	_look.z -= 7.0 * twist
	if _hit_kind == &"rattle":
		_look.x += 8.0 * impulse
		_spread.z += 8.0 * impulse
	elif _hit_kind == &"fold":
		_spread.x -= 14.0 * impulse
		_lean.y -= 7.0 * twist
	_lean.z += 4.0 * rebound * _hit_side
	# The light scouts whip back first. A laden carrier rocks through the
	# second beat, while the guard checks the shoulder against its mantle.
	match profile:
		Body.HUNTER:
			_look.x -= 9.0 * rebound * _detail
			_look.y += 8.0 * rebound * _hit_side * _detail
		Body.SPITTER:
			_spread.z -= 9.0 * rebound * _detail
			_crest_bias += 0.14 * twist * _detail
		Body.BLOATER:
			_lean += Vector3(-6.0, 0.0, 5.0 * _hit_side) * rebound * _detail
		Body.ELITE:
			_lean.y += 9.0 * _hit_side * rebound * _detail
			_spread.x -= 8.0 * rebound * _detail


func _beat(t: float, rise: float, peak: float, hold: float, end: float) -> float:
	return smoothstep(rise, peak, t) - smoothstep(hold, end, t)


func _pair(pitch: float, yaw: float, roll: float) -> void:
	_left_goal = Vector3(pitch, -yaw, -roll)
	_right_goal = Vector3(pitch, yaw, roll)


func _phrasing(t: float) -> void:
	if _pose == &"spent" or _pose == &"stagger":
		_wilt(t)
		return
	match _pose:
		&"watch", &"gather", &"pursue", &"withdraw":
			_track()
			return
	match profile:
		Body.HUNTER:
			# Counterbalance with the free limb. StrikePose owns the other arm.
			var hunter: XenoEnemy = _actor as XenoEnemy
			if _pose == &"coil":
				var lock: float = hunter.strike_lock_fraction
				_gesture = &"sight" if _phase < lock else &"hook"
				var hook: float = smoothstep(lock * 0.5, 0.89, _phase)
				_left_goal = Vector3(21, -16, -11) * hook
				# The leading shoulder dips before the signal locks. Do not
				# rotate the chest once the strike modifier owns that chain.
				var drop: float = _beat(_phase, 0.02, 0.21, 0.28, 0.64)
				_spread.x -= 10.0 * drop * _detail
				_look.x -= 6.0 * drop * _detail
				if _phase < lock:
					_look.y += 17.0 * _bearing() * (1.0 - smoothstep(0.0, lock, _phase)) * _detail
				_look.z -= 5.0 * hook * _detail
			elif _pose == &"strike":
				_gesture = &"counter_swing"
				_left_goal = Vector3(21, -16, -11).lerp(Vector3(-19, 14, 9), _phase)
			elif _pose == &"recover":
				_gesture = &"retract"
				_left_goal = Vector3(-19, 14, 9) * (1.0 - smoothstep(0.0, 0.72, _phase))
				# Only a confirmed miss has the longer recovery. Catch the
				# excess swing low, then turn back up to find the target.
				if hunter._whiffed and _phase < 0.75:
					_gesture = &"overreach"
					var dip: float = _beat(_phase, 0.0, 0.25, 0.37, 0.75)
					_left_goal += Vector3(-12, 9, 7) * dip
					_look.x -= 12.0 * dip * _detail
			elif _pose == &"rush":
				_gesture = &"reach"
				_left_goal = Vector3(14, -8, -5)
		Body.SPITTER:
			if _pose == &"draw_spit":
				_gesture = &"cup" if _phase < 0.49 else &"splay"
				var cup: float = _beat(_phase, 0.0, 0.26, 0.38, 0.69)
				var fan: float = smoothstep(0.41, 0.87, _phase)
				_pair(17 * cup - 12 * fan, 14 * cup - 9 * fan, 14 * fan)
				# The two shoulders draw inward before the fans part.
				_spread.z -= 11.0 * cup * _detail
				_spread.x += (8.0 * cup - 6.0 * fan) * _detail
			elif _pose == &"release" or _pose == &"recover":
				# The inherited attack starts one physics tick before the
				# first projectile. Keep the arms apart until that tick.
				if t <= 0.0:
					_gesture = &"splay"
					_pair(-12, -9, 14)
					return
				_gesture = &"cough" if _pose == &"release" else &"refill"
				var fold: float = 1.0 - smoothstep(0.19, 0.69, _phase)
				var reset: float = _beat(_phase, 0.36, 0.61, 0.69, 0.99)
				_pair(22 * fold - 8 * reset, 12 * fold, -10 * fold + 8 * reset)
		Body.BLOATER:
			if _pose == &"inflate":
				_gesture = &"gulp" if _phase < 0.33 else (&"strain" if _phase < 0.78 else &"flare")
				# The same accelerating heartbeat drives the existing swell.
				var pulse: float = sin(_phase * _phase * 40.0) * _phase
				var lift: float = _beat(_phase, 0.0, 0.28, 0.34, 0.63)
				var spread: float = smoothstep(0.32, 0.98, _phase)
				_pair(19 * lift - 13 * spread, 8 * lift, 16 * spread + 7 * pulse)
				_look.z += pulse * 4.0 * _detail
				_lean.x += (-6.0 * lift + 3.0 * pulse) * _detail
				_spread.x += (8.0 * lift - 4.0 * pulse) * _detail
		Body.ELITE:
			_heavy_gesture(t)


func _heavy_gesture(t: float) -> void:
	match _pose:
		&"brace":
			_gesture = &"crouch" if _phase < 0.48 else &"tuck"
			_pair(22 * _phase, -7 * _phase, -8 * _phase)
			var crouch: float = _beat(_phase, 0.0, 0.28, 0.42, 0.9)
			_lean.x -= 5.0 * crouch * _detail
			_look.x += (6.0 * crouch + 3.0 * _phase) * _detail
		&"rush":
			_gesture = &"drive"
			_pair(18, -4, -5)
		&"load_sweep":
			var raise: float = smoothstep(0.03, 0.74, _phase)
			if _actor.state == &"slam":
				_gesture = &"overhead"
				_pair(22 * raise, -11 * raise, 17 * raise)
				var hoist: float = _beat(_phase, 0.07, 0.56, 0.71, 1.0)
				_lean.x += 8.0 * hoist * _detail
				_look.x -= 10.0 * hoist * _detail
			else:
				_gesture = &"wind_across"
				_left_goal = Vector3(17, -7, -8) * raise
				_right_goal = Vector3(-10, 14, 10) * raise
				_lean.y -= 6.0 * raise * _detail
				_look.y += 7.0 * raise * _detail
		&"release":
			var since: float = t - _actor.windup_time
			var carry: float = 1.0 - smoothstep(0.12, 0.47, since)
			var landing: float = _beat(since, 0.0, 0.08, 0.12, 0.29)
			var return_arc: float = _beat(since, 0.14, 0.25, 0.28, 0.46)
			var swing: float = (landing - 0.48 * return_arc) * _detail
			if _actor.state == &"slam":
				_gesture = &"land"
				_pair(-18 * carry, 0, 9 * carry)
				_lean.x -= 8.0 * swing
				_spread.x -= 7.0 * swing
			else:
				_gesture = &"follow_through"
				_left_goal = Vector3(-11, 9, 4) * carry
				_right_goal = Vector3(16, -12, 5) * carry
				_lean.y += 8.0 * swing
				_look.y -= 9.0 * swing
		&"combo":
			var brute: XenoBrute = _actor as XenoBrute
			_gesture = &"reset_guard"
			for i in 3:
				var beat: float = t - brute.combo_hit_time(i)
				if beat < -0.31 or beat >= 0.21:
					continue
				var draw: float = _beat(beat, -0.31, -0.11, -0.08, 0.0)
				var drive: float = _beat(beat, -0.08, 0.01, 0.05, 0.21)
				if i == 2:
					_gesture = &"double_drop"
					_pair(20 * (draw - drive), -9 * draw, 14 * draw)
					_lean.x += (5.0 * draw - 8.0 * drive) * _detail
					_look.x -= 5.0 * draw * _detail
				else:
					_gesture = &"left_hook" if i == 0 else &"right_hook"
					var side: float = 1.0 if i == 0 else -1.0
					_left_goal += Vector3(13 * side, -12, -8) * (draw - drive)
					_right_goal += Vector3(-13 * side, 12, 8) * (draw - drive)
					_lean.z -= 4.5 * side * (draw - drive) * _detail
					_look.z += 4.0 * side * (draw - drive) * _detail
		&"recover":
			_gesture = &"catch_weight"
			_pair(-14 * (1.0 - _phase), 4, 6)


func _bearing() -> float:
	if not is_instance_valid(_actor.target):
		return 0.0
	var toward: Vector3 = _actor.global_position.direction_to(_actor.target.global_position)
	return -_actor.global_basis.x.dot(toward)


func _track() -> void:
	var side: float = clampf(_actor.velocity.dot(_actor.global_basis.x) / 3.0, -1.0, 1.0)
	var bearing: float = _bearing()
	_look.y += 17.0 * bearing * _detail
	if profile == Body.HUNTER or profile == Body.SPITTER:
		# The paired membranes lean together while finding the vibration.
		# Clear this offset as soon as a real attack warning takes over.
		_crest_bias = (0.12 * bearing + 0.08 * side) * _detail
	if _pose == &"watch":
		_gesture = &"listen" if _actor.state == &"idle" else &"track"
		var pulse: float = sin(TAU * _phase)
		_pair(5.0 * pulse, 3.0, 4.0 * pulse)
		_left_goal.x += 9.0 * bearing
		_right_goal.x -= 9.0 * bearing
		return
	# Use the current clip as a gait clock, including reverse and strafe.
	var clip: AnimationPlayer = _actor._anim
	var stride: float = 0.0
	if clip != null and clip.is_playing():
		var length: float = maxf(0.01, clip.current_animation_length)
		stride = sin(TAU * clip.current_animation_position / length)
	match profile:
		Body.HUNTER:
			_gesture = &"bank" if absf(side) > 0.35 else &"stalk"
			_left_goal = Vector3(14 + 10 * stride, -9 * side, -8)
			_spread.z += 4.5 * stride * _detail
		Body.SPITTER:
			_gesture = &"backstep" if _pose == &"withdraw" else &"skitter"
			_pair(16 if _pose == &"withdraw" else -9, 4.0, 7.0)
			_left_goal.x += 9.0 * stride + 11.0 * bearing
			_right_goal.x -= 9.0 * stride + 11.0 * bearing
		Body.BLOATER:
			_gesture = &"waddle"
			_left_goal = Vector3(-11 * stride, 6, -8)
			_right_goal = Vector3(11 * stride, -6, 8)
			_lean.z += 3.8 * stride * _detail
			_look.z -= 4.5 * stride * _detail
		Body.ELITE:
			_gesture = &"circle" if absf(side) > 0.3 else &"advance"
			_left_goal = Vector3(9 + 11 * side, -9, -3 * stride)
			_right_goal = Vector3(9 - 11 * side, 9, -3 * stride)
			_lean.y += 3.5 * stride * _detail
			_look.y -= 3.5 * stride * _detail


func _wilt(t: float) -> void:
	var sink: float = smoothstep(0.04, 0.35, t)
	match profile:
		Body.HUNTER:
			_gesture = &"droop"
			_left_goal = Vector3(-19, 7, 6) * sink
			_look.z += 8.0 * sink * _detail
		Body.SPITTER:
			_gesture = &"close_fans"
			_pair(19 * sink, -14, -7)
		Body.BLOATER:
			_gesture = &"cradle"
			_pair(17 * sink, 12, -9)
			_lean.x += 4.0 * sink * _detail
		Body.ELITE:
			_gesture = &"drop_guard"
			_left_goal = Vector3(-15, -6, 0) * sink
			_right_goal = Vector3(7, 4, 8)
			_lean.z -= 5.0 * sink * _detail


func _locomotion(t: float) -> void:
	var moving: bool = _actor.velocity.length_squared() > 0.16
	var breath: float = sin(3.1 * t + _phase_offset)
	if _actor.state == &"idle" or not moving:
		_pose = &"watch"
		_phase = fposmod(t * 0.38 + _phase_offset, 1.0)
		var glance: float = smoothstep(0.08, 0.28, _phase) - smoothstep(0.5, 0.73, _phase)
		_look = Vector3(2.0 * breath, (glance - 0.45) * 21.0, -4.0 * glance)
		_lean = Vector3(2.5 * breath, 0.0, 0.0)
		_spread = Vector3(3.0 * breath, -6.0 * glance, 4.0 * breath)
		return
	_phase = smoothstep(0.0, 0.23, t)
	_pose = &"gather" if t < 0.23 else &"pursue"
	var gather: float = sin(PI * _phase)
	var side: float = clampf(_actor.velocity.dot(_actor.global_basis.x) / 4.0, -1.0, 1.0)
	_lean = Vector3(-4.0 - 5.0 * gather, 0.0, -5.0 * side)
	_look = Vector3(4.0 + 2.0 * gather, 5.0 * side, 0.0)
	match profile:
		Body.HUNTER:
			_spread = Vector3(-5.0, -7.0, 8.0 + 6.0 * gather)
		Body.SPITTER:
			if _actor.velocity.dot(_actor.global_basis.z) > 0.2:
				_pose = &"withdraw"
				_spread = Vector3(-9.0, 6.0, 13.0)
			else:
				_spread = Vector3(4.0, -7.0, -5.0)
		Body.BLOATER:
			_lean.z += 4.0 * sin(8.2 * t + _phase_offset)
			_spread = Vector3(0.0, -4.0, 6.0)
		Body.ELITE:
			_lean.y = -5.0 * side
			_spread = Vector3(0.0, 4.0, 3.0 + gather * 6.0)


func _windup(t: float) -> void:
	var span: float = _actor.windup_time if _actor.windup_time > 0.0 else _actor.data.attack_windup
	_phase = clampf(t / maxf(span, 0.01), 0.0, 1.0)
	var lift: float = smoothstep(0.0, 0.74, _phase)
	match profile:
		Body.HUNTER:
			_pose = &"coil"
			_look = Vector3(-8.0, 13.0, 0.0) * lift
			_spread = Vector3(0.0, 11.0, 16.0) * lift
		Body.SPITTER:
			_pose = &"draw_spit"
			_spread = Vector3(11.0, -15.0, 22.0) * lift
		Body.BLOATER:
			_pose = &"inflate"
			_lean.x = 7.0 * lift
			_look.x = 9.0 * lift
			_spread = Vector3(-3.0, -7.0, 19.0) * lift
		Body.ELITE:
			_pose = &"brace" if _actor.state == &"charge_windup" else &"load_sweep"
			(
					_lean
			) = (
					Vector3(-9.0, 0.0, 0.0) * lift if _pose == &"brace"
					else Vector3(3.0, -7.0, -3.0) * lift
			)
			_spread = Vector3(1.0, -5.0, 6.0) * lift
			if _phase >= 1.0 and _actor.telegraph_kind() == &"":
				_pose = &"release"
				_lean = Vector3(-4.0, 4.0, 0.0)
				_spread = Vector3.ZERO


func _release(t: float) -> void:
	if _actor.state == &"combo":
		var elite: XenoBrute = _actor as XenoBrute
		_pose = &"combo"
		_phase = clampf(t / maxf(0.01, elite.combo_length), 0.0, 1.0)
		var beat: float = elite.combo_hit_time(mini(2, elite.combo_index))
		var pull: float = smoothstep(beat - 0.27, beat - 0.09, t) - smoothstep(beat - 0.08, beat, t)
		_lean.y = pull * (-7.0 if elite.combo_index != 1 else 7.0)
		_look.y = -_lean.y
	elif _actor.state in [&"charge", &"lunge"]:
		_pose = &"rush"
		_phase = smoothstep(0.0, 0.18, t)
		_lean = Vector3(-8.0, 0.0, 0.0)
		_look.x = 5.0
	elif _actor.state == &"recover":
		_pose = &"recover"
		_phase = smoothstep(0.0, 0.45, t)
		_lean.x = -5.0 * (1.0 - _phase)
	elif profile == Body.HUNTER:
		var hunter: XenoEnemy = _actor as XenoEnemy
		# The state changes on the final windup tick. StrikePose still
		# shows the coil until the next tick writes the first strike sample.
		if hunter.strike_phase == &"windup":
			_windup(_actor.windup_time)
			return
		_pose = &"recover" if hunter.strike_phase == &"recover" else &"strike"
		_phase = hunter.strike_progress
		_look.y = -12.0 * (_phase if _pose == &"strike" else 1.0 - _phase)
	else:
		_phase = clampf(t / maxf(0.01, _actor.data.attack_recover), 0.0, 1.0)
		_pose = &"release" if _phase < 0.4 else &"recover"
		_spread = Vector3(-10.0, 9.0, -10.0) * (1.0 - smoothstep(0.2, 1.0, _phase))
