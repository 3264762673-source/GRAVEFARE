class_name SquadFxBeam
extends MeshInstance3D
## Beam / tracer / pillar carrier (SQ-FX-B): a cylinder with the fx_beam shader, oriented from
## `from` to `to`. Vertical light pillars, horizontal tracers and rising bars share it.

@export var default_life: float = 0.25

var _life: float = 0.25
var _t: float = 0.0
var _radius: float = 0.1
var _energy: float = 1.8
var _mat: ShaderMaterial
var _follow: Node3D
var _follow_offset: Vector3 = Vector3.ZERO


func _ready() -> void:
	_mat = material_override as ShaderMaterial
	set_process(false)


func play(cfg: Dictionary) -> void:
	if _mat == null:
		_mat = material_override as ShaderMaterial
	_life = maxf(float(cfg.get("life", default_life)), 0.02)
	_t = 0.0
	_radius = maxf(float(cfg.get("radius", 0.1)), 0.01)
	_energy = float(cfg.get("energy", 1.8))
	var from: Vector3 = cfg.get("from", Vector3.ZERO)
	var to: Vector3 = cfg.get("to", from + Vector3.UP)
	var dir: Vector3 = to - from
	var length: float = maxf(dir.length(), 0.01)
	global_transform = Transform3D(SquadFxLib.orient_y(dir), (from + to) * 0.5)
	scale = Vector3(_radius, length, _radius)
	_follow = cfg.get("follow") as Node3D
	if _follow != null and is_instance_valid(_follow):
		_follow_offset = global_position - _follow.global_position
	_mat.set_shader_parameter(&"color", cfg.get("color", SquadFxLib.CYAN))
	_mat.set_shader_parameter(&"color_tip", cfg.get("color_tip", SquadFxLib.WHITE))
	_mat.set_shader_parameter(&"head_pos", float(cfg.get("head_pos", 0.0)))
	_mat.set_shader_parameter(&"fade_pow", float(cfg.get("fade_pow", 1.0)))
	_mat.set_shader_parameter(&"edge_glow", float(cfg.get("edge_glow", 0.0)))
	_mat.set_shader_parameter(&"soft_radius", float(cfg.get("soft_radius", 0.75)))
	_mat.set_shader_parameter(&"energy", _energy)
	_apply(0.0)
	visible = true
	set_process(true)


## Live parameter update (long-lived beacons).
func set_param(name: StringName, value: Variant) -> void:
	if _mat == null:
		_mat = material_override as ShaderMaterial
	if _mat != null:
		_mat.set_shader_parameter(name, value)


func _process(delta: float) -> void:
	if _follow != null:
		if is_instance_valid(_follow):
			global_position = _follow.global_position + _follow_offset
		else:
			_follow = null
	_t += delta
	if _t >= _life:
		queue_free()
		return
	_apply(_t / _life)


func _apply(k: float) -> void:
	var a: float = 1.0 - k
	if _mat != null:
		_mat.set_shader_parameter(&"energy", _energy * a)
