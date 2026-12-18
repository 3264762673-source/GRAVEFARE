extends Node3D
## The windlass answers the clockkeeper. Every position is seekable, with no
## delta-time accumulation or independent motion when the dialogue is paused.

# Exterior seconds, duration, start and end arm angles in degrees.
const CUTS: Dictionary[StringName, Vector4] = {
	&"call": Vector4(0.0, 3.2, -13.0, -7.0),
	&"promise": Vector4(7.7, 4.5, -7.0, 3.0),
	&"asking": Vector4(17.0, 2.4, 3.0, 24.0),
	&"window": Vector4(25.0, 3.9, 24.0, 31.0),
	&"rear": Vector4(32.5, 3.3, 31.0, 40.0),
	&"correction": Vector4(36.0, 4.3, 40.0, 47.0),
	&"terminus": Vector4(40.3, 3.7, 47.0, 54.0),
	&"returning": Vector4(53.0, 4.2, 52.0, 38.0),
	&"late": Vector4(57.2, 3.6, 38.0, 32.0),
	&"home": Vector4(69.4, 5.2, 28.0, 5.0),
}

@export_range(0.0, 45.0) var winch_speed: float = 19.0
@export_range(0.0, 1.0) var wind: float = 0.8
@onready var _finish: ShaderMaterial = $SolePlates.material_override as ShaderMaterial
@onready var _glass: MeshInstance3D = $Keeper/Glass
@onready var _halo: ShaderMaterial = _glass.material_override as ShaderMaterial
@onready var _signal: MeshInstance3D = $Keeper/Semaphore
@onready var _wheel: MeshInstance3D = $Sheave
@onready var _rest: float = _signal.rotation.z
@onready var _index: float = _wheel.rotation.z


func frame(id: StringName, t: float, dawn: bool) -> void:
	var take: Vector4 = CUTS.get(id, Vector4(0.0, 1.0, 0.0, 0.0))
	var seconds: float = take.x + clampf(t, 0.0, 1.0) * take.y
	var hold: float = smoothstep(16.9, 18.65, seconds)
	var raised: float = smoothstep(27.4, 32.5, seconds)
	var tug: float = smoothstep(17.08, 17.93, seconds) - smoothstep(18.05, 18.38, seconds)
	var gust: float = wind * (0.31 if dawn else 1.0)
	var shake: float = sin(seconds * 4.63) + 0.43 * sin(seconds * 7.18)
	var angle: float = lerpf(take.z, take.w, smoothstep(0.19, 0.79, t))
	_signal.rotation.z = _rest + deg_to_rad(angle + 1.95 * shake * gust + tug * 7.5)
	_wheel.rotation.z = _index + deg_to_rad(winch_speed * (seconds + 5.1 * hold + 3.2 * raised))
	var beat: float = fposmod(seconds, 3.6)
	var pulse: float = smoothstep(0.15, 0.42, beat) - smoothstep(1.23, 2.75, beat)
	var light: float = 0.25 + 0.38 * pulse if dawn else 0.14 + 0.86 * pulse
	_finish.set_shader_parameter(&"morning", 1.0 if dawn else 0.0)
	_finish.set_shader_parameter(&"reply", light)
	_finish.set_shader_parameter(&"seconds", seconds)
	_finish.set_shader_parameter(&"source", _glass.global_position)
	_halo.set_shader_parameter(&"brightness", light * (0.46 if dawn else 1.0))
