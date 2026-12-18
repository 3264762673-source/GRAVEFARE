class_name SimulationCodec
extends RefCounted

const _MATH_NUMBER_BYTES: int = 384 if Vector3(1.0e-100, 0, 0).x != 0.0 else 96

## Strict JSON-safe record codec. The schema, never a packet, selects the script.
## Signed 64-bit integers use decimal strings to survive JSON persistence exactly.

static func validate(value: RefCounted, schema: SimulationSchema, json_size: bool = true) -> Error:
	if value == null or schema == null or not schema.valid or value.get_script() != schema.record_script:
		return ERR_INVALID_DATA
	if schema._accessors != null:
		if not schema._accessors.valid(value): return ERR_INVALID_DATA
		if json_size and not schema._native_layout_bounded and _record_byte_bound(value, schema) > SimulationSchema.MAX_RECORD_BYTES:
			return ERR_INVALID_DATA if encode(value, schema).is_empty() else OK
		return OK
	var byte_bound: int = 512
	for field: SimulationField in schema.fields:
		var item: Variant = value.get(field.field_name)
		if not _valid_field(item, field): return ERR_INVALID_DATA
		if not schema._native_layout_bounded and byte_bound <= SimulationSchema.MAX_RECORD_BYTES:
			byte_bound += 32 + field.field_name.length() * 6 + _field_byte_bound(item, field)
	if schema._native_layout_bounded or byte_bound <= SimulationSchema.MAX_RECORD_BYTES: return OK
	var fits := not encode(value, schema).is_empty() if json_size else _runtime_size_ok(value, schema)
	return OK if fits else ERR_INVALID_DATA


static func copy_record(value: RefCounted, schema: SimulationSchema, json_size: bool = true) -> RefCounted:
	if value == null or schema == null or not schema.valid or value.get_script() != schema.record_script:
		return null
	if schema._accessors != null:
		if json_size and not schema._native_layout_bounded and _record_byte_bound(value, schema) > SimulationSchema.MAX_RECORD_BYTES \
				and encode(value, schema).is_empty():
			return null
		var clone: RefCounted = schema._accessors.checked_copy(value)
		if value is SimEvent and clone is SimEvent: clone._stamp(value.event_id, value.tick, value.source)
		return clone
	var values: Array = []
	var byte_bound: int = 512
	for field: SimulationField in schema.fields:
		var field_value: Variant = value.get(field.field_name)
		if not _valid_field(field_value, field): return null
		values.append(_copy_field(field_value, field, json_size))
		if not schema._native_layout_bounded and byte_bound <= SimulationSchema.MAX_RECORD_BYTES:
			byte_bound += 32 + field.field_name.length() * 6 + _field_byte_bound(field_value, field)
	if not schema._native_layout_bounded and byte_bound > SimulationSchema.MAX_RECORD_BYTES:
		var fits := not encode(value, schema).is_empty() if json_size else _runtime_size_ok(value, schema)
		if not fits: return null
	var clone: RefCounted = schema.record_script.new()
	if clone == null or clone.get_script() != schema.record_script: return null
	for index: int in schema.fields.size():
		clone.set(schema.fields[index].field_name, values[index])
	if not _matches_values(clone, values, schema): return null
	if value is SimEvent and clone is SimEvent:
		clone._stamp(value.event_id, value.tick, value.source)
	return clone


static func _runtime_size_ok(value: RefCounted, schema: SimulationSchema) -> bool:
	if not _network_record_fits(_encode_network(value, schema), schema): return false
	# A committed State must fit the existing checkpoint envelope too. The
	# shared conservative bound skips this exact check for ordinary records.
	return schema.category != "state" or not encode(value, schema).is_empty()


static func encode(value: RefCounted, schema: SimulationSchema, json_size: bool = true) -> Dictionary:
	if value == null or schema == null or not schema.valid or value.get_script() != schema.record_script:
		return {}
	var payload: Dictionary = {}
	for field: SimulationField in schema.fields:
		var field_value: Variant = value.get(field.field_name)
		if not _valid_field(field_value, field): return {}
		payload[field.field_name] = _encode_field(field_value, field)

	# Validate the exact object returned to the boundary once. Rebuilding it
	# after validation repeated both field traversal and JSON serialization.
	var wire := {"schema": schema.fingerprint, "fields": payload}
	if not schema._native_layout_bounded and not _named_record_fits(wire, json_size):
		return {}
	return wire


static func _named_record_fits(wire: Dictionary, json_size: bool) -> bool:
	return var_to_bytes(wire).size() <= SimulationSchema.MAX_RECORD_BYTES \
		and (not json_size or JSON.stringify(wire).to_utf8_buffer().size() <= SimulationSchema.MAX_RECORD_BYTES)


