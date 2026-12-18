@tool
extends RefCounted
## Generates specialized accessors for validated records at build time.
## Trusted catalogs reference these scripts; network data never selects code.
const REVISION := 10


static func generate(schema: SimulationSchema) -> Script:
	var schemas: Array[SimulationSchema] = [schema]
	var bundle := generate_bundle(schemas)
	if bundle == null: return null
	schema._accessor_bundle = bundle
	var member: Variant = bundle.get_script_constant_map().get("Schema_" + schema.fingerprint)
	return member if member is Script else null


## 内部构建入口；同一声明脚本的记录辅助代码共享一个文件。
static func generate_bundle(schemas: Array[SimulationSchema], source_digest: String = "") -> Script:
	if schemas.is_empty(): return null
	var declaring: Script
	var unique: Dictionary[String, SimulationSchema] = {}
	for schema: SimulationSchema in schemas:
		if schema == null or not schema.valid \
				or schema.declaring_script == null or schema.declaring_script.resource_path.is_empty(): return null
		if declaring == null: declaring = schema.declaring_script
		if schema.declaring_script != declaring: return null
		if unique.has(schema.fingerprint) and (unique[schema.fingerprint].record_script != schema.record_script \
				or unique[schema.fingerprint].inner_class_name != schema.inner_class_name): return null
		unique[schema.fingerprint] = schema
	var fingerprints: Array[String] = unique.keys()
	fingerprints.sort()
	if source_digest.is_empty(): source_digest = SimulationCatalogBuilder._semantic_digest(declaring)
	if source_digest.length() != 64: return null
	var source := "extends RefCounted\nconst REVISION = %d\nconst SOURCE_DIGEST = %s\nconst DECLARING_SCRIPT = preload(%s)\n" % [REVISION, var_to_str(source_digest), var_to_str(declaring.resource_path)]
	for fingerprint: String in fingerprints:
		var body := _record_source(unique[fingerprint])
		if body.is_empty(): return null
		source += "\nclass Schema_%s extends RefCounted:\n%s" % [fingerprint, body.indent("\t")]
	# Content-addressed containers keep an old catalog's inner Script references
	# intact until its owner retires; schema changes never rewrite that container.
	var digest := JSON.stringify([REVISION, declaring.resource_path, source_digest, fingerprints]).sha256_text()
	var path := "res://gamewave_generated/accessors_bundle_%s_%d.gd" % [digest, REVISION]
	if DirAccess.make_dir_recursive_absolute("res://gamewave_generated") != OK: return null
	var changed := not FileAccess.file_exists(path) or FileAccess.get_file_as_string(path) != source
	if changed:
		var file := FileAccess.open(path, FileAccess.WRITE)
		if file == null: return null
		file.store_string(source)
		file.close()
	var bundle := ResourceLoader.load(path, "Script", ResourceLoader.CACHE_MODE_REPLACE if changed else ResourceLoader.CACHE_MODE_REUSE) as Script
	if bundle == null: return null
	# Restoring old source bytes can reuse a path whose Script is still cached by
	# an older catalog. Godot's resource cache does not recompile GDScript here.
	# SDK base changes can also replace inner Record classes without changing a
	# model's gameplay digest. Check the actual compiled identity in both cases.
	if changed or bundle.source_code != source or not _matches_records(bundle, schemas):
		bundle.source_code = source
		if bundle.reload(true) != OK or not _matches_records(bundle, schemas): return null
	return bundle


static func _matches_records(bundle: Script, schemas: Array[SimulationSchema]) -> bool:
	var members := bundle.get_script_constant_map()
	for schema: SimulationSchema in schemas:
		var member: Variant = members.get("Schema_" + schema.fingerprint)
		if not member is Script: return false
		var metadata: Dictionary = member.get_script_constant_map()
		if metadata.get("REVISION") != REVISION or metadata.get("FINGERPRINT") != schema.fingerprint \
				or metadata.get("Record") != schema.record_script: return false
		if not schema._native_layout_bounded and (not member.has_method("_refresh_schema") or not member._refresh_schema()): return false
	return true


