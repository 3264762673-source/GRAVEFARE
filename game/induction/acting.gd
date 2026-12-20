extends SkeletonModifier3D
## Shot-time acting on the HD marine. The clip owns travel and foot contacts.
## Sample from scratch on seeks, pauses, skips and restarts.

enum Order { MOVE, FIRE, BLADE, RELOAD, LEVER, BRIDGE, CROSS, RELAY, HOLD, BELL, CLEAR, EXIT, END }

const Score = preload("res://game/seven/performance/role_score.gd")
const Passenger = preload("res://game/greyline/through/passenger_score.gd")
const Reach = preload("res://game/greyline/through/passenger_reach.gd")
const Gestures = preload("res://game/seven/performance/gestures.gd")
const Limbs = preload("res://game/seven/performance/limb_pose.gd")
const ACTIONS: Dictionary[StringName, int] = {
	&"order_1": Order.FIRE, &"order_2": Order.BLADE, &"order_3": Order.RELOAD,
	&"order_4": Order.LEVER, &"order_6": Order.CROSS, &"order_8": Order.HOLD,
	&"order_10": Order.CLEAR, &"order_11": Order.EXIT,
}
const IN_MOTION: Dictionary[StringName, int] = {
	&"call": Order.MOVE, &"asking": Order.BRIDGE, &"arrival": Order.RELAY,
	&"listen": Order.BELL, &"terminus": Order.END, &"asks": Order.MOVE,
	&"returning": Order.MOVE,
}

# Cumulative metres every 100 ms. Derived from the weighted displacement of
# planted sole vertices, sampled at 30 Hz on the 1.2941176-scale HD rig.
const HEAVY: Array[float] = [
	0.0, 0.058, 0.127, 0.196, 0.266, 0.339, 0.411, 0.468, 0.503, 0.525,
	0.542, 0.560, 0.582, 0.601, 0.626, 0.670, 0.718, 0.767, 0.824, 0.881,
	0.942, 0.990, 1.032, 1.065, 1.092, 1.127, 1.172, 1.211, 1.259, 1.319,
	1.378, 1.437, 1.498, 1.556, 1.609, 1.653, 1.703, 1.743, 1.795, 1.840, 1.873,
]
const WALK: Array[float] = [
	0.0, 0.088, 0.196, 0.319, 0.423, 0.505, 0.581, 0.664, 0.765, 0.906,
	1.046, 1.159, 1.253, 1.345, 1.438, 1.545, 1.718, 1.875, 1.991, 2.086,
	2.177, 2.270, 2.383, 2.537, 2.675, 2.778, 2.866, 2.954, 3.040, 3.150,
	3.314, 3.458, 3.565, 3.671, 3.784, 3.895, 3.999, 4.136, 4.283, 4.394, 4.490,
]

# Actor-space rotations in degrees. The helmet leads, then the breastplate,
# then the heavier gauntlets. Positive X pitches the visor down on this rig.
var _gaze: Vector3
var _torso: Vector3
var _right: Vector3
var _left: Vector3
var _lift: Vector2
var _indices: Dictionary[StringName, int] = {}
var _limbs: Limbs = Limbs.new()
var _weight: Vector3
var _hand: Vector3
var _wrist: Vector3
var _contact: Vector3
var _roll: float
var _mark: Vector3


# A single seat performance. After the salute, follow Nat's count, nod
# on "Present", then let the eyes find the light before the chest turns.
# All offsets are absolute samples, including on resume and reverse seeks.
func sample_passenger(seconds: float, progress: float) -> void:
	sample_role(&"home", minf(5.2, seconds * 5.2 / 6.0), 5.2, progress)
	var listen := smoothstep(4.7, 6.95, seconds)
	var nod := _beat(seconds, 8.88, 9.24, 9.38, 9.92)
	var daylight := smoothstep(11.58, 13.73, seconds)
	var turn := smoothstep(12.03, 14.4, seconds)
	var rest := smoothstep(9.57, 11.37, seconds)
	_gaze += Vector3(9.0, 18.0, 2.0) * listen + Vector3(14.0, -1.0, 0.0) * nod
	_gaze += Vector3(-16.0, -30.0, -2.0) * daylight
	_torso += Vector3(-2.0, 7.0, 0.0) * listen + Vector3(3.0, 0.0, 0.0) * nod
	_torso += Vector3(-3.0, -9.0, 1.5) * turn
	_lift -= Vector2(2.6, 3.8) * rest


