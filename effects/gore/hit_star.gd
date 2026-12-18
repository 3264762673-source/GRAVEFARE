class_name GoreHitStar
extends MeshInstance3D
## FXT-01 pooled camera-facing star (hit starburst or kill energy flash). Lives a fixed number
## of rendered frames, growing and eroding over them. GoreFX owns the pool in GoreFX.tscn.

var serial: int = 0
var _start_frame: int = -1
var _frames: int = 2
var _size: float = 0.3
var _grow: float = 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	top_level = true
	visible = false
	set_process(false)


func is_active() -> bool:
	return _start_frame >= 0


## Shows the star at `pos` for `frame_count` rendered frames. `grow` is the extra scale share
## reached on the last frame (energy flashes expand, hit stars shrink with a negative value).
func play(pos: Vector3, size_m: float, frame_count: int, grow: float, look: Dictionary, play_serial: int) -> void:
	serial = play_serial
	_rng.seed = play_serial * 7919 + 13
	global_transform = Transform3D(Basis.IDENTITY, pos)
	_size = size_m
	_frames = maxi(1, frame_count)
	_grow = grow
	var m := material_override as ShaderMaterial
	for key: String in look:
		m.set_shader_parameter(StringName(key), look[key])
	_start_frame = Engine.get_frames_drawn()
	_apply(0)
	visible = true
	set_process(true)


func kill() -> void:
	_start_frame = -1
	visible = false
	set_process(false)


func _process(_delta: float) -> void:
	var f := Engine.get_frames_drawn() - _start_frame
	if f >= _frames:
		kill()
		return
	_apply(f)


func _apply(frame: int) -> void:
	var k := float(frame) / maxf(float(_frames - 1), 1.0)
	var s := _size * (1.0 + _grow * k) * _rng.randf_range(0.9, 1.1)
	scale = Vector3(s, s, s)
	var m := material_override as ShaderMaterial
	m.set_shader_parameter(&"seed", _rng.randf())
	m.set_shader_parameter(&"fade", 0.0 if _frames <= 2 else k * 0.75)
