extends Node

## Input node. Its fields are declared by the content's _move_input() and provided dynamically at run time.
##
## GDScript cannot add named properties to a node at run time, yet netfox needs real properties on both ends:
## reads and writes go through node.get_indexed() / set_indexed() (which pass through _get / _set),
## and PropertyEntry.is_valid() also checks whether get_property_list() reports the name.
## All three virtual functions are required: if only _get/_set are implemented the property is judged invalid and silently not synchronized.
##
## MoveSync sets the authority to the corresponding player, and netfox concludes from it that these values are driven by that client.
## Every write path runs the same type, finite-value and range validation: the whole-packet apply() of snapshot mode is
## atomic; when rollback/netfox writes a single property through _set() it cannot bypass validation either.

const SUPPORTED_TYPES := [
	TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_VECTOR2, TYPE_VECTOR3, TYPE_VECTOR4,
]
const CONSTRAINT_KEYS := [&"min", &"max", &"max_length"]

var _spec: Dictionary = {}
var _constraints: Dictionary = {}
var _values: Dictionary = {}
var _last_validation_error := ""


## Declares the input schema: [param spec] maps field name to its default value (which also fixes the type), [param constraints] maps field name to `min`, `max` or `max_length` rules. Resets the current values to the defaults.
func setup(spec: Dictionary, constraints: Dictionary = {}) -> void:
	_spec = spec.duplicate(true)
	_constraints = constraints.duplicate(true)
	_values = spec.duplicate(true)
	_last_validation_error = ""


## Apply a complete input packet atomically. A malformed field, missing field,
## or undeclared field rejects the whole packet instead of mixing new and old
## controls in authoritative state.
func apply(values: Dictionary) -> bool:
	_last_validation_error = packet_error(values)
	if not _last_validation_error.is_empty():
		return false
	_values = values.duplicate(true)
	return true


## Returns the current input values (field name to value).
func values() -> Dictionary:
	return _values


## Returns the reason the last [method apply] rejected a packet, or an empty string if it succeeded.
func last_validation_error() -> String:
	return _last_validation_error


## Returns why [param values] is not a valid complete input packet (field count, missing/undeclared field, type, finiteness or constraint violation), or an empty string if it is valid.
func packet_error(values: Dictionary) -> String:
	if values.size() != _spec.size():
		return "input packet fields do not match the declared input schema"
	for field: String in _spec:
		if not values.has(field):
			return "input packet is missing declared field '%s'" % field
		var error := _value_error(field, values[field])
		if not error.is_empty():
			return error
	return ""


func _get(property: StringName) -> Variant:
	var field := String(property)
	return _values[field] if _values.has(field) else null


func _set(property: StringName, value: Variant) -> bool:
	var field := String(property)
	if not _spec.has(field):
		return false
	_last_validation_error = _value_error(field, value)
	if _last_validation_error.is_empty():
		_values[field] = value
	# The dynamic property was handled even when the value was rejected. Returning
	# false would make Godot attempt a second property path and emit a misleading
	# "invalid property" error for what is actually an untrusted input rejection.
	return true


func _get_property_list() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for field: String in _spec:
		out.append({
			"name": field,
			"type": typeof(_spec[field]),
			"usage": PROPERTY_USAGE_STORAGE | PROPERTY_USAGE_SCRIPT_VARIABLE,
		})
	return out


func _value_error(field: String, value: Variant) -> String:
	return field_error(_spec, _constraints, field, value)


## Returns why [param value] is not valid for [param field] under [param spec] and [param constraints] (undeclared field, wrong type, non-finite, below `min`, above `max` or `max_length`), or an empty string if it is valid.
static func field_error(
		spec: Dictionary, constraints: Dictionary, field: String, value: Variant) -> String:
	if not spec.has(field):
		return "input field '%s' is not declared" % field
	var expected: Variant = spec[field]
	if typeof(value) != typeof(expected):
		return "input field '%s' expected %s but received %s" % [
			field, type_string(typeof(expected)), type_string(typeof(value)),
		]
	if not _is_finite_value(value):
		return "input field '%s' must be finite" % field
	var rule: Dictionary = constraints.get(field, {})
	return _constraint_error(field, value, rule)


static func _constraint_error(field: String, value: Variant, rule: Dictionary) -> String:
	if rule.has("min") and not _greater_equal(value, rule["min"]):
		return "input field '%s' is below its declared minimum" % field
	if rule.has("max") and not _less_equal(value, rule["max"]):
		return "input field '%s' exceeds its declared maximum" % field
	if rule.has("max_length") and _vector_length(value) > float(rule["max_length"]):
		return "input field '%s' exceeds its declared maximum length" % field
	return ""


