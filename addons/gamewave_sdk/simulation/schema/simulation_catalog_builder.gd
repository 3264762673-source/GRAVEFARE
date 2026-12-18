@tool
class_name SimulationCatalogBuilder
extends RefCounted

## Build-time discovery from explicit trusted PackedScenes, without instantiation.
const KIND_METADATA := "_gamewave_simulation_kind_id"
const MAX_KINDS := 1024
const MAX_DEPENDENCIES := 512
const MANIFEST_PATH := "res://gamewave_generated/simulation_catalog_manifest.json"
const ENTITY_SYNC_PATH := "res://addons/gamewave_sdk/simulation/entity_sync.gd"
const SIM_COMMAND := preload("../contracts/sim_command.gd")
const SIM_EVENT := preload("../contracts/sim_event.gd")
const SIM_INPUT := preload("../contracts/sim_input.gd")
const COLLISION_BACKEND := preload("../collision_backend_3d.gd")
const COLLISION_BACKEND_2D := preload("../collision_backend_2d.gd")
const SIM_STATE := preload("../contracts/sim_state.gd")


## Builds a complete catalog. Only the editor's verified dependency cache may
## supply unchanged kinds; identities are still checked across the full input.
static func build(scenes: Array[PackedScene], assign_missing_ids: bool = false,
		reusable_kinds: Dictionary[PackedScene, SimulationKind] = {}) -> SimulationCatalog:
	var catalog := SimulationCatalog.new()
	if scenes.size() > MAX_KINDS:
		return catalog._invalid("The typed scene catalog exceeds %d kinds" % MAX_KINDS)
	var identities: Dictionary[String, String] = {}
	var paths: Dictionary[String, bool] = {}
	var known_paths: Dictionary[String, String] = {}
	if assign_missing_ids and FileAccess.file_exists(MANIFEST_PATH):
		var parser := JSON.new()
		if parser.parse(FileAccess.get_file_as_string(MANIFEST_PATH)) == OK \
				and parser.data is Dictionary and parser.data.get("scenes") is Dictionary:
			for identity: Variant in parser.data.scenes:
				if identity is String and parser.data.scenes[identity] is String:
					known_paths[identity] = parser.data.scenes[identity]
	for original: PackedScene in scenes:
		if original == null:
			return catalog._invalid("The trusted scene list contains an absent scene")
		if not original.resource_path.is_empty() and paths.has(original.resource_path):
			continue
		paths[original.resource_path] = true
		var scene := original
		var state := scene.get_state()
		if _has_inherited_binding(state):
			return catalog._invalid("%s: inherited EntitySync bindings are unsupported; save a standalone typed entity scene" % scene.resource_path)
		if _is_collision_backend(state):
			var backend_script: Script = _property(state, 0, "script", null)
			if not _backend_script_valid(backend_script):
				return catalog._invalid("Collision backend must keep configuration in geometry and inherit SDK tree registration")
			var semantic := _semantic_digest(backend_script)
			if semantic.is_empty(): return catalog._invalid("Collision backend requires static source dependencies")
			var data: Variant = _backend_data(_property(state, 0, "geometry", null), [], 0)
			if data == null: return catalog._invalid("Collision geometry must be finite, acyclic exported Resource data")
			var digest := JSON.stringify([semantic, data]).sha256_text()
			catalog.collision_backends[scene] = digest
		var bindings := _binding_nodes(state)
		if bindings.is_empty():
			continue
		if bindings.size() != 1 or state.get_node_path(bindings[0], true) != NodePath("."):
			return catalog._invalid("%s: EntitySync must be exactly one direct child of the entity root" % scene.resource_path)
		var identity := str(_property(state, 0, "metadata/%s" % KIND_METADATA, ""))
		# A known original still exists: this new path is a duplicate, not a
		# rename. Assign it a fresh kind. Ambiguous copied metadata without an
		# existing catalog is rejected below and has an explicit editor repair.
		var duplicated := assign_missing_ids and known_paths.has(identity) \
			and known_paths[identity] != scene.resource_path \
			and FileAccess.file_exists(known_paths[identity])
		if duplicated:
			identity = ""
		if identity.is_empty() and assign_missing_ids:
			identity = _new_identity()
			if not _write_identity(scene.resource_path, identity):
				return catalog._invalid("%s: could not persist typed identity; save the scene and import again" % scene.resource_path)
			scene = ResourceLoader.load(scene.resource_path, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE_DEEP) as PackedScene
			state = scene.get_state()
		if identity.is_empty():
			return catalog._invalid("%s: typed scene metadata is missing; run the normal SDK import/build" % scene.resource_path)
		if identity.length() > 128 or identities.has(identity):
			return catalog._invalid("%s: duplicate typed scene identity (also %s); use Repair duplicated simulation scene in the SDK menu" % [scene.resource_path, identities.get(identity, "")])
		identities[identity] = scene.resource_path
		var kind: SimulationKind = reusable_kinds.get(scene)
		if kind == null or kind.scene != scene or kind.kind_id != identity:
			kind = _build_kind(scene, bindings[0], identity)
		if not kind.valid:
			return catalog._invalid("%s: %s" % [scene.resource_path, kind.error])
		catalog.kinds.append(kind)
	catalog.kinds.sort_custom(func(a: SimulationKind, b: SimulationKind) -> bool:
		return a.kind_id < b.kind_id)
	var descriptor: Array = [SimulationCatalog.PROTOCOL_VERSION]
	for kind: SimulationKind in catalog.kinds:
		descriptor.append([kind.kind_id, kind.fingerprint, kind.semantic_digest])
	if not catalog.collision_backends.is_empty(): descriptor.append(catalog._backend_descriptor())
	catalog.fingerprint = JSON.stringify(descriptor).sha256_text()
	if not _generate_accessors(catalog):
		return catalog._invalid("Cannot generate native simulation accessor bundles; rebuild the project")
	catalog.valid = true
	return catalog