static func _valid_record_wire(wire: Variant, schema: SimulationSchema) -> bool:
	if schema == null or not schema.valid or not wire is Dictionary or wire.size() != 2 \
			or not wire.has("schema") or not wire.schema is String or wire.schema != schema.fingerprint \
			or not wire.has("fields") or not wire.fields is Dictionary \
			or wire.fields.size() != schema.fields.size():
		return false
	for field: SimulationField in schema.fields:
		if not wire.fields.has(field.field_name) or not _valid_wire_field(wire.fields[field.field_name], field): return false
	return true


static func decode(wire: Variant, schema: SimulationSchema, json_size: bool = true) -> RefCounted:
	if not _valid_record_wire(wire, schema): return null
	# Bound the received record before constructing any game-owned object.
	if not _named_record_fits(wire, json_size):
		return null
	var values: Array = []
	for field: SimulationField in schema.fields:
		if not wire.fields.has(field.field_name):
			return null
		var raw: Variant = wire.fields[field.field_name]
		if not _valid_wire_field(raw, field):
			return null
		var decoded: Variant = _decode_field(raw, field, json_size)
		if not _valid_field(decoded, field):
			return null
		values.append(decoded)
	var record: RefCounted = schema.record_script.new()
	if record == null or record.get_script() != schema.record_script: return null
	for index: int in schema.fields.size():
		record.set(schema.fields[index].field_name, values[index])
	# Received numeric components may normalize when stored in native vectors.
	# Bound the canonical representation too; raw input size alone is insufficient.
	return record if _matches_values(record, values, schema) and validate(record, schema, json_size) == OK else null


static func _encode_network(value: RefCounted, schema: SimulationSchema) -> Array:
	if schema._accessors != null and schema._native_layout_bounded: return schema._accessors.values(value)
	# Catalog negotiation fixes field order/types. Persistence keeps its existing
	# named JSON codec; the typed byte channel need not repeat those descriptors.
	var values: Array = []
	for field: SimulationField in schema.fields:
		var item: Variant = value.get(field.field_name)
		values.append(_freeze_field(item, field) if field.variant_type in [TYPE_OBJECT, TYPE_ARRAY] else item)
	return values


static func _network_record_fits(values: Array, schema: SimulationSchema) -> bool:
	return schema._native_layout_bounded or var_to_bytes(values).size() <= SimulationSchema.MAX_RECORD_BYTES


static func _decode_network(values: Variant, schema: SimulationSchema) -> RefCounted:
	if schema == null or not schema.valid or not values is Array or values.size() != schema.fields.size() \
		or not _network_record_fits(values, schema): return null
	if schema._accessors != null: return schema._accessors.from_values(values)
	var native: Array = []
	for index: int in schema.fields.size():
		var field := schema.fields[index]
		var item: Variant = values[index]
		if field.variant_type in [TYPE_OBJECT, TYPE_ARRAY]:
			item = _thaw_field(item, field)
		if not _valid_field(item, field): return null
		native.append(item)
	var record: RefCounted = schema.record_script.new()
	if record == null or record.get_script() != schema.record_script: return null
	for index: int in schema.fields.size(): record.set(schema.fields[index].field_name, native[index])
	return record if _matches_values(record, native, schema) \
		and (schema._native_layout_bounded or validate(record, schema, false) == OK) else null


static func _field_values(value: RefCounted, schema: SimulationSchema) -> Array:
	if schema._accessors != null: return schema._accessors.values(value)
	# Snapshot only for comparison against an already validated record. Mutable
	# scoped references must be detached even when native fields are immutable.
	var values: Array = []
	for field: SimulationField in schema.fields:
		var item: Variant = value.get(field.field_name)
		values.append(_copy_field(item, field))
	return values


static func _matches_values(record: RefCounted, values: Array, schema: SimulationSchema) -> bool:
	if schema._accessors != null: return schema._accessors.matches(record, values)
	# Copy input is already canonical and byte-bounded, so exact equality
	# preserves its limits. Decode checks its canonical output size separately.
	for index: int in schema.fields.size():
		var actual: Variant = record.get(schema.fields[index].field_name)
		var expected: Variant = values[index]
		if not _same_field(actual, expected, schema.fields[index]): return false
	return true


static func _same_value_records(value: RefCounted, held: RefCounted, schema: SimulationSchema) -> bool:
	# Value-only records can be compared synchronously without exposing any
	# held field to object methods. Callers gate this on the verified layout.
	for field: SimulationField in schema.fields:
		if not _same_field(value.get(field.field_name), held.get(field.field_name), field):
			return false
	return true


