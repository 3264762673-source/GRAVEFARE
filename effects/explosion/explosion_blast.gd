extends Node3D
## FX-03 one pooled explosion instance. Timeline (seconds, scaled by `duration` / 1.1):
##   0.00 electric flash (blue-white star, short electric light peak) + arcs crackle 0.35 s
##   0.02 fireball grows to fireball_share * radius by 0.18, then erodes and darkens by 0.59
##   0.00 shockwave ring expands from 0.2 m to `radius` by 0.30, thins out
##   0.00 sparks + debris burst; smoke starts at 0.12 and rises for ~2 s
## The light is a local, short highlight: it must not wash the room or the HUD out.

@onready var _flash: MeshInstance3D = $Flash
@onready var _fireball: MeshInstance3D = $Fireball
@onready var _ring: MeshInstance3D = $Ring
@onready var _arcs: Node3D = $Arcs
@onready var _sparks: CPUParticles3D = $Sparks
@onready var _debris: CPUParticles3D = $Debris
@onready var _smoke: CPUParticles3D = $Smoke
@onready var _light: OmniLight3D = $Light

## Peak electric light energy. Kept low enough that room silhouettes stay readable.
@export_range(0.5, 8.0, 0.1) var light_peak: float = 4.0
## Light reach as a share of the gameplay radius (4 m radius -> about 5.8 m).
@export_range(0.5, 3.0, 0.05) var light_range_share: float = 1.45
## Seconds of the warm afterglow after the electric beat.
@export_range(0.0, 1.5, 0.05) var light_fade_time: float = 0.45
## Higher values fall off faster; keeps the light near the blast.
@export_range(1.0, 4.0, 0.05) var light_attenuation: float = 1.8
## Share of the gameplay radius used by the electric star billboard.
@export_range(0.2, 1.2, 0.02) var flash_share: float = 0.62
## Duration of the electric star and the electric light beat, seconds.
@export_range(0.03, 0.3, 0.01) var flash_time: float = 0.10
@export var electric_color: Color = Color(0.6, 0.85, 1.0)
@export var fire_color: Color = Color(1.0, 0.6, 0.25)

var _t: float = -1.0
var _radius: float = 4.0
var _duration: float = 1.1
var _share: float = 0.42
var _speed: float = 1.0
var _smoke_started: bool = false
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	top_level = true
	stop()


func is_active() -> bool:
	return _t >= 0.0


func play(pos: Vector3, radius: float, duration: float, share: float, seed_value: int) -> void:
	_rng.seed = seed_value
	global_transform = Transform3D(Basis.IDENTITY, pos)
	_radius = radius
	_duration = duration
	_share = share
	_t = 0.0
	_smoke_started = false
	visible = true
	var k := clampf(radius / 4.0, 0.4, 2.0)
	for mi: MeshInstance3D in [_flash, _fireball, _ring]:
		(mi.material_override as ShaderMaterial).set_shader_parameter(&"seed", _rng.randf())
	_sparks.initial_velocity_min = 5.0 * k
	_sparks.initial_velocity_max = 13.0 * k
	_sparks.restart()
	_sparks.emitting = true
	_debris.initial_velocity_min = 3.0 * k
	_debris.initial_velocity_max = 8.0 * k
	_debris.restart()
	_debris.emitting = true
	_smoke.emitting = false
	for arc: Node in _arcs.get_children():
		var a := arc as MeshInstance3D
		var dir := Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-0.2, 1.0), _rng.randf_range(-1, 1)).normalized()
		var length := radius * _rng.randf_range(0.35, 0.7)
		var up := dir
		var side := up.cross(Vector3.FORWARD if absf(up.z) < 0.9 else Vector3.RIGHT).normalized()
		a.transform = Transform3D(Basis(side, up * length, side.cross(up)), Vector3.ZERO)
		(a.material_override as ShaderMaterial).set_shader_parameter(&"seed", _rng.randf())
		a.visible = true
	_apply(0.0)
	set_process(true)


func stop() -> void:
	_t = -1.0
	visible = false
	if _sparks != null:
		_sparks.emitting = false
		_debris.emitting = false
		_smoke.emitting = false
		_light.light_energy = 0.0
	set_process(false)


func set_speed(value: float) -> void:
	_speed = value
	_sparks.speed_scale = value
	_debris.speed_scale = value
	_smoke.speed_scale = value


func _process(delta: float) -> void:
	_t += delta * _speed
	_apply(_t)
	if _t > _duration * 3.0:
		stop()


func _apply(t: float) -> void:
	var u := t / maxf(_duration, 0.05) * 1.1
	# Electric flash.
	var fp := clampf(u / flash_time, 0.0, 1.0)
	_flash.visible = fp < 1.0
	var fs := _radius * flash_share * (1.0 + fp * 0.35)
	_flash.scale = Vector3(fs, fs, fs)
	(_flash.material_override as ShaderMaterial).set_shader_parameter(&"progress", fp)
	# Light: electric blue for the flash, then warm fire.
	if u < flash_time:
		_light.light_color = electric_color
		_light.light_energy = light_peak * (1.0 - fp * 0.45)
	else:
		var lf := clampf(1.0 - (u - flash_time) / maxf(light_fade_time, 0.01), 0.0, 1.0)
		_light.light_color = fire_color
		_light.light_energy = light_peak * 0.38 * lf * lf
	_light.omni_range = _radius * light_range_share
	_light.omni_attenuation = light_attenuation
	# Arcs.
	var arcs_on := u < 0.35
	for arc: Node in _arcs.get_children():
		(arc as Node3D).visible = arcs_on and _rng.randf() > 0.15
	# Fireball: a short hot core that is eaten away by pixel erosion and darkens quickly,
	# so the smoke and debris behind it become readable while it still sells the blast.
	var gp := clampf((u - 0.02) / 0.16, 0.0, 1.0)
	var ep := clampf((u - 0.14) / 0.45, 0.0, 1.0)
	_fireball.visible = u >= 0.02 and ep < 1.0
	var r := _radius * _share * (0.3 + 0.7 * (1.0 - pow(1.0 - gp, 3.0))) * (1.0 + 0.15 * ep)
	_fireball.scale = Vector3(r, r * 0.85, r)
	_fireball.position = Vector3(0, r * 0.35 + ep * 0.6, 0)
	(_fireball.material_override as ShaderMaterial).set_shader_parameter(&"progress", ep)
	# Shockwave ring.
	var rp := clampf(u / 0.30, 0.0, 1.0)
	_ring.visible = rp < 1.0
	var rr := lerpf(0.2, _radius, 1.0 - pow(1.0 - rp, 2.2))
	_ring.scale = Vector3(rr, 1.0, rr)
	(_ring.material_override as ShaderMaterial).set_shader_parameter(&"progress", rp)
	# Smoke.
	if not _smoke_started and u >= 0.12:
		_smoke_started = true
		_smoke.restart()
		_smoke.emitting = true
