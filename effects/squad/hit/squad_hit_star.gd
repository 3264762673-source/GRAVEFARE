class_name SquadHitStar
extends MeshInstance3D
## Pooled camera-facing cartoon impact starburst / hit flash (SQ-FX-A). Lives a fixed number of
## rendered frames, growing or eroding over them, so a two-frame hit reads in the real game.

var serial: int = 0

var _start_frame: int = -1
var _frames: int = 2
var _size: float = 0.5
var _grow: float = 0.0
var _material: ShaderMaterial
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	top_level = true
	visible = false
	set_process(false)
	if material_override is ShaderMaterial:
		_material = (material_override as ShaderMaterial).duplicate() as ShaderMaterial
		material_override = _material


func is_active() -> bool:
	return _start_frame >= 0


## Shows the star at `pos` for `frame_count` rendered frames. `look` sets the shader parameters
## (points, color_core/mid/edge, energy, inner, core_share, pixels).
func play(pos: Vector3, size_m: float, frame_count: int, grow: float, look: Dictionary,
		play_serial: int) -> void:
	serial = play_serial
	_rng.seed = play_serial * 7919 + 13
	global_transform = Transform3D(Basis.IDENTITY, pos)
	_size = size_m
	_frames = maxi(1, frame_count)
	_grow = grow
	if _material != null:
		_material.set_shader_parameter(&"seed", _rng.randf())
		for key: String in look:
			_material.set_shader_parameter(StringName(key), look[key])
	_start_frame = Engine.get_frames_drawn()
	_apply(0)
	visible = true
	set_process(true)


func kill() -> void:
	_start_frame = -1
	visible = false
	set_process(false)
	if is_inside_tree():
		queue_free()


func _process(_delta: float) -> void:
	var f: int = Engine.get_frames_drawn() - _start_frame
	if f >= _frames:
		kill()
		return
	_apply(f)


func _apply(frame: int) -> void:
	var k: float = float(frame) / maxf(float(_frames - 1), 1.0)
	var s: float = _size * (1.0 + _grow * k) * _rng.randf_range(0.9, 1.1)
	scale = Vector3(s, s, s)
	if _material != null:
		_material.set_shader_parameter(&"seed", _rng.randf())
		_material.set_shader_parameter(&"fade", 0.0 if _frames <= 2 else k * 0.75)
