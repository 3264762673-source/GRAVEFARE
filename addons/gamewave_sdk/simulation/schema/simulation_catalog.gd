@tool
class_name SimulationCatalog
extends Resource

## Trusted generated content. A network kind ID only selects an existing entry.
const PATH := "res://gamewave_generated/simulation_catalog.tres"
const PROTOCOL_VERSION: int = 3

@export var protocol_version: int = PROTOCOL_VERSION
@export var kinds: Array[SimulationKind] = []
@export var collision_backends: Dictionary[PackedScene, String] = {}
@export var fingerprint: String = ""
@export var valid: bool = false
@export var error: String = ""


static func load_packaged() -> SimulationCatalog:
	if not ResourceLoader.exists(PATH):
		return null
	var resource := ResourceLoader.load(PATH)
	if not resource is SimulationCatalog:
		return SimulationCatalog.new()._invalid("The packaged simulation catalog has the wrong resource type")
	resource.validate_catalog()
	return resource


## Compiled Script metadata survives export. This validation performs no runtime
## filesystem discovery and never loads a resource named by a network packet.
func validate_catalog() -> Error:
	if protocol_version != PROTOCOL_VERSION or kinds.size() > SimulationCatalogBuilder.MAX_KINDS:
		_invalid("Unsupported generated simulation catalog profile")
		return ERR_INVALID_DATA
	var identities: Dictionary[String, bool] = {}
	var descriptor: Array = [PROTOCOL_VERSION]
	for kind: SimulationKind in kinds:
		if kind == null or not kind.valid or kind.kind_id.is_empty() or identities.has(kind.kind_id) \
				or kind.model == null or kind.scene == null or kind.policy == null or not kind.policy._valid():
			_invalid("Invalid or duplicate packaged simulation kind")
			return ERR_INVALID_DATA
		identities[kind.kind_id] = true
		if not _scene_matches(kind):
			_invalid("%s: packaged scene binding, policy or collision differs from its generated catalog" % kind.scene.resource_path)
			return ERR_INVALID_DATA
		var schemas: Array[SimulationSchema] = [kind.state_schema]
		if kind.controls_schema != null: schemas.append(kind.controls_schema)
		schemas.append_array(kind.command_schemas.values())
		schemas.append_array(kind.event_schemas.values())
		for schema: SimulationSchema in schemas:
			if schema == null or not schema.valid or schema.record_script == null:
				_invalid("%s: packaged record class is missing; rebuild both game roles" % kind.scene.resource_path)
				return ERR_INVALID_DATA
			var actual := SimulationSchema.from_script(schema.record_script, schema.category, schema.type_id)
			if not actual.valid or actual.fingerprint != schema.fingerprint:
				_invalid("%s: packaged schema is stale; run the normal SDK import/build" % kind.scene.resource_path)
				return ERR_INVALID_DATA
			if actual.fields.size() != schema.fields.size():
				_invalid("Packaged simulation field descriptors do not match their schema")
				return ERR_INVALID_DATA
			for index: int in actual.fields.size():
				if schema.fields[index] == null or actual.fields[index].descriptor() != schema.fields[index].descriptor():
					_invalid("Packaged simulation field constraints are stale")
					return ERR_INVALID_DATA
			schema._native_layout_bounded = actual._native_layout_bounded
			schema._value_only_fields = actual._value_only_fields
			schema._remote_grid = actual._remote_grid
			schema._remote_grid_bytes = actual._remote_grid_bytes
			schema._checkpoint_fingerprint = actual._checkpoint_fingerprint
			# Bind nested classes from the verified local model after reload. Inner
			# Script objects are not serialized or selected by received payloads.
			if not actual._native_layout_bounded: schema.fields = actual.fields
			if not schema._resolve_accessors():
				_invalid("Missing generated simulation accessors; rebuild both game roles")
				return ERR_INVALID_DATA
			var metadata := schema._accessors.get_script_constant_map()
			if metadata.get("REVISION") != preload("simulation_accessors.gd").REVISION \
					or metadata.get("FINGERPRINT") != schema.fingerprint or metadata.get("Record") != schema.record_script:
				_invalid("Generated simulation accessor identity is stale")
				return ERR_INVALID_DATA
			for method: StringName in [&"valid", &"values", &"same", &"matches", &"flat", &"checked_flat", &"checked_copy", &"from_values", &"from_flat"]:
				if not schema._accessors.has_method(method):
					_invalid("Generated simulation accessor methods are stale")
					return ERR_INVALID_DATA
		if kind.descriptor_fingerprint() != kind.fingerprint:
			_invalid("Packaged simulation policy/collision descriptor is stale")
			return ERR_INVALID_DATA
		if kind.semantic_digest.length() != 64:
			_invalid("%s: missing generated model descriptor" % kind.scene.resource_path)
			return ERR_INVALID_DATA
		descriptor.append([kind.kind_id, kind.fingerprint, kind.semantic_digest])
	if collision_backends.size() > 1024:
		_invalid("Too many packaged collision backends")
		return ERR_INVALID_DATA
	for scene: PackedScene in collision_backends:
		if scene == null or not SimulationCatalogBuilder._is_collision_backend(scene.get_state()) \
				or not SimulationCatalogBuilder._backend_script_valid(SimulationCatalogBuilder._property(scene.get_state(), 0, "script", null)) \
				or collision_backends[scene].length() != 64:
			_invalid("Invalid packaged collision backend")
			return ERR_INVALID_DATA
	if not collision_backends.is_empty(): descriptor.append(_backend_descriptor())
	if JSON.stringify(descriptor).sha256_text() != fingerprint:
		_invalid("The packaged simulation catalog fingerprint is invalid")
		return ERR_INVALID_DATA
	valid = true
	error = ""
	return OK


