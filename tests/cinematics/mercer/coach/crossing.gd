extends Node3D
## Sample from original bind every time. The four original articulated
## chains share an absolute sole schedule and the rifle's shoulder seam.
const Limbs = preload("res://game/seven/performance/limb_pose.gd")
const DECK := -0.896
const ARRIVE := Vector3(0.003, DECK, -0.72)
const YAW := 2.986 - TAU
const CADENCE := 0.514
const SPACING := 0.391

const OUT := -1.316
const YARD := -0.77966865

const STOPS := 6.0
var hands: Array = []
var pins: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var lifts: Array[float] = [0.0, 0.0]
var head_yaw: float
var body_yaw: float
var pitch: float
var phase: float
var stride: float
var global_s: float
var nod: float
var raise: float
var head_id: int
var hips: int
var upper: int
var shoulder: int
var head_anchor: Transform3D
@onready var rig: Skeleton3D = $Ward/Model/Armature/Skeleton3D
@onready var ward: Node3D = $Ward
@onready var gun: Node3D = $SevenGun


func _ready() -> void:
	var player: AnimationPlayer = $Ward/AnimationPlayer
	player.stop()
	player.active = false
	rig.reset_bone_poses()
	$SevenGun/RifleHands.fit(rig)
	hands = [
		rig,
		Limbs.Chain.new(rig, &"RightHand"),
		Limbs.Chain.new(rig, &"LeftHand"),
		Limbs.Chain.new(rig, &"RightFoot"),
		Limbs.Chain.new(rig, &"LeftFoot"),
	]
	head_id = rig.find_bone(&"Head")
	hips = rig.find_bone(&"Hips")
	upper = rig.find_bone(&"Spine01")
	shoulder = rig.find_bone(&"LeftShoulder")


func _point(step: float) -> Vector3:
	var eased := maxf(0.0, step - 5.4)
	var x := minf(STOPS, step - minf(0.6, 0.5 * eased * eased / 1.2))
	return ARRIVE + Vector3(SPACING * (x - STOPS), 0.0, -0.168 * (1.0 - smoothstep(1.4, 5.9, step)))


func _yaw(step: float) -> float:
	return lerpf(-PI * 0.5, YAW, smoothstep(3.3, 6.5, step))


func _sole(at: float, side: int) -> Vector3:
	var lateral := 0.171 if side == 0 else -0.171
	return (
			_point(at)
			+ Basis(Vector3.UP, _yaw(at)) * Vector3(lateral, 0.2426 if side == 0 else 0.2374, 0.0)
	)


func _foot(
		side: int,
		start: Vector3,
		target: Vector3,
		yaw: float,
		amount: float,
		height: float
) -> void:
	var value := smoothstep(0.0, 1.0, amount)
	var lift := sin(amount * PI)
	var point := start.lerp(target, value) + Vector3.UP * height * lift
	pins[side] = point
	lifts[side] = lift
	var leg: RefCounted = hands[side + 3]
	var axis := Basis(Vector3.UP, yaw)
	var dir := axis * Vector3(0.09 if side == 0 else -0.09, 0.0, -1.0)
	var pole: Vector3 = (rig.global_basis.inverse() * dir).normalized() * 100.0
	leg.solve(rig, rig.to_local(to_global(point)), pole, 1.0)
	var ankle: int = leg.end
	var foot := rig.get_bone_global_rest(ankle).basis.orthonormalized()
	var parent := rig.get_bone_global_pose(leg.hinge).basis.orthonormalized()
	var incline := Basis(Vector3.RIGHT, -0.22 * lift * (1.0 - amount))
	foot = Basis(Vector3.UP, yaw - body_yaw) * incline * foot
	rig.set_bone_pose_rotation(ankle, (parent.inverse() * foot).get_rotation_quaternion())
	rig.reset_bone_pose(rig.find_bone(&"RightToeBase" if side == 0 else &"LeftToeBase"))


