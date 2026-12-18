class_name WorldTransferRetirement
extends RefCounted

## Only the assembly creates this record after sealing the captured incarnation.
# Local diagnostic only. Never serialized into the source-ready request.
var _failure_reason := ""
var confirmed := false
var writes: Array[WorldTransferWrite] = []
var checkpoint_protocol := 0

func to_wire() -> Array:
	var result: Array = []
	for write: WorldTransferWrite in writes:
		result.append(write.to_wire())
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a.handler_id < b.handler_id if a.handler_id != b.handler_id else a.operation_id < b.operation_id)
	return result
