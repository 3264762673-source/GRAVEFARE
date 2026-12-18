class_name GameConfigDefinition
extends RefCounted

class Field extends RefCounted:
	var key: String
	var label: String
	var description: String
	var type: String
	var default_value: Variant
	var has_min: bool = false
	var has_max: bool = false
	var minimum: float = 0.0
	var maximum: float = 0.0
	var step: float = 1.0
	var options: Array[String] = []

	func accepts(value: Variant) -> bool:
		match type:
			"number", "integer":
				if not value is float and not value is int: return false
				var number := float(value)
				return is_finite(number) and absf(number) <= 9007199254740991.0 and (type != "integer" or floor(number) == number) and (not has_min or number >= minimum) and (not has_max or number <= maximum)
			"boolean": return value is bool
			"string": return value is String and value.to_utf8_buffer().size() <= 1024
			"enum": return value is String and options.has(value)
		return false

var contract_version: String
var fields: Array[Field] = []
var _wire: Dictionary = {}

static func from_wire(raw: Variant) -> GameConfigDefinition:
	if not raw is Dictionary or not raw.get("contract_version") is String or not raw.get("fields") is Array: return null
	if raw.contract_version.is_empty() or raw.fields.is_empty() or raw.fields.size() > 32: return null
	var result := GameConfigDefinition.new()
	result.contract_version = raw.contract_version
	result._wire = raw.duplicate(true)
	var seen: Dictionary[String, bool] = {}
	for item: Variant in raw.fields:
		if not item is Dictionary: return null
		for required: String in ["key", "label", "type"]:
			if not item.get(required) is String or item[required].is_empty(): return null
		if not item.has("default") or seen.has(item.key): return null
		seen[item.key] = true
		var field := Field.new()
		field.key = item.key
		field.label = item.label
		field.type = item.type
		field.default_value = item.default
		if item.has("description") and not item.description is String: return null
		field.description = item.get("description", "")
		for bound: String in ["min", "max", "step"]:
			if item.has(bound) and (not item[bound] is float and not item[bound] is int or not is_finite(float(item[bound]))): return null
		field.has_min = item.has("min")
		field.has_max = item.has("max")
		field.minimum = float(item.get("min", 0))
		field.maximum = float(item.get("max", 0))
		field.step = float(item.get("step", 1 if field.type == "integer" else 0.1))
		if field.step <= 0 or field.has_min and field.has_max and field.minimum > field.maximum: return null
		if field.type == "integer" and floor(field.step) != field.step: return null
		if item.has("options"):
			if not item.options is Array: return null
			for option: Variant in item.options:
				if not option is String or field.options.has(option): return null
				field.options.append(option)
		if not field.accepts(field.default_value): return null
		result.fields.append(field)
	return result

func validates(values: Dictionary) -> bool:
	if values.size() != fields.size(): return false
	for field: Field in fields:
		if not values.has(field.key) or not field.accepts(values[field.key]): return false
	return true

func defaults() -> Dictionary:
	var values := {}
	for field: Field in fields: values[field.key] = field.default_value
	return values

func copy() -> GameConfigDefinition:
	return from_wire(_wire)

func to_wire() -> Dictionary:
	return _wire.duplicate(true)
