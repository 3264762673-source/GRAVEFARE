extends Node3D
## P15. All tracks use the uninterrupted Orders clock. The root is the top
## of the breaker cover in metres. Only the original finger bind uses cm.

const FIRST := 53.680
const SECOND := 54.690
const RELEASE := 53.739
const BEARING := 55.377
const FREE := 56.335
const DEG := PI / 180.0
const DIGITS: Array[Vector3] = [
	Vector3(43, 58, 47),
	Vector3(40, 75, 54),
	Vector3(44, 74, 52),
	Vector3(47, 72, 52),
]
const RELAX: Array[Vector3] = [
	Vector3(-20, -21, -9),
	Vector3(-13, -12, -4),
	Vector3(-10, -8, -2),
	Vector3(-7, -5, -1),
]
const FAN: Array[float] = [-5.0, -1.0, 2.0, 4.0]
const VELOCITY: Array[Vector3] = [
	Vector3(0.59, 0.72, 0.24),
	Vector3(-0.26, 0.67, 0.35),
	Vector3(0.61, 0.66, -0.18),
	Vector3(0.16, 0.93, 0.38),
	Vector3(0.48, 0.44, 0.38),
	Vector3(-0.4, 0.5, -0.26),
]
# Vertex on the curved steel lip at Index3. Both points have weight 1.
# The review probe separately skins every vertex, including seam blends.
const PAD_VERTEX := 1432
const BRACE_VERTEX := 656

@export var glove_clay: Material
@export var arm_clay: Material
@export var plate_clay: Material
@export var rim_clay: Material
@export var finger_film: Material
@export var contact_shadows: bool = true
@export var water_drops: bool = true
@export_range(0, 0.7, 0.01) var reaction_degrees: float = 0.37
@onready var _palm: Skeleton3D = $Wrist/Palm
@onready var _glove: MeshInstance3D = $Wrist/Palm/Glove
@onready var _wrist: Node3D = $Wrist
@onready var _sleeve: MeshInstance3D = $Wrist/Sleeve
@onready var _cuff: MeshInstance3D = $Wrist/Cuff
@onready var _first: Marker3D = $First
@onready var _second: Marker3D = $Second
@onready var _patch: MeshInstance3D = $Impact/Contact
@onready var _shade: MeshInstance3D = $Impact/Shade
@onready var _drops: MultiMesh = $Impact/Drops.multimesh

var _pad: Vector3
var _brace: Vector3
var _clock: float = -1.0
var _phase: String = "off"
var _impacts: bool = true
var _budget: int = 6
var _paint: Dictionary[MeshInstance3D, Material] = {}
var _arm_film: Material
var _points: PackedVector3Array
var _indices: PackedInt32Array
var _weights: PackedFloat32Array
var _brace_points: PackedVector3Array
var _cuff_points: PackedVector3Array
var _hardware: Array[AABB] = []
var _hardware_hit: bool
var _reach: Node3D
var _clay: bool


func _ready() -> void:
	_drops.instance_count = VELOCITY.size()
	_drops.visible_instance_count = 0
	_glove.layers = _sleeve.layers
	_glove.material_overlay = finger_film
	_arm_film = _sleeve.material_overlay
	var raw: PackedVector3Array = _glove.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	_pad = _glove.skin.get_bind_pose(3) * raw[PAD_VERTEX]
	var sleeve_points: PackedVector3Array = _sleeve.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	_brace = Basis(Vector3.RIGHT, 9.0 * DEG) * (_sleeve.transform * sleeve_points[BRACE_VERTEX])
	for piece: MeshInstance3D in find_children("*", "MeshInstance3D", true, false):
		if not $Impact.is_ancestor_of(piece):
			_paint[piece] = piece.material_override
	var director: EffectsDirector = EffectsDirector.find(self)
	if director:
		director.quality_changed.connect(_set_quality)
		_set_quality(director.quality_level, director.budget_scale)


func _set_quality(_level: StringName, budget: float) -> void:
	_budget = clampi(roundi(VELOCITY.size() * budget), 2, VELOCITY.size())
	if _wrist.visible and _clock >= 0 and not (_reach and _reach.visible):
		sample(_clock)


