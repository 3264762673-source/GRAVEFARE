extends RefCounted
## Initial state of a transfer (session/README.md, "Maps"): validation
## against the character's declared state properties, and the typed JSON encoding
## of the checkpoint record.
##
## `types` maps each declared property to its Variant type, as read from the
## character scene by the MoveSync runtime. An initial state may also set movement
## data (`_move_data()`, see move_sync/README.md); a
## checkpoint record never holds data, so its encoding covers state types only.

## Bound for position and velocity components.
const MAX_ABS := 1.0e6
const QUATERNION_TOLERANCE := 1.0e-3
const _BOUNDED := ["position", "global_position", "velocity"]


## "" when `state` is valid, otherwise a description of the first problem.
static func validate(state: Dictionary, types: Dictionary) -> String:
	for key: Variant in state:
		if not key is String and not key is StringName:
			return "state key %s is not a property name" % [key]
		var property := String(key)
		if not types.has(property):
			return "\"%s\" is not a declared state or movement data property" % property
		var value: Variant = state[key]
		var problem := validate_value(property, value, int(types[property]))
		if not problem.is_empty():
			return problem
	return ""


## JSON-safe form: vectors and quaternions as number arrays, bases and transforms
## as arrays of their columns (a transform's origin last).
static func encode(state: Dictionary) -> Dictionary:
	var out := {}
	for key: Variant in state:
		out[String(key)] = _encode_value(state[key])
	return out


## Decode against the declared types. Returns null when the data does not decode
## to a valid state; a record that does not decode is treated as no record.
static func decode(data: Variant, types: Dictionary) -> Variant:
	if not data is Dictionary:
		return null
	var out := {}
	for key: Variant in data:
		if not key is String or not types.has(key):
			return null
		var value: Variant = _decode_value(data[key], int(types[key]))
		if value == null:
			return null
		out[key] = value
	return out if validate(out, types).is_empty() else null


## Validate a field whose declaration has already been resolved by the caller.
## Keeps the dictionary entry point's diagnostics without allocating a one-field
## dictionary or flattening scalar/vector values into temporary arrays.
static func validate_value(property: String, value: Variant, expected_type: int) -> String:
	if typeof(value) != expected_type:
		return "\"%s\" must be %s, got %s" % [property, type_string(expected_type), type_string(typeof(value))]
	# Movement data is predominantly flags, counters and scalar timers. Once
	# its declared type matches, avoid the geometric-component dispatch.
	if expected_type == TYPE_BOOL or expected_type == TYPE_INT:
		return ""
	if expected_type == TYPE_FLOAT:
		return "" if is_finite(value) else "\"%s\" has a non-finite component" % property
	var problem := _value_problem(property, value)
	return "\"%s\" %s" % [property, problem] if not problem.is_empty() else ""


static func _value_problem(property: String, value: Variant) -> String:
	if not _components_are_finite(value):
		return "has a non-finite component"
	match typeof(value):
		TYPE_VECTOR2:
			var vector: Vector2 = value
			if property in _BOUNDED and (absf(vector.x) > MAX_ABS or absf(vector.y) > MAX_ABS):
				return "is outside ±%s" % MAX_ABS
		TYPE_VECTOR3:
			if property in _BOUNDED and _outside_bounds(value):
				return "is outside ±%s" % MAX_ABS
		TYPE_QUATERNION:
			if absf((value as Quaternion).length() - 1.0) > QUATERNION_TOLERANCE:
				return "is not a normalized quaternion"
		TYPE_BASIS:
			if is_zero_approx((value as Basis).determinant()):
				return "is a singular basis"
		TYPE_TRANSFORM2D:
			var transform: Transform2D = value
			if is_zero_approx(transform.determinant()):
				return "is a singular transform"
			if property in ["transform", "global_transform"] and (absf(transform.origin.x) > MAX_ABS or absf(transform.origin.y) > MAX_ABS):
				return "has an origin outside ±%s" % MAX_ABS
		TYPE_TRANSFORM3D:
			var transform: Transform3D = value
			if is_zero_approx(transform.basis.determinant()):
				return "is a singular transform"
			if _outside_bounds(transform.origin):
				return "has an origin outside ±%s" % MAX_ABS
	return ""


