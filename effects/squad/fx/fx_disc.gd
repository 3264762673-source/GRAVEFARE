class_name SquadFxDisc
extends MeshInstance3D
## Ground disc carrier (SQ-FX-B): a flat plane in XZ drawn with fx_disc.gdshader. One instance
## draws an AoE ring, a filled area or an arc sector; the gameplay size arrives as the node scale
## (scale.x = radius in metres) so the effect can never disagree with the judgement range.
## Configure with play(cfg); it frees itself after `life` seconds.

@export var default_life: float = 0.45

var _life: float = 0.45
var _t: float = 0.0
var _radius: float = 1.0
var _grow: float = 0.0
var _hold: float = 0.4
var _fade_in: float = 0.08
var _energy: float = 1.6
var _spin: float = 0.0
var _yaw: float = 0.0
var _follow: Node3D
var _face_follow: bool = false
var _mat: ShaderMaterial


func _ready() -> void:
	_mat = material_override as ShaderMaterial
	set_process(false)


func play(cfg: Dictionary) -> void:
	if _mat == null:
		_mat = material_override as ShaderMaterial
	_life = maxf(float(cfg.get("life", default_life)), 0.02)
	_t = 0.0
	_radius = maxf(float(cfg.get("radius", 1.0)), 0.01)
	_grow = float(cfg.get("grow", 0.0))
	_hold = clampf(float(cfg.get("hold", 0.4)), 0.0, 1.0)
	_fade_in = maxf(float(cfg.get("fade_in", 0.08)), 0.001)
	_energy = float(cfg.get("energy", 1.6))
	_spin = float(cfg.get("spin", 0.0))
	_yaw = float(cfg.get("yaw", 0.0))
	_follow = cfg.get("follow") as Node3D
	_face_follow = bool(cfg.get("face_follow", false))
	var pos: Vector3 = cfg.get("pos", Vector3.ZERO)
	global_position = pos + Vector3.UP * 0.06
	_mat.set_shader_parameter(&"color", cfg.get("color", SquadFxLib.WHITE))
	_mat.set_shader_parameter(&"color2", cfg.get("color2", SquadFxLib.WHITE))
	_mat.set_shader_parameter(&"style", int(cfg.get("style", 0)))
	_mat.set_shader_parameter(&"ring_inner", float(cfg.get("inner", 0.82)))
	_mat.set_shader_parameter(&"ring_outer", float(cfg.get("outer", 1.0)))
	_mat.set_shader_parameter(&"soft", float(cfg.get("soft", 0.06)))
	_mat.set_shader_parameter(&"angle_a", float(cfg.get("angle_a", -PI)))
	_mat.set_shader_parameter(&"angle_b", float(cfg.get("angle_b", PI)))
	_mat.set_shader_parameter(&"pixels", float(cfg.get("pixels", 0.0)))
	_apply(0.0)
	visible = true
	set_process(true)


## Live parameter update (used by long-lived rings such as the teleporter charge arc).
func set_param(name: StringName, value: Variant) -> void:
	if _mat == null:
		_mat = material_override as ShaderMaterial
	if _mat != null:
		_mat.set_shader_parameter(name, value)


func _process(delta: float) -> void:
	_t += delta
	if _t >= _life:
		queue_free()
		return
	_apply(_t / _life)


func _apply(k: float) -> void:
	if _follow != null:
		if is_instance_valid(_follow):
			global_position = _follow.global_position + Vector3.UP * 0.06
			if _face_follow:
				var f: Vector3 = -_follow.global_transform.basis.z
				f.y = 0.0
				if f.length() > 0.001:
					_yaw = atan2(-f.normalized().z, f.normalized().x)
		else:
			_follow = null
	var s: float = _radius * (1.0 + _grow * k)
	scale = Vector3(s, 1.0, s)
	var a: float
	if _t < _fade_in:
		a = _t / _fade_in
	elif _hold >= 0.999:
		a = 1.0
	else:
		a = 1.0 - clampf((k - _hold) / maxf(1.0 - _hold, 0.001), 0.0, 1.0)
	rotation.y = _yaw + _spin * k
	if _mat != null:
		_mat.set_shader_parameter(&"energy", _energy * a)
		_mat.set_shader_parameter(&"alpha", a)
