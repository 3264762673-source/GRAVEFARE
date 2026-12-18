extends Node3D
## The brake releases one bank of dampers. The core feeds the outer
## panes even if the player takes the direct route past the brake.
## The mission supplies its clock, including pause and briefing holds.

@export_range(0.5, 2.0, 0.05) var running_speed: float = 1.45
@export_range(0.5, 3.0, 0.1) var run_up_seconds: float = 1.6

var _elapsed: float = 0.0
var _angle: float = 0.0
var _speed: float = 0.0
var _feed: float = 0.0

@onready var _enamel: ShaderMaterial = $Head.material_override


func pose(delta: float, released: bool, loaded: bool) -> void:
	if not released and not loaded:
		return
	_elapsed += delta
	var speed: float = running_speed * (1.0 if loaded else 0.63)
	var previous: float = _speed
	_speed = move_toward(_speed, speed, delta * running_speed / run_up_seconds)
	_angle = fposmod(_angle + delta * (previous + _speed) * 0.5, TAU)
	_feed = move_toward(_feed, 1.0 if loaded else 0.0, delta * 1.27)
	var inside: float = smoothstep(0.04, 0.46, _elapsed)
	var outside: float = smoothstep(0.1, 1.0, _feed)
	_enamel.set_shader_parameter(&"drive", Vector4(cos(_angle), sin(_angle), inside, outside))