static func _generate_accessors(catalog: SimulationCatalog) -> bool:
	var groups: Dictionary[String, Array] = {}
	var source_digests: Dictionary[String, String] = {}
	for kind: SimulationKind in catalog.kinds:
		source_digests[kind.model.resource_path] = kind.semantic_digest
		var schemas: Array[SimulationSchema] = [kind.state_schema]
		if kind.controls_schema != null: schemas.append(kind.controls_schema)
		schemas.append_array(kind.command_schemas.values())
		schemas.append_array(kind.event_schemas.values())
		for schema: SimulationSchema in schemas:
			if schema.declaring_script == null or schema.declaring_script.resource_path.is_empty(): return false
			var path := schema.declaring_script.resource_path
			if not groups.has(path): groups[path] = []
			groups[path].append(schema)
	var bundles: Dictionary[String, Script] = {}
	for path: String in groups:
		var schemas: Array[SimulationSchema] = []
		schemas.assign(groups[path])
		var bundle: Script = preload("simulation_accessors.gd").generate_bundle(schemas, source_digests.get(path, ""))
		if bundle == null: return false
		bundles[path] = bundle
	for path: String in groups:
		for schema: SimulationSchema in groups[path]:
			schema._accessor_bundle = bundles[path]
			schema._accessors = null
			if not schema._resolve_accessors(): return false
	return true


