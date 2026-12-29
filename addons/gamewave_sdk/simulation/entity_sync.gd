@tool
class_name EntitySync
extends Node

## @experimental: Opt-in typed simulation API. Default games use MoveSync _move_* callbacks.
## Opt-in scene binding. MoveSync owns its lifetime and canonical state.
## Games may sample presented_state() for animation; neither view grants writes.

enum RemovalReason { DESTROYED, OUT_OF_VIEW, MAP_CHANGED, DISCONNECTED, RETIRED }

## Optional per-binding observation; gameplay never depends on a subscriber.
signal removed(reference: EntityRef, reason: RemovalReason)

## Authority only: a detached final committed State after the reference has been
## revoked. Capture it for game-owned reconnect/respawn rules; it grants no writes
## to the retired entity. Clients receive only [signal removed].
signal state_retired(reference: EntityRef, state: SimState, reason: RemovalReason)

@export var model: Script
@export var policy: SyncPolicy = SyncPolicy.player_motion()
@export var collision_shape: Shape3D
@export var collision_shape_2d: Shape2D
@export_flags_3d_physics var collision_mask: int = 1
## Layers omitted from client predicted movement only. Authority and traces retain collision_mask.
@export_flags_3d_physics var client_prediction_excluded_layers: int = 0
@export_flags_3d_physics var collision_layer: int = 1
@export var shape_transform: Transform3D = Transform3D.IDENTITY
@export var shape_transform_2d: Transform2D = Transform2D.IDENTITY
@export var floor_normal: Vector3 = Vector3.UP
@export_range(0.0, 1.57079632679) var floor_max_angle: float = PI / 4.0
@export_range(1, 8) var max_slides: int = 4
## Maximum initial separation from other moving typed entities, in world units.
## Static geometry retains the 0.05 limit. Size this for the maximum relative
## displacement per tick; the value is frozen and included in the wire catalog.
@export_range(0.05, 10.0) var entity_recovery_distance: float = 0.05
## Optional convex profiles; a pure collision_profile(State) -> int selects one.
## An empty array preserves the established single-shape binding.
@export var collision_profiles: Array[CollisionProfile3D] = []
@export var collision_profiles_2d: Array[CollisionProfile2D] = []
## Owner prediction samples visible collider history at the replay tick.
## Disabled by default; static trace/overlap queries do not require this.
@export var historical_collision: bool = false

var reference: EntityRef:
	get: return _reference.copy() if _reference != null else null

var _reference: EntityRef
var _presented: SimState
var _presented_values: Dictionary = {}
var _schema: SimulationSchema
var _kind: SimulationKind
var _state: SimState
var _step: SimulationStep
var _step_controls: SimInput
var _default_control_values: Array = []
var _state_fields: Dictionary[String, SimulationField] = {}
var _control_fields: Dictionary[String, SimulationField] = {}
var _motion_properties: Array[String] = []
var _presentation_fields: Array[StringName] = []
var _history_controls: Dictionary = {}
var _last_error: Error = OK


func _validate_property(property: Dictionary) -> void:
	if property.name in ["collision_mask", "collision_layer", "client_prediction_excluded_layers"] and get_parent() is Node2D:
		property.hint = PROPERTY_HINT_LAYERS_2D_PHYSICS

const STATE_PREFIX := "_sim_s_"
const INPUT_PREFIX := "_sim_i_"


func presented_state() -> SimState:
	if not _presented_values.is_empty(): return _state_from_values(_presented_values)
	return SimulationCodec.copy_record(_presented, _schema, false) as SimState if _presented != null else null


func _bind(value: EntityRef, schema: SimulationSchema) -> void:
	_reference = value.copy() if value != null else null
	_schema = schema


