## Optional replayable 3D walking/jumping equations for game-owned Typed models.
## A reusable implementation, not a required Player interface. Custom 2D/3D models
## can use EntitySync without this helper or the avatar lifecycle component.
class_name PlayerMotion3D
extends RefCounted

## Shared default tuning. Definitions may override these before entry on both endpoints.
const DEFAULT_WALK_SPEED := 12.0
## Default running speed in world units per second.
const DEFAULT_RUN_SPEED := 18.0
## Default initial upward jump velocity.
const DEFAULT_JUMP_SPEED := 15.1
## Default upward-flight deceleration in units per second squared.
const DEFAULT_RISE_GRAVITY := 64.0
## Default falling acceleration in units per second squared.
const DEFAULT_FALL_GRAVITY := 100.0
## Ground contact is a probe, not airborne acceleration. Bound its slope drag.
const MAX_FLOOR_CONTACT_ACCELERATION := 62.0

## Replayed walking/jumping state; a game's Typed State may extend it with its own fields.
class State extends MotionState3D:
	## Whether the last simulated move ended on the floor.
	var grounded: bool = false
	## Jump input of the previous step; a jump starts only on a new press.
	var jump_held: bool = false
	## Cleared by the Stop command: horizontal velocity eases to zero and there are no
	## jumps or turning; gravity and collision still apply.
	var movement_enabled: bool = true
	## Set by the Enter command; until then [method PlayerMotion3D.simulate] does
	## nothing and [method PlayerMotion3D.collision_enabled] returns false.
	var entry_active: bool = false
	## Whether a grounded jump press starts a jump.
	var jump_enabled: bool = true
	## When standing still on the floor, hold position instead of drifting down a slope.
	var floor_stop_on_slope: bool = true
	## Horizontal target speed at full stick without run, in world units per second.
	var walk_speed: float = PlayerMotion3D.DEFAULT_WALK_SPEED
	## Horizontal target speed at full stick while run is held, in world units per second.
	var run_speed: float = PlayerMotion3D.DEFAULT_RUN_SPEED
	## How quickly the orientation turns toward horizontal velocity, per second.
	var turn_response: float = 16.0
	## Initial upward velocity of a jump, in world units per second.
	var jump_speed: float = PlayerMotion3D.DEFAULT_JUMP_SPEED
	## Downward acceleration while rising, in units per second squared.
	var rise_gravity: float = PlayerMotion3D.DEFAULT_RISE_GRAVITY
	## Downward acceleration while falling, in units per second squared; falling speed
	## is capped at 45 units per second.
	var fall_gravity: float = PlayerMotion3D.DEFAULT_FALL_GRAVITY

## Movement intent of one step; a game's Typed Controls may extend it.
class Controls extends SimInput:
	## Stick vector mapped to world X and Z (its length scales the speed), at most 1
	## ([method PlayerMotion3D.validate_controls] rejects longer or non-finite values).
	var move: Vector2 = Vector2.ZERO
	## Hold to use the State's [code]run_speed[/code] instead of [code]walk_speed[/code].
	var run: bool = false
	## Held jump input; a new press on the floor starts one jump when movement and
	## jumping are enabled.
	var jump: bool = false

## Server-only commands; neither is a client SimAction.
const Stop := preload("player_stop.gd")

const Enter := preload("player_enter.gd")

## Shared commands used when this preset is bound directly as the Player model.
static func command_types() -> Array[Script]:
	return [Enter, Stop]

## Reject non-finite or over-length movement intent.
static func validate_controls(controls: Controls) -> Error:
	return OK if controls.move.is_finite() and controls.move.length() <= 1.001 else ERR_INVALID_PARAMETER

## Advance velocity and the jump edge by one fixed simulation step.
static func accelerate(state: State, controls: Controls, delta: float) -> void:
	var stick := controls.move.limit_length()
	var speed := state.run_speed if controls.run else state.walk_speed
	var target := Vector3(stick.x, 0.0, stick.y) * speed if state.movement_enabled else Vector3.ZERO
	state.velocity.x = move_toward(state.velocity.x, target.x, 55.0 * delta)
	state.velocity.z = move_toward(state.velocity.z, target.z, 55.0 * delta)
	if state.grounded and controls.jump and not state.jump_held and state.movement_enabled and state.jump_enabled:
		state.velocity.y = state.jump_speed
	elif not state.grounded:
		state.velocity.y = maxf(state.velocity.y - (state.rise_gravity if state.velocity.y > 0.0 else state.fall_gravity) * delta, -45.0)
	else:
		# Retain enough contact bias for shallow sweeps, but do not project the
		# stronger airborne fall gravity into downhill drag on a walkable slope.
		state.velocity.y = -maxf(0.1, minf(state.fall_gravity, MAX_FLOOR_CONTACT_ACCELERATION) * delta)
	state.jump_held = controls.jump

## Turn toward horizontal velocity using replayed orientation and step delta.
static func face_motion(state: State, delta: float) -> void:
	var horizontal := state.velocity.slide(Vector3.UP)
	if state.movement_enabled and horizontal.length() > 0.2:
		var yaw := state.orientation.get_euler().y
		yaw = lerp_angle(yaw, atan2(horizontal.x, horizontal.z), 1.0 - exp(-maxf(0.0, state.turn_response) * delta))
		state.orientation = Quaternion(Vector3.UP, yaw)

## Advance an active game State through the SDK physics context.
static func simulate(state: State, controls: Controls, step: SimulationStep) -> void:
	# Entry is committed by a server transaction before motion starts.
	if not state.entry_active: return
	accelerate(state, controls, step.delta)
	var hold_floor := state.grounded and state.floor_stop_on_slope and state.velocity.y <= 0.0 and state.velocity.slide(Vector3.UP).is_zero_approx()
	var motion := step.physics.move_character_3d(state.position, state.velocity, step.delta)
	if motion == null: return
	# A downward contact probe must not become downhill locomotion while idle.
	# Query first: if contact is lost, gravity proceeds normally.
	if hold_floor and motion.grounded:
		# Collision separation is mandatory even when slope drift is suppressed.
		state.position += motion.recovery
		state.velocity = Vector3.ZERO
	else:
		state.position = motion.position
		state.velocity = motion.velocity
	state.grounded = motion.grounded
	face_motion(state, step.delta)

## Entry activation controls whether this model contributes a collision proxy.
static func collision_enabled(state: State) -> bool:
	return state.entry_active

## Apply shared server-only entry/stop commands; reject other command types.
static func apply_command(state: State, command: SimCommand, _step: SimulationStep) -> Error:
	if command is Enter:
		state.entry_active = true
		return OK
	if command is Stop:
		state.movement_enabled = false
		return OK
	return ERR_INVALID_PARAMETER