static func _build_kind(scene: PackedScene, binding_index: int, identity: String) -> SimulationKind:
	var kind := SimulationKind.new()
	kind.scene = scene
	kind.kind_id = identity
	var state := scene.get_state()
	var model_value: Variant = _property(state, binding_index, "model", null)
	kind.model = model_value if model_value is Script else null
	var selected: Variant = _property(state, binding_index, "policy", SyncPolicy.player_motion())
	kind.policy = selected.copy() if selected is SyncPolicy else null
	if kind.model == null or kind.policy == null or not kind.policy._valid():
		return kind._invalid("Typed binding needs a model Script and a supported SyncPolicy")
	var root_value: Variant = _property(state, 0, "script", null)
	var root_script: Script = root_value if root_value is Script else null
	if root_script != null:
		for method: Dictionary in root_script.get_script_method_list():
			if str(method.name) in ["_move_state", "_move_data", "_move_input", "_move_tick"]:
				return kind._invalid("EntitySync and legacy _move_* callbacks cannot own the same entity")
	var constants := kind.model.get_script_constant_map()
	var state_value: Variant = constants.get("State", null)
	var state_script: Script = state_value if state_value is Script else null
	if state_script == null:
		return kind._invalid("The typed model must declare inner State")
	kind.state_schema = SimulationSchema.from_script(state_script, "state", "%s::State" % kind.model.resource_path)
	kind.state_schema.declaring_script = kind.model
	kind.state_schema.inner_class_name = "State"
	if not kind.state_schema.valid:
		return kind._invalid(kind.state_schema.error)
	var controls_value: Variant = constants.get("Controls", null)
	var controls_script: Script = controls_value if controls_value is Script else null
	if constants.has("Controls") and controls_script == null:
		return kind._invalid("Controls must be an inner SimInput class")
	if controls_script != null:
		kind.controls_schema = SimulationSchema.from_script(controls_script, "controls", "%s::Controls" % kind.model.resource_path)
		kind.controls_schema.declaring_script = kind.model
		kind.controls_schema.inner_class_name = "Controls"
		if not kind.controls_schema.valid:
			return kind._invalid(kind.controls_schema.error)
	if kind.policy.mode == SyncPolicy.Mode.PLAYER_MOTION and controls_script == null:
		return kind._invalid("player_motion requires inner Controls")
	var names: Array = constants.keys()
	# Script constant keys are StringNames; their default order is pointer-based.
	names.sort_custom(func(a: Variant, b: Variant) -> bool: return str(a) < str(b))
	for constant_name: Variant in names:
		if not constants[constant_name] is Script:
			continue
		var script: Script = constants[constant_name]
		# External command constants may merely be emitted by this model. Only
		# inner classes and explicit command_types() grant receiver capability.
		if not script.resource_path.is_empty():
			continue
		if SimulationSchema.derives(script, SIM_COMMAND) and script != SIM_COMMAND:
			var command_id := _nominal_id(script, kind.model, str(constant_name), identity)
			var schema := SimulationSchema.from_script(script, "command", command_id)
			schema.declaring_script = kind.model
			schema.inner_class_name = str(constant_name)
			if not schema.valid:
				return kind._invalid(schema.error)
			kind.command_schemas[command_id] = schema
		elif SimulationSchema.derives(script, SIM_EVENT) and script != SIM_EVENT:
			var event_id := _nominal_id(script, kind.model, str(constant_name), identity)
			var schema := SimulationSchema.from_script(script, "event", event_id)
			schema.declaring_script = kind.model
			schema.inner_class_name = str(constant_name)
			if not schema.valid:
				return kind._invalid(schema.error)
			kind.event_schemas[event_id] = schema
	var methods: Dictionary[String, Dictionary] = {}
	for method: Dictionary in kind.model.get_script_method_list():
		methods[str(method.name)] = method
	if methods.has("command_types"):
		if not _signature(methods.command_types, [], TYPE_ARRAY, kind.model):
			return kind._invalid("command_types must be static and return Array[Script] without arguments")
		var shared: Variant = kind.model.call("command_types")
		if not shared is Array or shared.size() > 64:
			return kind._invalid("command_types must return a bounded Array[Script]")
		for value: Variant in shared:
			if not value is Script or not SimulationSchema.derives(value, SIM_COMMAND):
				return kind._invalid("command_types contains a non-command Script")
			var schema := SimulationSchema.from_script(value, "command")
			if not schema.valid:
				return kind._invalid(schema.error)
			kind.command_schemas[schema.type_id] = schema
	if kind.policy.mode != SyncPolicy.Mode.SERVER_STATE:
		if not methods.has("simulate") or not _signature(methods.simulate,
				[state_script, controls_script if controls_script != null else SIM_INPUT, "SimulationStep"], TYPE_NIL, kind.model):
			return kind._invalid("simulate must be static (State, Controls or SimInput, SimulationStep) -> void")
	if not kind.command_schemas.is_empty():
		if not methods.has("apply_command") or not _signature(methods.apply_command,
				[state_script, SIM_COMMAND, "SimulationStep"], TYPE_INT, kind.model):
			return kind._invalid("apply_command must be static (State, SimCommand, SimulationStep) -> Error")
	if methods.has("validate_controls") and (controls_script == null or not _signature(
			methods.validate_controls, [controls_script], TYPE_INT, kind.model)):
		return kind._invalid("validate_controls must be static (Controls) -> Error")
	if methods.has("collision_enabled") and not _signature(methods.collision_enabled, [state_script], TYPE_BOOL, kind.model):
		return kind._invalid("collision_enabled must be static (State) -> bool")
	var profiles: Array = _property(state, binding_index, "collision_profiles", [])
	var profiles_2d: Array = _property(state, binding_index, "collision_profiles_2d", [])
	kind.collision_profile_count = profiles.size() + profiles_2d.size()
	kind.historical_collision = _property(state, binding_index, "historical_collision", false)
	if kind.collision_profile_count > 0 and (not methods.has("collision_profile") or not _signature(
			methods.collision_profile, [state_script], TYPE_INT, kind.model, "int")):
		return kind._invalid("collision_profiles requires static collision_profile(State) -> int")
	if kind.historical_collision and (kind.policy.mode != SyncPolicy.Mode.PLAYER_MOTION \
			or not (SimulationSchema.derives(state_script, preload("../contracts/motion_state_3d.gd")) \
				or SimulationSchema.derives(state_script, preload("../contracts/motion_state_2d.gd")))):
		return kind._invalid("historical_collision requires a 2D or 3D player_motion binding")
	var collision_error := _collision_error(state, binding_index, kind.model)
	if not collision_error.is_empty():
		return kind._invalid(collision_error)
	kind.collision_descriptor = _collision_descriptor(state, binding_index)
	kind.fingerprint = kind.descriptor_fingerprint()
	kind.semantic_digest = _semantic_digest(kind.model)
	if kind.semantic_digest.is_empty():
		return kind._invalid("The model source/dependency closure is unavailable, uses dynamic loading or named property setters, or exceeds the build profile")
	kind.valid = true
	return kind


