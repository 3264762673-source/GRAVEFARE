# Internal launch attribution wire boundary. Authority is verified by MPS.
extends RefCounted

## Internal detached metadata owned by the telemetry service.
class Snapshot extends RefCounted:
	var trace_id: String
	var launch_id: String
	var payload: Dictionary
	var proof: String

	func to_wire() -> Dictionary:
		return {"version": 1, "trace_id": trace_id, "launch_id": launch_id,
			"payload": payload.duplicate(true), "proof": proof}

static func parse(raw: Variant) -> Snapshot:
	if not raw is Dictionary or raw.get("version") != 1:
		return null
	var identifier := RegEx.create_from_string("^[A-Za-z0-9][A-Za-z0-9_.:-]{0,127}$")
	for key: String in ["trace_id", "launch_id"]:
		if not raw.get(key) is String or identifier.search(raw[key]) == null:
			return null
	if not raw.get("payload") is Dictionary or JSON.stringify(raw.payload).to_utf8_buffer().size() > 2048:
		return null
	if not raw.get("proof") is String or not raw.proof.begins_with("gwctx_") or raw.proof.length() > 8192:
		return null
	var result := Snapshot.new()
	result.trace_id = raw.trace_id
	result.launch_id = raw.launch_id
	result.payload = raw.payload.duplicate(true)
	result.proof = raw.proof
	return result
