class_name GameplayReadyContext
extends RefCounted

const Fields := preload("res://addons/gamewave_sdk/platform/contracts/common/wire_fields.gd")
const Binding := preload("res://addons/gamewave_sdk/platform/contracts/server/runtime_binding.gd")
const VERSION := "1.0.0"

var binding: RuntimeBinding
var assignment_version: int = 0
var assignment_digest: String = ""

static func from_wire(value: Variant) -> GameplayReadyContext:
	if not value is Dictionary or not Fields.unsigned(value.get("schema_version"), 1) or value.schema_version != 1 or value.get("management_mode") != "host-managed" \
			or value.get("runtime_kind", "match") != "match" or value.get("gameplay_ready_protocol_version") != VERSION \
			or not Fields.unsigned(value.get("assignment_version"), 1):
		return null
	var parsed_binding := Binding.from_wire(value.get("runtime_binding"))
	var digest: Variant = value.get("assignment_digest")
	if parsed_binding == null or not parsed_binding.is_complete() or not digest is String or digest.length() != 71 or not digest.begins_with("sha256:"):
		return null
	for character: String in digest.substr(7):
		if not character in "0123456789abcdef": return null
	var result := GameplayReadyContext.new()
	result.binding = parsed_binding
	result.assignment_version = int(value.assignment_version)
	result.assignment_digest = digest
	return result

func signal_document() -> Dictionary:
	return {"schema_version": 1, "state": "ready", "gameplay_ready_protocol_version": VERSION,
		"game_session_id": binding.game_session_id, "runtime_id": binding.runtime_id,
		"runtime_epoch": binding.runtime_epoch, "assignment_version": assignment_version,
		"assignment_digest": assignment_digest}
