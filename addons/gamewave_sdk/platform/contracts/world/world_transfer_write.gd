class_name WorldTransferWrite
extends RefCounted

var handler_id: String
var operation_id: String
var outcome := "unknown"

func _init(handler := "", operation := "", result := "unknown") -> void:
	handler_id = handler
	operation_id = operation
	outcome = result

static func from_wire(value: Variant) -> WorldTransferWrite:
	if not value is Dictionary or not value.get("handler_id") is String or value.handler_id.is_empty() \
			or not value.get("operation_id") is String or value.operation_id.is_empty() or value.get("outcome") not in ["confirmed", "failed", "unknown"]: return null
	return WorldTransferWrite.new(value.handler_id, value.operation_id, value.outcome)

func to_wire() -> Dictionary:
	return {"handler_id": handler_id, "operation_id": operation_id, "outcome": outcome}

func copy() -> WorldTransferWrite:
	return WorldTransferWrite.new(handler_id, operation_id, outcome)