## Validate declarations during MoveSync.start(), before a networked input node
## exists. Empty string means the schema is usable.
static func declaration_error(spec: Dictionary, constraints: Dictionary) -> String:
	for field: String in spec:
		var default_value: Variant = spec[field]
		if field.is_empty():
			return "_move_input() contains an empty field name"
		if typeof(default_value) not in SUPPORTED_TYPES:
			return "input field '%s' uses unsupported type %s" % [
				field, type_string(typeof(default_value)),
			]
		if not _is_finite_value(default_value):
			return "input field '%s' has a non-finite default value" % field

	for field: String in constraints:
		if not spec.has(field):
			return "_move_input_constraints() references undeclared field '%s'" % field
		var raw_rule: Variant = constraints[field]
		if not raw_rule is Dictionary:
			return "constraints for input field '%s' must be a Dictionary" % field
		var rule := raw_rule as Dictionary
		for raw_key: Variant in rule:
			var key := StringName(String(raw_key))
			if key not in CONSTRAINT_KEYS:
				return "input field '%s' has unsupported constraint '%s'" % [field, key]
		var expected: Variant = spec[field]
		for key: String in ["min", "max"]:
			if rule.has(key):
				var bound: Variant = rule[key]
				if not _bound_type_matches(expected, bound):
					return "input field '%s' constraint '%s' has the wrong type" % [field, key]
				if not _is_finite_value(bound):
					return "input field '%s' constraint '%s' must be finite" % [field, key]
		if rule.has("min") and rule.has("max") \
				and not _less_equal(rule["min"], rule["max"]):
			return "input field '%s' has min greater than max" % field
		if rule.has("max_length"):
			if typeof(expected) not in [TYPE_VECTOR2, TYPE_VECTOR3, TYPE_VECTOR4]:
				return "input field '%s' uses max_length but is not a vector" % field
			var limit: Variant = rule["max_length"]
			if typeof(limit) not in [TYPE_INT, TYPE_FLOAT] \
					or not is_finite(float(limit)) or float(limit) < 0.0:
				return "input field '%s' max_length must be finite and non-negative" % field
		var default_error := _constraint_error(field, expected, rule)
		if not default_error.is_empty():
			return "default value violates constraints: %s" % default_error
	return ""


static func _bound_type_matches(expected: Variant, bound: Variant) -> bool:
	if typeof(expected) == TYPE_FLOAT:
		return typeof(bound) in [TYPE_INT, TYPE_FLOAT]
	return typeof(expected) == typeof(bound) and typeof(expected) in [
		TYPE_INT, TYPE_VECTOR2, TYPE_VECTOR3, TYPE_VECTOR4,
	]


## Whether `value` has a supported type and finite components. Movement data
## (`_move_data()`) follows the same value rules as inputs.
static func is_supported_value(value: Variant) -> bool:
	return typeof(value) in SUPPORTED_TYPES and _is_finite_value(value)


static func _is_finite_value(value: Variant) -> bool:
	match typeof(value):
		TYPE_BOOL, TYPE_INT:
			return true
		TYPE_FLOAT:
			return is_finite(float(value))
		TYPE_VECTOR2:
			var v := value as Vector2
			return is_finite(v.x) and is_finite(v.y)
		TYPE_VECTOR3:
			var v := value as Vector3
			return is_finite(v.x) and is_finite(v.y) and is_finite(v.z)
		TYPE_VECTOR4:
			var v := value as Vector4
			return is_finite(v.x) and is_finite(v.y) and is_finite(v.z) and is_finite(v.w)
		_:
			return false


static func _greater_equal(value: Variant, bound: Variant) -> bool:
	match typeof(value):
		TYPE_INT, TYPE_FLOAT:
			return value >= bound
		TYPE_VECTOR2:
			return value.x >= bound.x and value.y >= bound.y
		TYPE_VECTOR3:
			return value.x >= bound.x and value.y >= bound.y and value.z >= bound.z
		TYPE_VECTOR4:
			return value.x >= bound.x and value.y >= bound.y \
				and value.z >= bound.z and value.w >= bound.w
		_:
			return false


static func _less_equal(value: Variant, bound: Variant) -> bool:
	match typeof(value):
		TYPE_INT, TYPE_FLOAT:
			return value <= bound
		TYPE_VECTOR2:
			return value.x <= bound.x and value.y <= bound.y
		TYPE_VECTOR3:
			return value.x <= bound.x and value.y <= bound.y and value.z <= bound.z
		TYPE_VECTOR4:
			return value.x <= bound.x and value.y <= bound.y \
				and value.z <= bound.z and value.w <= bound.w
		_:
			return false


static func _vector_length(value: Variant) -> float:
	match typeof(value):
		TYPE_VECTOR2, TYPE_VECTOR3, TYPE_VECTOR4:
			return value.length()
		_:
			return 0.0