func travel_distance(clip: StringName, t: float, duration: float) -> float:
	var curve: Array[float] = HEAVY if clip == &"walk_heavy" else WALK
	# Preserve the authored actor mark at 52% of the shot.
	return _distance(curve, t * duration) - _distance(curve, 0.52 * duration)


func _distance(curve: Array[float], seconds: float) -> float:
	var u: float = clampf(seconds * 10.0, 0.0, float(curve.size() - 1))
	var i: int = mini(floori(u), curve.size() - 2)
	return cubic_interpolate(curve[i], curve[i + 1], curve[maxi(0, i - 1)],
			curve[mini(i + 2, curve.size() - 1)], u - float(i))


func _reset_pose() -> void:
	_lift = Vector2.ZERO
	_gaze = Vector3.ZERO
	_torso = Vector3.ZERO
	_right = Vector3.ZERO
	_left = Vector3.ZERO
	_weight = Vector3.ZERO
	_hand = Vector3.ZERO
	_wrist = Vector3.ZERO
	_contact = Vector3.ZERO
	_roll = 0.0
	_mark = Vector3.ZERO


## The camera cuts to an insert at 0.62 for MOVE, LEVER, BRIDGE, RELAY, BELL
## and EXIT. Complete the acting beat before that handoff.
func sample_order(order: int, t: float) -> void:
	_reset_pose()
	match order:
		Order.MOVE:
			# Lift the visor out of the hunch, pick out the gallery, then lead in.
			var scan: float = _beat(t, 0.04, 0.20, 0.33, 0.52)
			var turn: float = smoothstep(0.17, 0.43, t)
			_gaze = Vector3(-11, 21, -3) * scan + Vector3(-9, -8, 0) * turn
			_torso = Vector3(-4, 6, -2) * turn
			_left = Vector3(-9, 0, 4) * _beat(t, 0.24, 0.40, 0.43, 0.60)
		Order.FIRE:
			# Snap to the first noise, bring the trailing arm up, take the weight.
			var ready: float = _beat(t, 0.16, 0.36, 0.70, 0.89)
			var catch: float = _beat(t, 0.38, 0.43, 0.45, 0.56)
			_gaze = Vector3(-14, 22, 1) * _beat(t, 0.06, 0.19, 0.65, 0.84)
			_torso = Vector3(4, 9, -3) * ready + Vector3(-4, -2, 1) * catch
			_right = Vector3(-26, 5, -3) * ready + Vector3(-7, 0, 0) * catch
			_left = Vector3(4, -4, 3) * ready
		Order.BLADE:
			# Anticipate the imported swing, brace through contact, glance back.
			var load: float = _beat(t, 0.02, 0.16, 0.20, 0.32)
			var brake: float = _beat(t, 0.32, 0.40, 0.48, 0.67)
			_gaze = Vector3(-6, -14, 0) * load + Vector3(-6, 16, -4) * _beat(t, 0.54, 0.68, 0.76, 0.94)
			_torso = Vector3(-3, -6, 2) * load + Vector3(5, 4, -2) * brake
			_right = Vector3(10, -4, 0) * brake
			_left = Vector3(-13, 3, 5) * load
		Order.RELOAD:
			# Brief visual check at the right glove, then a short reseating jolt.
			var lift: float = _beat(t, 0.11, 0.33, 0.49, 0.68)
			var seat: float = _beat(t, 0.43, 0.48, 0.49, 0.57)
			_gaze = Vector3(21, -26, -4) * _beat(t, 0.07, 0.30, 0.43, 0.60)
			_torso = Vector3(5, -5, -3) * lift
			_right = Vector3(-42, 6, 4) * lift + Vector3(10, -2, 0) * seat
			_left = Vector3(4, 0, 5) * lift
		Order.LEVER:
			# Track the mechanism, lean in and dip the near shoulder into the cut.
			var lean: float = smoothstep(0.20, 0.51, t)
			_gaze = Vector3(16, -21, 2) * _beat(t, 0.06, 0.23, 0.41, 0.60)
			_torso = Vector3(8, -8, -4) * lean
			_right = Vector3(-21, -5, -2) * smoothstep(0.27, 0.54, t)
		Order.BRIDGE:
			# Recoil at the winch, coil, then drive the chest into the next step.
			var recoil: float = _beat(t, 0.07, 0.16, 0.20, 0.34)
			var drive: float = smoothstep(0.26, 0.50, t)
			_gaze = Vector3(-8, 16, -4) * recoil + Vector3(-17, -10, 1) * drive
			_torso = Vector3(-5, 6, 0) * recoil + Vector3(10, -7, -4) * drive
			_right = Vector3(-19, 2, -3) * drive
			_left = Vector3(14, -5, 2) * smoothstep(0.33, 0.54, t)
		Order.CROSS:
			# Check the footing, shift away from the edge and counterbalance.
			var sidestep: float = _beat(t, 0.19, 0.40, 0.48, 0.71)
			_gaze = Vector3(5, -18, 3) * _beat(t, 0.06, 0.23, 0.32, 0.53) + Vector3(-12, 7, 0) * smoothstep(0.53, 0.79, t)
			_torso = Vector3(3, -5, 8) * sidestep
			_left = Vector3(-10, 0, 11) * sidestep
			_right = Vector3(-8, 0, -6) * _beat(t, 0.35, 0.57, 0.63, 0.85)
		Order.RELAY:
			# Sight the dial and fold forward, head settling before the shoulder.
			var press: float = _beat(t, 0.24, 0.38, 0.42, 0.56)
			_gaze = Vector3(15, -12, 3) * _beat(t, 0.12, 0.30, 0.37, 0.53)
			_torso = Vector3(7, 5, 2) * press
			_left = Vector3(-23, 2, 4) * _beat(t, 0.19, 0.36, 0.42, 0.58)
		Order.HOLD:
			# Read the advancing silhouette, absorb two heavy footfalls.
			var brace: float = _beat(t, 0.19, 0.39, 0.71, 0.94)
			var step: float = _beat(t, 0.31, 0.36, 0.38, 0.50) + 0.65 * _beat(t, 0.58, 0.63, 0.65, 0.78)
			_gaze = Vector3(-23, 17, -2) * _beat(t, 0.05, 0.21, 0.68, 0.90)
			_torso = Vector3(7, 5, 4) * brace + Vector3(3, 0, -1) * step
			_left = Vector3(-15, 4, 4) * brace + Vector3(7, 0, 0) * step
			_right = Vector3(-10, 0, -5) * brace
		Order.BELL:
			# Follow the bell upwards, then flinch on its first stroke.
			var listen: float = _beat(t, 0.04, 0.25, 0.33, 0.51)
			var toll: float = _beat(t, 0.35, 0.41, 0.42, 0.58)
			_gaze = Vector3(-22, -10, 6) * listen + Vector3(10, 14, -6) * toll
			_torso = Vector3(-5, -6, 2) * listen + Vector3(5, 4, -3) * toll
			_left = Vector3(-12, 0, 6) * toll
		Order.CLEAR:
			# Keep the overhead silhouette compact and lead the recovery with the eyes.
			var apex: float = _beat(t, 0.12, 0.27, 0.41, 0.55)
			var rise: float = _beat(t, 0.62, 0.79, 0.88, 1.0)
			_gaze = Vector3(7, 15, 0) * apex + Vector3(-18, -8, 2) * rise
			_torso = Vector3(3, 3, 0) * apex + Vector3(-6, -4, 2) * rise
			_left = Vector3(7, 0, 3) * apex
		Order.EXIT:
			# Last shoulder check. Hands trail the torso as it turns to the exit.
			_gaze = Vector3(-4, -32, 4) * _beat(t, 0.05, 0.21, 0.29, 0.49)
			_torso = Vector3(4, -12, -3) * _beat(t, 0.12, 0.27, 0.34, 0.55)
			_right = Vector3(-13, -7, -4) * _beat(t, 0.18, 0.33, 0.39, 0.59)
		Order.END:
			# Acknowledge the squad. Let the shoulder plates drop after the nod.
			var nod: float = _beat(t, 0.23, 0.37, 0.40, 0.54)
			var exhale: float = _beat(t, 0.40, 0.64, 0.74, 0.93)
			_gaze = Vector3(16, -9, 0) * nod + Vector3(-6, 0, 0) * smoothstep(0.73, 0.90, t)
			_torso = Vector3(4, 0, 0) * nod - Vector3(4, 0, 0) * exhale
			_left = Vector3(5, 0, -5) * exhale
			_right = Vector3(6, 0, 5) * exhale


