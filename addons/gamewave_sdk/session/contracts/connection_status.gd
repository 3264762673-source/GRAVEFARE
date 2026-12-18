## Detached client-side connection diagnostics produced by [method GameSession.connection_status].
## Gameplay readiness belongs to [method GameSession.state], not this projection.
class_name ConnectionStatus
extends RefCounted

## Connection-plan status name (for example [code]"admitted"[/code]); empty before any plan.
var status := ""
## Transport kind recorded in the accepted connection plan; empty before a plan exists.
var transport := ""
## True while the connection status allows recovery (transport_ready, admitted, reconnecting).
var reconnectable := false
## Failure code when the session is FAILED; otherwise empty.
var reason := ""
## Trace ID of the current connection context, for support diagnostics.
var trace_id := ""
## Revision of the accepted connection plan; higher revisions supersede lower ones.
var revision := 0


## Serialize this projection to a Dictionary with the same field names.
func to_wire() -> Dictionary:
	return {"status": status, "transport": transport, "reconnectable": reconnectable,
		"reason": reason, "trace_id": trace_id, "revision": revision}
