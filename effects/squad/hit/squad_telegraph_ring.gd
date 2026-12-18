class_name SquadTelegraphRing
extends Node3D
## Ground danger ring (SQ-FX-A, FX-SQ-03). Radius comes from the gameplay telegraph event; the rim
## sits exactly at that radius and an inner ring sweeps to the centre over `duration`, so the ring
## lands when the attack fires. Presentation only: it never sets the damage area.

signal expired(ring: SquadTelegraphRing)

@onready var _mesh: MeshInstance3D = $Quad

var radius: float = 1.0
var duration: float = 1.0
var _t: float = 0.0
var _fading: bool = false
var _fade: float = 0.0
var _material: ShaderMaterial
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	if _mesh.material_override is ShaderMaterial:
		_material = (_mesh.material_override as ShaderMaterial).duplicate() as ShaderMaterial
		_mesh.material_override = _material
	visible = false
	set_process(false)


## `pos` is the ground centre, `r` the gameplay radius in metres, `dur` the gameplay windup.
func show_ring(pos: Vector3, r: float, dur: float, color: Color, seed: int) -> void:
	_rng.seed = seed
	radius = maxf(r, 0.05)
	duration = maxf(dur, 0.05)
	_t = 0.0
	_fading = false
	global_position = pos + Vector3.UP * 0.04
	_mesh.scale = Vector3(radius, radius, 1.0)
	if _material != null:
		_material.set_shader_parameter(&"color", color)
		_material.set_shader_parameter(&"color_fill", Color(
			lerpf(color.r, 1.0, 0.25), lerpf(color.g, 0.3, 0.2), lerpf(color.b, 0.3, 0.2), 1.0))
		_material.set_shader_parameter(&"progress", 0.0)
		_material.set_shader_parameter(&"alpha", 0.8)
	visible = true
	set_process(true)


func kill() -> void:
	set_process(false)
	visible = false
	expired.emit(self)
	queue_free()


func _process(delta: float) -> void:
	_t += delta
	if not _fading and _t >= duration:
		_fading = true
		_fade = 0.0
	var progress: float = clampf(_t / duration, 0.0, 1.0)
	if _material != null:
		_material.set_shader_parameter(&"progress", progress)
		if _fading:
			_fade += delta / 0.18
			_material.set_shader_parameter(&"alpha", maxf(0.0, 0.8 * (1.0 - _fade)))
	if _fading and _fade >= 1.0:
		kill()