static func _signature(method: Dictionary, arguments: Array, return_type: int, model: Script, return_name: String = "") -> bool:
	if (int(method.flags) & METHOD_FLAG_STATIC) == 0 or method.args.size() != arguments.size() \
			or not method.default_args.is_empty() or int(method["return"].type) != return_type:
		return false
	# Godot erases inner script parameter names to RefCounted in reflection.
	# Combine compiled method metadata with the actual declaration in trusted
	# build-time source; runtime never tries to infer a type from packet strings.
	var expression := RegEx.new()
	if expression.compile("(?m)^static[ \\t]+func[ \\t]+%s[ \\t]*\\(([^)]*)\\)[ \\t\\r\\n]*->[ \\t]*([A-Za-z_][A-Za-z0-9_\\[\\]]*)[ \\t]*:" % method.name) != OK:
		return false
	var declaration := expression.search(_code_only(model.source_code))
	if declaration == null:
		return false
	var declaration_args := declaration.get_string(1).strip_edges().split(",", false)
	if declaration_args.size() != arguments.size():
		return false
	var expected_return: String = {TYPE_NIL: "void", TYPE_INT: "Error", TYPE_BOOL: "bool", TYPE_ARRAY: "Array[Script]"}.get(return_type, "")
	if not return_name.is_empty(): expected_return = return_name
	if declaration.get_string(2) != expected_return:
		return false
	for index: int in arguments.size():
		var expected: Variant = arguments[index]
		var actual: Dictionary = method.args[index]
		if int(actual.type) != TYPE_OBJECT:
			return false
		var actual_name := str(actual.class_name)
		var expected_name := str(expected) if expected is String else str(expected.get_global_name())
		if expected is Script and expected_name.is_empty():
			for constant_name: Variant in model.get_script_constant_map():
				var constant: Variant = model.get_script_constant_map()[constant_name]
				if constant is Script and constant == expected:
					expected_name = str(constant_name)
					break
			if actual_name != "RefCounted":
				return false
		elif actual_name != expected_name:
			return false
		var parts := declaration_args[index].split(":")
		if parts.size() != 2 or parts[1].strip_edges() != expected_name:
			return false
	return true


static func _code_only(source: String) -> String:
	# Preserve source positions and legacy unterminated-string handling while
	# avoiding repeated copies of a growing String for large model sources.
	var result := PackedStringArray()
	var quote := ""
	var index := 0
	while index < source.length():
		var character := source[index]
		if not quote.is_empty():
			if source.substr(index, quote.length()) == quote:
				result.append(" ".repeat(quote.length()))
				index += quote.length()
				quote = ""
				continue
			if character == "\\":
				result.append("  ")
				index += 2
				continue
			result.append("\n" if character == "\n" else " ")
		elif character == "#":
			while index < source.length() and source[index] != "\n":
				result.append(" ")
				index += 1
			continue
		elif character in ["\"", "'"]:
			quote = character.repeat(3) if source.substr(index, 3) == character.repeat(3) else character
			result.append(" ".repeat(quote.length()))
			index += quote.length()
			continue
		else:
			result.append(character)
		index += 1
	return "".join(result)


static func _nominal_id(script: Script, model: Script, name: String, _identity: String) -> String:
	# Inner classes share their model's nominal identity. Shared command scripts use
	# one exact source identity in every receiver's independent allowlist.
	return "%s::%s" % [model.resource_path, name] if script.resource_path.is_empty() \
		or script.resource_path.begins_with(model.resource_path + "::") \
		or script.resource_path.begins_with(model.resource_path + ".") else script.resource_path


static func _binding_nodes(state: SceneState) -> Array[int]:
	var result: Array[int] = []
	for node_index: int in state.get_node_count():
		var script_value: Variant = _property(state, node_index, "script", null)
		var script: Script = script_value if script_value is Script else null
		while script != null:
			if script.resource_path == ENTITY_SYNC_PATH:
				result.append(node_index)
				break
			script = script.get_base_script()
	return result


static func _has_inherited_binding(state: SceneState) -> bool:
	var parent := state.get_base_scene_state()
	while parent != null:
		if not _binding_nodes(parent).is_empty():
			return true
		parent = parent.get_base_scene_state()
	return false