## The last 0.47 s of idle_look has planted feet and a quiet spine. The
## earlier patrol turn would compete with the eyelines of these reverse shots.
## Each take has its own clock so a scrub or cut cannot carry over a gesture.
func sample_radio(order: int, t: float) -> void:
	t = clampf(t, 0.0, 1.0)
	_reset_pose()
	match order:
		Order.MOVE:
			# A crackle at the collar interrupts the first breath. Pause to
			# listen, then lift the chin on the reply and find the gallery.
			var listen: float = _beat(t, 0.035, 0.18, 0.43, 0.62)
			var air: float = _beat(t, 0.105, 0.32, 0.45, 0.74)
			var reply: float = _beat(t, 0.55, 0.64, 0.66, 0.76)
			var turn: float = smoothstep(0.705, 0.92, t)
			_gaze = Vector3(-10, 5, 0) + Vector3(14, -16, -7) * listen
			_gaze += Vector3(5, -1, 1) * reply + Vector3(-5, 21, 2) * turn
			_torso = Vector3(-2, -5, -2) * air + Vector3(-3, 8, 1) * smoothstep(0.76, 0.99, t)
			_lift = Vector2(4.6, 1.6) * air
			_right = Vector3(-6, 1, -2) * _beat(t, 0.16, 0.38, 0.48, 0.78)
			_left = Vector3(-4, 0, 1) * smoothstep(0.815, 1.0, t)
		Order.BRIDGE:
			# The winch catches twice. The second jolt is smaller. Track the
			# rising deck while the braced arm gradually takes the slack.
			var shock: float = _beat(t, 0.06, 0.14, 0.15, 0.30)
			shock += 0.48 * _beat(t, 0.32, 0.395, 0.405, 0.49)
			var track: float = smoothstep(0.29, 0.85, t)
			var brace: float = _beat(t, 0.105, 0.28, 0.52, 0.93)
			_gaze = Vector3(1, 9, 0) + Vector3(-7, 9, -3) * shock + Vector3(-19, -23, 3) * track
			_torso = Vector3(4, 4, -2) * brace + Vector3(-3, -6, 0) * smoothstep(0.45, 0.97, t)
			_lift = Vector2(3.0, 4.0) * brace + Vector2(2.5, 1.0) * shock
			_right = Vector3(-10, 0, -2) * _beat(t, 0.15, 0.34, 0.49, 0.84)
			_left = Vector3(-6, 2, 2) * _beat(t, 0.22, 0.40, 0.60, 0.99)
		Order.RELAY:
			# Lean toward the receiver, hold the breath through the gap in
			# the signal, then release and pick up the illuminated dial.
			var incline: float = _beat(t, 0.025, 0.21, 0.61, 0.86)
			var hold: float = _beat(t, 0.10, 0.31, 0.65, 0.96)
			var resolve: float = smoothstep(0.68, 0.92, t)
			_gaze = Vector3(-6, -7, 0) + Vector3(-4, 19, 8) * incline
			_gaze += Vector3(6, 6, 1) * resolve
			_torso = Vector3(5, 7, 3) * hold
			_lift = Vector2(1.7, 4.8) * hold
			_left = Vector3(-7, 2, 2) * _beat(t, 0.17, 0.39, 0.60, 0.94)
			_right = Vector3(-6, 2, -1) * smoothstep(0.76, 0.98, t)
		Order.BELL:
			# Look back over the shoulder. The chest follows the train's
			# motion after the visor and continues as the neck unwinds.
			var glance: float = _beat(t, 0.04, 0.31, 0.47, 0.87)
			var follow: float = smoothstep(0.135, 0.555, t) - 0.46 * smoothstep(0.72, 1.0, t)
			_gaze = Vector3(-17, 12, 0) + Vector3(11, -44, -5) * glance
			_gaze += Vector3(7, -9, 0) * smoothstep(0.37, 0.76, t)
			_torso = Vector3(-2, -22, -3) * follow
			_lift = Vector2(3.8, 1.2) * _beat(t, 0.20, 0.51, 0.56, 0.96)
			_right = Vector3(-8, 6, -2) * _beat(t, 0.22, 0.53, 0.57, 0.95)
			_left = Vector3(4, 4, 1) * _beat(t, 0.28, 0.57, 0.65, 1.0)
		Order.END:
			# Recognize the driver's voice, find the north door and nod.
			# Let the weight drop one shoulder at a time after the reply.
			var listen: float = _beat(t, 0.02, 0.14, 0.285, 0.46)
			var look: float = smoothstep(0.325, 0.50, t)
			var nod: float = _beat(t, 0.54, 0.645, 0.667, 0.805)
			var release: float = smoothstep(0.66, 0.985, t)
			_gaze = Vector3(-9, 5, 0) + Vector3(9, -15, -5) * listen
			_gaze += Vector3(-7, 18, 2) * look + Vector3(17, -2, 0) * nod
			_torso = Vector3(-3, 9, 1) * smoothstep(0.37, 0.56, t)
			_torso += Vector3(3, 0, 0) * _beat(t, 0.59, 0.69, 0.71, 0.875)
			_lift.x = 3.5 * _beat(t, 0.07, 0.27, 0.64, 0.85) - 2.0 * release
			_lift.y = 2.6 * _beat(t, 0.13, 0.34, 0.71, 0.96) - 1.5 * release
			_right = Vector3(-5, 1, -1) * (1.0 - release)
			_left = Vector3(-4, -1, 1) * (1.0 - smoothstep(0.73, 1.0, t))


