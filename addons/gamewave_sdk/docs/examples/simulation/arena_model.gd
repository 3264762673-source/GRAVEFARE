extends RefCounted
## Optional low-level motor example, not a port of OpenArena's movement rules.
enum Collider { STANDING, CROUCHED }

class State extends MotionState3D:
	var crouched: bool = false
	var grounded: bool = false
	var ground: EntityRef = null
	var ground_position: Vector3 = Vector3.ZERO
	var ground_orientation: Quaternion = Quaternion.IDENTITY

class Controls extends SimInput:
	@export_range(-1.0, 1.0) var forward: float = 0.0
	@export_range(-1.0, 1.0) var strafe: float = 0.0
	var crouch: bool = false

class Jump extends SimAction:
	pass


static func collision_profile(state: State) -> int:
	return Collider.CROUCHED if state.crouched else Collider.STANDING


static func simulate(state: State, controls: Controls, step: SimulationStep) -> void:
	if controls.crouch:
		state.crouched = true
	elif state.crouched:
		var clearance := step.physics.overlap_3d(state.position, Collider.STANDING)
		if clearance == null: return
		if not clearance.blocked: state.crouched = false
	# Carrier motion uses the same tick's query world during normal simulation
	# and replay. Store only its scoped reference in restorable State.
	if state.grounded and state.ground != null:
		var carrier := step.physics.carrier(state.ground)
		if carrier != null:
			var local := Basis(state.ground_orientation).inverse() * (state.position - state.ground_position)
			var carried := step.physics.trace_3d(state.position,
				carrier.transform * local, collision_profile(state))
			if carried == null: return
			state.position = carried.end_position
	var desired := Vector3(controls.strafe, 0.0, -controls.forward).limit_length()
	state.velocity.x = desired.x * (2.5 if state.crouched else 5.0)
	state.velocity.z = desired.z * (2.5 if state.crouched else 5.0)
	state.velocity.y -= 18.0 * step.delta
	state.grounded = false
	state.ground = null
	var remaining := step.delta
	for plane: int in 4:
		var trace := step.physics.trace_3d(state.position, state.position + state.velocity * remaining, collision_profile(state))
		if trace == null: return
		if trace.start_solid:
			state.velocity = Vector3.ZERO
			return
		state.position = trace.end_position
		if not trace.hit: break
		if trace.contact.normal.dot(Vector3.UP) > 0.7:
			state.grounded = true
			state.ground = trace.contact.entity
			state.ground_position = trace.contact.transform.origin
			state.ground_orientation = trace.contact.transform.basis.get_rotation_quaternion()
		state.velocity = state.velocity.slide(trace.contact.normal)
		remaining *= 1.0 - trace.fraction


static func apply_command(state: State, command: SimCommand, _step: SimulationStep) -> Error:
	if command is Jump:
		if not state.grounded: return ERR_UNAVAILABLE
		state.velocity.y = 6.0
		state.grounded = false
		state.ground = null
		return OK
	return ERR_INVALID_PARAMETER