## Internal contract adapter; the existing MoveSync runtime remains its owner.
func _bind_kind(kind: SimulationKind) -> Error:
	if kind == null or not kind.valid or kind.state_schema == null or not kind.state_schema.valid:
		return ERR_INVALID_DATA
	_kind = kind
	_schema = kind.state_schema
	model = kind.model
	policy = kind.policy.copy()
	_state_fields.clear()
	_control_fields.clear()
	_history_controls.clear()
	_default_control_values = []
	for field: SimulationField in _schema.fields:
		_state_fields[STATE_PREFIX + field.field_name] = field
	if kind.controls_schema != null:
		for field: SimulationField in kind.controls_schema.fields:
			_control_fields[INPUT_PREFIX + field.field_name] = field
	var initial: SimState = _schema.record_script.new() as SimState
	if SimulationCodec.validate(initial, _schema, false) != OK:
		return ERR_INVALID_DATA
	_state = initial
	# Pair native State keys with their interpolation aliases once per binding.
	_motion_properties = _move_state()
	_presentation_fields.clear()
	for property: String in _motion_properties:
		_presentation_fields.append(StringName(_presentation_property(property)))
	if kind.controls_schema != null:
		var defaults := kind.controls_schema.record_script.new() as SimInput
		_history_controls = _controls_values(defaults)
		if _history_controls.size() != _control_fields.size(): return ERR_INVALID_DATA
		_default_control_values = SimulationCodec._field_values(defaults, kind.controls_schema)
	# One direct shape is the ordinary scene authoring default. Snapshot it once;
	# later presentation or scene edits cannot switch the registered query shape.
	if collision_profiles.is_empty() and collision_profiles_2d.is_empty() and collision_shape == null and collision_shape_2d == null and get_parent() != null:
		var shapes: Array[Node] = []
		for child: Node in get_parent().get_children():
			if child is CollisionShape3D and child.shape != null:
				shapes.append(child)
			elif child is CollisionShape2D and child.shape != null:
				shapes.append(child)
		if shapes.size() == 1:
			if shapes[0] is CollisionShape3D:
				collision_shape = shapes[0].shape.duplicate()
				shape_transform = shapes[0].transform
			else:
				collision_shape_2d = shapes[0].shape.duplicate()
				shape_transform_2d = shapes[0].transform
	notify_property_list_changed()
	return OK


func _capture_state() -> SimState:
	return SimulationCodec.copy_record(_state, _schema, false) as SimState


func _restore_state(value: SimState) -> Error:
	var restored := SimulationCodec.copy_record(value, _schema, false) as SimState
	if restored == null:
		return ERR_INVALID_DATA
	_state = restored
	return OK


func _set_step(value: SimulationStep, controls: SimInput = null) -> void:
	_step = value
	_step_controls = controls


## Existing MoveSync callback shape, implemented by the SDK rather than games.
func _move_tick(delta: float, input: Dictionary) -> void:
	if _step == null or not is_equal_approx(delta, _step.delta):
		_last_error = ERR_UNCONFIGURED
		return
	var owned_controls := _step_controls == null
	var controls := _step_controls if _step_controls != null else _controls_from_values(input)
	_step_controls = null
	if _kind.controls_schema != null and controls == null:
		_last_error = ERR_INVALID_DATA
		return
	_last_error = _invoke(_step, controls, owned_controls)


func _invoke(step: SimulationStep, controls: SimInput, owned_controls: bool = false) -> Error:
	if _kind == null or _state == null or step == null or not step._active:
		return ERR_UNCONFIGURED
	var owner_kind := _kind
	var owner_state := _state
	if _kind.policy.mode == SyncPolicy.Mode.SERVER_STATE:
		return OK
	var isolated: SimInput
	var before: Array
	var schema := owner_kind.controls_schema
	var accessors: Script
	if schema != null:
		isolated = controls if owned_controls else SimulationCodec.copy_record(controls, schema, false) as SimInput
		if isolated == null:
			return ERR_INVALID_DATA
		# Use the same validated accessor for both checks in this invocation.
		accessors = schema._accessors
		before = accessors.values(isolated) if accessors != null else SimulationCodec._field_values(isolated, schema)
		if model.has_method("validate_controls"):
			var checked: Variant = model.call("validate_controls", isolated)
			if _kind != owner_kind or _state != owner_state or _kind.controls_schema != schema: return ERR_UNAVAILABLE
			if not checked is int or checked != OK:
				return ERR_INVALID_DATA
			if not (accessors.matches(isolated, before) if accessors != null else SimulationCodec._matches_values(isolated, before, schema)):
				return ERR_INVALID_DATA
	elif controls != null:
		return ERR_INVALID_DATA
	model.call("simulate", _state, isolated, step)
	if _kind != owner_kind or _state != owner_state or _kind.controls_schema != schema: return ERR_UNAVAILABLE
	if isolated != null and not (accessors.matches(isolated, before) if accessors != null else SimulationCodec._matches_values(isolated, before, schema)):
		return ERR_INVALID_DATA
	# A model retaining a borrowed argument cannot mutate canonical state after
	# its callback returns; the coordinator receives this detached post-state.
	_state = SimulationCodec.copy_record(_state, _schema, false) as SimState
	return OK if _state != null else ERR_INVALID_DATA


func _move_state() -> Array[String]:
	var properties: Array[String] = []
	if _state is MotionState3D:
		properties.assign([STATE_PREFIX + "position", STATE_PREFIX + "velocity", STATE_PREFIX + "orientation"])
	elif _state is MotionState2D:
		properties.assign([STATE_PREFIX + "position", STATE_PREFIX + "velocity", STATE_PREFIX + "rotation"])
	return properties


func _move_data() -> Array[String]:
	var properties: Array[String] = []
	var motion := _move_state()
	for property: String in _state_fields:
		if property not in motion:
			properties.append(property)
	return properties


