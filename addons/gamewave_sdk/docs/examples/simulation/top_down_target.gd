extends RefCounted
## Target rules are game code; SDK commits accepted changes and entity removal.
class State extends MotionState2D:
	var health: int = 100
class Damage extends SimCommand:
	@export_range(1, 100) var amount: int = 25
static func apply_command(state: State, command: SimCommand, step: SimulationStep) -> Error:
	if not command is Damage: return ERR_INVALID_PARAMETER
	state.health = maxi(0, state.health - command.amount)
	if state.health == 0: return step.despawn(step.entity)
	return OK