static func _record_source(schema: SimulationSchema) -> String:
	if not schema._native_layout_bounded: return _composite_record_source(schema)
	var source := "const REVISION = %d\nconst FINGERPRINT = %s\n" % [REVISION, var_to_str(schema.fingerprint)]
	source += "const Record = preload(%s)%s\n" % [var_to_str(schema.declaring_script.resource_path),
		"." + schema.inner_class_name if not schema.inner_class_name.is_empty() else ""]
	source += "\nstatic func _refresh_schema() -> bool:\n\treturn true\n"
	var names: Array[String] = []
	var checks: Array[String] = []
	var assignments: Array[String] = []
	var equalities: Array[String] = []
	var flat: Array[String] = []
	var checked_flat: Array[String] = []
	var flat_keys: Array[String] = []
	var flat_locals := ""
	var locals := ""
	var prefix := "_sim_s_" if schema.category == "state" else "_sim_i_"
	for index: int in schema.fields.size():
		var field := schema.fields[index]
		var name := field.field_name
		# Field names come from compiled Script properties, not source fragments.
		if not name.is_valid_identifier(): return ""
		# Bit-preserving constants avoid rounding range metadata in generated
		# decimal source. They initialize once in this trusted local script.
		if not field.bounds.is_empty():
			for boundary: int in 2:
				source += "static var _bound_%s_%d: float = bytes_to_var(PackedByteArray(%s))\n" % [name, boundary, var_to_str(Array(var_to_bytes(field.bounds[boundary])))]
		var local := "v%d" % index
		names.append("value." + name)
		locals += "\tvar %s := value.%s\n" % [local, name]
		checks.append(_check(local, field, false))
		assignments.append("\tclone.%s = %s\n" % [name, local])
		equalities.append("clone.%s == %s" % [name, local])
		flat.append("%s: value.%s" % [var_to_str(prefix + name), name])
		checked_flat.append("%s: %s" % [var_to_str(prefix + name), local])
		flat_keys.append("values.has(%s)" % var_to_str(prefix + name))
		flat_locals += "\tvar %s: Variant = values[%s]\n" % [local, var_to_str(prefix + name)]
	var valid_checks: Array[String] = []
	var input_checks: Array[String] = []
	var input_locals := ""
	var matches: Array[String] = []
	var same: Array[String] = []
	for index: int in schema.fields.size():
		var field := schema.fields[index]
		same.append("value.%s == other.%s" % [field.field_name, field.field_name])
		valid_checks.append(_check("value." + field.field_name, field, false))
		input_checks.append(_check("v%d" % index, field, true))
		input_locals += "\tvar v%d: Variant = values[%d]\n" % [index, index]
		# Bounded Record members are statically typed. Check the untyped
		# snapshot against that type without loading the member twice.
		if field.variant_type in [TYPE_BOOL, TYPE_INT]:
			matches.append("is_same(value.%s, values[%d])" % [field.field_name, index])
		else:
			matches.append("(typeof(values[%d]) == %d and value.%s == values[%d])" % [index, field.variant_type, field.field_name, index])
	source += "\nstatic func same(value: Record, other: Record) -> bool:\n\treturn %s\n" % _and(same)
	source += "\nstatic func valid(value: Record) -> bool:\n\treturn %s\n" % _and(valid_checks)
	source += "\nstatic func values(value: Record) -> Array:\n\treturn [%s]\n" % ", ".join(names)
	source += "\nstatic func matches(value: Record, values: Array) -> bool:\n\treturn values.size() == %d and %s\n" % [names.size(), _and(matches)]
	source += "\nstatic func flat(value: Record) -> Dictionary:\n\treturn {%s}\n" % ", ".join(flat)
	source += "\nstatic func checked_flat(value: Record) -> Dictionary:\n" + locals
	source += "\treturn {%s} if %s else {}\n" % [", ".join(checked_flat), _and(checks)]
	source += "\nstatic func checked_copy(value: Record) -> RefCounted:\n" + locals
	source += "\tif not (%s): return null\n" % _and(checks)
	source += "\tvar clone := Record.new()\n\tif clone == null or clone.get_script() != Record: return null\n" + "".join(assignments)
	source += "\treturn clone if %s else null\n" % _and(equalities)
	# Reuse from_flat's exact ingress checks without constructing a record.
	source += "\nstatic func valid_flat(values: Dictionary) -> bool:\n"
	source += "\tif values.size() != %d or not (%s): return false\n" % [names.size(), _and(flat_keys)]
	source += flat_locals + "\treturn %s\n" % _and(input_checks)

	source += "\nstatic func from_flat(values: Dictionary) -> RefCounted:\n"
	source += "\tif values.size() != %d or not (%s): return null\n" % [names.size(), _and(flat_keys)]
	source += flat_locals + "\tif not (%s): return null\n" % _and(input_checks)
	source += "\tvar clone := Record.new()\n\tif clone == null or clone.get_script() != Record: return null\n" + "".join(assignments)
	source += "\treturn clone if %s else null\n" % _and(equalities)
	source += "\nstatic func from_values(values: Array) -> RefCounted:\n\tif values.size() != %d: return null\n" % names.size()
	source += input_locals + "\tif not (%s): return null\n" % _and(input_checks)
	source += "\tvar clone := Record.new()\n\tif clone == null or clone.get_script() != Record: return null\n" + "".join(assignments)
	source += "\treturn clone if %s else null\n" % _and(equalities)
	if not schema._remote_grid.is_empty(): source += _remote_grid_source(schema)
	return source