static func _property(state: SceneState, node_index: int, name: String, fallback: Variant) -> Variant:
	for property_index: int in state.get_node_property_count(node_index):
		if str(state.get_node_property_name(node_index, property_index)) == name:
			return state.get_node_property_value(node_index, property_index)
	return fallback


static func _collision_descriptor(state: SceneState, binding: int) -> Array:
	var descriptor: Array = ["canonical-q0-q1", 2,
		["movement_3d", "body_test_motion"],
		["sweep_fraction_tolerance", _canonical_value(SimulationPhysics.FRACTION_TOLERANCE)],
		["maximum_sweep_contacts", SimulationPhysics.MAX_SWEEP_CONTACTS],
		["initial_movement_overlap_2d", "reject"],
		["initial_movement_recovery_3d", _canonical_value(SimulationPhysics.MAX_INITIAL_RECOVERY)],
		["movement_recovery_steps_3d", SimulationPhysics.MAX_RECOVERY_STEPS],
		["movement_endpoint_refinements_3d", SimulationPhysics.MAX_MOTION_REFINEMENTS]]
	var names := ["collision_shape", "collision_shape_2d", "collision_mask", "collision_layer",
		"shape_transform", "shape_transform_2d", "floor_normal", "floor_max_angle", "max_slides"]
	var defaults: Array = [null, null, 1, 1, Transform3D.IDENTITY, Transform2D.IDENTITY,
		Vector3.UP, PI / 4.0, 4]
	for index: int in names.size():
		descriptor.append([names[index], _canonical_value(_property(state, binding, names[index], defaults[index]))])
	var excluded: int = _property(state, binding, "client_prediction_excluded_layers", 0)
	if excluded != 0: descriptor.append(["client_prediction_excluded_layers", excluded])
	var recovery: float = _property(state, binding, "entity_recovery_distance", 0.05)
	if recovery != 0.05: descriptor.append(["entity_recovery_distance", _canonical_value(recovery)])
	# Opt-in additions must not change the descriptors of existing scenes.
	var profiles: Array = _property(state, binding, "collision_profiles", [])
	if not profiles.is_empty(): descriptor.append(["collision_profiles", _canonical_value(profiles)])
	var profiles_2d: Array = _property(state, binding, "collision_profiles_2d", [])
	if not profiles_2d.is_empty(): descriptor.append(["collision_profiles_2d", _canonical_value(profiles_2d)])
	if _property(state, binding, "historical_collision", false):
		descriptor.append(["historical_collision", 1, 12])
	var surface: Variant = _property(state, 0, "metadata/gamewave_surface", null)
	if surface != null: descriptor.append(["gamewave_surface", _canonical_value(surface)])
	# Include auto-discovered root/body collision shapes independently of visuals.
	for node_index: int in state.get_node_count():
		if state.get_node_type(node_index) in [&"CollisionShape3D", &"CollisionShape2D"]:
			descriptor.append([str(state.get_node_path(node_index)),
				_canonical_value(_property(state, node_index, "shape", null)),
				_canonical_value(_property(state, node_index, "transform", null)),
				_canonical_value(_property(state, node_index, "position", null)),
				_canonical_value(_property(state, node_index, "rotation", null)),
				_canonical_value(_property(state, node_index, "scale", null)),
				_property(state, node_index, "disabled", false)])
	return descriptor