static func _valid_field(value: Variant, field: SimulationField) -> bool:
	if field.record_schema != null:
		if not value is RefCounted or value.get_script() != field.record_schema.record_script: return false
		for child: SimulationField in field.record_schema.fields:
			if not _valid_field(value.get(child.field_name), child): return false
		return true
	if field.element != null:
		if not value is Array or not value.is_typed() or value.get_typed_builtin() != field.element.variant_type \
				or value.get_typed_script() != _element_script(field.element) \
				or value.size() < field.array_bounds.x or value.size() > field.array_bounds.y: return false
		# The typed array already enforces the element type. Every bool and int
		# is representable unless the descriptor imposes a value restriction.
		if field.element.variant_type in [TYPE_BOOL, TYPE_INT] \
				and field.element.bounds.is_empty() and field.element.enum_values.is_empty():
			return true
		for item: Variant in value:
			if not _valid_field(item, field.element): return false
		return true
	if field.variant_type == TYPE_OBJECT:
		return (value == null and field.nullable) or (value is EntityRef and value._valid())
	if typeof(value) != field.variant_type:
		return false
	match field.variant_type:
		TYPE_FLOAT:
			if not is_finite(value): return false
		TYPE_VECTOR2, TYPE_VECTOR3, TYPE_VECTOR4, TYPE_BASIS, TYPE_TRANSFORM2D, TYPE_TRANSFORM3D:
			if not value.is_finite(): return false
		TYPE_QUATERNION:
			if not value.is_finite() or not value.is_normalized(): return false
	if not field.bounds.is_empty() and (value < field.bounds[0] or value > field.bounds[1]):
		return false
	if not field.enum_values.is_empty() and value not in field.enum_values:
		return false
	return true


static func _encode_field(value: Variant, field: SimulationField) -> Variant:
	if field.record_schema != null:
		var fields: Dictionary = {}
		for child: SimulationField in field.record_schema.fields:
			fields[child.field_name] = _encode_field(value.get(child.field_name), child)
		# The owning boundary checks the entire tree's bytes once. A too-large
		# child must never become an empty placeholder in an accepted parent.
		return {"schema": field.record_schema.fingerprint, "fields": fields}
	if field.element != null:
		var items: Array = []
		if field.element.variant_type == TYPE_INT:
			for item: int in value: items.append(str(item))
			return items
		for item: Variant in value: items.append(_encode_field(item, field.element))
		return items
	match field.variant_type:
		TYPE_INT:
			return str(value)
		TYPE_OBJECT:
			if value == null:
				return null
			var reference: Dictionary = value._to_wire()
			reference.id = str(reference.id)
			reference.generation = str(reference.generation)
			return reference
		TYPE_VECTOR2:
			return [value.x, value.y]
		TYPE_VECTOR3:
			return [value.x, value.y, value.z]
		TYPE_VECTOR4, TYPE_QUATERNION:
			return [value.x, value.y, value.z, value.w]
		TYPE_BASIS:
			return [value.x.x, value.x.y, value.x.z, value.y.x, value.y.y, value.y.z, value.z.x, value.z.y, value.z.z]
		TYPE_TRANSFORM2D:
			return [value.x.x, value.x.y, value.y.x, value.y.y, value.origin.x, value.origin.y]
		TYPE_TRANSFORM3D:
			return [value.basis.x.x, value.basis.x.y, value.basis.x.z,
				value.basis.y.x, value.basis.y.y, value.basis.y.z,
				value.basis.z.x, value.basis.z.y, value.basis.z.z,
				value.origin.x, value.origin.y, value.origin.z]
	return value


static func _valid_wire_field(value: Variant, field: SimulationField) -> bool:
	if field.record_schema != null: return _valid_record_wire(value, field.record_schema)
	if field.element != null:
		if not value is Array or value.size() < field.array_bounds.x or value.size() > field.array_bounds.y: return false
		for item: Variant in value:
			if not _valid_wire_field(item, field.element): return false
		return true
	match field.variant_type:
		TYPE_BOOL:
			return value is bool
		TYPE_INT:
			return _integer_string(value)
		TYPE_FLOAT:
			return (value is float or value is int) and is_finite(float(value))
		TYPE_OBJECT:
			if value == null:
				return field.nullable
			if not value is Dictionary or not value.has("id") or not value.has("generation") \
					or not _integer_string(value.id) or not _integer_string(value.generation):
				return false
			var reference: Dictionary = value.duplicate()
			reference.id = value.id.to_int()
			reference.generation = value.generation.to_int()
			return EntityRef._from_wire(reference) != null
		TYPE_VECTOR2, TYPE_VECTOR3, TYPE_VECTOR4, TYPE_QUATERNION, TYPE_BASIS, TYPE_TRANSFORM2D, TYPE_TRANSFORM3D:
			var count := 2 if field.variant_type == TYPE_VECTOR2 else (3 if field.variant_type == TYPE_VECTOR3 else 4)
			if field.variant_type == TYPE_BASIS: count = 9
			elif field.variant_type == TYPE_TRANSFORM2D: count = 6
			elif field.variant_type == TYPE_TRANSFORM3D: count = 12
			if not value is Array or value.size() != count:
				return false
			for component: Variant in value:
				if (not component is float and not component is int) or not is_finite(float(component)):
					return false
			return true
	return false


