extends Node3D
## Independent dispatch insert. A single caller samples absolute time.
## The drive here is an unpowered, script-free instance of the game mesh.
## No game root, journal, checkpoint, input handler or audio is present.

const FPS := 30.0
const FILM := Vector2(36.0, 20.25)
const HIT := 98.5 / FPS
const RAD := PI / 180.0
const OPEN: Array[Vector3] = [
	Vector3(12, 13, 7),
	Vector3(23, 28, 15),
	Vector3(30, 37, 19),
	Vector3(34, 43, 24),
]
const HEAVY: Array[Vector3] = [
	Vector3(24, 35, 19),
	Vector3(33, 50, 23),
	Vector3(39, 58, 29),
	Vector3(44, 60, 31),
]
const FAN: Array[float] = [-4.7, -1.0, 2.0, 5.0]

@export var steel_clay: Material
@export var glove_clay: Material
@export var tool_clay: Material
@export_range(0.0, 0.002, 0.00005) var seating_clearance := 0.00022
@export_range(0.018, 0.08, 0.001) var first_gap := 0.038

var _paint: Dictionary[MeshInstance3D, Material] = {}
var _original: Transform3D
var _state: String = "D04"
var _view: String = "beauty"
var _arrival: Vector3
var _points: PackedVector3Array
var _joints: PackedInt32Array
var _weight: PackedFloat32Array
var _matrices: Array[Transform3D] = []
var _bone: int
var _arrival_vertex: int
var _rim: Vector3
var _elapsed: float
var _base: Transform3D

@onready var lens: Camera3D = $Lens
@onready var wrist: Node3D = $Wrist
@onready var palm: Skeleton3D = $Wrist/Palm
@onready var glove: MeshInstance3D = $Wrist/Palm/Glove
@onready var drum: Node3D = $Cylinder
@onready var spanner: Node3D = $Spanner
@onready var wheel: MeshInstance3D = $ArchiveDrive/Wheel
@onready var stop: MeshInstance3D = $Coupling/Stop
@onready var spindle: Marker3D = $Coupling/Spindle


func _ready() -> void:
	_original = drum.transform
	_base = wrist.transform

	for part: MeshInstance3D in find_children("*", "MeshInstance3D", true, false):
		_paint[part] = part.material_override
	glove.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	for part: MeshInstance3D in [$ArchiveDrive/Wheel, $ArchiveDrive/Pinion]:
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var values: Array = glove.mesh.surface_get_arrays(0)
	_points = values[Mesh.ARRAY_VERTEX]
	_joints = values[Mesh.ARRAY_BONES]
	_weight = values[Mesh.ARRAY_WEIGHTS]
	_matrices.resize(glove.skin.get_bind_count())
	_calibrate()
	sample(0.0)


func _digits(t: float) -> void:
	# Each phalanx has a separate authored local angle. No bind edits.
	for digit: int in 4:
		var lag := 0.036 * digit
		var relax := smoothstep(0.05 + lag, 0.54 + lag, t)
		var gather := smoothstep(1.43 + lag, 1.93 + lag, t)
		var reach := smoothstep(2.12 + lag, 3.13 + lag, t)
		var amount := (0.58 - 0.39 * relax + 0.76 * gather) * (1.0 - reach)
		var a: Vector3 = OPEN[digit].lerp(HEAVY[digit], amount) * RAD
		var j: int = 1 + 3 * digit
		var spread := Quaternion(Vector3.UP, FAN[digit] * RAD * (1.0 - 0.42 * amount))
		palm.set_bone_pose_rotation(j, spread * Quaternion(Vector3.BACK, -a.x))
		palm.set_bone_pose_rotation(j + 1, Quaternion(Vector3.BACK, -a.y))
		palm.set_bone_pose_rotation(j + 2, Quaternion(Vector3.BACK, -a.z))
	var thumb := smoothstep(1.78, 2.96, t)
	var yaw := Quaternion(Vector3.UP, (-56.0 + thumb * 7.0) * RAD)
	yaw *= Quaternion(Vector3.BACK, (39.0 - 13.0 * thumb) * RAD)
	palm.set_bone_pose_rotation(13, yaw * Quaternion(Vector3.RIGHT, 66.0 * RAD))
	palm.set_bone_pose_rotation(14, Quaternion(Vector3.BACK, (-26.0 + 11.0 * thumb) * RAD))
	palm.set_bone_pose_rotation(15, Quaternion(Vector3.BACK, (-32.0 + 9.0 * thumb) * RAD))


