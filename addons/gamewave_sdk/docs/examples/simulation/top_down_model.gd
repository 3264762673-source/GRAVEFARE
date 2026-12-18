extends RefCounted
## Game movement and held intent only; no SceneTree, combat or physics queries.
class State extends MotionState2D:
	var active: bool = true
	var speed: float = 120.0
	var fire_held: bool = false
	var aim: Vector2 = Vector2.RIGHT
	func _init() -> void:
		position = Vector2(100, 150)
class Controls extends SimInput:
	@export_range(-1.0, 1.0) var horizontal: float = 0.0
	@export_range(-1.0, 1.0) var vertical: float = 0.0
	var fire: bool = false

static func simulate(state: State, controls: Controls, step: SimulationStep) -> void:
	var move := Vector2(controls.horizontal, controls.vertical).limit_length()
	state.velocity = move * state.speed if state.active else Vector2.ZERO
	state.position = (state.position + state.velocity * step.delta).clamp(Vector2(32, 64), Vector2(600, 400))
	state.fire_held = state.active and controls.fire
	if move.length_squared() > 0.0001: state.aim = move.normalized()
