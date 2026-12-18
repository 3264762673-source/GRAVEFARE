extends RefCounted
## Optional hitscan example. Weapon policy and damage remain game rules.
const Damage := preload("damage.gd")
class State extends MotionState3D:
	@export_range(0, 100) var health: int = 100
	var fire_cooldown: float = 0.0
class Controls extends SimInput:
	## World-space horizontal axes for this top-down example.
	@export_range(-1.0, 1.0) var horizontal: float = 0.0
	@export_range(-1.0, 1.0) var vertical: float = 0.0
class Fire extends SimAction:
	## Captured world-space unit direction; no client timestamp.
	var aim: Vector3 = Vector3.FORWARD

static func command_types() -> Array[Script]: return [Damage]

static func simulate(state: State, controls: Controls, step: SimulationStep) -> void:
	state.fire_cooldown = maxf(0.0, state.fire_cooldown - step.delta)
	state.velocity = Vector3(controls.horizontal, 0, controls.vertical).limit_length() * 5.0 if state.health > 0 else Vector3.ZERO
	state.position += state.velocity * step.delta

static func apply_command(state: State, command: SimCommand, step: SimulationStep) -> Error:
	if command is Damage:
		state.health = maxi(0, state.health - command.amount)
		return OK
	if not command is Fire or state.health == 0 or state.fire_cooldown > 0.0 \
			or not command.aim.is_finite() or not command.aim.is_normalized(): return ERR_UNAVAILABLE
	state.fire_cooldown = 0.25
	if not step.is_authority: return OK
	var history := step.history.for_action()
	if not history.available: return ERR_UNAVAILABLE
	var brackets := history.samples(step.entity)
	if brackets == null: return ERR_UNAVAILABLE
	var before := brackets.before as State
	var after := brackets.after as State
	var muzzle := before.position.lerp(after.position, brackets.weight)
	# A small box is this example's weapon shape, not a universal hitscan rule.
	var hit := history.trace_box_3d(muzzle, muzzle + command.aim * 100.0,
		-Vector3.ONE * 0.01, Vector3.ONE * 0.01)
	if hit == null: return ERR_UNAVAILABLE
	if hit.hit and hit.contact.entity != null: return step.command(hit.contact.entity, Damage.new())
	return OK