static func _remote_grid_source(schema: SimulationSchema) -> String:
	var constants := ""
	var readers := ""
	var pack := "\nstatic func pack_remote(exact: Array) -> Array:\n\tif exact.size() != %d: return []\n" % schema.fields.size()
	pack += "\tvar bytes := PackedByteArray()\n\tbytes.resize(%d)\n" % schema._remote_grid_bytes
	var projected: Array[String] = ["bytes"]
	var unpacked: Array[String] = []
	var grid_index := 0
	var offset := 0
	for index: int in schema.fields.size():
		if grid_index == schema._remote_grid.size() or schema._remote_grid[grid_index].index != index:
			unpacked.append("wire[%d]" % projected.size())
			projected.append("exact[%d]" % index)
			continue
		var grid := schema._remote_grid[grid_index]
		var suffix := str(index)
		for bound: Array in [["first", grid.first], ["last", grid.last], ["step", grid.step]]:
			constants += "static var _grid_%s_%s: float = bytes_to_var(PackedByteArray(%s))\n" % [bound[0], suffix, var_to_str(Array(var_to_bytes(bound[1])))]
		var first := "_grid_first_" + suffix
		var last := "_grid_last_" + suffix
		var step := "_grid_step_" + suffix
		var original := "original_" + suffix
		var reader := "_read_grid_" + suffix
		var converted := "decoded_" + suffix
		var raw := "raw_" + suffix
		var type_name := type_string(grid.variant_type)
		pack += "\tvar %s: %s = exact[%d]\n" % [original, type_name, index]
		readers += "\nstatic func %s(bytes: PackedByteArray) -> Variant:\n" % reader
		var values: Array[String] = []
		var error_checks: Array[String] = []
		for component: int in grid.components:
			var component_suffix := "%s_%d" % [suffix, component]
			var component_path := "" if grid.components == 1 else "." + "xyzw"[component]
			var actual := "float(%s)" % original if component_path.is_empty() else original + component_path
			var code := "code_" + component_suffix
			var value := "component_%d" % component
			var width := grid.width * 8
			pack += "\tif not is_finite(%s) or %s < %s or %s > %s: return []\n" % [actual, actual, first, actual, last]
			pack += "\tvar %s := roundi((%s - %s) / %s)\n" % [code, actual, first, step]
			pack += "\tif %s < 0 or %s > %d: return []\n\tbytes.encode_u%d(%d, %s)\n" % [code, code, grid.last_code, width, offset, code]
			readers += "\tvar %s := bytes.decode_u%d(%d)\n\tif %s > %d: return null\n" % [code, width, offset, code, grid.last_code]
			readers += "\tvar %s := %s + %s * %s\n\tif %s > %s: return null\n" % [value, first, code, step, value, last]
			values.append(value)
			error_checks.append("absf(%s - %s%s) <= %s * 0.5" % [actual, converted, component_path, step])
			offset += grid.width
		readers += "\tvar value := %s(%s)\n" % [type_name, ", ".join(values)]
		if grid.components > 1:
			for component: int in grid.components:
				var value := "value." + "xyzw"[component]
				readers += "\tif not is_finite(%s) or %s < %s or %s > %s: return null\n" % [value, value, first, value, last]
		readers += "\treturn value\n"
		pack += "\tvar %s: Variant = %s(bytes)\n\tif %s == null: return []\n" % [raw, reader, raw]
		pack += "\tvar %s: %s = %s\n" % [converted, type_name, raw]
		pack += "\tif not (%s and %s): return []\n" % [_check(converted, schema.fields[index], false), _and(error_checks)]
		unpacked.append(raw)
		grid_index += 1
	pack += "\treturn [%s]\n" % ", ".join(projected)
	var unpack := "\nstatic func unpack_remote(wire: Array) -> Array:\n\tif wire.size() != %d or not wire[0] is PackedByteArray: return []\n" % projected.size()
	unpack += "\tvar bytes: PackedByteArray = wire[0]\n\tif bytes.size() != %d: return []\n" % schema._remote_grid_bytes
	for grid: SimulationSchema.RemoteGrid in schema._remote_grid:
		unpack += "\tvar raw_%d: Variant = _read_grid_%d(bytes)\n\tif raw_%d == null: return []\n" % [grid.index, grid.index, grid.index]
	unpack += "\treturn [%s]\n" % ", ".join(unpacked)
	return constants + readers + pack + unpack


