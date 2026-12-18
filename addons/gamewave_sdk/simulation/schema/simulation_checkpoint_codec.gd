extends RefCounted

## Internal adapter at the existing map checkpoint boundary. State dictionaries
## contain native values; only this explicit boundary produces JSON-safe fields.
var _kind: SimulationKind

func _init(kind: SimulationKind) -> void:
	_kind = kind

func encode_checkpoint(state: Dictionary) -> Dictionary:
	if not _configured() or state.size() != _kind.state_schema.fields.size():
		return {}
	# Check before assigning into typed properties: malformed native overrides
	# must become a controlled failure, never a GDScript assignment error.
	for field: SimulationField in _kind.state_schema.fields:
		if not state.has(field.field_name) or not SimulationCodec._valid_field(state[field.field_name], field):
			return {}
	var record: SimState = _kind.state_schema.record_script.new()
	for field: SimulationField in _kind.state_schema.fields:
		var value: Variant = state[field.field_name]
		record.set(field.field_name, SimulationCodec._copy_field(value, field))
	var wire := SimulationCodec.encode(record, _kind.state_schema)
	if wire.is_empty():
		return {}
	return {"kind": _kind.kind_id, "schema": _checkpoint_fingerprint(), "fields": wire.fields}

func decode_checkpoint(wire: Variant) -> Variant:
	if not _configured() or not wire is Dictionary or wire.size() != 3 \
			or not wire.has("kind") or not wire.kind is String or wire.kind != _kind.kind_id \
			or not wire.has("schema") or not wire.schema is String or not wire.has("fields"):
		return null
	var schema := _kind.state_schema
	if wire.schema != _checkpoint_fingerprint() and wire.schema != schema.fingerprint:
		return null
	var record := SimulationCodec.decode({"schema": schema.fingerprint, "fields": wire.fields}, schema)
	if record == null:
		return null
	var state: Dictionary = {}
	for field: SimulationField in _kind.state_schema.fields:
		var value: Variant = record.get(field.field_name)
		state[field.field_name] = SimulationCodec._copy_field(value, field)
	return state

func _checkpoint_fingerprint() -> String:
	var schema := _kind.state_schema
	return schema.fingerprint if schema._checkpoint_fingerprint.is_empty() else schema._checkpoint_fingerprint


func _configured() -> bool:
	return _kind != null and _kind.valid and not _kind.kind_id.is_empty() \
		and _kind.state_schema != null and _kind.state_schema.valid