## Reconstruct the base action and the matching take together. This can be
## sampled standalone or after sample_order / sample_radio without stacking.
func sample_role(key: StringName, local_s: float, duration_s: float, progress_in_order: float) -> void:
	var through: bool = Passenger.LOOK.has(key)
	if (not through and not Score.LOOK.has(key)) or duration_s <= 0.0:
		_reset_pose()
		return
	var ratio: float = clampf(local_s / duration_s, 0.0, 1.0)
	var track: Array = Passenger.LOOK[key] if through else Score.LOOK[key]
	var end: Vector4 = track.back()
	var seconds: float = end.x * ratio
	var planted: bool = not ACTIONS.has(key) and not IN_MOTION.has(key)
	if ACTIONS.has(key):
		sample_order(ACTIONS[key], ratio)
	elif IN_MOTION.has(key):
		sample_order(IN_MOTION[key], ratio)
		# Retain the impact or the travelling step, leave the eyeline to the take.
		_gaze *= 0.45
		_torso *= 0.5
	else:
		_reset_pose()
	var armour: Array = Passenger.CHEST[key] if through else Score.CHEST[key]
	var chest: Vector3 = Score.sample(armour, seconds)
	var lag: Vector3 = Score.sample(armour, seconds - 0.16)
	var cycles: float = 0.63 if ACTIONS.has(key) else 3.0
	var phase: float = clampf(progress_in_order, 0.0, 1.0) * TAU * cycles
	var breath: float = sin(phase)
	_gaze += Score.sample(track, seconds)
	_gaze.x += 0.55 * sin(phase - 0.38)
	_torso += chest + Vector3(-0.85 * breath, 0.0, 0.27 * sin(phase - 0.72))
	_lift += Vector2(1.64 * breath, 1.42 * sin(phase - 0.3))
	# The armoured shoulders resist the beginning of a turn and catch up
	# when the spine stops. Avoid changing the long prop's orientation.
	_left += (lag - chest) * 0.78
	_right += (lag - chest) * 0.52
	if Gestures.RIGHT.has(key):
		_right += Score.sample(Gestures.RIGHT[key], seconds)
	if planted:
		_sample_planted(key, seconds, chest, lag, breath)
		if through:
			_perform_crossing(key, seconds)
	elif key == &"listen":
		_left += Vector3(-58, 9, 16) * _beat(seconds, 1.32, 1.91, 2.14, 3.27)