static func _and(values: Array[String]) -> String:
	return " and ".join(values) if not values.is_empty() else "true"


static func _check(value: String, field: SimulationField, ingress: bool, descriptor: String = "") -> String:
	if _native_array(field): return "_valid_array_%s(%s)" % [field.field_name, value]
	if field.variant_type in [TYPE_OBJECT, TYPE_ARRAY]:
		return "Codec._valid_field(%s, %s)" % [value, descriptor]
	var checks: Array[String] = []
	if ingress: checks.append("typeof(%s) == %d" % [value, field.variant_type])
	match field.variant_type:
		TYPE_FLOAT: checks.append("is_finite(%s)" % value)
		TYPE_VECTOR2, TYPE_VECTOR3, TYPE_VECTOR4, TYPE_BASIS, TYPE_TRANSFORM2D, TYPE_TRANSFORM3D: checks.append("%s.is_finite()" % value)
		TYPE_QUATERNION:
			checks.append("(%s.is_finite() and %s.is_normalized())" % [value, value])
	if not field.bounds.is_empty():
		checks.append("(%s >= %s and %s <= %s)" % [value, "_bound_%s_0" % field.field_name, value, "_bound_%s_1" % field.field_name])
	if not field.enum_values.is_empty(): checks.append("%s in %s" % [value, var_to_str(Array(field.enum_values))])
	return "(" + _and(checks) + ")"


