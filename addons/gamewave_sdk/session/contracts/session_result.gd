## Terminal result of a local session operation or of a session's lifetime, produced
## by the gameplay addon ([signal GameSession.on_failed], [signal SessionServer.closed],
## [SessionOperation]). Callers read named fields; [method to_wire] supplies diagnostic JSON.
## Check [member ok] first. It is not a platform [SdkResult] (no shared [code]data[/code]
## wrapper, no [code]error.code[/code]); Storage and leaderboard calls on a [GamePlayer]
## return their own typed results. [method GameSession.error] is null before a failure.
class_name SessionResult
extends RefCounted

## True when the operation succeeded.
var ok := false
## Machine-readable failure code such as [code]CONNECTION_CANCELLED[/code]; empty on success.
var code := ""
## Whether retrying the same operation may succeed.
var retryable := false
## Trace ID for support diagnostics; may be empty.
var trace_id := ""
## Session this result refers to; may be empty.
var session_id := ""
## Extra details; a failure's human-readable message is stored under [code]"message"[/code].
var details: Dictionary = {}


## Create a successful result with optional [param details], [param session_id] and [param trace_id].
static func success(details: Dictionary = {}, session_id := "", trace_id := "") -> SessionResult:
	var result := SessionResult.new()
	result.ok = true
	result.session_id = session_id
	result.trace_id = trace_id
	result.details = details.duplicate(true)
	return result


## Create a failed result. A non-empty [param message] is stored in [member details]
## under [code]"message"[/code] and read back with [method message].
static func failure(code: String, message := "", retryable := false,
		details: Dictionary = {}, session_id := "", trace_id := "") -> SessionResult:
	var result := SessionResult.new()
	result.ok = false
	result.code = code
	result.retryable = retryable
	result.session_id = session_id
	result.trace_id = trace_id
	result.details = details.duplicate(true)
	if message != "":
		result.details["message"] = message
	return result


## The human-readable failure message, or an empty string.
func message() -> String:
	return str(details.get("message", ""))


## Detach details and fields so caller/signal mutation cannot rewrite completion.
func copy() -> SessionResult:
	var clone := SessionResult.new()
	clone.ok = ok
	clone.code = code
	clone.retryable = retryable
	clone.trace_id = trace_id
	clone.session_id = session_id
	clone.details = details.duplicate(true)
	return clone


## Serialize to a Dictionary with ok, code, retryable, trace_id, session_id and details.
func to_wire() -> Dictionary:
	return {"ok": ok, "code": code, "retryable": retryable, "trace_id": trace_id,
		"session_id": session_id, "details": details.duplicate(true)}