func _walk(t: float) -> void:
	stride = t / CADENCE
	var motion := 1.0 - smoothstep(5.0, 6.62, stride)
	phase = (stride - 0.16) * PI
	body_yaw = _yaw(stride)
	var notice := smoothstep(0.5, 1.85, t)
	var turn := smoothstep(0.56, 1.96, t)
	head_yaw = lerpf(-1.755, -3.321, turn)
	head_yaw -= 0.266 * sin(PI * smoothstep(1.61, 3.39, t))
	head_yaw = lerpf(head_yaw, YAW, smoothstep(2.72, 3.4, t))
	pitch = -0.211 + 0.351 * notice - 0.14 * smoothstep(2.41, 3.51, t)
	ward.rotation.y = body_yaw
	ward.position = _point(stride)
	var weight := Vector3(0.034 * cos(phase), -0.043 - 0.028 * cos(phase * 2.0), 0.0) * motion
	weight.y += 0.003 * sin(2.85 * (t - 3.7))
	_hips(weight)
	for side: int in 2:
		var span := fposmod(stride - side, 2.0)
		var plant := stride - span
		var progress := clampf((span - 1.07) / 0.93, 0.0, 1.0)
		var first := minf(plant + 0.51, STOPS + 0.6)
		var last := minf(plant + 2.51, STOPS + 0.6)
		if plant >= 4.0:
			last = STOPS + 0.6
		if plant >= 6.0:
			first = STOPS + 0.6
			progress = 0.0
		if plant >= 7.0:
			last = STOPS + 0.6
		_foot(
				side,
				_sole(first, side),
				_sole(last, side),
				lerpf(_yaw(first), _yaw(last), smoothstep(0.0, 1.0, progress)),
				progress,
				0.115
		)
	var brace := 1.0 - smoothstep(2.02, 3.28, t)
	var twist: float = -0.62 * brace - 0.041 * cos(phase + 0.2) * motion
	_torso(twist)
	_carry(
			body_yaw + twist + 1.24 + 0.252 * smoothstep(0.71, 3.18, t),
			-0.288 - 0.218 * smoothstep(0.65, 2.81, t)
	)


func _hips(weight: Vector3) -> void:
	var delta := rig.global_basis.inverse() * (ward.global_basis * weight)
	rig.set_bone_pose_position(hips, rig.get_bone_pose_position(hips) + delta)


func _torso(twist: float) -> void:
	var chest := rig.get_bone_global_pose(upper)
	chest.basis = Basis(Vector3.UP, twist) * chest.basis
	rig.set_bone_global_pose(upper, chest)
	var neck := rig.get_bone_global_pose(head_id)
	(
			neck.basis
	) = (
			Basis(Vector3.UP, head_yaw - body_yaw)
			* Basis(Vector3.RIGHT, -pitch)
			* rig.get_bone_global_rest(head_id).basis
	)
	rig.set_bone_global_pose(head_id, neck)
	head_anchor = rig.global_transform * rig.get_bone_global_pose(head_id)
	var arm := rig.get_bone_pose_rotation(shoulder)
	rig.set_bone_pose_rotation(shoulder, arm * Quaternion(Vector3.UP, -0.482))


func _carry(yaw: float, angle: float) -> void:
	var axis := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, angle)
	var point := ward.global_position + Vector3.UP * 1.61 - axis.z * 25.0
	$SevenGun/RifleHands.aim(gun, rig, hands, point, 0.0)
	$SevenGun/RifleHands.perform(0.0, 10.0, true)
	$Ward/Model/Armature/Skeleton3D/Plate/Pennant.run(global_s, phase)


func _anchor(at: Vector3, yaw: float, side: int) -> Vector3:
	var offset := Vector3(0.171 if side == 0 else -0.171, 0.2426 if side == 0 else 0.2374, 0.0)
	return at + Basis(Vector3.UP, yaw) * offset


