extends RefCounted

const Damage := preload("damage.gd")
const Projectile := preload("projectile_model.gd")
const PROJECTILE_SCENE := preload("Projectile.tscn")

enum Gait { WALK = 0, SPRINT = 1 }

class State extends MotionState3D:
	var grounded: bool = false
	var boost_remaining: float = 0.0
	var fire_cooldown: float = 0.0
	@export_range(0, 100) var health: int = 100
	func _init() -> void:
		# Canonical spawn state is independent of the scene's displayed pose.
		position = Vector3(0.0, 1.0, 3.0)

class Controls extends SimInput:
	## Character-local right and forward axes, not world X/Y coordinates.
	@export_range(-1.0, 1.0) var strafe: float = 0.0
	@export_range(-1.0, 1.0) var forward: float = 0.0
	@export var gait: Gait = Gait.WALK

class Jump extends SimAction:
	pass

class Fire extends SimAction:
	## World-space direction captured on the press edge.
	var aim: Vector3 = Vector3.FORWARD

class Damaged extends SimEvent:
	var amount: int = 0
	var remaining_health: int = 0

static func command_types() -> Array[Script]:
	return [Damage]

static func simulate(state: State, controls: Controls, step: SimulationStep) -> void:
	state.boost_remaining = maxf(0.0, state.boost_remaining - step.delta)
	state.fire_cooldown = maxf(0.0, state.fire_cooldown - step.delta)
	var speed := 8.0 if controls.gait == Gait.SPRINT else 5.0
	if state.boost_remaining > 0.0:
		speed *= 1.5
	if state.health == 0:
		speed = 0.0
	var local_direction := Vector3(controls.strafe, 0.0, -controls.forward)
	var direction := state.orientation * local_direction.limit_length()
	state.velocity.x = direction.x * speed
	state.velocity.z = direction.z * speed
	state.velocity.y -= 20.0 * step.delta
	var motion := step.physics.move_3d(state.position, state.velocity, step.delta)
	if motion == null:
		return
	state.position = motion.position
	state.velocity = motion.velocity
	state.grounded = motion.grounded

static func apply_command(state: State, command: SimCommand, step: SimulationStep) -> Error:
	if command is Damage:
		if state.health == 0:
			return ERR_UNAVAILABLE
		var amount := mini(command.amount, state.health)
		state.health -= amount
		if step.is_authority:
			var event := Damaged.new()
			event.amount = amount
			event.remaining_health = state.health
			return step.emit_event(event)
		return OK
	if state.health == 0:
		return ERR_UNAVAILABLE
	if command is Jump:
		if not state.grounded:
			return ERR_UNAVAILABLE
		state.velocity.y = 7.0
		state.grounded = false
		return OK
	if command is Fire:
		if state.fire_cooldown > 0.0 or not command.aim.is_finite() or command.aim.length_squared() < 0.9:
			return ERR_UNAVAILABLE
		state.fire_cooldown = 0.3
		if step.is_authority:
			var shot := Projectile.State.new()
			var direction: Vector3 = command.aim.normalized()
			shot.position = state.position + Vector3.UP * 0.5 + direction * 0.8
			shot.velocity = direction * 28.0
			return step.spawn(PROJECTILE_SCENE, shot)
		return OK
	return ERR_INVALID_PARAMETER
