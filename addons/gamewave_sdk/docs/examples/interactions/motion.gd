extends RefCounted
## Minimal stationary spatial state; the game still owns shared pickup rules.
class State extends MotionState3D:
	pass
class Controls extends SimInput:
	pass
static func simulate(_state: State, _controls: Controls, _step: SimulationStep) -> void:
	pass