func _basis(t: float) -> Basis:
	var settle := smoothstep(0.0, 0.71, t)
	var search := smoothstep(1.61, 2.78, t)
	var touch := smoothstep(2.45, HIT, t)
	var angles := Vector3(36.0, 26.0, 6.0)
	angles += Vector3(-4.0, -6.0, -5.0) * settle
	angles += Vector3(18.0, -21.0, -15.0) * search
	angles += Vector3(-11.0, 15.5, 11.0) * touch
	return Basis.from_euler(angles * RAD)


func _bones() -> void:
	var arm := wrist.transform * palm.transform
	for i: int in _matrices.size():
		_matrices[i] = arm * palm.get_bone_global_pose(i) * glove.skin.get_bind_pose(i)


func _point(i: int) -> Vector3:
	var p := Vector3.ZERO
	for j: int in 4:
		var k: int = i * 4 + j
		if _weight[k] > 0:
			p += (_matrices[_joints[k]] * _points[i]) * _weight[k]
	return p


func _calibrate() -> void:
	# The support plane is the measured leftmost rim vertex of the original
	# 40-sided brass hub. A glove vertex on this plane cannot cross the drum.
	var crown: MeshInstance3D = $Cylinder/Crown
	var face: PackedVector3Array = crown.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	_rim = Vector3(INF, 0, 0)
	for p: Vector3 in face:
		var v := crown.global_transform * p
		if v.x < _rim.x:
			_rim = v
	_digits(HIT)
	wrist.transform = Transform3D(_basis(HIT), Vector3.ZERO)
	_bones()
	var lead := Vector3(-INF, 0, 0)
	for i: int in _points.size():
		var p := _point(i)
		if p.x > lead.x:
			lead = p
			_arrival_vertex = i
			_bone = _joints[4 * i]
	_arrival = _rim - lead + Vector3.LEFT * seating_clearance


func _reach(t: float) -> void:
	var hover := smoothstep(0, 0.55, t)
	var draw_back := smoothstep(1.36, 1.98, t)
	var seek := smoothstep(1.85, 2.85, t)
	var settle := smoothstep(2.58, HIT, t)
	var at := _base.origin + Vector3(-0.040, 0.014, 0.024) * (1.0 - hover)
	at.z += first_gap - 0.038
	at += Vector3(-0.046, -0.024, 0.066) * draw_back
	at = at.lerp(_arrival + Vector3(-0.074, 0.044, 0.039), seek)
	at = at.lerp(_arrival, settle)
	wrist.transform = Transform3D(_basis(t), at)
	_digits(t)


func _eye(aim: Vector3, distance: float, yaw: float, rise: float) -> void:
	var ray := Basis.from_euler(Vector3(-rise * RAD, yaw * RAD, 0.0)) * Vector3.BACK
	lens.look_at_from_position(aim + distance * ray, aim, Vector3.UP)


func _trace(t: float) -> void:
	var walk := smoothstep(-0.18, 1.27, t)
	var descend := smoothstep(1.43, 2.38, t)
	var reach := smoothstep(1.96, 3.39, t)
	var ease := smoothstep(-0.23, 3.51, t)
	var aim := Vector3(-0.28, -0.184, 0.035).lerp(Vector3(-0.007, -0.002, 0.008), walk)
	aim = aim.lerp(Vector3(0.011, -0.215, 0.115), descend)
	aim = aim.lerp(Vector3(-0.249, -0.442, 0.406), reach)
	var distance := 0.945 - walk * 0.475 + descend * 0.269 + reach * 0.313
	var yaw := 23.0 - 19.0 * walk - 14.0 * ease - 10.0 * reach
	_eye(aim, distance, yaw, 15.0 - 3.0 * walk + 7.0 * descend + 2.0 * ease)


