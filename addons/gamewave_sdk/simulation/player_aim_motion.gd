## Optional aim model; does not extend the wire schema of PlayerMotion3D.Controls.
class_name PlayerAimMotion
extends RefCounted

## Server-only stop command.
const Stop = PlayerMotion3D.Stop
## Server-only activation after the Character entry barrier.
const Enter = PlayerMotion3D.Enter

## Aim state replicated to observers.
class State extends PlayerMotion3D.State:
	## Camera yaw/pitch; positive pitch looks up.
	var look := Vector2.ZERO

## Opt-in continuous aim inputs.
class Controls extends PlayerMotion3D.Controls:
	## Camera yaw/pitch in radians.
	var look := Vector2.ZERO

## Validate finite movement and bounded view intent before simulation.
static func validate_controls(controls: Controls) -> Error:
	if PlayerMotion3D.validate_controls(controls) != OK: return ERR_INVALID_PARAMETER
	return OK if controls.look.is_finite() and absf(controls.look.x) <= PI and absf(controls.look.y) < PI / 2 else ERR_INVALID_PARAMETER

## Reuse movement and collision; heading is server simulated, never a local transform write.
static func simulate(state: State, controls: Controls, step: SimulationStep) -> void:
	PlayerMotion3D.simulate(state, controls, step)
	if state.movement_enabled and state.entry_active:
		state.look = controls.look
		state.orientation = Quaternion(Vector3.UP, state.look.x + PI)

## Keep pending aim entities outside the simulation collision set.
static func collision_enabled(state: State) -> bool:
	return PlayerMotion3D.collision_enabled(state)

## Reuse authoritative lifecycle command application.
static func apply_command(state: State, command: SimCommand, step: SimulationStep) -> Error:
	return PlayerMotion3D.apply_command(state, command, step)