func _move_input() -> Dictionary:
	if _kind == null or _kind.controls_schema == null:
		return {}
	return _controls_values(_kind.controls_schema.record_script.new() as SimInput)


func _move_input_constraints() -> Dictionary:
	var constraints: Dictionary = {}
	for property: String in _control_fields:
		var field := _control_fields[property]
		if not field.bounds.is_empty():
			constraints[property] = {"min": int(field.bounds[0]), "max": int(field.bounds[1])} \
				if field.variant_type == TYPE_INT else {"min": field.bounds[0], "max": field.bounds[1]}
	# Enum membership, references and cross-field rules are checked by the typed
	# contract at ingress, not weakened to the legacy numeric bounds contract.
	return constraints


func _state_values(value: SimState = null) -> Dictionary:
	return _record_values(value if value != null else _state, _schema, _state_fields)


func _state_from_values(values: Dictionary) -> SimState:
	return _record_from_values(values, _schema, _state_fields) as SimState


func _restore_values(values: Dictionary) -> Error:
	var restored := _state_from_values(values)
	if restored == null:
		return ERR_INVALID_DATA
	_state = restored
	return OK


func _controls_values(controls: SimInput) -> Dictionary:
	if _kind == null or _kind.controls_schema == null:
		return {}
	return _record_values(controls, _kind.controls_schema, _control_fields)


func _controls_from_values(values: Dictionary) -> SimInput:
	if _kind == null or _kind.controls_schema == null:
		return null
	return _record_from_values(values, _kind.controls_schema, _control_fields) as SimInput


## Internal atomic playback of a complete native Controls history sample.
## Mutable/composite layouts and partial-property adapters keep per-field replay.
func _restore_controls_values(values: Dictionary, owned: bool = false) -> Error:
	if _state == null or _kind == null or _kind.controls_schema == null \
			or not _kind.controls_schema._native_layout_bounded:
		return ERR_UNCONFIGURED
	if values.size() != _control_fields.size(): return ERR_INVALID_DATA
	var schema := _kind.controls_schema
	if schema._accessors != null:
		if not schema._accessors.valid_flat(values): return ERR_INVALID_DATA
	else:
		for property: String in _control_fields:
			if not values.has(property) or not SimulationCodec._valid_field(values[property], _control_fields[property]):
				return ERR_INVALID_DATA
	# Only the SDK's freshly assembled private dictionary transfers ownership.
	# Other callers retain no alias to the installed immutable-value projection.
	_history_controls = values if owned else values.duplicate()
	return OK


func _get(property: StringName) -> Variant:
	var key := String(property)
	if _control_fields.has(key): return _history_controls.get(key)
	if _state == null or not _state_fields.has(key):
		return null
	var field := _state_fields[key]
	return _history_value(_state.get(field.field_name), field)


func _set(property: StringName, value: Variant) -> bool:
	var key := String(property)
	var is_control := _control_fields.has(key)
	if _state == null or (not is_control and not _state_fields.has(key)):
		return false
	var field: SimulationField = _control_fields[key] if is_control else _state_fields[key]
	var decoded: Variant = _history_decode(value, field)
	if not SimulationCodec._valid_field(decoded, field):
		_last_error = ERR_INVALID_DATA
		return true
	if is_control:
		_history_controls[key] = _history_value(decoded, field)
	else:
		_state.set(field.field_name, decoded)
	return true


func _get_property_list() -> Array[Dictionary]:
	var properties: Array[Dictionary] = []
	var all_fields: Dictionary = _state_fields.duplicate()
	all_fields.merge(_control_fields)
	for property: String in all_fields:
		var field: SimulationField = all_fields[property]
		properties.append({"name": property,
			"type": TYPE_ARRAY if field.variant_type in [TYPE_OBJECT, TYPE_ARRAY] else field.variant_type,
			"usage": PROPERTY_USAGE_STORAGE | PROPERTY_USAGE_SCRIPT_VARIABLE})
	return properties


## Snapshot rendering uses existing interpolation names without mutating state.
func _presentation_property(property: String) -> String:
	var name := property.trim_prefix(STATE_PREFIX)
	return "quaternion" if name == "orientation" and _state is MotionState3D else name


static func _record_values(record: RefCounted, schema: SimulationSchema,
		fields: Dictionary[String, SimulationField]) -> Dictionary:
	if schema != null and schema._accessors != null:
		if record == null or not schema.valid or record.get_script() != schema.record_script: return {}
		return schema._accessors.checked_flat(record)
	if SimulationCodec.validate(record, schema, false) != OK:
		return {}
	var values: Dictionary = {}
	for property: String in fields:
		var field := fields[property]
		values[property] = _history_value(record.get(field.field_name), field)
	return values


