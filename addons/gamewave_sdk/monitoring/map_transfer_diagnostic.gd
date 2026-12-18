class_name MapTransferDiagnostic
extends RefCounted
const SdkLog := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")
## Internal observation captured by value before deferred delivery. Dictionary
## exists only in to_wire(), at stdout/telemetry serialization boundaries.

const EVENT := "gamewave.map_transfer_diagnostic"

class Waiting extends RefCounted:
	var phase: int
	var ready: bool
	var committed: bool
	var deadline_msec: int
	var wait_elapsed_ms: int
	func copy() -> Waiting:
		var value := Waiting.new()
		value.phase = phase
		value.ready = ready
		value.committed = committed
		value.deadline_msec = deadline_msec
		value.wait_elapsed_ms = wait_elapsed_ms
		return value

var stage: String
var log_level: GameWaveLog.Level = SdkLog.Level.DEBUG
var peer_id: int
var transfer_epoch: int
var map_name: String
var map_epoch: int
var reason: String
var engine_error: int = OK
var event_id: String
var source_role: String
var timestamp_ms: int
var monotonic_ms: int
var process_frame: int
var suppressed_events: int
var local_peer_id: int
var peer_connection_status: int
var context: MapTransferDiagnosticContext
var waiting: Waiting
## Nonnegative frames/gaps are present. -1 means this observation has no sample.
var queued_frame: int = -1
var process_gap_ms: int = -1
var max_process_gap_ms: int = -1


func copy() -> MapTransferDiagnostic:
	var value := MapTransferDiagnostic.new()
	value.stage = stage
	value.log_level = log_level
	value.peer_id = peer_id
	value.transfer_epoch = transfer_epoch
	value.map_name = map_name
	value.map_epoch = map_epoch
	value.reason = reason
	value.engine_error = engine_error
	value.event_id = event_id
	value.source_role = source_role
	value.timestamp_ms = timestamp_ms
	value.monotonic_ms = monotonic_ms
	value.process_frame = process_frame
	value.suppressed_events = suppressed_events
	value.local_peer_id = local_peer_id
	value.peer_connection_status = peer_connection_status
	value.context = context.copy() if context != null else null
	value.waiting = waiting.copy() if waiting != null else null
	value.queued_frame = queued_frame
	value.process_gap_ms = process_gap_ms
	value.max_process_gap_ms = max_process_gap_ms
	return value


func to_wire() -> Dictionary:
	var payload := {
		"stage": stage, "peer_id": peer_id, "transfer_epoch": transfer_epoch,
		"map_name": map_name, "map_epoch": map_epoch, "reason": reason,
		"engine_error": engine_error, "observed_wall_ms": timestamp_ms,
		"observed_monotonic_ms": monotonic_ms, "process_frame": process_frame,
		"suppressed_events": suppressed_events, "local_peer_id": local_peer_id,
		"peer_connection_status": peer_connection_status,
	}
	if waiting != null:
		payload["phase"] = waiting.phase
		payload["ready"] = waiting.ready
		payload["committed"] = waiting.committed
		payload["deadline_msec"] = waiting.deadline_msec
		payload["wait_elapsed_ms"] = waiting.wait_elapsed_ms
	if queued_frame >= 0: payload["queued_frame"] = queued_frame
	if process_gap_ms >= 0: payload["process_gap_ms"] = process_gap_ms
	if max_process_gap_ms >= 0: payload["max_process_gap_ms"] = max_process_gap_ms
	if context != null: payload.merge(context.to_wire())
	var wire := {
		"event_name": EVENT, "event_id": event_id,
		"level": SdkLog.level_name(log_level),
		"schema_version": 1, "sdk": "gamewave_sdk", "component": "map_transfer",
		"source_role": source_role, "timestamp_ms": timestamp_ms,
		"monotonic_ms": monotonic_ms, "payload": payload,
	}
	if payload.has("game_id"): wire["game_id"] = payload.game_id
	if payload.has("release_id"): wire["release_id"] = payload.release_id
	if payload.has("game_session_id"): wire["session_id"] = payload.game_session_id
	return wire
