extends RefCounted

## Internal binary projection. The catalog supplies order, bounds and widths.
const Codec := preload("simulation_codec.gd")


static func pack(exact: Array, schema: SimulationSchema) -> Array:
	if schema._remote_grid.is_empty(): return []
	if schema._accessors != null: return schema._accessors.pack_remote(exact)
	return _pack_generic(exact, schema)


static func _pack_generic(exact: Array, schema: SimulationSchema) -> Array:
	if schema._remote_grid.is_empty() or exact.size() != schema.fields.size(): return []
	var bytes := PackedByteArray()
	bytes.resize(schema._remote_grid_bytes)
	var offset := 0
	var grid_index := 0
	var projected: Array = [bytes]
	for index: int in exact.size():
		if grid_index == schema._remote_grid.size() or schema._remote_grid[grid_index].index != index:
			projected.append(exact[index])
			continue
		var grid := schema._remote_grid[grid_index]
		var original: Variant = exact[index]
		for component: int in grid.components:
			var actual: float = float(original) if grid.components == 1 else original[component]
			if not is_finite(actual) or actual < grid.first or actual > grid.last: return []
			var code := roundi((actual - grid.first) / grid.step)
			if code < 0 or code > grid.last_code: return []
			if grid.width == 1: bytes.encode_u8(offset, code)
			else: bytes.encode_u16(offset, code)
			offset += grid.width
		var decoded: Variant = _read(bytes, offset - grid.width * grid.components, grid)
		if not Codec._valid_field(decoded, schema.fields[index]): return []
		for component: int in grid.components:
			var before: float = float(original) if grid.components == 1 else original[component]
			var after: float = float(decoded) if grid.components == 1 else decoded[component]
			if absf(after - before) > grid.step * 0.5: return []
		grid_index += 1
	return projected


static func unpack(wire: Array, schema: SimulationSchema) -> Array:
	if schema._remote_grid.is_empty(): return []
	if schema._accessors != null: return schema._accessors.unpack_remote(wire)
	return _unpack_generic(wire, schema)


static func _unpack_generic(wire: Array, schema: SimulationSchema) -> Array:
	if schema._remote_grid.is_empty() or not is_packed(wire) \
			or wire.size() != schema.fields.size() - schema._remote_grid.size() + 1:
		return []
	var bytes: PackedByteArray = wire[0]
	if bytes.size() != schema._remote_grid_bytes: return []
	var exact: Array = []
	var wire_index := 1
	var grid_index := 0
	var offset := 0
	for index: int in schema.fields.size():
		if grid_index == schema._remote_grid.size() or schema._remote_grid[grid_index].index != index:
			exact.append(wire[wire_index])
			wire_index += 1
			continue
		var grid := schema._remote_grid[grid_index]
		var value: Variant = _read(bytes, offset, grid)
		if value == null: return []
		exact.append(value)
		offset += grid.width * grid.components
		grid_index += 1
	return exact


static func is_packed(wire: Variant) -> bool:
	return wire is Array and not wire.is_empty() and wire[0] is PackedByteArray


static func _read(bytes: PackedByteArray, offset: int, grid: SimulationSchema.RemoteGrid) -> Variant:
	var values := Vector4.ZERO
	for component: int in grid.components:
		var code := bytes.decode_u8(offset) if grid.width == 1 else bytes.decode_u16(offset)
		if code > grid.last_code: return null
		var value := grid.first + code * grid.step
		if value > grid.last: return null
		if grid.variant_type == TYPE_INT: return int(value)
		if grid.variant_type == TYPE_FLOAT: return value
		values[component] = value
		if not is_finite(values[component]) or values[component] < grid.first or values[component] > grid.last:
			return null
		offset += grid.width
	match grid.variant_type:
		TYPE_VECTOR2: return Vector2(values.x, values.y)
		TYPE_VECTOR3: return Vector3(values.x, values.y, values.z)
		TYPE_VECTOR4: return values
	return null
