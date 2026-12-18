extends RefCounted

class State extends MotionState3D:
	var open: bool = false

class SetOpen extends SimCommand:
	var open: bool = false

static func apply_command(state: State, command: SimCommand, _step: SimulationStep) -> Error:
	if not command is SetOpen:
		return ERR_INVALID_PARAMETER
	state.open = command.open
	return OK

static func collision_enabled(state: State) -> bool:
	return not state.open