func _sample_planted(key: StringName, seconds: float, chest: Vector3, lag: Vector3, breath: float) -> void:
	# Move into the leading leg on a bow and settle slightly after the
	# breastplate. The leg solve below preserves both sole transforms.
	var settle: float = 0.74 + 0.26 * maxf(lag.x, 0.0) - 0.36 * breath
	_weight = Vector3(-0.34 * lag.z + 0.08 * chest.y, -settle, 0.19 * lag.x)
	var through: bool = Reach.HAND.has(key)
	if not through and not Gestures.HAND.has(key):
		return
	var path: Array = Reach.HAND[key] if through else Gestures.HAND[key]
	_hand = Score.sample(path, seconds)
	_mark = Reach.MARK[key] if through else Gestures.MARK.get(key, Vector3.ZERO)
	var follow: Vector3 = Score.sample(path, seconds - 0.09)
	_wrist = Vector3(-3, -17, -4) * follow.x + Vector3(-4, -14, -7) * follow.y
	_wrist += Vector3(7, -7, -15) * follow.z
	if through or Gestures.TURN.has(key):
		var turn: Vector3 = Score.sample(Reach.TURN[key] if through else Gestures.TURN[key], seconds)
		_roll = deg_to_rad(turn.x)
		_wrist += Vector3(turn.y, turn.z, 0)
	_lift.y += 4.2 * _hand.x + 1.7 * _hand.y + 3.3 * _hand.z
	_lift.x -= 0.85 * follow.x + 0.64 * follow.z
	_right += Vector3(5, -2, -4) * follow.z + Vector3(-4, 1, 2) * follow.y