static func _record_from_values(values: Dictionary, schema: SimulationSchema,
		fields: Dictionary[String, SimulationField]) -> RefCounted:
	if schema == null or values.size() != fields.size():
		return null
	if schema._accessors != null:
		return schema._accessors.from_flat(values)
	var record: RefCounted = schema.record_script.new()
	if record == null or record.get_script() != schema.record_script: return null
	var decoded: Array = []
	for property: String in fields:
		if not values.has(property): return null
		var field := fields[property]
		var value: Variant = _history_decode(values[property], field)
		if not SimulationCodec._valid_field(value, field): return null
		decoded.append(value)
		record.set(field.field_name, value)
	# This is a local netfox history adapter, not JSON ingress. Native values
	# still require exact assignment, full constraints and canonical byte limits.
	return record if SimulationCodec._matches_values(record, decoded, schema) \
		and (schema._native_layout_bounded or SimulationCodec.validate(record, schema, false) == OK) else null


static func _history_value(value: Variant, field: SimulationField) -> Variant:
	return SimulationCodec._freeze_field(value, field)


static func _history_decode(value: Variant, field: SimulationField) -> Variant:
	var decoded: Variant = SimulationCodec._thaw_field(value, field)
	if value is Array and not decoded is bool \
			and SimulationCodec._field_byte_bound(decoded, field) > SimulationSchema.MAX_RECORD_BYTES \
			and var_to_bytes(value).size() > SimulationSchema.MAX_RECORD_BYTES:
		return false
	return decoded


func _retire() -> void:
	_reference = null
	_presented = null
	_presented_values = {}
	_schema = null
	_state = null
	_kind = null
	_step = null
	_step_controls = null
	_default_control_values = []
	_state_fields.clear()
	_control_fields.clear()
	_motion_properties.clear()
	_presentation_fields.clear()
	_history_controls.clear()


func _present(value: SimState, owned: bool = false) -> void:
	_presented_values = {}
	# An SDK-owned canonical record has no game-held alias. Public observations
	# still detach, and the next model invocation receives a fresh working copy.
	_presented = value if owned else SimulationCodec.copy_record(value, _schema, false) as SimState
	if _presented == null:
		return
	var root := get_parent()
	var projection := _presented
	var owner_schema := _schema
	if _presented is MotionState3D and root is Node3D:
		root.position = _presented.position
		if not is_instance_valid(root) or root.is_queued_for_deletion() or _presented != projection or _schema != owner_schema: return
		root.quaternion = _presented.orientation
	elif _presented is MotionState2D and root is Node2D:
		root.position = _presented.position
		if not is_instance_valid(root) or root.is_queued_for_deletion() or _presented != projection or _schema != owner_schema: return
		root.rotation = _presented.rotation
	else:
		# A discrete spatial State can declare position without carrying motor
		# velocity/rotation fields. Its canonical position still drives its view.
		for field: SimulationField in _schema.fields:
			if field.field_name != "position": continue
			if field.variant_type == TYPE_VECTOR3 and root is Node3D:
				root.position = _presented.get("position")
			elif field.variant_type == TYPE_VECTOR2 and root is Node2D:
				root.position = _presented.get("position")


func _present_values(values: Dictionary, trusted_history: bool = false) -> void:
	# Rendering already has a complete immutable native history sample. Keep it
	# as the presented representation, materializing a detached record only when
	# the game asks for one. Variable-size layouts retain the exact codec path.
	if _schema == null: return
	if not _schema._native_layout_bounded or values.is_empty():
		var value := _state_from_values(values)
		if value != null: _present(value, true)
		return
	if values.size() != _state_fields.size(): return
	# Only the SDK's validated state projection or fused typed buffer can opt
	# out. Ingress, external histories and variable layouts still validate.
	if not trusted_history:
		for property: String in _state_fields:
			if not values.has(property) or not SimulationCodec._valid_field(values[property], _state_fields[property]): return
	_presented = null
	_presented_values = values
	var owner_schema := _schema
	var root := get_parent()
	if root is Node3D and values.get(STATE_PREFIX + "position") is Vector3:
		root.position = values[STATE_PREFIX + "position"]
		if not is_instance_valid(root) or root.is_queued_for_deletion() or _schema != owner_schema \
			or not is_same(_presented_values, values): return
		if _state is MotionState3D: root.quaternion = values[STATE_PREFIX + "orientation"]
	elif root is Node2D and values.get(STATE_PREFIX + "position") is Vector2:
		root.position = values[STATE_PREFIX + "position"]
		if not is_instance_valid(root) or root.is_queued_for_deletion() or _schema != owner_schema \
			or not is_same(_presented_values, values): return
		if _state is MotionState2D: root.rotation = values[STATE_PREFIX + "rotation"]


static func find_on(root: Node) -> EntitySync:
	var found: EntitySync
	for child: Node in root.get_children():
		if child is EntitySync:
			if found != null: return null
			found = child
	return found
