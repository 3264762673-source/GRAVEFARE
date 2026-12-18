@tool
class_name SimulationSchema
extends Resource

## Internal generated schema. Only trusted, locally registered scripts are loaded.
const CODEC_REVISION: int = 1
const MAX_RECORD_BYTES: int = 16384
const MAX_RECORD_DEPTH: int = 4
const MAX_ARRAY_LENGTH: int = 64
const MAX_VALUE_NODES: int = 1024
const FIELD_LIMITS := {"controls": 32, "state": 64, "command": 16, "event": 16}
const BASES := {
	"controls": preload("../contracts/sim_input.gd"),
	"state": preload("../contracts/sim_state.gd"),
	"command": preload("../contracts/sim_command.gd"),
	"event": preload("../contracts/sim_event.gd"),
}
const EVENT_METADATA := ["event_id", "tick", "source", "_event_id", "_tick", "_source"]

@export var declaring_script: Script
@export var inner_class_name: String = ""
var record_script: Script:
	get:
		if _record_script == null and declaring_script != null:
			var candidate: Variant = declaring_script if inner_class_name.is_empty() \
				else declaring_script.get_script_constant_map().get(inner_class_name, null)
			_record_script = candidate if candidate is Script else null
		return _record_script
	set(value):
		_record_script = value
var _record_script: Script
@export var category: String = ""
@export var type_id: String = ""
@export var fields: Array[SimulationField] = []
@export var fingerprint: String = ""
# Derived from verified local descriptors, never supplied by a packet or saved.
var _native_layout_bounded: bool = false
var _value_only_fields: bool = false
var _value_nodes: int = 1
var _remote_grid: Array[RemoteGrid] = []
var _remote_grid_bytes: int = 0
var _checkpoint_fingerprint := ""


class RemoteGrid extends RefCounted:
	var index: int
	var variant_type: int
	var components: int
	var first: float
	var last: float
	var step: float
	var last_code: int
	var width: int
@export var _accessor_bundle: Script:
	set(value):
		if _accessor_bundle != value:
			_accessor_bundle = value
			_accessors = null
# Resolved once from the trusted container, never serialized as an inner Script
# resource or looked up by name on the codec's hot path.
var _accessors: Script
@export var valid: bool = false
@export var error: String = ""


func _resolve_accessors() -> bool:
	if _accessor_bundle == null: return false
	var candidate: Variant = _accessor_bundle.get_script_constant_map().get("Schema_" + fingerprint)
	if not candidate is Script or (_accessors != null and _accessors != candidate): return false
	if not _native_layout_bounded and (not candidate.has_method("_refresh_schema") or not candidate._refresh_schema()): return false
	_accessors = candidate
	return true


static func from_script(script: Script, record_category: String,
		nominal_id: String = "") -> SimulationSchema:
	return _from_script(script, record_category, nominal_id, [])