static func _composite_record_source(schema: SimulationSchema) -> String:
	var source := "const REVISION = %d\nconst FINGERPRINT = %s\n" % [REVISION, var_to_str(schema.fingerprint)]
	source += "const Record = preload(%s)%s\n" % [var_to_str(schema.declaring_script.resource_path),
		"." + schema.inner_class_name if not schema.inner_class_name.is_empty() else ""]
	source += "const Codec = preload('res://addons/gamewave_sdk/simulation/schema/simulation_codec.gd')\n"
	source += "static var _schema: SimulationSchema\n"
	source += "\nstatic func _refresh_schema() -> bool:\n\t_schema = SimulationSchema.from_script(Record, %s, %s)\n\treturn _schema.valid and _schema.fingerprint == FINGERPRINT\n" % [var_to_str(schema.category), var_to_str(schema.type_id)]
	var valid_checks: Array[String] = []
	var local_checks: Array[String] = []
	var ingress_checks: Array[String] = []
	var same: Array[String] = []
	var matches: Array[String] = []
	var values: Array[String] = []
	var flat: Array[String] = []
	var checked_flat: Array[String] = []
	var keys: Array[String] = []
	var equalities: Array[String] = []
	var locals := ""
	var copy_assignments := ""
	var assignments := ""
	var flat_locals := ""
	var network_locals := ""
	var budget := 512
	var math_components := 0
	var bound_locals := ""
	var budget_terms: Array[String] = []
	var prefix := "_sim_s_" if schema.category == "state" else "_sim_i_"
	for index: int in schema.fields.size():
		var field := schema.fields[index]
		var name := field.field_name
		if not name.is_valid_identifier(): return ""
		if not field.bounds.is_empty():
			for boundary: int in 2:
				source += "static var _bound_%s_%d: float = bytes_to_var(PackedByteArray(%s))\n" % [name, boundary, var_to_str(Array(var_to_bytes(field.bounds[boundary])))]
		var descriptor := "_schema.fields[%d]" % index
		var local := "v%d" % index
		var member := "value." + name
		var composite := field.variant_type in [TYPE_OBJECT, TYPE_ARRAY]
		var copied := (local + ".duplicate()" if _native_array(field) else "Codec._copy_field(%s, %s)" % [local, descriptor]) if composite else local
		if _native_array(field):
			source += "\nstatic func _valid_array_%s(value: Variant) -> bool:\n" % name
			source += "\tif not value is Array or not value.is_typed() or value.get_typed_builtin() != %d or value.get_typed_script() != null or value.size() < %d or value.size() > %d: return false\n" % [field.element.variant_type, field.array_bounds.x, field.array_bounds.y]
			var check := _check("item", field.element, false)
			if check != "(true)": source += "\tfor item: Variant in value:\n\t\tif not %s: return false\n" % check
			source += "\treturn true\n"
		var encoded := "EntitySync._history_value(%s, %s)" % [local, descriptor] if composite else local
		var equal := "Codec._same_field(clone.%s, %s, %s)" % [name, local, descriptor] if composite else "clone.%s == %s" % [name, local]
		locals += "\tvar %s = %s\n" % [local, member]
		valid_checks.append(_check(member, field, false, descriptor))
		local_checks.append(_check(local, field, false, descriptor))
		ingress_checks.append(_check(local, field, true, descriptor))
		values.append(copied.replace(local, member))
		same.append("Codec._same_field(%s, other.%s, %s)" % [member, name, descriptor] if composite else "%s == other.%s" % [member, name])
		matches.append("Codec._same_field(%s, values[%d], %s)" % [member, index, descriptor] if composite else "(typeof(%s) == typeof(values[%d]) and %s == values[%d])" % [member, index, member, index])
		equalities.append(equal)
		copy_assignments += "\tclone.%s = %s\n" % [name, copied]
		assignments += "\tclone.%s = %s\n" % [name, local]
		keys.append("values.has(%s)" % var_to_str(prefix + name))
		flat.append("%s: %s" % [var_to_str(prefix + name), encoded.replace(local, member)])
		checked_flat.append("%s: %s" % [var_to_str(prefix + name), encoded])
		flat_locals += "\tvar %s: Variant = values[%s]\n" % [local, var_to_str(prefix + name)]
		network_locals += "\tvar %s: Variant = values[%d]\n" % [local, index]
		if composite:
			flat_locals += "\t%s = EntitySync._history_decode(%s, %s)\n" % [local, local, descriptor]
			network_locals += "\t%s = Codec._thaw_field(%s, %s)\n" % [local, local, descriptor]
		# 字段名在构建时已知，使用实际转义字节数，避免把普通状态误判为需要完整编码。
		budget += 32 + JSON.stringify(name).to_utf8_buffer().size()
		var fixed := _fixed_byte_bound(field)
		if fixed.x >= 0:
			budget += fixed.x
			math_components += fixed.y
		elif field.variant_type == TYPE_FLOAT:
			budget += 32
			var magnitude := "m%d" % index
			bound_locals += "\tvar %s: float = absf(%s)\n" % [magnitude, member]
			budget_terms.append("(96 if %s == 0.0 or (%s >= 1.0e-64 and %s <= 1.0e48) else 384)" % [magnitude, magnitude, magnitude])
		elif field.element != null and _fixed_byte_bound(field.element).x >= 0:
			var element := _fixed_byte_bound(field.element)
			budget += 32
			budget_terms.append("%s.size() * (%d + %d * Codec._MATH_NUMBER_BYTES)" % [member, element.x, element.y])
		else: budget_terms.append("Codec._field_byte_bound(%s, %s)" % [member, descriptor])
	if math_components > 0: budget_terms.append("%d * Codec._MATH_NUMBER_BYTES" % math_components)
	var bound := str(budget) + (" + " + " + ".join(budget_terms) if not budget_terms.is_empty() else "")
	source += "\nstatic func _size_ok(value: Record) -> bool:\n" + bound_locals + "\treturn %s <= SimulationSchema.MAX_RECORD_BYTES or Codec._runtime_size_ok(value, _schema)\n" % bound
	source += "\nstatic func same(value: Record, other: Record) -> bool:\n\treturn %s\n" % _and(same)
	source += "\nstatic func valid(value: Record) -> bool:\n\treturn %s and _size_ok(value)\n" % _and(valid_checks)
	source += "\nstatic func values(value: Record) -> Array:\n\treturn [%s]\n" % ", ".join(values)
	source += "\nstatic func matches(value: Record, values: Array) -> bool:\n\treturn values.size() == %d and %s\n" % [values.size(), _and(matches)]
	source += "\nstatic func flat(value: Record) -> Dictionary:\n\treturn {%s}\n" % ", ".join(flat)
	source += "\nstatic func checked_flat(value: Record) -> Dictionary:\n" + locals
	source += "\treturn {%s} if %s and _size_ok(value) else {}\n" % [", ".join(checked_flat), _and(local_checks)]
	var clone := "\tvar clone := Record.new()\n\tif clone == null or clone.get_script() != Record: return null\n"
	source += "\nstatic func checked_copy(value: Record) -> RefCounted:\n" + locals
	source += "\tif not (%s) or not _size_ok(value): return null\n" % _and(local_checks)
	source += clone + copy_assignments + "\treturn clone if %s else null\n" % _and(equalities)
	source += "\nstatic func from_flat(values: Dictionary) -> RefCounted:\n\tif values.size() != %d or not (%s): return null\n" % [values.size(), _and(keys)]
	source += flat_locals + "\tif not (%s): return null\n" % _and(ingress_checks)
	source += clone + assignments + "\treturn clone if %s and _size_ok(clone) else null\n" % _and(equalities)
	source += "\nstatic func from_values(values: Array) -> RefCounted:\n\tif values.size() != %d: return null\n" % values.size()
	source += network_locals + "\tif not (%s): return null\n" % _and(ingress_checks)
	source += clone + assignments + "\treturn clone if %s and _size_ok(clone) else null\n" % _and(equalities)
	return source