static func _scene_matches(kind: SimulationKind) -> bool:
	# Inspect only this trusted packaged SceneState; no constructors, source
	# reads, filesystem discovery or packet-provided resource names are used.
	var state := kind.scene.get_state()
	var bindings := SimulationCatalogBuilder._binding_nodes(state)
	if SimulationCatalogBuilder._has_inherited_binding(state) or bindings.size() != 1 \
			or state.get_node_path(bindings[0], true) != NodePath("."): return false
	if SimulationCatalogBuilder._property(state, 0, "metadata/%s" % SimulationCatalogBuilder.KIND_METADATA, "") != kind.kind_id:
		return false
	if SimulationCatalogBuilder._property(state, bindings[0], "model", null) != kind.model: return false
	var policy: Variant = SimulationCatalogBuilder._property(state, bindings[0], "policy", SyncPolicy.player_motion())
	if not policy is SyncPolicy or not policy._valid() or policy.mode != kind.policy.mode: return false
	var profiles: Array = SimulationCatalogBuilder._property(state, bindings[0], "collision_profiles", [])
	var profiles_2d: Array = SimulationCatalogBuilder._property(state, bindings[0], "collision_profiles_2d", [])
	if profiles.size() + profiles_2d.size() != kind.collision_profile_count or SimulationCatalogBuilder._property(
			state, bindings[0], "historical_collision", false) != kind.historical_collision: return false
	return SimulationCatalogBuilder._collision_descriptor(state, bindings[0]) == kind.collision_descriptor


func for_scene(value: PackedScene) -> SimulationKind:
	if value == null:
		return null
	for kind: SimulationKind in kinds:
		if kind.scene == value or (not value.resource_path.is_empty() \
				and kind.scene.resource_path == value.resource_path):
			return kind
	return null


func for_id(value: String) -> SimulationKind:
	for kind: SimulationKind in kinds:
		if kind.kind_id == value:
			return kind
	return null


func command_schema(value: SimCommand) -> SimulationSchema:
	for kind: SimulationKind in kinds:
		var schema := kind.command_schema(value)
		if schema != null:
			return schema
	return null


func _invalid(message: String) -> SimulationCatalog:
	valid = false
	error = message
	return self


func _backend_descriptor() -> Array:
	var entries: Array = []
	var entries_2d: Array = []
	for scene: PackedScene in collision_backends:
		var script: Script = SimulationCatalogBuilder._property(scene.get_state(), 0, "script", null)
		if SimulationSchema.derives(script, preload("../collision_backend_2d.gd")):
			entries_2d.append([scene.resource_path, collision_backends[scene]])
		else: entries.append([scene.resource_path, collision_backends[scene]])
	entries.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	if entries_2d.is_empty(): return ["collision_backends_3d", 1, entries]
	entries_2d.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	return ["collision_backends", 2, ["3d", entries], ["2d", entries_2d]]

func accepts_backend(backend: CollisionBackend3D) -> bool:
	return _accepts_backend(backend, backend.geometry)

func accepts_backend_2d(backend: CollisionBackend2D) -> bool:
	return _accepts_backend(backend, backend.geometry)

func _accepts_backend(backend: Node, geometry: Resource) -> bool:
	for scene: PackedScene in collision_backends:
		if scene.resource_path != backend.scene_file_path: continue
		var state := scene.get_state()
		return SimulationCatalogBuilder._property(state, 0, "script", null) == backend.get_script() \
			and SimulationCatalogBuilder._property(state, 0, "geometry", null) == geometry
	return false
