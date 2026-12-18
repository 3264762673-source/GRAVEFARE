extends RefCounted
## Optional native 2D movement and occupancy preview. No gameplay signals needed.
class State extends MotionState2D:
	var placement_available: bool = false
class Controls extends SimInput:
	@export_range(-1.0, 1.0) var horizontal: float = 0.0
	@export_range(-1.0, 1.0) var vertical: float = 0.0

static func simulate(state: State, controls: Controls, step: SimulationStep) -> void:
	var desired := Vector2(controls.horizontal, controls.vertical).limit_length() * 120.0
	var movement := step.physics.move_2d(state.position, desired, step.delta)
	if movement == null: return
	state.position = movement.position
	state.velocity = movement.velocity
	# This game previews a 16-by-16 placement, 32 units to the right.
	var area := step.physics.overlap_box_2d(
		state.position + Vector2(32, 0), Vector2(-8, -8), Vector2(8, 8))
	if area == null: return
	state.placement_available = not area.blocked