static func _from_script(script: Script, record_category: String,
		nominal_id: String, ancestors: Array[Script]) -> SimulationSchema:
	var schema := SimulationSchema.new()
	schema.record_script = script
	if script != null and not script.resource_path.is_empty():
		schema.declaring_script = script
	schema.category = record_category
	if script == null or script in ancestors or ancestors.size() >= MAX_RECORD_DEPTH:
		return schema._invalid("Simulation records must be acyclic and at most %d records deep" % MAX_RECORD_DEPTH)
	if record_category == "record":
		if script.get_instance_base_type() != "RefCounted":
			return schema._invalid("Nested records must extend RefCounted")
	elif not BASES.has(record_category) or not derives(script, BASES[record_category]):
		return schema._invalid("Record must derive from the declared simulation base")
	schema.type_id = nominal_id if not nominal_id.is_empty() else script.resource_path
	if schema.type_id.is_empty():
		return schema._invalid("A generated nominal type identity is required for an inner record")
	var computed: Dictionary[String, bool] = {}
	for method: Dictionary in script.get_script_method_list():
		var method_name := str(method.name)
		if method_name == "_init" and method.args.size() > method.default_args.size():
			return schema._invalid("Simulation records must construct without required arguments")
		if method_name.begins_with("@") and method_name.ends_with("_setter"):
			return schema._invalid("Simulation payload fields cannot define setters")
		if method_name.begins_with("@") and method_name.ends_with("_getter"):
			computed[method_name.trim_prefix("@").trim_suffix("_getter")] = true
	var names: Dictionary[String, bool] = {}
	var array_limits: Dictionary = {}
	var declaring := script
	while declaring != null:
		var declared: Variant = declaring.get_script_constant_map().get("ARRAY_BOUNDS", {})
		if not declared is Dictionary:
			return schema._invalid("ARRAY_BOUNDS must map array field names to Vector2i(minimum, maximum)")
		array_limits.merge(declared, false)
		declaring = declaring.get_base_script()
	var used_limits: Dictionary[String, bool] = {}
	var chain: Array[Script] = ancestors.duplicate()
	chain.append(script)
	var prototype: RefCounted
	for property: Dictionary in script.get_script_property_list():
		var field_name := str(property.name)
		if (int(property.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE) == 0 or computed.has(field_name):
			continue
		if record_category == "event" and field_name in EVENT_METADATA:
			continue
		if names.has(field_name):
			return schema._invalid("Duplicate field: %s" % field_name)
		names[field_name] = true
		var field := SimulationField.new()
		field.field_name = field_name
		field.variant_type = int(property.type)
		if field.variant_type == TYPE_OBJECT and str(property.class_name) == "EntityRef":
			field.nullable = true
		elif field.variant_type in [TYPE_OBJECT, TYPE_ARRAY]:
			# Compiled typed arrays retain their element Script. Required nested
			# records supply a concrete, zero-argument default; packets never select it.
			if prototype == null: prototype = script.new() as RefCounted
			if prototype == null: return schema._invalid("Cannot construct simulation record")
			var initial: Variant = prototype.get(field_name)
			if field.variant_type == TYPE_OBJECT:
				if str(property.class_name) == "Object" or not initial is RefCounted or initial is Resource or initial.get_script() == null:
					return schema._invalid("%s: nested typed records require an initialized RefCounted default" % field_name)
				field.record_schema = _from_script(initial.get_script(), "record", schema.type_id + "." + field_name, chain)
				if not field.record_schema.valid: return schema._invalid(field_name + ": " + field.record_schema.error)
			else:
				if not initial is Array or not initial.is_typed() or not array_limits.has(field_name) \
						or not array_limits[field_name] is Vector2i:
					return schema._invalid("%s: typed arrays require ARRAY_BOUNDS with Vector2i(minimum, maximum)" % field_name)
				field.array_bounds = array_limits[field_name]
				if field.array_bounds.x < 0 or field.array_bounds.y < field.array_bounds.x or field.array_bounds.y > MAX_ARRAY_LENGTH:
					return schema._invalid("%s: array bounds must be within 0..%d" % [field_name, MAX_ARRAY_LENGTH])
				used_limits[field_name] = true
				field.element = SimulationField.new()
				field.element.variant_type = initial.get_typed_builtin()
				if field.element.variant_type == TYPE_OBJECT:
					var element_script: Script = initial.get_typed_script()
					if element_script == preload("../contracts/entity_ref.gd"):
						field.element.nullable = true
					else:
						field.element.record_schema = _from_script(element_script, "record", schema.type_id + "." + field_name + "[]", chain)
						if not field.element.record_schema.valid: return schema._invalid(field_name + ": " + field.element.record_schema.error)
				elif not _value_type(field.element.variant_type):
					return schema._invalid("%s: unsupported array element type" % field_name)
		elif field.variant_type not in [TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_VECTOR2,
				TYPE_VECTOR3, TYPE_VECTOR4, TYPE_QUATERNION, TYPE_BASIS, TYPE_TRANSFORM2D, TYPE_TRANSFORM3D]:
			return schema._invalid("%s: unsupported simulation field type" % field_name)
		var hint: int = int(property.hint)
		var hint_text := str(property.hint_string)
		if hint == PROPERTY_HINT_RANGE:
			if field.variant_type not in [TYPE_INT, TYPE_FLOAT]:
				return schema._invalid("%s: range requires a numeric field" % field_name)
			var pieces := hint_text.split(",")
			if pieces.size() < 2 or pieces.size() > 3 or not pieces[0].is_valid_float() \
					or not pieces[1].is_valid_float():
				return schema._invalid("%s: only finite closed export ranges are supported" % field_name)
			var minimum := pieces[0].to_float()
			var maximum := pieces[1].to_float()
			if not is_finite(minimum) or not is_finite(maximum) or minimum > maximum:
				return schema._invalid("%s: invalid finite range" % field_name)
			if pieces.size() == 3 and (not pieces[2].is_valid_float() or pieces[2].to_float() <= 0.0):
				return schema._invalid("%s: unsupported range hint" % field_name)
			field.bounds = PackedFloat64Array([minimum, maximum])
		elif hint == PROPERTY_HINT_ENUM:
			if field.variant_type != TYPE_INT:
				return schema._invalid("%s: only integer enums are supported" % field_name)
			for entry: String in hint_text.split(","):
				var separator := entry.rfind(":")
				if separator < 0 or not entry.substr(separator + 1).is_valid_int():
					return schema._invalid("%s: enum needs explicit numeric metadata" % field_name)
				var enum_value := entry.substr(separator + 1).to_int()
				if enum_value not in field.enum_values:
					field.enum_values.append(enum_value)
			field.enum_values.sort()
		elif hint != PROPERTY_HINT_NONE and not (field.variant_type == TYPE_ARRAY and hint == PROPERTY_HINT_ARRAY_TYPE):
			return schema._invalid("%s: unsupported field hint" % field_name)
		schema.fields.append(field)
		schema._value_nodes += _field_nodes(field)
	if used_limits.size() != array_limits.size(): return schema._invalid("ARRAY_BOUNDS contains an undeclared array field")
	var field_limit: int = FIELD_LIMITS.get(record_category, 64)
	if schema.fields.size() > field_limit:
		return schema._invalid("%s exceeds the %d-field profile" % [record_category, field_limit])
	if schema._value_nodes > MAX_VALUE_NODES:
		return schema._invalid("Simulation record exceeds the %d-value expanded budget" % MAX_VALUE_NODES)
	schema.fields.sort_custom(func(a: SimulationField, b: SimulationField) -> bool:
		return a.field_name < b.field_name)
	var descriptor: Array = [CODEC_REVISION, schema.type_id, schema.category]
	for field: SimulationField in schema.fields:
		descriptor.append(field.descriptor())
	var precision: Variant = script.get_script_constant_map().get("REMOTE_PRECISION", {})
	if not precision is Dictionary or (not precision.is_empty() and record_category != "state"):
		return schema._invalid("REMOTE_PRECISION requires a State field dictionary")
	if not precision.is_empty():
		var grid_descriptor: Array = []
		for index: int in schema.fields.size():
			var field := schema.fields[index]
			if not precision.has(field.field_name): continue
			var grid := _build_remote_grid(field, index, precision[field.field_name])
			if grid == null: return schema._invalid("%s: invalid remote precision range or step" % field.field_name)
			schema._remote_grid.append(grid)
			schema._remote_grid_bytes += grid.width * grid.components
			grid_descriptor.append([field.field_name, var_to_bytes([grid.first, grid.last, grid.step]).hex_encode()])
		if grid_descriptor.size() != precision.size():
			return schema._invalid("REMOTE_PRECISION contains an undeclared field")
		# Observer projection changes the negotiated wire layout, not saved State.
		schema._checkpoint_fingerprint = JSON.stringify(descriptor).sha256_text()
		descriptor.append(["remote_grid_v1", grid_descriptor])
	schema.fingerprint = JSON.stringify(descriptor).sha256_text()
	var byte_bound := 128 + schema.fingerprint.length() * 6
	var native_only := true
	var value_only := true
	for field: SimulationField in schema.fields:
		# A finite float64 needs fewer than 384 bytes even in fixed decimal
		# notation. Four components plus Variant headers bound every math field.
		var components := 1
		match field.variant_type:
			TYPE_VECTOR2: components = 2
			TYPE_VECTOR3: components = 3
			TYPE_VECTOR4, TYPE_QUATERNION: components = 4
		var size := 32 if field.variant_type in [TYPE_BOOL, TYPE_INT] else 32 + components * 384
		byte_bound += size + field.field_name.length() * 6
		# Existing native layout also promises a <=48-byte network field and no
		# nested constructors. New shapes use the existing exact-size codec path.
		if field.variant_type in [TYPE_OBJECT, TYPE_ARRAY, TYPE_BASIS, TYPE_TRANSFORM2D, TYPE_TRANSFORM3D]: native_only = false
		if field.variant_type == TYPE_OBJECT or (field.element != null and field.element.variant_type == TYPE_OBJECT):
			value_only = false
	schema._native_layout_bounded = native_only and byte_bound <= MAX_RECORD_BYTES
	schema._value_only_fields = value_only
	if not schema._remote_grid.is_empty() and not schema._native_layout_bounded:
		return schema._invalid("REMOTE_PRECISION requires a native value-only State layout")
	schema.valid = true
	return schema


static func _build_remote_grid(field: SimulationField, index: int, declaration: Variant) -> RemoteGrid:
	var integer := field.variant_type == TYPE_INT
	if not declaration is Array or declaration.size() != (2 if integer else 3):
		return null
	for item: Variant in declaration:
		if not item is int and not item is float: return null
	var grid := RemoteGrid.new()
	grid.index = index
	grid.variant_type = field.variant_type
	match field.variant_type:
		TYPE_INT, TYPE_FLOAT: grid.components = 1
		TYPE_VECTOR2: grid.components = 2
		TYPE_VECTOR3: grid.components = 3
		TYPE_VECTOR4: grid.components = 4
		_: return null
	if integer and (not declaration[0] is int or not declaration[1] is int \
			or declaration[0] < -2147483648 or declaration[1] > 2147483647):
		return null
	grid.first = float(declaration[0])
	grid.last = float(declaration[1])
	grid.step = 1.0 if integer else float(declaration[2])
	if not is_finite(grid.first) or not is_finite(grid.last) or not is_finite(grid.step) \
			or grid.first >= grid.last or grid.step <= 0.0 or grid.first + grid.step <= grid.first:
		return null
	var intervals := (grid.last - grid.first) / grid.step
	if not is_finite(intervals) or intervals < 1.0 or intervals >= 65536.0: return null
	grid.last_code = floori(intervals)
	if grid.first + grid.last_code * grid.step > grid.last: grid.last_code -= 1
	if grid.last_code < 1: return null
	grid.width = 1 if grid.last_code <= 255 else 2
	return grid


static func _value_type(type: int) -> bool:
	return type in [TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_VECTOR2, TYPE_VECTOR3,
		TYPE_VECTOR4, TYPE_QUATERNION, TYPE_BASIS, TYPE_TRANSFORM2D, TYPE_TRANSFORM3D]


static func _field_nodes(field: SimulationField) -> int:
	if field.record_schema != null: return field.record_schema._value_nodes
	if field.element != null: return 1 + field.array_bounds.y * _field_nodes(field.element)
	return 1


static func derives(script: Script, base: Script) -> bool:
	var current := script
	while current != null:
		if current == base:
			return true
		current = current.get_base_script()
	return false


func _invalid(message: String) -> SimulationSchema:
	error = message
	valid = false
	return self
