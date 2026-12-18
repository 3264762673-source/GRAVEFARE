extends Node3D
## A hanging standard with a pinned top and an inextensible centreline.
## Evaluate on the actor's presentation clock. Skips and jumps reset history.

const SEGMENTS := 12
const STEP := 1.0 / 90.0
@export_range(0.45, 1.15) var drop: float = 0.92
@export_range(0.0, 3.0) var crosswind: float = 1.05
@onready var _fabric: ShaderMaterial = $Cloth.material_override as ShaderMaterial
@onready var _skeleton: Skeleton3D = get_parent().get_parent() as Skeleton3D
var _pos := PackedVector3Array()
var _old := PackedVector3Array()
var _last: float = -1.0
var _clock: float
var _carry: float
var _last_pin: Vector3
var _new_take: bool
var updates: int


func _ready() -> void:
	_pos.resize(SEGMENTS + 1)
	_old.resize(SEGMENTS + 1)
	_skeleton.skeleton_updated.connect(_after_pose)


func _exit_tree() -> void:
	if is_instance_valid(_skeleton) and _skeleton.skeleton_updated.is_connected(_after_pose):
		_skeleton.skeleton_updated.disconnect(_after_pose)


func seek(seconds: float) -> void:
	_clock = seconds
	if seconds <= 0.001:
		_new_take = true


func _after_pose() -> void:
	if not is_inside_tree() or not is_visible_in_tree() or (not _new_take and is_equal_approx(_clock, _last)):
		return
	var frame: Transform3D = global_transform.orthonormalized()
	var pin: Vector3 = frame.origin
	var rear: Vector3 = -frame.basis.z
	rear.y = clampf(rear.y, -0.18, 0.86)
	rear = rear.normalized()
	var span: float = drop / float(SEGMENTS)
	var dt: float = _clock - _last
	if _new_take or _last < 0.0 or dt > 0.18 or dt < 0.0 or pin.distance_to(_last_pin) > 0.55:
		_new_take = false
		_carry = 0.0
		for row in SEGMENTS + 1:
			_pos[row] = pin + (Vector3.DOWN + rear * 0.21).normalized() * span * row
			_old[row] = _pos[row]
	else:
		_carry += dt
		var total: int = floori(_carry / STEP)
		for sub in total:
			var alpha: float = float(sub + 1) / float(total)
			_step(_last_pin.lerp(pin, alpha), rear, frame.basis.x, span)
			_carry -= STEP
	_pos[0] = pin
	_last = _clock
	_last_pin = pin
	updates += 1
	_fabric.set_shader_parameter(&"knots", frame.affine_inverse() * _pos)
	_fabric.set_shader_parameter(&"stroke", _clock)


func _step(pin: Vector3, rear: Vector3, side: Vector3, span: float) -> void:
	_pos[0] = pin
	var wind: Vector3 = side * crosswind * sin(_clock * 3.3) + rear * 1.85
	var accel: Vector3 = (Vector3.DOWN * 14.8 + wind) * STEP * STEP
	for row in range(1, SEGMENTS + 1):
		var now: Vector3 = _pos[row]
		var inertia: Vector3 = (now - _old[row]).limit_length(0.045)
		_pos[row] = now + inertia * 0.973 + accel
		_old[row] = now
	for iteration in 5:
		for row in range(1, SEGMENTS + 1):
			var segment: Vector3 = _pos[row] - _pos[row - 1]
			var correction: Vector3 = segment * (1.0 - span / maxf(segment.length(), 0.0001))
			if row > 1:
				_pos[row - 1] += correction * 0.5
				correction *= 0.5
			_pos[row] -= correction
			# The pack is wider near the shoulders, then falls away at the belt.
			var clearance: float = 0.025 - maxf(0.0, float(row) - 5.0) * 0.058
			var behind: float = (_pos[row] - pin).dot(rear)
			if behind < clearance:
				_pos[row] += rear * (clearance - behind)
