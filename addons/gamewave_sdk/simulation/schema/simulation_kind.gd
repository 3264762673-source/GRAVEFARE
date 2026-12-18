@tool
class_name SimulationKind
extends Resource

## Internal immutable-on-registration descriptor for one trusted entity scene.
@export var kind_id: String = ""
@export var scene: PackedScene
@export var model: Script
@export var policy: SyncPolicy
@export var state_schema: SimulationSchema
@export var controls_schema: SimulationSchema
@export var command_schemas: Dictionary[String, SimulationSchema] = {}
@export var event_schemas: Dictionary[String, SimulationSchema] = {}
@export var fingerprint: String = ""
@export var semantic_digest: String = ""
@export var collision_descriptor: Array = []
@export var collision_profile_count: int = 0
@export var historical_collision: bool = false
@export var valid: bool = false
@export var error: String = ""


func command_schema(value: SimCommand) -> SimulationSchema:
	return schema_for_script(value.get_script() if value != null else null, command_schemas)


func event_schema(value: SimEvent) -> SimulationSchema:
	return schema_for_script(value.get_script() if value != null else null, event_schemas)


func descriptor_fingerprint() -> String:
	if state_schema == null or policy == null:
		return ""
	var descriptors: Array = [state_schema.fingerprint,
		controls_schema.fingerprint if controls_schema != null else ""]
	var command_ids: Array = command_schemas.keys()
	command_ids.sort()
	for type_id: String in command_ids:
		descriptors.append(["command", type_id, command_schemas[type_id].fingerprint])
	var event_ids: Array = event_schemas.keys()
	event_ids.sort()
	for type_id: String in event_ids:
		descriptors.append(["event", type_id, event_schemas[type_id].fingerprint])
	return JSON.stringify([kind_id, policy.mode, descriptors, collision_descriptor,
		SimulationSchema.CODEC_REVISION]).sha256_text()


static func schema_for_script(script: Script, schemas: Dictionary[String, SimulationSchema]) -> SimulationSchema:
	if script == null:
		return null
	for schema: SimulationSchema in schemas.values():
		if schema.record_script == script:
			return schema
	return null


func _invalid(message: String) -> SimulationKind:
	error = message
	valid = false
	return self
