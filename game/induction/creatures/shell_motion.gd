extends MeshInstance3D
## Presentation only. FieldMotion samples the same clock as the skeletal
## pose. The shell has no independent timer, light, pass or simulation.

@export_range(0.0, 1.25, 0.05) var flex: float = 1.0

var _angles: Vector3
var _pressure: float
var _shown: Vector4
var _marked: bool

@onready var _actor: Enemy = $"../../.."
@onready var _material: ShaderMaterial = material_override as ShaderMaterial


func articulate(
		pose: StringName,
		phase: float,
		delta: float,
		near: float,
		impact: float,
		hit_side: float,
		bias: float = 0.0
) -> void:
	_pressure = 0.0
	# Spread, lateral bias and pitch in radians. Near-only motion can fade
	# with the additive skeleton. Attack cues remain legible at any distance.
	var target: Vector3 = _shape(pose, phase, near)
	target.y += bias * near
	if impact > 0.0:
		var side: float = signf(global_basis.x.dot(_actor.global_basis.x)) * hit_side
		target += Vector3(-0.135, -0.205 * side, -0.15) * impact * near
	# A fast snap followed by a slower settling motion, including on whiffs.
	var snap: bool = impact > 0.05 or pose in [&"release", &"strike", &"rush"]
	var blend: float = 1.0 - exp(-delta * (42.0 if snap else 21.0))
	_angles = _angles.lerp(target * flex, blend)
	# Pressure is tied to the warning itself. Never lag a cancellation.
	_apply(Vector4(_angles.x, _angles.y, _angles.z, _pressure))


func rest() -> void:
	_angles = Vector3.ZERO
	_apply(Vector4.ZERO)


func current_hinge() -> Vector4:
	return _shown


## An inverted hull overlay would use the undeformed mesh and leave a
## second silhouette. Shade the live contour in the existing pass instead.
func mark_ready(value: bool) -> void:
	if value != _marked:
		_material.set_shader_parameter(&"finishable", value)
		_marked = value


func _shape(_pose: StringName, _phase: float, _near: float) -> Vector3:
	return Vector3.ZERO


func _apply(value: Vector4) -> void:
	if value.distance_squared_to(_shown) < 0.000001 and value.w == _shown.w:
		return
	_material.set_shader_parameter(&"hinge", value)
	_shown = value