func review_mode(clay: bool, impacts: bool) -> void:
	_glove.material_overlay = null if clay else finger_film
	_sleeve.material_overlay = null if clay else _arm_film
	for piece: MeshInstance3D in _paint:
		if not clay:
			piece.material_override = _paint[piece]
		elif piece == _glove:
			piece.material_override = glove_clay
		elif piece == _sleeve:
			piece.material_override = arm_clay
		elif piece == $Plate/Face or piece == $Plate/Flange:
			piece.material_override = rim_clay
		else:
			piece.material_override = plate_clay
	_impacts = impacts
	_clay = clay
	if _reach:
		_reach.review_mode(clay)
	if _clock >= 0 and not (_reach and _reach.visible):
		sample(_clock)


func reset() -> void:
	if _clock < 0 and not visible:
		return
	if _reach and _reach.visible:
		_reach.reset()
	hide()
	_wrist.hide()
	$Impact.hide()
	_drops.visible_instance_count = 0
	_clock = -1.0
	_phase = "off"


func pitch_response(seconds: float) -> float:
	var age: float = seconds - (SECOND if seconds >= SECOND else FIRST)
	if age <= 0.0 or age >= 0.206:
		return 0.0
	return (
			reaction_degrees
			* DEG
			* smoothstep(0.0, 0.041, age)
			* (1.0 - smoothstep(0.041, 0.206, age))
	)


## The earlier performance shares this glove. It has no runtime owner in
## either the stand-alone P15 probe or the inherited rail-shot rig.
func perform(t: float, eye: Transform3D, actor: Skeleton3D, gun: Marker3D) -> void:
	if t < 13.8 or t >= 50.8:
		if _reach and _reach.visible:
			_reach.reset()
		sample(t)
		return
	if not _reach:
		_reach = load("res://game/induction/cg/reach/Reach.tscn").instantiate()
		add_child(_reach)
		_reach.review_mode(_clay)
	# Blend into the actual plate approach, finishing before its handles.
	if t >= 49.88:
		sample(maxf(50.45, t))
	_clock = t
	_phase = "reach"
	show()
	_wrist.show()
	$Impact.hide()
	_drops.visible_instance_count = 0
	_reach.pose(t, eye, actor, gun)


func sample(t: float) -> void:
	if t < 47.3 or t >= 59.72:
		reset()
		return
	_clock = t
	visible = true
	_wrist.visible = t >= 49.88 and t < 56.93
	$Impact.visible = _wrist.visible and _impacts
	if not _wrist.visible:
		_phase = "outside"
		_drops.visible_instance_count = 0
		return

	# The wrist leads in from the strap. Small fingers close after the
	# index and hang on a fraction longer when the hand recovers.
	var enter: float = 1.0 - smoothstep(49.88, 51.31, t)
	var depart: float = smoothstep(FREE, 56.93, t)
	var cross: float = smoothstep(RELEASE, 54.446, t)
	var catch: float = smoothstep(SECOND + 0.087, BEARING, t)
	var wind: float = smoothstep(52.72, 53.586, t)
	var recoil: float = smoothstep(RELEASE, 54.097, t)
	var cock: float = smoothstep(54.178, 54.575, t)
	var drop_a: float = _stroke(53.586, FIRST, t)
	var drop_b: float = _stroke(54.555, SECOND, t)
	var listening: float = (1.0 - wind) * (0.041 + 0.009 * sin((t - 50.92) * 2.8))
	var lift: float = listening + 0.079 * wind * (1.0 - drop_a)
	lift += (0.064 * recoil + 0.019 * cock) * (1.0 - drop_b)
	lift += enter * 0.038 + 0.115 * depart
	var ready: float = (1.0 - drop_a) * wind + (1.0 - drop_b) * (0.64 * recoil + 0.36 * cock)
	_articulate(t, enter, depart, ready, catch)
	var heading: float = 0.47 + 0.035 * cross - 0.09 * enter + 0.075 * ready
	var flex: float = -7.0 + 15.0 * ready + 6.0 * catch + 9.0 * depart
	var hand_basis: Basis = Basis(Vector3.UP, heading) * Basis(Vector3.BACK, flex * DEG)
	hand_basis *= Basis(Vector3.RIGHT, (14.0 - 4.0 * ready - catch) * DEG)
	var anchor: Vector3 = _first.position.lerp(_second.position, cross)
	anchor += Vector3(-0.36, 0, 0.2) * enter + Vector3(-0.166, 0, 0.345) * depart
	anchor.x -= 0.017 * ready + (1.0 - wind) * 0.009
	anchor.z += 0.012 * ready
	var pad: Vector3 = (_palm.get_bone_global_pose(3) * _pad) * 0.01
	var socket: Vector3 = anchor + Vector3.UP * lift - hand_basis * pad

	# After the second impact the wrist rolls around the planted index.
	# The radial rim descends to its own support, then remains planted.
	var roll: float = asin(clampf(socket.y / Vector2(_brace.x, _brace.y).length(), -1, 1))
	roll -= atan2(-_brace.y, -_brace.x)
	var elbow: float = lerpf((-3.2 + 6.0 * ready) * DEG, roll, catch * (1.0 - depart))
	var arm_basis: Basis = Basis(Vector3.UP, 0.74 + 0.08 * enter + 0.06 * ready)
	arm_basis *= Basis(Vector3.BACK, elbow) * Basis(Vector3.RIGHT, 9.0 * DEG)
	_wrist.transform = Transform3D(arm_basis, socket)
	# Transfer weight onto the arm before the fingertips leave the plate.
	var ease: float = smoothstep(BEARING + 0.028, 55.751, t)
	hand_basis *= Basis(Vector3.BACK, 6.5 * DEG * ease)
	_palm.basis = (arm_basis.transposed() * hand_basis).scaled(Vector3.ONE * 0.01)
	_phase = _beat(t)
	if _impacts:
		var tip: Vector3 = socket + hand_basis * pad
		_impact(t, socket, tip, tip.y, catch)
	elif _drops.visible_instance_count > 0:
		_drops.visible_instance_count = 0