static func _native_array(field: SimulationField) -> bool:
	return field.element != null and field.element.record_schema == null \
		and field.element.variant_type not in [TYPE_OBJECT, TYPE_ARRAY] \
		and field.element.bounds.is_empty() and field.element.enum_values.is_empty()


static func _fixed_byte_bound(field: SimulationField) -> Vector2i:
	if field.record_schema != null:
		var total := Vector2i(512, 0)
		for child: SimulationField in field.record_schema.fields:
			var bound := _fixed_byte_bound(child)
			if bound.x < 0: return Vector2i(-1, 0)
			var overhead := 32 + JSON.stringify(child.field_name).to_utf8_buffer().size()
			if overhead > SimulationSchema.MAX_RECORD_BYTES: return Vector2i(SimulationSchema.MAX_RECORD_BYTES + 1, 0)
			total += bound + Vector2i(overhead, 0)
			if total.x > SimulationSchema.MAX_RECORD_BYTES: return Vector2i(SimulationSchema.MAX_RECORD_BYTES + 1, 0)
		return total
	match field.variant_type:
		TYPE_BOOL, TYPE_INT: return Vector2i(32, 0)
		TYPE_VECTOR2: return Vector2i(32, 2)
		TYPE_VECTOR3: return Vector2i(32, 3)
		TYPE_VECTOR4, TYPE_QUATERNION: return Vector2i(32, 4)
		TYPE_BASIS: return Vector2i(32, 9)
		TYPE_TRANSFORM2D: return Vector2i(32, 6)
		TYPE_TRANSFORM3D: return Vector2i(32, 12)
	return Vector2i(-1, 0)