func _pivot(t: float) -> void:
	var look := smoothstep(0.47, 2.68, t)
	var turn := smoothstep(0.94, 3.46, t)
	var release := smoothstep(0.18, 1.24, t)
	var settle := smoothstep(2.23, 3.69, t)
	var keep := 1.0 - release
	var weight := Vector3(0.0, -0.018, -0.031) * keep
	weight.y += 0.003 * sin((global_s - 3.7) * 2.85)
	weight.x += 0.034 * sin(TAU * (turn - 0.03)) * sin(PI * turn)
	weight.y -= 0.041 * sin(PI * turn) + 0.012 * sin(3.0 * PI * turn)
	body_yaw = lerpf(YAW, OUT, turn)
	head_yaw = lerpf(YAW, -1.15, look) + 0.16 * settle
	pitch = -0.164 + 0.186 * release - 0.088 * settle
	phase = 7.16 * PI + 0.21 * (global_s - 3.7) + turn * PI * 2.0
	ward.rotation.y = body_yaw
	ward.position = ARRIVE + Vector3.RIGHT * 0.006 * sin(4.1 * 1.87) * keep
	_hips(weight)
	for side: int in 2:
		var a := YAW
		var b := OUT
		var rise := 1.516
		var plant := 2.613
		if side == 0:
			if t < 2.02:
				b = -2.194
				rise = 1.011
				plant = 1.673
			else:
				a = -2.194
				rise = 2.424
				plant = 3.193
		var progress := clampf((t - rise) / (plant - rise), 0.0, 1.0)
		_foot(
				side,
				_anchor(ARRIVE, a, side),
				_anchor(ARRIVE, b, side),
				lerpf(a, b, smoothstep(0.0, 1.0, progress)),
				progress,
				0.086
		)
	var twist: float = -0.445 * turn + 0.214 * sin(PI * turn)
	_torso(twist)
	_carry(body_yaw + twist + 1.492, -0.506 + 0.091 * turn)


func _depart(t: float) -> void:
	nod = sin(PI * smoothstep(0.122, 0.656, t))
	raise = smoothstep(0.586, 1.118, t)
	var take := smoothstep(0.954, 2.88, t)
	var glance := smoothstep(0.99, 1.54, t) * (1.0 - smoothstep(1.692, 2.50, t))
	var leave := smoothstep(1.96, 3.24, t)
	var trail := smoothstep(1.113, 2.99, t)
	var axis := Basis(Vector3.UP, YARD)
	var final := ARRIVE - axis.z * 1.505
	ward.position = ARRIVE.lerp(final, take)
	body_yaw = lerpf(OUT, YARD, leave)
	ward.rotation.y = body_yaw
	phase = 7.16 * PI + 0.21 * (global_s - 3.7) + PI * 2.0 + 2.0 * PI * trail
	var target := Vector3(0.29, 0.46, 0.39) - ward.position
	var reverse := atan2(-target.x, -target.z)
	if reverse > 0.0:
		reverse -= TAU
	head_yaw = lerpf(lerpf(-0.99, OUT - 0.6, smoothstep(0.0, 0.338, t)), YARD, leave)
	head_yaw = lerpf(head_yaw, maxf(reverse, body_yaw - 1.864), glance)
	pitch = -0.066 - 0.153 * nod - 0.171 * glance + 0.038 * leave
	var weight := Vector3(0.0, 0.003 * sin((global_s - 3.7) * 2.85), 0.0)
	weight.x += 0.048 * sin(PI * 3.0 * take) * sin(PI * take)
	weight.y -= 0.051 * sin(PI * take) + 0.017 * sin(5.0 * PI * take)
	_hips(weight)
	for side: int in 2:
		var first := ARRIVE
		var last := ARRIVE.lerp(final, 0.943)
		var a := OUT
		var b := YARD
		var start := 1.481
		var end := 2.287
		if side == 0:
			if t < 1.84:
				last = first.lerp(final, 0.428)
				b = -1.11
				start = 0.977
				end = 1.645
			else:
				first = ARRIVE.lerp(final, 0.428)
				last = final
				a = -1.11
				start = 2.045
				end = 2.826
		var progress := clampf((t - start) / (end - start), 0.0, 1.0)
		_foot(
				side,
				_anchor(first, a, side),
				_anchor(last, b, side),
				lerpf(a, b, smoothstep(0.0, 1.0, progress)),
				progress,
				0.121
		)
	var twist: float = -0.445 - 0.204 * raise - 0.083 * glance - 0.039 * sin(take * TAU)
	_torso(twist)
	_carry(
			body_yaw + twist + 1.492 - 0.295 * raise,
			-0.415 + 0.289 * raise - 0.032 * sin(take * TAU)
	)


func sample(shot: String, t: float, seconds: float) -> void:
	rig.reset_bone_poses()
	global_s = seconds
	nod = 0.0
	raise = 0.0
	if shot == "F08":
		_walk(t)
	else:
		if shot == "F10":
			_pivot(t)
		else:
			_depart(t)