static func _outside_bounds(vector: Vector3) -> bool:
	return absf(vector.x) > MAX_ABS or absf(vector.y) > MAX_ABS or absf(vector.z) > MAX_ABS


static func _components_are_finite(value: Variant) -> bool:
	match typeof(value):
		TYPE_FLOAT:
			return is_finite(value)
		TYPE_VECTOR2:
			return (value as Vector2).is_finite()
		TYPE_VECTOR3:
			return (value as Vector3).is_finite()
		TYPE_VECTOR4:
			return (value as Vector4).is_finite()
		TYPE_QUATERNION:
			return (value as Quaternion).is_finite()
		TYPE_BASIS:
			return (value as Basis).is_finite()
		TYPE_TRANSFORM2D:
			return (value as Transform2D).is_finite()
		TYPE_TRANSFORM3D:
			return (value as Transform3D).is_finite()
	return true


static func _encode_value(value: Variant) -> Variant:
	match typeof(value):
		TYPE_FLOAT:
			return value
		TYPE_VECTOR2:
			return [value.x, value.y]
		TYPE_VECTOR3:
			return [value.x, value.y, value.z]
		TYPE_QUATERNION:
			return [value.x, value.y, value.z, value.w]
		TYPE_BASIS:
			return [_encode_value(value.x), _encode_value(value.y), _encode_value(value.z)]
		TYPE_TRANSFORM2D:
			return [_encode_value(value.x), _encode_value(value.y), _encode_value(value.origin)]
		TYPE_TRANSFORM3D:
			return [_encode_value(value.basis.x), _encode_value(value.basis.y),
				_encode_value(value.basis.z), _encode_value(value.origin)]
	return null


static func _numbers(data: Variant, count: int) -> Array[float]:
	var out: Array[float] = []
	if not data is Array or (data as Array).size() != count:
		return out
	for item: Variant in data:
		if typeof(item) not in [TYPE_INT, TYPE_FLOAT]:
			return [] as Array[float]
		out.append(float(item))
	return out


static func _decode_value(data: Variant, type: int) -> Variant:
	match type:
		TYPE_FLOAT:
			return float(data) if typeof(data) in [TYPE_INT, TYPE_FLOAT] else null
		TYPE_VECTOR2:
			var n := _numbers(data, 2)
			return Vector2(n[0], n[1]) if n.size() == 2 else null
		TYPE_VECTOR3:
			var n := _numbers(data, 3)
			return Vector3(n[0], n[1], n[2]) if n.size() == 3 else null
		TYPE_QUATERNION:
			var n := _numbers(data, 4)
			return Quaternion(n[0], n[1], n[2], n[3]) if n.size() == 4 else null
		TYPE_BASIS:
			if not data is Array or (data as Array).size() != 3:
				return null
			var columns: Array = []
			for column: Variant in data:
				var vector: Variant = _decode_value(column, TYPE_VECTOR3)
				if vector == null:
					return null
				columns.append(vector)
			return Basis(columns[0], columns[1], columns[2])
		TYPE_TRANSFORM2D:
			if not data is Array or (data as Array).size() != 3:
				return null
			var columns: Array = []
			for column: Variant in data:
				var vector: Variant = _decode_value(column, TYPE_VECTOR2)
				if vector == null:
					return null
				columns.append(vector)
			return Transform2D(columns[0], columns[1], columns[2])
		TYPE_TRANSFORM3D:
			if not data is Array or (data as Array).size() != 4:
				return null
			var columns: Array = []
			for column: Variant in data:
				var vector: Variant = _decode_value(column, TYPE_VECTOR3)
				if vector == null:
					return null
				columns.append(vector)
			return Transform3D(Basis(columns[0], columns[1], columns[2]), columns[3])
	return null
