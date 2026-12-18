extends Node3D
## FX-03 pooled laser-axe hit burst: one-frame jagged star, cyan/magenta energy shards and a
## short cyan light.

@onready var _flash: MeshInstance3D = $Flash
@onready var _shards: CPUParticles3D = $Shards
@onready var _ring: CPUParticles3D = $Ring
@onready var _light: OmniLight3D = $Light

@export var light_peak: float = 5.0

var _t: float = -1.0


func _ready() -> void:
	top_level = true
	stop()


func play(pos: Vector3, direction: Vector3) -> void:
	var fwd := direction.normalized() if direction.length_squared() > 0.001 else Vector3.FORWARD
	var ref := Vector3.UP if absf(fwd.y) < 0.95 else Vector3.RIGHT
	global_transform = Transform3D(Basis.looking_at(fwd, ref), pos)
	(_flash.material_override as ShaderMaterial).set_shader_parameter(&"seed", randf())
	_flash.visible = true
	_shards.restart()
	_shards.emitting = true
	_ring.restart()
	_ring.emitting = true
	_light.light_energy = light_peak
	_t = 0.0
	visible = true
	set_process(true)


func stop() -> void:
	_t = -1.0
	if _shards != null:
		_shards.emitting = false
		_ring.emitting = false
		_light.light_energy = 0.0
		_flash.visible = false
	set_process(false)


func _process(delta: float) -> void:
	_t += delta
	_flash.visible = _t < 0.05
	var s := 0.5 + _t * 4.0
	_flash.scale = Vector3(s, s, s)
	_light.light_energy = light_peak * maxf(0.0, 1.0 - _t / 0.15)
	if _t > 0.8:
		stop()