static func _decode_field(value: Variant, field: SimulationField, json_size: bool = true) -> Variant:
	if field.record_schema != null: return decode(value, field.record_schema, json_size)
	if field.element != null:
		var items := _empty_array(field.element)
		for item: Variant in value:
			var decoded: Variant = _decode_field(item, field.element, json_size)
			if not _valid_field(decoded, field.element): return null
			items.append(decoded)
		return items
	match field.variant_type:
		TYPE_INT:
			return value.to_int()
		TYPE_FLOAT:
			return float(value)
		TYPE_OBJECT:
			if value == null:
				return null
			var reference: Dictionary = value.duplicate()
			reference.id = value.id.to_int()
			reference.generation = value.generation.to_int()
			return EntityRef._from_wire(reference)
		TYPE_VECTOR2:
			return Vector2(value[0], value[1])
		TYPE_VECTOR3:
			return Vector3(value[0], value[1], value[2])
		TYPE_VECTOR4:
			return Vector4(value[0], value[1], value[2], value[3])
		TYPE_QUATERNION:
			return Quaternion(value[0], value[1], value[2], value[3])
		TYPE_BASIS:
			return Basis(Vector3(value[0], value[1], value[2]), Vector3(value[3], value[4], value[5]), Vector3(value[6], value[7], value[8]))
		TYPE_TRANSFORM2D:
			return Transform2D(Vector2(value[0], value[1]), Vector2(value[2], value[3]), Vector2(value[4], value[5]))
		TYPE_TRANSFORM3D:
			return Transform3D(Basis(Vector3(value[0], value[1], value[2]), Vector3(value[3], value[4], value[5]),
				Vector3(value[6], value[7], value[8])), Vector3(value[9], value[10], value[11]))
	return value


static func _element_script(element: SimulationField) -> Script:
	if element.record_schema != null: return element.record_schema.record_script
	return preload("../contracts/entity_ref.gd") if element.variant_type == TYPE_OBJECT else null


static func _empty_array(element: SimulationField) -> Array:
	return Array([], element.variant_type, &"RefCounted" if element.variant_type == TYPE_OBJECT else &"", _element_script(element))


static func _copy_field(value: Variant, field: SimulationField, json_size: bool = false) -> Variant:
	if field.record_schema != null: return copy_record(value, field.record_schema, json_size)
	if field.element != null:
		if field.element.variant_type in [TYPE_BOOL, TYPE_INT]:
			return value.duplicate()
		var items := _empty_array(field.element)
		for item: Variant in value: items.append(_copy_field(item, field.element, json_size))
		return items
	return value.copy() if value is EntityRef else value


static func _same_field(actual: Variant, expected: Variant, field: SimulationField) -> bool:
	if typeof(actual) != typeof(expected): return false
	if field.record_schema != null:
		if not actual is RefCounted or not expected is RefCounted \
				or actual.get_script() != field.record_schema.record_script or expected.get_script() != field.record_schema.record_script: return false
		for child: SimulationField in field.record_schema.fields:
			if not _same_field(actual.get(child.field_name), expected.get(child.field_name), child): return false
		return true
	if field.element != null:
		if not actual is Array or not expected is Array or actual.size() != expected.size() \
				or not actual.is_same_typed(expected): return false
		if actual.get_typed_builtin() in [TYPE_BOOL, TYPE_INT]:
			return actual == expected
		for index: int in actual.size():
			if not _same_field(actual[index], expected[index], field.element): return false
		return true
	if actual is EntityRef: return expected is EntityRef and actual.equals(expected)
	return actual == expected


static func _integer_string(value: Variant) -> bool:
	if not value is String or value.is_empty() or value.length() > 20 or not value.is_valid_int():
		return false
	# Canonical roundtrip rejects overflow, leading zeros, signs and whitespace.
	return str(value.to_int()) == value


