class_name SquadTeleporter
extends SquadRunObject
## Teleporter node (design §6): interact to start → the guardian lands nearby → charge for
## `charge_seconds`, advancing only while at least one living standing hero is inside the circle
## → at 100 % with the guardian down the node turns gold → interact again to teleport.
## Publishes SquadEvents teleporter_activated / teleporter_progress / teleporter_charged and
## drives the objective steps through SquadObjectiveState. Final-arena mode has no guardian.
## Bots (SQ-BOT) read group `squad_teleporter`, `charge_radius` and is_charging().

enum State { IDLE, CHARGING, READY, USED }

@export var tuning: SquadRunTuning
## Charge circle radius in metres (bots, HUD and effects read it). Copied from tuning on ready
## unless overridden here (> 0).
@export var charge_radius: float = 18.0
## Seconds between teleporter_progress emissions (HUD refresh rate).
@export var progress_interval: float = 0.1
@export var idle_color: Color = Color(0.3, 0.7, 1.0)
@export var ready_color: Color = Color(1.0, 0.8, 0.25)

var state: State = State.IDLE
var charge: float = 0.0
var inside: bool = false
var guardian: Node3D
var guardian_defeated: bool = false
var _progress_left: float = 0.0


func _ready() -> void:
	add_to_group(&"squad_teleporter")
	if tuning == null:
		tuning = load("res://game/squad/data/run/run_tuning.tres") as SquadRunTuning
	if tuning != null:
		charge_radius = tuning.charge_radius
	_refresh_look()


func ratio() -> float:
	return clampf(charge / maxf(tuning.charge_seconds, 0.01), 0.0, 1.0)


func is_charging() -> bool:
	return state == State.CHARGING and not is_charged()


func is_charged() -> bool:
	return charge >= tuning.charge_seconds


func can_interact(_hero: Node3D) -> bool:
	return state == State.IDLE or state == State.READY


func interact(hero: Node3D) -> bool:
	match state:
		State.IDLE:
			activate()
			return true
		State.READY:
			state = State.USED
			_refresh_look()
			var flow: Node = run_flow()
			if flow != null:
				flow.call(&"teleport_requested", self, hero)
			return true
	return false


func activate() -> void:
	if state != State.IDLE:
		return
	state = State.CHARGING
	charge = 0.0
	guardian_defeated = false
	SquadEvents.teleporter_activated.emit(self)
	var director: Node = get_tree().get_first_node_in_group(&"spawn_director")
	if director != null:
		director.set(&"charging", true)
		guardian = director.call(&"spawn_guardian", self) as Node3D
	if guardian == null:
		guardian_defeated = true
	_set_objective(SquadObjectiveState.STEP_CHARGE, self)
	_refresh_look()


func _physics_process(delta: float) -> void:
	if state != State.CHARGING:
		return
	inside = _hero_inside()
	if inside and not is_charged():
		charge = minf(charge + delta, tuning.charge_seconds)
	if not guardian_defeated and (guardian == null or not is_instance_valid(guardian) or not bool(guardian.call(&"is_alive"))):
		guardian_defeated = true
	var objective: SquadObjectiveState = _objective()
	if objective != null:
		objective.set_progress(ratio(), inside)
	_progress_left -= delta
	if _progress_left <= 0.0 or is_charged():
		_progress_left = progress_interval
		SquadEvents.teleporter_progress.emit(ratio(), inside)
	if is_charged():
		var director: Node = get_tree().get_first_node_in_group(&"spawn_director")
		if director != null:
			director.set(&"charging", false)
		if guardian_defeated:
			state = State.READY
			SquadEvents.teleporter_charged.emit(self)
			_set_objective(SquadObjectiveState.STEP_ENTER, self)
			_refresh_look()
		elif objective != null and objective.main_step() != SquadObjectiveState.STEP_GUARDIAN:
			_set_objective(SquadObjectiveState.STEP_GUARDIAN, guardian)


func _hero_inside() -> bool:
	var r2: float = charge_radius * charge_radius
	for node in get_tree().get_nodes_in_group(&"squad_hero"):
		var hero := node as SquadHero
		if hero == null or not hero.is_alive() or hero.is_downed():
			continue
		var offset: Vector3 = hero.global_position - global_position
		offset.y = 0.0
		if offset.length_squared() <= r2:
			return true
	return false


func _objective() -> SquadObjectiveState:
	return get_tree().get_first_node_in_group(&"squad_objective") as SquadObjectiveState


func _set_objective(step: StringName, target: Node3D) -> void:
	var objective: SquadObjectiveState = _objective()
	if objective != null:
		objective.set_step(step, target)


func prompt_text() -> String:
	match state:
		State.IDLE:
			return GameText.text("squad.prompt.teleporter", "Activate teleporter", {})
		State.READY:
			return GameText.text("squad.prompt.teleport", "Teleport to the next map", {})
	return ""


func _refresh_look() -> void:
	var color: Color = ready_color if state == State.READY or state == State.USED else idle_color
	for path in [^"Beam", ^"Pad"]:
		var mesh: MeshInstance3D = get_node_or_null(path) as MeshInstance3D
		if mesh != null:
			var mat: StandardMaterial3D = mesh.get_surface_override_material(0) as StandardMaterial3D
			if mat != null:
				mat.albedo_color = Color(color, mat.albedo_color.a)
				mat.emission = color
	# SQ-MAT: the PROP-SQ-TELEPORT model glows through its emission mask; tint that glow per state
	# on an instance-local copy of the shared toon material.
	var prop_mesh: MeshInstance3D = get_node_or_null(^"Prop/Model/Mesh") as MeshInstance3D
	if prop_mesh != null and prop_mesh.material_override is ShaderMaterial:
		if not prop_mesh.material_override.resource_local_to_scene:
			prop_mesh.material_override = prop_mesh.material_override.duplicate()
			prop_mesh.material_override.resource_local_to_scene = true
		(prop_mesh.material_override as ShaderMaterial).set_shader_parameter(&"emission_color", color)
	var ring: Node3D = get_node_or_null(^"ChargeRing") as Node3D
	if ring != null:
		ring.visible = state == State.CHARGING
		ring.scale = Vector3(charge_radius, 1.0, charge_radius)
