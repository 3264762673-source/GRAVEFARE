class_name SquadFxFlash
extends MeshInstance3D
## Camera-facing flash carrier (SQ-FX-B): a soft round flash or a pixel star, plus an optional
## short-lived omni light. Used for muzzle flashes, sparks, heal motes and impact puffs.

@export var default_life: float = 0.16

var _life: float = 0.16
var _t: float = 0.0
var _size: float = 0.5
var _energy: float = 2.0
var _light_energy: float = 0.0
var _rng := RandomNumberGenerator.new()
var _mat: ShaderMaterial
var _light: OmniLight3D


func _ready() -> void:
	_mat = material_override as ShaderMaterial
	_light = get_node_or_null(^"Light") as OmniLight3D
	set_process(false)


func play(cfg: Dictionary) -> void:
	if _mat == null:
		_mat = material_override as ShaderMaterial
		_light = get_node_or_null(^"Light") as OmniLight3D
	_life = maxf(float(cfg.get("life", default_life)), 0.02)
	_t = 0.0
	_size = maxf(float(cfg.get("size", 0.5)), 0.02)
	_rng.seed = int(float(cfg.get("seed", 0.0)) * 1000003.0) + 7
	global_position = cfg.get("pos", Vector3.ZERO)
	_mat.set_shader_parameter(&"color_core", cfg.get("color_core", SquadFxLib.WHITE))
	_mat.set_shader_parameter(&"color_edge", cfg.get("color_edge", SquadFxLib.CYAN))
	_mat.set_shader_parameter(&"shape", float(cfg.get("shape", 0.0)))
	_mat.set_shader_parameter(&"points", float(cfg.get("points", 6.0)))
	_mat.set_shader_parameter(&"inner", float(cfg.get("inner", 0.3)))
	_mat.set_shader_parameter(&"soft", float(cfg.get("soft", 0.35)))
	_mat.set_shader_parameter(&"seed", _rng.randf())
	_energy = float(cfg.get("energy", 2.0))
	_mat.set_shader_parameter(&"energy", _energy)
	_light_energy = 0.0
	if _light != null:
		var on: bool = bool(cfg.get("light", false))
		_light.visible = on
		if on:
			_light.light_color = cfg.get("light_color", cfg.get("color_edge", SquadFxLib.CYAN))
			_light.omni_range = float(cfg.get("light_range", 5.0))
			_light_energy = _energy * 0.8
			_light.light_energy = _light_energy
	_apply(0.0)
	visible = true
	set_process(true)


func _process(delta: float) -> void:
	_t += delta
	if _t >= _life:
		queue_free()
		return
	_apply(_t / _life)


func _apply(k: float) -> void:
	var s: float = _size * (1.0 - 0.35 * k)
	scale = Vector3(s, s, s)
	var a: float = 1.0 - k
	if _mat != null:
		_mat.set_shader_parameter(&"energy", _energy * a)
	if _light != null and _light.visible:
		_light.light_energy = _light_energy * a
