extends RefCounted
## Optional game-owned 2D slide/crouch/platform rules using the same query facade.
enum Collider { STANDING, CROUCHED }
class State extends MotionState2D:
	var crouched: bool = false
	var grounded: bool = false
	var ground: EntityRef = null
	var ground_position: Vector2
	var ground_rotation: float = 0.0
	func _init() -> void: position = Vector2(64, 120)
class Controls extends SimInput:
	@export_range(-1.0, 1.0) var horizontal: float = 0.0
	var crouch: bool = false
class Jump extends SimAction:
	pass

static func collision_profile(state: State) -> int:
	return Collider.CROUCHED if state.crouched else Collider.STANDING

static func simulate(state: State, controls: Controls, step: SimulationStep) -> void:
	if controls.crouch:
		state.crouched = true
	elif state.crouched:
		var clearance := step.physics.overlap_2d(state.position, Collider.STANDING)
		if clearance == null: return
		if not clearance.blocked: state.crouched = false
	if state.grounded and state.ground != null:
		var carrier := step.physics.carrier_2d(state.ground)
		if carrier != null:
			var local := Transform2D(state.ground_rotation, state.ground_position).affine_inverse() * state.position
			var carried := step.physics.trace_2d(state.position, carrier.transform * local, collision_profile(state))
			if carried == null: return
			state.position = carried.end_position
	state.velocity.x = controls.horizontal * (60.0 if state.crouched else 120.0)
	state.velocity.y += 600.0 * step.delta
	state.grounded = false
	state.ground = null
	var remaining := step.delta
	for plane: int in 4:
		var trace := step.physics.trace_2d(state.position, state.position + state.velocity * remaining, collision_profile(state))
		if trace == null: return
		if trace.start_solid:
			state.velocity = Vector2.ZERO
			return
		state.position = trace.end_position
		if not trace.hit: break
		if trace.contact.normal.dot(Vector2.UP) > 0.7:
			state.grounded = true
			state.ground = trace.contact.entity
			state.ground_position = trace.contact.transform.origin
			state.ground_rotation = trace.contact.transform.get_rotation()
		state.velocity = state.velocity.slide(trace.contact.normal)
		remaining *= 1.0 - trace.fraction

static func apply_command(state: State, command: SimCommand, _step: SimulationStep) -> Error:
	if command is Jump:
		if not state.grounded: return ERR_UNAVAILABLE
		state.velocity.y = -240.0
		state.grounded = false
		state.ground = null
		return OK
	return ERR_INVALID_PARAMETER
