extends RefCounted

const Damage := preload("damage.gd")

class State extends MotionState3D:
	var remaining: float = 3.0
	@export_range(1, 100) var damage: int = 10

class Impact extends SimEvent:
	var position: Vector3 = Vector3.ZERO
	var normal: Vector3 = Vector3.UP
	var target: EntityRef = null

static func simulate(state: State, _controls: SimInput, step: SimulationStep) -> void:
	state.remaining -= step.delta
	if state.remaining <= 0.0:
		if step.despawn(step.entity) != OK:
			return
		return
	var destination := state.position + state.velocity * step.delta
	var hit := step.physics.sweep_3d(state.position, destination, 0.1)
	if hit == null:
		return
	if not hit.hit:
		state.position = destination
		return
	state.position = hit.position
	if hit.entity != null:
		var damage := Damage.new()
		damage.amount = state.damage
		if step.command(hit.entity, damage) != OK:
			return
	var impact := Impact.new()
	impact.position = hit.position
	impact.normal = hit.normal
	impact.target = hit.entity
	if step.emit_event(impact) != OK:
		return
	if step.despawn(step.entity) != OK:
		return