func _beat(t: float) -> String:
	if t < 53.586:
		return "listen" if t < 52.72 else "prepare"
	if t < FIRST:
		return "down_1"
	if t < RELEASE:
		return "contact_1"
	if t < 54.555:
		return "release"
	if t < SECOND:
		return "down_2"
	if t < BEARING:
		return "contact_2"
	return "brace" if t <= FREE else "rise"


func _stroke(start: float, hit: float, t: float) -> float:
	var u: float = clampf((t - start) / (hit - start), 0.0, 1.0)
	return u * u


func _articulate(t: float, enter: float, depart: float, ready: float, settle: float) -> void:
	for digit: int in 4:
		var lag: float = 0.043 * digit
		var tension: float = 0.63 - 0.31 * smoothstep(51.02 + lag, 51.91 + lag, t)
		tension *= 1.0 - smoothstep(52.61 + lag, 53.53 + lag, t)
		(
				tension
		) += (
				0.18
				* smoothstep(RELEASE + lag, 54.18 + lag, t)
				* (1.0 - smoothstep(54.2 + lag, 54.653, t))
		)
		tension += 0.68 * depart
		if digit > 0:
			tension += 0.18 * settle
		var angles: Vector3 = DIGITS[digit] + RELAX[digit] * tension
		var i: int = 1 + digit * 3
		var fan: Quaternion = Quaternion(Vector3.UP, FAN[digit] * (1.0 + 0.5 * tension) * DEG)
		_palm.set_bone_pose_rotation(i, fan * Quaternion(Vector3.BACK, -angles.x * DEG))
		_palm.set_bone_pose_rotation(i + 1, Quaternion(Vector3.BACK, -angles.y * DEG))
		_palm.set_bone_pose_rotation(i + 2, Quaternion(Vector3.BACK, -angles.z * DEG))
	var thumb: float = clampf(0.15 + 0.8 * enter + 0.63 * ready + 0.42 * settle, 0.0, 1.0)
	var turn: Quaternion = Quaternion(Vector3.UP, (-56.5 - 1.8 * thumb) * DEG)
	turn *= Quaternion(Vector3.BACK, (47.0 - 9.0 * thumb) * DEG)
	_palm.set_bone_pose_rotation(13, turn * Quaternion(Vector3.RIGHT, (72.0 - 4.0 * thumb) * DEG))
	_palm.set_bone_pose_rotation(14, Quaternion(Vector3.BACK, (-21.0 - 2.0 * thumb) * DEG))
	_palm.set_bone_pose_rotation(15, Quaternion(Vector3.BACK, (-26.0 - 4.0 * thumb) * DEG))