static func _collision_error(state: SceneState, binding: int, model: Script) -> String:
	var surface: Variant = _property(state, 0, "metadata/gamewave_surface", null)
	if surface != null:
		if ClassDB.is_parent_class(state.get_node_type(0), &"Node2D"):
			if not surface is PhysicsSurface2D or not surface.is_valid(): return "gamewave_surface must be a valid PhysicsSurface2D"
		elif not surface is PhysicsSurface3D or not surface.is_valid():
			return "gamewave_surface must be a valid PhysicsSurface3D"
	var transform_3d: Variant = _property(state, binding, "shape_transform", Transform3D.IDENTITY)
	var transform_2d: Variant = _property(state, binding, "shape_transform_2d", Transform2D.IDENTITY)
	if not transform_3d is Transform3D or not transform_3d.origin.is_finite() \
			or not transform_3d.basis.is_finite() or is_zero_approx(transform_3d.basis.determinant()):
		return "shape_transform must be finite and invertible"
	if not transform_2d is Transform2D or not transform_2d.origin.is_finite() \
			or not transform_2d.x.is_finite() or not transform_2d.y.is_finite() \
			or is_zero_approx(transform_2d.determinant()):
		return "shape_transform_2d must be finite and invertible"
	for property: String in ["collision_mask", "collision_layer", "client_prediction_excluded_layers"]:
		var value: Variant = _property(state, binding, property, 0 if property == "client_prediction_excluded_layers" else 1)
		if not value is int or value < 0 or value > 4294967295:
			return "%s must be a 32-bit physics mask" % property
	var recovery: Variant = _property(state, binding, "entity_recovery_distance", 0.05)
	if (not recovery is float and not recovery is int) or not is_finite(float(recovery)) or recovery < 0.05 or recovery > 10.0:
		return "entity_recovery_distance must be finite and between 0.05 and 10"
	var floor: Variant = _property(state, binding, "floor_normal", Vector3.UP)
	var angle: Variant = _property(state, binding, "floor_max_angle", PI / 4.0)
	var slides: Variant = _property(state, binding, "max_slides", 4)
	if not floor is Vector3 or not floor.is_finite() or not floor.is_normalized():
		return "floor_normal must be a finite normalized Vector3"
	if (not angle is float and not angle is int) or not is_finite(float(angle)) \
			or angle < 0.0 or angle > PI / 2.0:
		return "floor_max_angle must be finite and between zero and PI/2"
	if not slides is int or slides < 1 or slides > 8:
		return "max_slides must be between one and eight"
	var shape_3d: Variant = _property(state, binding, "collision_shape", null)
	var shape_2d: Variant = _property(state, binding, "collision_shape_2d", null)
	var profiles: Array = _property(state, binding, "collision_profiles", [])
	var profiles_2d: Array = _property(state, binding, "collision_profiles_2d", [])
	if not profiles.is_empty() and not profiles_2d.is_empty(): return "An entity cannot author both 2D and 3D profiles"
	if profiles_2d.size() > 16: return "At most sixteen collision_profiles_2d may be authored"
	for profile: Variant in profiles_2d:
		if not profile is CollisionProfile2D or not profile.is_valid():
			return "collision_profiles_2d must contain valid finite convex CollisionProfile2D resources"
	if not profiles_2d.is_empty():
		if shape_3d != null: return "collision_profiles_2d are 2D only"
		if shape_2d != null: return "Use collision_profiles_2d or collision_shape_2d, not both"
		shape_2d = profiles_2d[0].shape
	if profiles.size() > 16: return "At most sixteen collision_profiles may be authored"
	for profile: Variant in profiles:
		if not profile is CollisionProfile3D or not profile.is_valid():
			return "collision_profiles must contain valid finite convex CollisionProfile3D resources"
	if not profiles.is_empty():
		if shape_2d != null: return "collision_profiles are 3D only"
		if shape_3d != null: return "Use collision_profiles or collision_shape, not both"
		shape_3d = profiles[0].shape
	if (shape_3d != null and not shape_3d is Shape3D) or (shape_2d != null and not shape_2d is Shape2D):
		return "Collision configuration must use a matching Shape2D or Shape3D"
	if shape_3d != null and shape_2d != null:
		return "An entity cannot bind both 2D and 3D query shapes"
	var root_type := str(state.get_node_type(0))
	if shape_3d != null and root_type != "Node3D" and not ClassDB.is_parent_class(root_type, "Node3D"):
		return "A 3D query shape requires a Node3D entity root"
	if shape_2d != null and root_type != "Node2D" and not ClassDB.is_parent_class(root_type, "Node2D"):
		return "A 2D query shape requires a Node2D entity root"
	var source := _code_only(model.source_code)
	for dimensions: int in [2, 3]:
		var needs_shape := source.contains("physics.move_%dd" % dimensions)
		if dimensions == 2: needs_shape = needs_shape or source.contains("physics.overlap_2d") or source.contains("physics.trace_2d")
		if dimensions == 3: needs_shape = needs_shape or source.contains("physics.trace_3d") or source.contains("physics.overlap_3d") or source.contains("physics.move_custom_3d")
		if not needs_shape:
			continue
		if (dimensions == 3 and shape_3d != null) or (dimensions == 2 and shape_2d != null):
			continue
		var automatic := 0
		for node_index: int in state.get_node_count():
			if str(state.get_node_type(node_index)) == "CollisionShape%dD" % dimensions \
					and state.get_node_path(node_index, true) == NodePath(".") \
					and _property(state, node_index, "shape", null) != null:
				automatic += 1
		if automatic != 1:
			return "Shape-based %dD queries require an explicit query shape/profile or one direct CollisionShape%dD" % [dimensions, dimensions]
	return ""