func review_mode(view: String, clay: bool, residue: bool = true, rim: bool = true) -> void:
	_view = view
	for piece: MeshInstance3D in _paint:
		if not clay:
			piece.material_override = _paint[piece]
		elif wrist.is_ancestor_of(piece):
			piece.material_override = glove_clay
		elif spanner.is_ancestor_of(piece):
			piece.material_override = tool_clay
		else:
			piece.material_override = steel_clay
	var isolated := view in ["tool", "rear", "edge"]
	var solo := view in ["hand", "tool_layer", "body", "cylinder", "fx"]
	$ArchiveDrive.visible = not isolated and (not solo or view == "body")
	$Case.visible = $ArchiveDrive.visible
	$Coupling.visible = not isolated and (not solo or view in ["body", "fx"])
	$Coupling/Tie.visible = view != "fx"
	stop.visible = view != "fx"
	$Coupling/Filings.visible = residue and not clay and view != "body"
	$Fixtures/Rim.visible = rim
	$Fixtures/Inspect.visible = isolated
	spanner.visible = not solo or view == "tool_layer"
	drum.visible = not isolated and (not solo or view == "cylinder")
	wrist.visible = not isolated and (not solo or view == "hand")
	sample(_elapsed)


func sample(time_s: float) -> void:
	_elapsed = clampf(time_s, -8.0 / FPS, 3.3 + 8.0 / FPS)
	var t := _elapsed
	_reach(t)
	match _view:
		"front", "wide":
			_eye(Vector3(-0.100, -0.322, 0.170), 3.35, 0, 0)
		"side":
			_eye(Vector3(-0.100, -0.322, 0.170), 3.35, -65.0, 8.0)
		"tool", "rear", "edge":
			var yaw: float = 0.0 if _view == "tool" else (180.0 if _view == "rear" else 61.0)
			_eye(Vector3(-0.161, -0.117, 0.031), 1.27, yaw, 5.0)
		"contact":
			_eye(_rim, 0.59, -36.0, 17.0)
		"jaw":
			_eye(Vector3.ZERO, 0.325, 26.0, 11.0)
		_:
			_trace(t)


func contact_snapshot() -> Dictionary:
	_bones()
	var nearest := _point(_arrival_vertex)
	var leading := nearest
	var tool_depth := INF
	var clear := INF
	var to_grip: Transform3D = spanner.global_transform.affine_inverse()
	for i: int in _points.size():
		var p := _point(i)
		if p.x > leading.x:
			leading = p
		# Clearance of a skinned vertex outside the convex axial envelope.
		# The hand travels above the drum before reaching its left tangent.
		var span := Vector2(p.x - drum.position.x, p.z - drum.position.z)
		var radial := span.length() - 0.276 * drum.scale.x
		clear = minf(clear, maxf(radial, p.y - drum.position.y - 0.417 * drum.scale.y))
		var q := to_grip * p
		if absf(q.x) < 0.049 and q.y > -0.149 and q.y < 0.311:
			tool_depth = minf(tool_depth, q.z - 0.017)
	return {
		"time_s": _elapsed,
		"tip_vertex": _arrival_vertex,
		"joint": palm.get_bone_name(_bone),
		"tip_m": [nearest.x, nearest.y, nearest.z],
		"target_m": [_rim.x, _rim.y, _rim.z],
		"tip_gap_mm": nearest.distance_to(_rim) * 1000.0,
		"rim_plane_mm": (_rim.x - leading.x) * 1000.0,
		"drum_envelope_mm": clear * 1000.0,
		"covered_tool_clearance_mm": tool_depth * 1000.0 if is_finite(tool_depth) else null,
		"wrist_m": [wrist.position.x, wrist.position.y, wrist.position.z],
		"eye_m": [lens.position.x, lens.position.y, lens.position.z],
		"axis": [-lens.basis.z.x, -lens.basis.z.y, -lens.basis.z.z],
	}
