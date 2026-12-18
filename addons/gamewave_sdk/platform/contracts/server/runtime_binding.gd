class_name RuntimeBinding
extends RefCounted

const Fields := preload("res://addons/gamewave_sdk/platform/contracts/common/wire_fields.gd")
const STRING_FIELDS := ["game_session_id", "allocation_id", "hosting_runtime_id", "allocation_attempt_id",
	"provider_allocation_generation", "runtime_id", "release_id", "release_seal_id", "release_seal_digest"]
var game_session_id: String = ""
var allocation_id: String = ""
var hosting_runtime_id: String = ""
var allocation_attempt_id: String = ""
var provider_allocation_generation: String = ""
var runtime_id: String = ""
var runtime_epoch: int = 0
var release_id: String = ""
var release_seal_id: String = ""
var release_seal_digest: String = ""

static func from_wire(value: Variant) -> RuntimeBinding:
	if not value is Dictionary or not Fields.strings(value, STRING_FIELDS, ["game_session_id", "runtime_id"]) or not Fields.unsigned(value.get("runtime_epoch"), 1):
		return null
	var binding := RuntimeBinding.new()
	for field: String in STRING_FIELDS: binding.set(field, value.get(field, ""))
	binding.runtime_epoch = int(value.runtime_epoch)
	return binding

func is_complete() -> bool:
	for field: String in STRING_FIELDS:
		if str(get(field)).strip_edges().is_empty(): return false
	return runtime_epoch > 0

func to_wire() -> Dictionary:
	var wire := {"runtime_epoch": runtime_epoch}
	for field: String in STRING_FIELDS:
		var value: String = get(field)
		if not value.is_empty(): wire[field] = value
	return wire

func copy() -> RuntimeBinding:
	return from_wire(to_wire())
