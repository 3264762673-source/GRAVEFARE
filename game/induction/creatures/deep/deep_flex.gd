extends "res://game/induction/creatures/heavy_swell.gd"
## The rib carrier and the shoulder guard share one host hinge. Only the
## extremities follow with inertia. FieldMotion owns pause, hit-stop and LOD.

@export_range(0.0, 1.25, 0.05) var tip_flex: float = 1.0
@export_range(4.0, 24.0, 1.0) var damping: float = 9.0
@export var plates: MeshInstance3D
@export var membrane: MeshInstance3D
@export var insignia: MeshInstance3D

var _trailing: Vector3
var _wake: Vector4
var _skins: Array[ShaderMaterial]


func _ready() -> void:
	_skins.append(plates.material_override as ShaderMaterial)
	if membrane != null:
		_skins.append(membrane.material_override as ShaderMaterial)
	if insignia != null:
		_skins.append(insignia.material_override as ShaderMaterial)


func articulate(
		pose: StringName,
		phase: float,
		delta: float,
		near: float,
		impact: float,
		hit_side: float,
		bias: float = 0.0
) -> void:
	super.articulate(pose, phase, delta, near, impact, hit_side, bias)
	var carrier: Vector3 = _angles
	if near > 0.0 and pose in [&"gather", &"pursue"]:
		# Follow the actual clip even when strafing, changing speed or
		# reversing. The two shoulders rock in opposition on each step.
		var clip: AnimationPlayer = _actor._anim
		if clip != null and clip.is_playing():
			var stride: float = (
					TAU * clip.current_animation_position
					/ maxf(0.01, clip.current_animation_length)
			)
			carrier.y += 0.17 * sin(stride)
			carrier.z += 0.068 * cos(2.0 * stride)
	_trailing = _trailing.lerp(carrier, 1.0 - exp(-damping * delta))
	var drift: Vector3 = (_trailing - _angles) * near
	var flutter: float = 0.0
	if pose == &"inflate":
		# Sample the host sac's accelerating pulse, never an independent clock.
		flutter = sin(phase * phase * 40.0) * phase
	elif pose == &"watch":
		flutter = 0.28 * sin(phase * TAU)
	elif pose == &"spent":
		flutter = -smoothstep(0.0, 1.0, phase)
	_follow(Vector4(drift.x, drift.y, drift.z, flutter * near) * tip_flex)


func _follow(value: Vector4) -> void:
	if _wake.is_equal_approx(value):
		return
	_wake = value
	for material: ShaderMaterial in _skins:
		material.set_shader_parameter(&"wake", value)


func _apply(value: Vector4) -> void:
	var previous: Vector4 = _shown
	super._apply(value)
	if previous != _shown:
		for material: ShaderMaterial in _skins:
			material.set_shader_parameter(&"hinge", _shown)


func mark_ready(value: bool) -> void:
	if _marked != value:
		super.mark_ready(value)
		for material: ShaderMaterial in _skins:
			material.set_shader_parameter(&"finishable", value)


func rest() -> void:
	super.rest()
	_trailing = Vector3.ZERO
	_follow(Vector4.ZERO)