## The receiver hand has its own targets. The opposite shoulder takes
## the weight of the freight and reacts to each distinct knock.
func _perform_crossing(key: StringName, seconds: float) -> void:
	if Reach.CONTACT.has(key):
		_contact = Score.sample(Reach.CONTACT[key], seconds)
	match key:
		&"mail", &"brass":
			# Root motion and the current sole positions belong to the walk.
			_weight = Vector3.ZERO
			_right += Vector3(14, -4, -6) * _hand.z
		&"hitch":
			_right += Vector3(-26, 7, 4) * _beat(seconds, 2.55, 2.74, 2.89, 3.92)
		&"locked", &"weight", &"drawer", &"hear", &"boarding":
			_right += Vector3(12, 4, -14) * _hand.z
			_lift.x -= 2.4 * _hand.z
		&"code", &"latch":
			var hold: float = smoothstep(0.38, 2.13, seconds) if key == &"code" else 1.0 - smoothstep(2.95, 3.93, seconds)
			_right += Vector3(-55, 11, -7) * hold
			_lift.x += 6.0 * hold
		&"fortyeight":
			_right += Vector3(-12, -3, 2) * _beat(seconds, 1.38, 2.12, 2.36, 3.64)
	if key in [&"answerme", &"code"]:
		var at: float = seconds + (0.04 if key == &"answerme" else 0.0)
		var knock: float = _beat(at, 2.58, 2.66, 2.68, 2.77) + _beat(at, 2.82, 2.90, 2.92, 3.01)
		knock += 1.35 * _beat(at, 3.09, 3.2, 3.26, 3.50)
		_lift.y += 1.6 * knock
		_right += Vector3(4.4, 1.2, 0.5) * knock
		_torso += Vector3(-1.1, -0.84, 0.0) * knock
		_wrist += Vector3(2, 4, -2) * knock


