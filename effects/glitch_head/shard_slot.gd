class_name GlitchShardSlot
extends Node3D
## One pooled burst of glitch shards: pixel squares plus a few mojibake glyphs (one-shot,
## world space). GlitchShards fires the oldest free slot.

var serial: int = 0
var _busy_until: float = -1.0
var _clock: float = 0.0
var _base_squares: int = 0
var _base_glyphs: int = 0

@onready var squares: CPUParticles3D = $Squares
@onready var glyphs: CPUParticles3D = $Glyphs


func _ready() -> void:
	_base_squares = squares.amount
	_base_glyphs = glyphs.amount
	squares.emitting = false
	glyphs.emitting = false


func _process(delta: float) -> void:
	_clock += delta


func is_busy() -> bool:
	return _clock < _busy_until


func fire(pos: Vector3, direction: Vector3, intensity: float, colors: Gradient, budget: float) -> void:
	global_position = pos
	var dir: Vector3 = direction.normalized() if direction.length_squared() > 1e-4 else Vector3.UP
	var k: float = clampf(intensity, 0.1, 1.0)
	# Changing `amount` resets a CPUParticles3D, so set it before restarting.
	var sq_amount: int = maxi(4, int(round(_base_squares * lerpf(0.4, 1.0, k) * budget)))
	var gl_amount: int = maxi(2, int(round(_base_glyphs * lerpf(0.4, 1.0, k) * budget)))
	if squares.amount != sq_amount:
		squares.amount = sq_amount
	if glyphs.amount != gl_amount:
		glyphs.amount = gl_amount
	squares.initial_velocity_max = lerpf(2.5, 5.5, k)
	glyphs.initial_velocity_max = lerpf(1.8, 3.8, k)
	for p: CPUParticles3D in [squares, glyphs]:
		p.direction = (dir + Vector3(0, 0.35, 0)).normalized()
		if colors != null:
			p.color_initial_ramp = colors
		p.speed_scale = 1.0
		p.restart()
		p.emitting = true
	_busy_until = _clock + maxf(squares.lifetime, glyphs.lifetime) + 0.1


func stop() -> void:
	squares.emitting = false
	glyphs.emitting = false
	squares.restart()
	glyphs.restart()
	squares.emitting = false
	glyphs.emitting = false
	_busy_until = -1.0


func set_hold(held: bool) -> void:
	squares.speed_scale = 0.0 if held else 1.0
	glyphs.speed_scale = 0.0 if held else 1.0