static func _canonical_value(value: Variant) -> Variant:
	if value is Resource:
		var result: Array = [value.get_class()]
		for property: Dictionary in value.get_property_list():
			if (int(property.usage) & PROPERTY_USAGE_STORAGE) != 0 \
					and not str(property.name).begins_with("resource_") and str(property.name) != "script":
				result.append([str(property.name), _canonical_value(value.get(property.name))])
		return result
	if typeof(value) in [TYPE_FLOAT, TYPE_VECTOR2, TYPE_VECTOR3, TYPE_VECTOR4, TYPE_QUATERNION,
			TYPE_TRANSFORM2D, TYPE_TRANSFORM3D, TYPE_BASIS, TYPE_PLANE,
			TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_VECTOR2_ARRAY,
			TYPE_PACKED_VECTOR3_ARRAY, TYPE_PACKED_VECTOR4_ARRAY]:
		# Text Resource serialization may round a float32 shape property such as
		# capsule radius 0.35. Store exact Variant bits as text in the descriptor.
		return ["numeric", var_to_bytes(value).hex_encode()]
	if value is Array:
		var result: Array = []
		for item: Variant in value: result.append(_canonical_value(item))
		return result
	return value


static func _semantic_digest(model: Script) -> String:
	var pending: Array[Script] = [model]
	var sources: Dictionary[String, String] = {}
	var global_classes: Dictionary[String, String] = {}
	for entry: Dictionary in ProjectSettings.get_global_class_list():
		global_classes[str(entry["class"])] = str(entry.path)
	var identifier := RegEx.new()
	identifier.compile("\\b[A-Za-z_][A-Za-z0-9_]*\\b")
	while not pending.is_empty():
		var script: Script = pending.pop_back()
		var path := script.resource_path
		if path.is_empty() or sources.has(path):
			continue
		if sources.size() >= MAX_DEPENDENCIES or not script.has_source_code():
			return ""
		# Models and deterministic helpers must declare executable dependencies
		# statically. A runtime loader cannot contribute a stable build digest.
		# Reject even literal load() calls: preload() is the supported spelling.
		var dynamic_loader := RegEx.new()
		dynamic_loader.compile("\\b(load|load_threaded_request|load_threaded_get|load_interactive)\\s*\\(")
		if dynamic_loader.search(_code_only(script.source_code)) != null:
			return ""
		var named_setter := RegEx.new()
		named_setter.compile("(?m)(?:^|[:,])\\s*set\\s*=\\s*[A-Za-z_]")
		if named_setter.search(_code_only(script.source_code)) != null: return ""
		if not _append_preloaded_scripts(script, pending): return ""
		sources[path] = script.source_code.sha256_text()
		# A global class may be used directly without preload/extends. Resolve
		# those trusted source identifiers against Godot's generated class list.
		for token: RegExMatch in identifier.search_all(_code_only(script.source_code)):
			var name := token.get_string()
			if not global_classes.has(name):
				continue
			var dependency_path := global_classes[name]
			if dependency_path.begins_with("res://addons/gamewave_sdk/simulation/") \
					or sources.has(dependency_path):
				continue
			var dependency := ResourceLoader.load(dependency_path) as Script
			if dependency != null:
				pending.append(dependency)
		for constant: Variant in script.get_script_constant_map().values():
			if constant is Script and not constant.resource_path.is_empty() \
					and not constant.resource_path.contains("::") \
					and not constant.resource_path.begins_with("res://addons/gamewave_sdk/simulation/"):
				pending.append(constant)
		var parent := script.get_base_script()
		if parent != null and not parent.resource_path.begins_with("res://addons/gamewave_sdk/simulation/"):
			pending.append(parent)
	var paths: Array = sources.keys()
	paths.sort()
	var descriptor: Array = []
	for path: String in paths:
		descriptor.append([path, sources[path]])
	return JSON.stringify(descriptor).sha256_text()


static func _append_preloaded_scripts(script: Script, pending: Array[Script]) -> bool:
	# Function-local preloads are absent from get_script_constant_map(). Match
	# every executable preload token, then resolve its literal build-time path.
	var paths: Array[String] = []
	if not _append_preload_paths(script, paths): return false
	for path: String in paths:
		var resource := ResourceLoader.load(path)
		if resource == null: return false
		var dependency := resource as Script if resource is Script else resource.get_script() as Script
		if dependency != null and not dependency.resource_path.begins_with("res://addons/gamewave_sdk/simulation/"):
			pending.append(dependency)
	return true


static func _append_preload_paths(script: Script, result: Array[String]) -> bool:
	return _append_source_preload_paths(script.source_code, script.resource_path, result)