func _impact(t: float, socket: Vector3, anchor: Vector3, lift: float, catch: float) -> void:
	_patch.visible = contact_shadows and lift < 0.058
	if _patch.visible:
		_patch.position = Vector3(anchor.x, 0.00055, anchor.z)
		_patch.scale = Vector3(1.36, 1, 0.92) * (1.0 + lift * 10.0)
		var fade: float = 1.0 - smoothstep(0.0001, 0.058, lift)
		_patch.material_override.set_shader_parameter(&"density", 0.82 * fade)
	_shade.visible = contact_shadows and socket.z < 0.122
	if _shade.visible:
		_shade.position = Vector3(socket.x - 0.016, 0.00037, socket.z + 0.012)
		_shade.scale = Vector3(4.13 + 1.5 * catch, 1, 2.99)
		_shade.rotation.y = 0.53
		var alpha: float = lerpf(0.66, 0.071, smoothstep(0.06, 0.166, socket.y))
		alpha *= 1.0 - smoothstep(0.06, 0.122, socket.z)
		_shade.material_override.set_shader_parameter(&"density", alpha)
	var age: float = t - (SECOND if t >= SECOND else FIRST)
	var count: int = 0
	if water_drops and age > 0 and age < 0.2:
		var point: Vector3 = _second.position if t >= SECOND else _first.position
		for i: int in _budget:
			var velocity: Vector3 = VELOCITY[i]
			if t >= SECOND:
				velocity = velocity.rotated(Vector3.UP, -0.28) * 0.96
			var offset: Vector3 = velocity * age + Vector3.DOWN * (4.905 * age * age)
			if offset.y < 0.0:
				continue
			var size: float = (1.18 - 0.09 * i) * smoothstep(0.0, 0.005, offset.y)
			var travel: Vector3 = velocity + Vector3.DOWN * (9.81 * age)
			var axes: Basis = Basis.looking_at(
					travel
			).scaled_local(Vector3(1, 1, 1.0 + travel.length()))
			_drops.set_instance_transform(
					count,
					Transform3D(axes.scaled(Vector3.ONE * size), point + offset)
			)
			count += 1
	if count != _drops.visible_instance_count:
		_drops.visible_instance_count = count


## Measurement only. Re-evaluate linear blend skinning from the original
## imported positions, weights and bind transforms, in cover coordinates.
func contact_snapshot() -> Dictionary:
	if _points.is_empty():
		var arrays: Array = _glove.mesh.surface_get_arrays(0)
		_points = arrays[Mesh.ARRAY_VERTEX]
		_indices = arrays[Mesh.ARRAY_BONES]
		_weights = arrays[Mesh.ARRAY_WEIGHTS]
		_brace_points = _sleeve.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		_cuff_points = _cuff.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		for part: MeshInstance3D in $Plate.get_children():
			var bounds: AABB = part.transform * part.mesh.get_aabb()
			if bounds.end.y > 0.0001:
				_hardware.append(bounds)
	_hardware_hit = false
	var transforms: Array[Transform3D] = []
	var origin: Transform3D = _wrist.transform * _palm.transform
	for i: int in _glove.skin.get_bind_count():
		transforms.append(origin * _palm.get_bone_global_pose(i) * _glove.skin.get_bind_pose(i))
	var low: Vector3 = Vector3(0, INF, 0)
	var rest: float = INF
	var vertex: int = -1
	for i: int in _points.size():
		var p: Vector3 = Vector3.ZERO
		for k: int in 4:
			var j: int = i * 4 + k
			if _weights[j] > 0.0:
				p += (transforms[_indices[j]] * _points[i]) * _weights[j]
		if p.y < 0.004:
			_check_hardware(p)
		if _indices[i * 4] != 3:
			rest = minf(rest, p.y)
		if p.y < low.y:
			low = p
			vertex = i
	var brace: Vector3 = _bottom(_brace_points, _wrist.transform * _sleeve.transform)
	var seal: Vector3 = _bottom(_cuff_points, _wrist.transform * _cuff.transform)
	if seal.y < brace.y:
		brace = seal
	return {
		"clock_s": _clock,
		"phase": _phase,
		"gap_mm": low.y * 1000.0,
		"brace_mm": brace.y * 1000.0,
		"other_mm": rest * 1000.0,
		"hardware_overlap": _hardware_hit,
		"contact_world": to_global(low),
		"brace_world": to_global(brace),
		"wrist_world": _wrist.global_position,
		"plate_local": low,
		"brace_local": brace,
		"vertex": vertex,
		"finger_bone": _palm.get_bone_name(_indices[vertex * 4]),
		"drops": _drops.visible_instance_count,
		"active": visible and _wrist.visible,
	}


func _bottom(points: PackedVector3Array, xform: Transform3D) -> Vector3:
	var low: Vector3 = Vector3(0, INF, 0)
	for p: Vector3 in points:
		var local: Vector3 = xform * p
		if local.y < 0.004:
			_check_hardware(local)
		if local.y < low.y:
			low = local
	return low


func _check_hardware(point: Vector3) -> void:
	for bounds: AABB in _hardware:
		if bounds.has_point(point):
			_hardware_hit = true
