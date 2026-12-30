extends RefCounted

# Owned by PlatformTelemetry. No IDs, provider references, payloads or retry state.
var admitted := 0
var in_flight := 0
var evicted := 0
var expired := 0
var send_errors := 0
var failed := 0
var acknowledged := 0
var persisted := 0
var rejected := 0
var ambiguous := 0
var closed_pending := 0

# The codec already validated the aggregate counts against the immutable selection.
# Even if a mixed batch has only one span, a rejection cannot be assigned to it.
func receipt(spans: int, selected: int, counts: Dictionary) -> void:
	var refused := int(counts.get("rejected", 0))
	if refused == selected:
		rejected += spans
	elif refused > 0:
		ambiguous += spans
	elif counts.get("handoff", "") == "persisted":
		if int(counts.accepted) == selected: persisted += spans
		else: ambiguous += spans
	else:
		acknowledged += spans

func append_to(result: Dictionary, queued: int) -> void:
	result["admitted"] = admitted
	result["queued"] = queued
	result["in_flight"] = in_flight
	result["evicted"] = evicted
	result["queue_expired"] = expired
	result["send_errors"] = send_errors
	result["send_failed"] = failed
	result["acknowledged"] = acknowledged
	result["host_persisted"] = persisted
	result["provider_rejected"] = rejected
	result["ambiguous"] = ambiguous
	result["closed_pending"] = closed_pending