static func _append_source_preload_paths(source: String, script_path: String, result: Array[String], code: String = "") -> bool:
	if code.is_empty(): code = _code_only(source)
	var token := RegEx.new()
	token.compile("\\bpreload\\s*\\(")
	var literal := RegEx.new()
	literal.compile("\\bpreload\\s*\\(\\s*([\"'])([^\"']+)\\1\\s*\\)")
	var paths: Dictionary[int, String] = {}
	for found: RegExMatch in literal.search_all(source):
		paths[found.get_start()] = found.get_string(2)
	for found: RegExMatch in token.search_all(code):
		if not paths.has(found.get_start()): return false
		var path := paths[found.get_start()]
		if path.contains("\\"): return false
		# The build profile requires canonical source paths. Let editor discovery
		# fall back for UID-only dependencies instead of inventing a relative path.
		if path.begins_with("uid://"): return false
		if not path.begins_with("res://"):
			path = script_path.get_base_dir().path_join(path).simplify_path()
		if not path.begins_with("res://"): return false
		result.append(path)
	return true


static func _new_identity() -> String:
	return Crypto.new().generate_random_bytes(16).hex_encode()


static func _write_identity(path: String, identity: String) -> bool:
	if not path.begins_with("res://") or path.get_extension() != "tscn":
		return false
	var source := FileAccess.get_file_as_string(path)
	var lines := source.split("\n")
	var root_index := -1
	for index: int in lines.size():
		if lines[index].begins_with("[node "):
			root_index = index
			break
	if root_index < 0:
		return false
	var metadata_line := "metadata/%s = %s" % [KIND_METADATA, var_to_str(identity)]
	var replaced := false
	for index: int in range(root_index + 1, lines.size()):
		if lines[index].begins_with("["):
			break
		if lines[index].begins_with("metadata/%s = " % KIND_METADATA):
			lines[index] = metadata_line
			replaced = true
			break
	if not replaced:
		lines.insert(root_index + 1, metadata_line)
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string("\n".join(lines))
	return true


static func _is_collision_backend(state: SceneState) -> bool:
	var script: Variant = _property(state, 0, "script", null)
	return script is Script and script != COLLISION_BACKEND and script != COLLISION_BACKEND_2D \
		and (SimulationSchema.derives(script, COLLISION_BACKEND) or SimulationSchema.derives(script, COLLISION_BACKEND_2D))


static func _backend_script_valid(script: Script) -> bool:
	if script == null or not (SimulationSchema.derives(script, COLLISION_BACKEND) \
		or SimulationSchema.derives(script, COLLISION_BACKEND_2D)): return false
	# Godot returns the full chain, including overridden declarations.
	var entries := 0
	for method: Dictionary in script.get_script_method_list():
		if str(method.name) == "_enter_tree": entries += 1
		if str(method.name) in ["_exit_tree", "_notification"]: return false
	for property: Dictionary in script.get_script_property_list():
		if (int(property.usage) & PROPERTY_USAGE_STORAGE) != 0 and str(property.name) != "geometry": return false
	return entries == 1


## Serialize only bounded exported geometry, including its executable Resource
## schemas. Null is an error sentinel; an absent optional value has a descriptor.
static func _backend_data(value: Variant, ancestors: Array, depth: int) -> Variant:
	if depth > 16: return null
	if value == null: return ["absent"]
	if value is Resource:
		if ancestors.has(value): return null
		var next := ancestors.duplicate()
		next.append(value)
		var code: Script = value.get_script()
		var semantic := _semantic_digest(code) if code != null else ""
		if code != null and semantic.is_empty(): return null
		var fields: Array = []
		for property: Dictionary in value.get_property_list():
			var name := str(property.name)
			if (int(property.usage) & PROPERTY_USAGE_STORAGE) == 0 or name.begins_with("resource_") or name == "script": continue
			var field: Variant = _backend_data(value.get(name), next, depth + 1)
			if field == null: return null
			fields.append([name, field])
		fields.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
		return [value.get_class(), semantic, fields]
	if value is Array or value is Dictionary:
		if value.size() > 65536: return null
		var fields: Array = []
		for key: Variant in value:
			var field: Variant = _backend_data(value[key] if value is Dictionary else key, ancestors, depth + 1)
			if field == null: return null
			if value is Dictionary:
				if not (key is String or key is StringName or key is int): return null
				fields.append([var_to_bytes(key).hex_encode(), field])
			else: fields.append(field)
		if value is Dictionary: fields.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
		return fields
	if value is Object or value is Callable or value is Signal or value is RID: return null
	if value is float and not is_finite(value): return null
	if value is Vector2 or value is Vector3 or value is Vector4 or value is Quaternion or value is Basis:
		if not value.is_finite(): return null
	if value is AABB and (not value.position.is_finite() or not value.size.is_finite()): return null
	if value is Rect2 and (not value.position.is_finite() or not value.size.is_finite()): return null
	if value is Transform3D and (not value.origin.is_finite() or not value.basis.is_finite()): return null
	# Exact bits include AABB/Plane and packed geometry buffers; JSON formatting
	# must not round different client/server geometry into the same identity.
	return [typeof(value), var_to_bytes(value).hex_encode()]