func _beat(t: float, start: float, peak: float, hold: float, end: float) -> float:
	return smoothstep(start, peak, t) - smoothstep(hold, end, t)


func _process_modification_with_delta(_delta: float) -> void:
	var skeleton: Skeleton3D = get_skeleton()
	if skeleton == null or not skeleton.is_visible_in_tree():
		return
	if not _weight.is_zero_approx():
		_limbs.bind(skeleton)
		_limbs.shift(skeleton, _weight)
	_add(skeleton, &"Spine02", _torso * 0.42)
	_add(skeleton, &"Spine01", _torso * 0.34)
	_add(skeleton, &"Spine", _torso * 0.24)
	_add(skeleton, &"neck", _gaze * 0.34)
	_add(skeleton, &"Head", _gaze * 0.66)
	# Roll the clavicles in opposite directions, counter-rotating each arm
	# so that a breath lifts the hands without swinging their long props.
	if not _lift.is_zero_approx():
		_add(skeleton, &"RightShoulder", Vector3.FORWARD * _lift.x)
		_add(skeleton, &"RightArm", Vector3.BACK * _lift.x)
		_add(skeleton, &"LeftShoulder", Vector3.BACK * _lift.y)
		_add(skeleton, &"LeftArm", Vector3.FORWARD * _lift.y)
	_add(skeleton, &"RightShoulder", _right * 0.12)
	_add(skeleton, &"RightArm", _right * 0.35)
	_add(skeleton, &"RightForeArm", _right * 0.53)
	_add(skeleton, &"LeftShoulder", _left * 0.12)
	_add(skeleton, &"LeftArm", _left * 0.35)
	_add(skeleton, &"LeftForeArm", _left * 0.53)
	if not _hand.is_zero_approx() or not _wrist.is_zero_approx():
		_limbs.bind(skeleton)
		_limbs.reach(skeleton, _hand, _mark, _roll)
		_add(skeleton, &"LeftHand", _wrist)
	_limbs.seat_glove(skeleton, _contact)


func _add(skeleton: Skeleton3D, joint: StringName, angles: Vector3) -> void:
	if angles.is_zero_approx():
		return
	if not _indices.has(joint):
		_indices[joint] = skeleton.find_bone(joint)
	var bone: int = _indices[joint]
	if bone < 0:
		return
	# The imported arm axes differ left-to-right and turn during a swing.
	# Express the desired actor-space delta in the current joint's frame.
	var frame: Quaternion = skeleton.get_bone_global_pose(bone).basis.get_rotation_quaternion()
	var offset: Quaternion = Quaternion.from_euler(angles * (PI / 180.0))
	var local: Quaternion = frame.inverse() * offset * frame
	skeleton.set_bone_pose_rotation(bone, (skeleton.get_bone_pose_rotation(bone) * local).normalized())
