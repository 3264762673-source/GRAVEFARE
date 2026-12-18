extends Node3D
## FX-03 pooled muzzle flash: round core on the first rendered frame, star on later frames,
## a flame tongue along the barrel and a short point light. Follows the first-person Muzzle
## node when given (view-model depth compression on), otherwise stays at the supplied transform.

@onready var _core: MeshInstance3D = $Core
@onready var _tongue: MeshInstance3D = $Tongue
@onready var _light: OmniLight3D = $Light
@onready var _original: ShaderMaterial = _core.material_override as ShaderMaterial

## Depth compression used while attached to the first-person weapon (matches ViewModel).
@export_range(0.05, 1.0, 0.05) var view_z_clip_scale: float = 0.6
@export var field_glint: ShaderMaterial

var _field_amount: float = -1.0
var _prof: FxMuzzleProfile = null
var _follow: Node3D = null
var _xform: Transform3D = Transform3D.IDENTITY
var _frame: int = -1
var _start_frame: int = 0
var _light_t: float = -1.0
var _scale: float = 1.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	top_level = true
	stop()


func fire(prof: FxMuzzleProfile, muzzle: Transform3D, follow: Node3D, rnd: float,
		field_amount: float = -1.0) -> void:
	_prof = prof
	_follow = follow
	_field_amount = field_amount if field_glint != null and follow != null else -1.0
	_xform = Transform3D(muzzle.basis.orthonormalized(), muzzle.origin)
	_rng.seed = int(rnd * 1000003.0)
	_scale = 1.0 + _rng.randf_range(-prof.size_jitter, prof.size_jitter)
	_start_frame = Engine.get_frames_drawn()
	_frame = 0
	_light_t = 0.0
	var z := view_z_clip_scale if follow != null else 1.0
	if _field_amount >= 0.0:
		if is_zero_approx(_field_amount):
			stop()
			return
		_core.material_override = field_glint
		_core.scale = Vector3.ONE
		field_glint.set_shader_parameter(&"strength", _field_amount)
		field_glint.set_shader_parameter(&"variation", rnd)
		field_glint.set_shader_parameter(&"z_clip_scale", z)
		_light.light_color = Color("ffdaa8")
		_light.omni_range = minf(prof.light_range, 3.4)
		_apply_frame()
		visible = true
		set_process(true)
		return
	_core.material_override = _original
	for mi: MeshInstance3D in [_core, _tongue]:
		var m := mi.material_override as ShaderMaterial
		m.set_shader_parameter(&"color_core", prof.color_core)
		m.set_shader_parameter(&"color_mid", prof.color_mid)
		m.set_shader_parameter(&"color_edge", prof.color_edge)
		m.set_shader_parameter(&"energy", prof.flash_energy)
		m.set_shader_parameter(&"points", float(prof.star_points))
		m.set_shader_parameter(&"spike_jitter", prof.spike_jitter)
		m.set_shader_parameter(&"z_clip_scale", z)
	_light.light_color = prof.light_color
	_light.omni_range = prof.light_range
	_apply_frame()
	visible = true
	set_process(true)


func stop() -> void:
	visible = false
	_frame = -1
	_light_t = -1.0
	if _light != null:
		_light.light_energy = 0.0
	set_process(false)


func _process(delta: float) -> void:
	if _prof == null:
		stop()
		return
	var frame := Engine.get_frames_drawn() - _start_frame
	if frame != _frame:
		_frame = frame
		_apply_frame()
	if _frame >= _prof.flash_frames:
		_light_t += delta
		var k := 1.0 - _light_t / maxf(_prof.light_fade, 0.001)
		_light.light_energy = _prof.light_energy * maxf(k, 0.0) * 0.6
		if _field_amount >= 0.0:
			_light.light_energy *= _field_amount * 0.19
		if k <= 0.0:
			stop()
			return
	_place()


func _apply_frame() -> void:
	var on := _frame < _prof.flash_frames
	_core.visible = on
	if _field_amount >= 0.0:
		_tongue.hide()
		if on:
			var progress: float = float(_frame) / maxf(1.0, _prof.flash_frames - 1)
			field_glint.set_shader_parameter(&"progress", progress)
			_light.light_energy = _prof.light_energy * _field_amount * lerpf(0.34, 0.13, progress)
			_place()
		return
	_tongue.visible = on and _prof.tongue_length > 0.0
	if not on:
		return
	var core_mat := _core.material_override as ShaderMaterial
	core_mat.set_shader_parameter(&"shape", 0 if _frame == 0 else 1)
	core_mat.set_shader_parameter(&"seed", _rng.randf())
	var tongue_mat := _tongue.material_override as ShaderMaterial
	tongue_mat.set_shader_parameter(&"seed", _rng.randf())
	# Frame 0 is the brightest, round and slightly larger; later frames shrink a little.
	var frame_scale := 1.15 if _frame == 0 else _rng.randf_range(0.8, 1.0)
	var s := _prof.core_size * _scale * frame_scale
	_core.scale = Vector3(s, s, s)
	var tl := _prof.tongue_length * _scale * (0.7 if _frame == 0 else _rng.randf_range(0.85, 1.15))
	var tw := _prof.tongue_width * _scale
	_tongue.scale = Vector3(tw, tw, maxf(tl, 0.001))
	_tongue.rotation.z = _rng.randf_range(0.0, PI)
	_light.light_energy = _prof.light_energy * (1.0 if _frame == 0 else 0.7)
	_place()


func _place() -> void:
	if _follow != null:
		if is_instance_valid(_follow):
			_xform = Transform3D(_follow.global_transform.basis.orthonormalized(), _follow.global_position)
		else:
			_follow = null
	global_transform = _xform
	# The core sits a little in front of the muzzle so it does not cut through the barrel.
	_core.position = Vector3(0, 0, -_prof.core_size * 0.25)
