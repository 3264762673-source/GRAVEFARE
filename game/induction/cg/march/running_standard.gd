extends "res://game/induction/pennant.gd"
## The pinned rail, twill, lengths and fold shader belong to Pennant.
## Sample an inextensible trailing profile on the stride clock instead
## of integrating a carriage garment across discontinuous film seeks.

var _stride: float


func run(seconds: float, phase: float) -> void:
	seek(seconds)
	_stride = phase


func _after_pose() -> void:
	if not is_visible_in_tree() or _last == _clock:
		return
	var frame: Basis = global_basis.orthonormalized()
	var aft: Vector3 = (-frame.z).slide(Vector3.UP).normalized()
	var tangent: Vector3 = aft.cross(Vector3.UP)
	_pos[0] = Vector3.ZERO
	for i: int in range(1, SEGMENTS + 1):
		var weight: float = i / float(SEGMENTS)
		var phase: float = _stride - weight * 1.92
		var wind: float = 0.48 + 0.21 * sin(phase * 2.0) + 0.084 * sin(_clock * 3.27 - weight)
		var flutter: float = 0.162 * sin(phase) + 0.058 * sin(_clock * 5.4 - 1.9 * weight)
		var drag: Vector3 = aft * wind + tangent * crosswind * flutter
		var step: Vector3 = (Vector3.DOWN + drag).normalized() * drop / float(SEGMENTS)
		_pos[i] = _pos[i - 1] + frame.transposed() * step
	_fabric.set_shader_parameter(&"knots", _pos)
	_fabric.set_shader_parameter(&"stroke", _clock)
	_last = _clock
	updates += 1
