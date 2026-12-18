class_name JoinRejection
extends RefCounted

var peer_id: int = 0
var code: String = "JOIN_REJECTED"
var message: String = ""
var retryable: bool = false

static func from_values(peer: int, reason_code: String, reason: String, can_retry: bool = false):
	var rejection = new()
	rejection.peer_id = peer
	rejection.code = reason_code
	rejection.message = reason
	rejection.retryable = can_retry
	return rejection