static func _record_byte_bound(value: RefCounted, schema: SimulationSchema) -> int:
	var total: int = 512
	for field: SimulationField in schema.fields:
		total += 32 + field.field_name.length() * 6 + _field_byte_bound(value.get(field.field_name), field)
		if total > SimulationSchema.MAX_RECORD_BYTES: break
	return total


static func _field_byte_bound(value: Variant, field: SimulationField) -> int:
	if field.record_schema != null: return _record_byte_bound(value, field.record_schema)
	if field.element != null:
		if field.element.variant_type in [TYPE_BOOL, TYPE_INT]:
			return 32 + 32 * value.size()
		var total: int = 32
		for item: Variant in value:
			total += _field_byte_bound(item, field.element)
			if total > SimulationSchema.MAX_RECORD_BYTES: break
		return total
	match field.variant_type:
		TYPE_OBJECT: return 32 if value == null else SimulationSchema.MAX_RECORD_BYTES + 1
		TYPE_BOOL, TYPE_INT: return 32
		TYPE_FLOAT: return 32 + _number_byte_bound(value)
		TYPE_VECTOR2: return 32 + 2 * _MATH_NUMBER_BYTES
		TYPE_VECTOR3: return 32 + 3 * _MATH_NUMBER_BYTES
		TYPE_VECTOR4, TYPE_QUATERNION: return 32 + 4 * _MATH_NUMBER_BYTES
		TYPE_BASIS: return 32 + 9 * _MATH_NUMBER_BYTES
		TYPE_TRANSFORM2D: return 32 + 6 * _MATH_NUMBER_BYTES
		TYPE_TRANSFORM3D: return 32 + 12 * _MATH_NUMBER_BYTES
	return SimulationSchema.MAX_RECORD_BYTES + 1


static func _number_byte_bound(value: float) -> int:
	var magnitude: float = absf(value)
	return 96 if magnitude == 0.0 or (magnitude >= 1.0e-64 and magnitude <= 1.0e48) else 384


static func _freeze_field(value: Variant, field: SimulationField) -> Variant:
	if field.record_schema != null:
		var fields: Array = []
		for child: SimulationField in field.record_schema.fields:
			fields.append(_freeze_field(value.get(child.field_name), child))
		fields.make_read_only()
		return fields
	if field.element != null:
		if field.element.variant_type != TYPE_OBJECT:
			var detached: Array = value.duplicate()
			detached.make_read_only()
			return detached
		var items: Array = []
		for item: Variant in value: items.append(_freeze_field(item, field.element))
		items.make_read_only()
		return items
	if field.variant_type != TYPE_OBJECT: return value
	var reference: Array = []
	if value != null:
		# Keep the reference wire callback boundary. Publication rechecks owner
		# and scoped identity after a reference encoder returns.
		var data: Dictionary = value._to_wire()
		if data.size() != 5 or not data.get("session") is String or not data.get("runtime") is String \
				or not data.get("map") is String or not data.get("id") is int or not data.get("generation") is int:
			return false
		reference.assign([data.session, data.runtime, data.map, data.id, data.generation])
	reference.make_read_only()
	return reference


# False is deliberately outside every composite field's native type. In
# particular, malformed input must stay distinct from a valid nullable ref.
static func _thaw_field(value: Variant, field: SimulationField) -> Variant:
	if field.variant_type not in [TYPE_OBJECT, TYPE_ARRAY]: return value
	if not value is Array: return false
	if field.record_schema != null:
		var schema := field.record_schema
		if value.size() != schema.fields.size(): return false
		var fields: Array = []
		for index: int in schema.fields.size():
			var child := schema.fields[index]
			var decoded: Variant = _thaw_field(value[index], child)
			if not _valid_field(decoded, child): return false
			fields.append(decoded)
		var record: RefCounted = schema.record_script.new()
		if record == null or record.get_script() != schema.record_script: return false
		for index: int in schema.fields.size():
			record.set(schema.fields[index].field_name, fields[index])
		return record if _matches_values(record, fields, schema) else false
	if field.element != null:
		if value.size() < field.array_bounds.x or value.size() > field.array_bounds.y: return false
		var items := _empty_array(field.element)
		for item: Variant in value:
			var decoded: Variant = _thaw_field(item, field.element)
			if not _valid_field(decoded, field.element): return false
			items.append(decoded)
		return items
	if value.is_empty(): return null if field.nullable else false
	if value.size() != 5: return false
	var reference := EntityRef._from_wire({"session": value[0], "runtime": value[1],
		"map": value[2], "id": value[3], "generation": value[4]})
	return reference if reference != null else false
