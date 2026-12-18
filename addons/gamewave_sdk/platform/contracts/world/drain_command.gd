class_name DrainCommand
extends RefCounted

const Fields := preload("res://addons/gamewave_sdk/platform/contracts/common/wire_fields.gd")
var type: String = "DRAIN"
var operation_id: String = ""
var runtime_id: String = ""
var runtime_epoch: int = 0
## Whether this empty upgrade accepts an independent final-save report.
var report_final_save := false
var deadline: String = ""
var _deadline_seconds := -1.0

static func from_wire(value: Variant) -> DrainCommand:
	if not value is Dictionary or not Fields.strings(value,
		["type", "operation_id", "runtime_id", "deadline"], ["type", "operation_id", "runtime_id", "deadline"]) or value.type != "DRAIN" or not Fields.unsigned(value.get("runtime_epoch"), 1):
		return null
	if value.has("report_final_save") and not value.report_final_save is bool: return null
	var command := DrainCommand.new()
	command.report_final_save = value.get("report_final_save", false)
	command.operation_id = value.operation_id
	command.runtime_id = value.runtime_id
	command.runtime_epoch = int(value.runtime_epoch)
	command.deadline = value.deadline
	command._deadline_seconds = Fields.timestamp_seconds(command.deadline)
	if command._deadline_seconds < 0: return null
	return command

func belongs_to(binding: RuntimeBinding) -> bool:
	return binding != null and runtime_id == binding.runtime_id and runtime_epoch == binding.runtime_epoch

func to_wire() -> Dictionary:
	var wire := {"type": type, "operation_id": operation_id, "runtime_id": runtime_id,
		"runtime_epoch": runtime_epoch, "deadline": deadline}
	if report_final_save: wire["report_final_save"] = true
	return wire

func copy() -> DrainCommand:
	return from_wire(to_wire())
