class_name LobbyWebRTCSignalingAdapter
extends "res://addons/gamewave_sdk/transport/signaling/signaling_adapter.gd"

const SdkLog := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")

## Lobby RTC signaling adapter: rides the lobby WebSocket that
## MultiplayerOnlineProvider already owns, so the game never opens or polls a
## second socket. The provider sends rtc_* commands and hands back rtc_* events;
## this adapter owns only this session's subscription, peer map, credentials and
## timeouts, and never closes the provider.
##
## Contract: multi-player-lab lobby RTC signaling version 1. The dedicated
## server is always peer 1 and players are 2..N; a transport peer id is always a
## number, never a role string.

const SIGNALING_VERSION := "1"
const SERVER_PEER_ID := 1
const MAX_TRACKED_PEERS := 64
const MAX_TOKEN_LENGTH := 512
const MAX_SESSION_ID_LENGTH := 128
const MAX_PEER_ID := 2147483647
const MAX_QUEUED_EVENTS := 128
const DEFAULT_ATTACH_TIMEOUT := 15.0
const DEFAULT_COMMAND_TIMEOUT := 10.0

const ERR_ATTACH_REJECTED := "RTC_ATTACH_REJECTED"
const ERR_ATTACH_TIMEOUT := "RTC_ATTACH_TIMEOUT"
const ERR_NOT_ATTACHED := "RTC_NOT_ATTACHED"
const ERR_UNKNOWN_PEER := "RTC_UNKNOWN_PEER"
const ERR_COMMAND_FAILED := "RTC_COMMAND_FAILED"
const ERR_ATTACH_RESPONSE_INVALID := "MULTIPLAYER_RESPONSE_INVALID"

var _provider: Variant
var _role: StringName = &""
var _game_session_id := ""
var _signaling_token := ""
var _attempt_id := ""
var _grant_id := ""
var _runtime_id := ""
var _runtime_generation := ""
var _attach_timeout := DEFAULT_ATTACH_TIMEOUT
var _command_timeout := DEFAULT_COMMAND_TIMEOUT
var _active := false
var _attached := false
var _generation := 0
var _binding_id := ""
var _local_peer_id := 0
var _attach_elapsed := 0.0
var _attach_pending := false
var _peers: Dictionary = {}
var _peer_order: Array[int] = []
var _queued: Array[Dictionary] = []
var _consumer_registered := false


## Validates the options without network I/O. Requires `provider` (with `send_rtc_command`), `game_session_id`, `signaling_token`, `connection_attempt_id` and `connection_grant_id`, and for servers `runtime_id`. Otherwise returns [constant ERR_INVALID_PARAMETER] with an error code in [member last_error_code].
func validate_options(role: StringName, options: Dictionary) -> Error:
	last_error_code = &""
	if role not in [&"client", &"server"]:
		last_error_code = &"INVALID_ROLE"
		return ERR_INVALID_PARAMETER
	var provider: Variant = options.get("provider")
	if provider == null or not provider.has_method("send_rtc_command"):
		last_error_code = &"MISSING_LOBBY_PROVIDER"
		return ERR_INVALID_PARAMETER
	var session_id := str(options.get("game_session_id", "")).strip_edges()
	var token := str(options.get("signaling_token", "")).strip_edges()
	if session_id.is_empty() or session_id.length() > MAX_SESSION_ID_LENGTH:
		last_error_code = &"INVALID_GAME_SESSION"
		return ERR_INVALID_PARAMETER
	if token.is_empty() or token.length() > MAX_TOKEN_LENGTH:
		last_error_code = &"INVALID_SIGNALING_TOKEN"
		return ERR_INVALID_PARAMETER
	# Both roles attach with the attempt/grant pair bound into the capability.
	# Servers additionally provide their runtime identity for the trusted
	# capability path; the runtime-only fields do not replace the attach IDs.
	var attempt := str(options.get("connection_attempt_id", "")).strip_edges()
	var grant := str(options.get("connection_grant_id", "")).strip_edges()
	if attempt.is_empty() != grant.is_empty():
		last_error_code = &"INCOMPLETE_CONNECTION_GRANT"
		return ERR_INVALID_PARAMETER
	if attempt.is_empty():
		last_error_code = &"MISSING_CONNECTION_GRANT"
		return ERR_INVALID_PARAMETER
	if role == &"server" and str(options.get("runtime_id", "")).strip_edges().is_empty():
		last_error_code = &"MISSING_RUNTIME_IDENTITY"
		return ERR_INVALID_PARAMETER
	return OK


## Validates [param options], subscribes to the provider's RTC events and sends the attach command. Optional `attach_timeout` and `command_timeout` (seconds, 1-60).
func start(role: StringName, options: Dictionary) -> Error:
	stop()
	var error := validate_options(role, options)
	if error != OK:
		return error
	_role = role
	_provider = options.get("provider")
	_game_session_id = str(options.get("game_session_id", "")).strip_edges()
	_signaling_token = str(options.get("signaling_token", "")).strip_edges()
	_attempt_id = str(options.get("connection_attempt_id", "")).strip_edges()
	_grant_id = str(options.get("connection_grant_id", "")).strip_edges()
	_runtime_id = str(options.get("runtime_id", "")).strip_edges()
	_runtime_generation = str(options.get("runtime_generation", "")).strip_edges()
	_attach_timeout = clampf(float(options.get("attach_timeout", DEFAULT_ATTACH_TIMEOUT)), 1.0, 60.0)
	_command_timeout = clampf(float(options.get("command_timeout", DEFAULT_COMMAND_TIMEOUT)), 1.0, 60.0)
	_generation += 1
	_active = true
	_attached = false
	_attach_pending = true
	_attach_elapsed = 0.0
	_peers.clear()
	_peer_order.clear()
	_queued.clear()
	var prepared_ready: Dictionary = {}
	if _role == &"client" and _provider.has_method("take_prepared_rtc"):
		var prepared: RefCounted = _provider.take_prepared_rtc(_game_session_id, _attempt_id, _grant_id)
		if not prepared.ok:
			last_error_code = StringName(prepared.error.code)
			_active = false
			_attach_pending = false
			return ERR_UNAVAILABLE
		if prepared.data.has("rtc_ready"):
			prepared_ready = prepared.data.rtc_ready
			# Own cleanup immediately, before a buffered event can cancel start.
			_binding_id = str(prepared_ready.get("rtc_binding_id", ""))
	_provider.rtc_event_received.connect(_on_rtc_event)
	if _provider.has_signal("disconnected") and not _provider.disconnected.is_connected(_on_provider_disconnected):
		_provider.disconnected.connect(_on_provider_disconnected)
	if _provider.has_method("register_rtc_consumer"):
		_provider.register_rtc_consumer()
		_consumer_registered = true
	# Frames that arrived before this adapter attached belong to this session.
	for buffered in _provider.take_rtc_backlog():
		_on_rtc_event(buffered)
	if not _active: return ERR_UNAVAILABLE
	if not prepared_ready.is_empty():
		_entry_mark("rtc_attach_prepared")
		_apply_ready(prepared_ready)
	else:
		_send_attach(_generation)
	return OK


## Advances attach and command timeouts.
func poll(delta: float) -> void:
	if not _active:
		return
	if _attach_pending:
		_attach_elapsed += delta
		if _attach_elapsed >= _attach_timeout:
			_attach_pending = false
			_fail(&"RTC_ATTACH_TIMEOUT", ERR_TIMEOUT)


## Cancels the subscription and clears state. The provider is not closed.
func stop() -> void:
	# Idempotent and safe to call from the transport teardown path: a second call
	# must not detach a session that already ended, and a late completion from a
	# previous start can never emit into this one.
	_generation += 1
	_active = false
	_attach_pending = false
	if _provider != null:
		if _provider.rtc_event_received.is_connected(_on_rtc_event):
			_provider.rtc_event_received.disconnect(_on_rtc_event)
		if _provider.has_signal("disconnected") and _provider.disconnected.is_connected(_on_provider_disconnected):
			_provider.disconnected.disconnect(_on_provider_disconnected)
		if _consumer_registered:
			_consumer_registered = false
			if _provider.has_method("unregister_rtc_consumer"):
				_provider.unregister_rtc_consumer()
	if not _binding_id.is_empty() and _provider != null and _provider.has_method("send_rtc_command"):
		var binding := _binding_id
		var provider: Variant = _provider
		_detach(provider, binding)
	_attached = false
	_binding_id = ""
	_local_peer_id = 0
	_game_session_id = ""
	_signaling_token = ""
	_attempt_id = ""
	_grant_id = ""
	_runtime_id = ""
	_runtime_generation = ""
	_peers.clear()
	_peer_order.clear()
	_queued.clear()
	_provider = null


## Sends an SDP description to [param peer_id] through the lobby provider.
func send_description(peer_id: int, description_type: String, sdp: String) -> Error:
	if description_type not in ["offer", "answer"]:
		last_error_code = &"INVALID_DESCRIPTION_TYPE"
		return ERR_INVALID_PARAMETER
	if sdp.is_empty():
		last_error_code = &"EMPTY_DESCRIPTION"
		return ERR_INVALID_PARAMETER
	var peer := _route_to(peer_id)
	if peer.is_empty():
		return ERR_UNAVAILABLE
	_send_command_for_peer(peer_id, peer, "rtc_description", {
		"negotiation_id": peer["negotiation_id"],
		"target_peer_id": peer_id,
		"target_binding_id": peer["binding_id"],
		"description_type": description_type,
		"sdp": sdp,
	})
	return OK


## Sends an ICE candidate to [param peer_id] through the lobby provider.
func send_candidate(peer_id: int, media: String, index: int, candidate: String) -> Error:
	if candidate.is_empty():
		last_error_code = &"EMPTY_CANDIDATE"
		return ERR_INVALID_PARAMETER
	var peer := _route_to(peer_id)
	if peer.is_empty():
		return ERR_UNAVAILABLE
	_send_command_for_peer(peer_id, peer, "rtc_candidate", {
		"negotiation_id": peer["negotiation_id"],
		"target_peer_id": peer_id,
		"target_binding_id": peer["binding_id"],
		"media": media,
		"index": index,
		"candidate": candidate,
	})
	return OK


## _route_to resolves a transport peer id to the routing identity the service
## issued for it. A peer that was never announced, or that left, is refused
## locally instead of being sent to a binding that no longer exists.
func _route_to(peer_id: int) -> Dictionary:
	last_error_code = &""
	if not _active or not _attached:
		last_error_code = &"RTC_NOT_ATTACHED"
		return {}
	var peer: Variant = _peers.get(peer_id)
	if not (peer is Dictionary):
		last_error_code = &"RTC_UNKNOWN_PEER"
		return {}
	return peer


## Provider results expose the shared typed result interface. RefCounted keeps
## this addon independent of the platform package class names.
func _send_attach(generation: int) -> void:
	if _provider == null:
		return
	var payload := {
		"game_session_id": _game_session_id,
		"signaling_token": _signaling_token,
		"signaling_version": SIGNALING_VERSION,
	}
	if not _attempt_id.is_empty():
		payload["connection_attempt_id"] = _attempt_id
		payload["connection_grant_id"] = _grant_id
	if not _runtime_id.is_empty():
		payload["runtime_id"] = _runtime_id
		payload["runtime_generation"] = _runtime_generation
	_entry_mark("rtc_attach_sent")
	var result: RefCounted = await _provider.send_rtc_command("rtc_attach", payload)
	if generation != _generation or not _active:
		return
	_entry_mark("rtc_attach_response_observed", {"result_status": result.status_code})
	if not result.ok:
		_attach_pending = false
		_fail(_reason_code(result.error.code, result.error.details), ERR_UNAUTHORIZED)
		return
	var data: Variant = result.data
	if not (data is Dictionary) or not (data.get("rtc_ready") is Dictionary):
		_attach_pending = false
		_fail(StringName(ERR_ATTACH_RESPONSE_INVALID), ERR_INVALID_DATA)
		return
	_apply_ready(data["rtc_ready"])
	_entry_mark("rtc_attach_returned")


func _send_command(op: String, payload: Dictionary) -> void:
	if _provider == null:
		return
	var generation := _generation
	var result: RefCounted = await _provider.send_rtc_command(op, payload)
	if generation != _generation or not _active:
		return
	if not result.ok:
		# A refused SDP/ICE frame is reported with the service's reason so the
		# caller can restart the negotiation instead of waiting for a timeout.
		_fail(_reason_code(result.error.code, result.error.details), ERR_UNAVAILABLE)


## A dedicated server negotiates with several players over one signaling
## binding. When the service refuses an SDP/ICE frame addressed to one player
## (most often a player who just left, so the binding is stale), only that player
## is affected: report it as peer_removed so WebRTCTransport releases that one
## connection. A client has the server as its only peer and keeps the original
## behaviour.
func _send_command_for_peer(peer_id: int, peer: Dictionary, op: String, payload: Dictionary) -> void:
	if _role != &"server":
		_send_command(op, payload)
		return
	if _provider == null:
		return
	var generation := _generation
	var result: RefCounted = await _provider.send_rtc_command(op, payload)
	if generation != _generation or not _active or result.ok:
		return
	# The same peer id may already have re-announced itself under a new binding;
	# a failure on the superseded binding must not evict it.
	if not _peer_matches(peer_id, str(peer.get("binding_id", ""))):
		return
	SdkLog.warn("transport", "RTC %s to peer %d refused: %s; dropping that peer only" % [op, peer_id, _reason_code(result.error.code, result.error.details)])
	_forget_peer(peer_id)
	peer_removed.emit(peer_id)


## The shared lobby socket is gone, and with it this session's signaling binding.
## Report it as closed so the transport can decide whether to fail or keep its
## established peers; nothing is sent on the dead socket.
func _on_provider_disconnected() -> void:
	if not _active:
		return
	_active = false
	_attached = false
	_attach_pending = false
	closed.emit("provider_disconnected")


func _detach(provider: Variant, binding_id: String) -> void:
	# Best effort: the binding is also released when the socket closes, so a
	# failed detach must not block teardown or surface as a second failure.
	await provider.send_rtc_command("rtc_detach", {"rtc_binding_id": binding_id})


func _on_rtc_event(event: Dictionary) -> void:
	if not _active:
		return
	var kind := str(event.get("event", ""))
	if kind == "":
		return
	if kind in ["rtc_ready", "rtc_peer_available", "rtc_description"]:
		_entry_mark("rtc_event_received", {"reason": kind, "state": "attached" if _attached else "before_attach"})
	if not _attached and kind != "rtc_ready":
		# Pairing and media can arrive before the ready acknowledgement is
		# processed; they are queued and replayed in order, never dropped.
		_queued.append(event)
		if _queued.size() > MAX_QUEUED_EVENTS:
			_queued = _queued.slice(_queued.size() - MAX_QUEUED_EVENTS)
		return
	_apply_event(kind, event)


func _apply_event(kind: String, event: Dictionary) -> void:
	match kind:
		"rtc_ready":
			if event.get("rtc_ready") is Dictionary:
				_apply_ready(event["rtc_ready"])
		"rtc_peer_available":
			_apply_peer_available(event.get("rtc_peer_available"))
		"rtc_description":
			_apply_description(event.get("rtc_description"))
		"rtc_candidate":
			_apply_candidate(event.get("rtc_candidate"))
		"rtc_peer_removed":
			_apply_peer_removed(event.get("rtc_peer_removed"))
		"error":
			var issue: Variant = event.get("error")
			if issue is Dictionary:
				var details: Variant = issue.get("details", {})
				_fail(_reason_code(str(issue.get("code", "")), details if details is Dictionary else {}), ERR_UNAVAILABLE)
			else:
				_fail(StringName(ERR_COMMAND_FAILED), ERR_UNAVAILABLE)


func _apply_ready(ready: Dictionary) -> void:
	var diagnostic := _entry_diagnostic
	_entry_mark("rtc_ready_apply_called")
	_attach_pending = false
	_attached = true
	_binding_id = str(ready.get("rtc_binding_id", ""))
	_local_peer_id = int(ready.get("local_peer_id", 0))
	var servers: Variant = ready.get("ice_servers", [])
	var ice: Array = servers if servers is Array else []
	session_ready.emit(_local_peer_id, ice)
	if diagnostic != null: diagnostic.mark("rtc_ready_apply_returned", {"peer_id": int(ready.get("local_peer_id", 0))})
	var queued := _queued
	_queued = []
	for event in queued:
		var kind := str(event.get("event", ""))
		if kind != "rtc_ready":
			_apply_event(kind, event)


static func _wire_int(value: Variant, fallback: int = 0) -> int:
	if value is int:
		return int(value)
	if value is float and is_finite(value) and value == floor(value):
		return int(value)
	if value is String and value.is_valid_int():
		return int(value)
	return fallback


func _apply_peer_available(value: Variant) -> void:
	if not (value is Dictionary):
		return
	var payload: Dictionary = value
	var peer_id := _wire_int(payload.get("peer_id", 0), 0)
	if peer_id <= 0 or peer_id > MAX_PEER_ID:
		return
	var role := str(payload.get("role", ""))
	# The dedicated server is peer 1. A role string must never reach the
	# transport, and a peer announced as the server under another id is refused.
	if role == "game_server" and peer_id != SERVER_PEER_ID:
		return
	if _role == &"server" and peer_id == SERVER_PEER_ID:
		return
	_track_peer(peer_id, str(payload.get("peer_binding_id", "")), str(payload.get("negotiation_id", "")))
	_entry_mark("rtc_peer_available_applied", {"peer_id": peer_id})
	var initiate_offer: Variant = payload.get("initiate_offer", false)
	peer_available.emit(peer_id, initiate_offer is bool and initiate_offer)


func _apply_description(value: Variant) -> void:
	if not (value is Dictionary):
		return
	var payload: Dictionary = value
	var peer_id := _wire_int(payload.get("from_peer_id", 0), 0)
	# Local generation plus the binding the service assigned to that peer: a
	# frame from a superseded socket never reaches the transport.
	if not _peer_matches(peer_id, str(payload.get("from_binding_id", ""))):
		return
	description_received.emit(peer_id, str(payload.get("description_type", "")), str(payload.get("sdp", "")))


func _apply_candidate(value: Variant) -> void:
	if not (value is Dictionary):
		return
	var payload: Dictionary = value
	var peer_id := _wire_int(payload.get("from_peer_id", 0), 0)
	if not _peer_matches(peer_id, str(payload.get("from_binding_id", ""))):
		return
	candidate_received.emit(peer_id, str(payload.get("media", "")), _wire_int(payload.get("index", 0), 0), str(payload.get("candidate", "")))


func _apply_peer_removed(value: Variant) -> void:
	if not (value is Dictionary):
		return
	var payload: Dictionary = value
	var peer_id := _wire_int(payload.get("peer_id", 0), 0)
	if peer_id <= 0:
		return
	var binding_id := str(payload.get("peer_binding_id", ""))
	var tracked: Variant = _peers.get(peer_id)
	# A removal from a superseded binding must not evict the peer that already
	# re-announced itself under the same numeric id with a new binding.
	if tracked is Dictionary and not binding_id.is_empty() and str(tracked["binding_id"]) != binding_id:
		return
	_forget_peer(peer_id)
	peer_removed.emit(peer_id)


func _track_peer(peer_id: int, binding_id: String, negotiation_id: String) -> void:
	if binding_id.is_empty() or negotiation_id.is_empty():
		return
	if not _peers.has(peer_id):
		_peer_order.append(peer_id)
	while _peer_order.size() > MAX_TRACKED_PEERS:
		var oldest: int = _peer_order.pop_front()
		_peers.erase(oldest)
	_peers[peer_id] = {"binding_id": binding_id, "negotiation_id": negotiation_id}


func _peer_matches(peer_id: int, binding_id: String) -> bool:
	if peer_id <= 0:
		return false
	var peer: Variant = _peers.get(peer_id)
	if not (peer is Dictionary):
		return false
	if binding_id.is_empty():
		return true
	return str(peer["binding_id"]) == binding_id


func _forget_peer(peer_id: int) -> void:
	_peers.erase(peer_id)
	var index := _peer_order.find(peer_id)
	if index >= 0:
		_peer_order.remove_at(index)


func _fail(code: StringName, error: Error) -> void:
	_attach_pending = false
	last_error_code = code
	failed.emit(code, error)


## _reason_code maps the service's explicit failure reason onto the adapter's
## error code, so a caller sees RTC_BINDING_STALE instead of a generic failure.
## The lobby client carries the server's reason both as the result code and in
## error.details.context.reason; the explicit context wins when both are present.
func _reason_code(code: String, details: Dictionary) -> StringName:
	var context: Variant = details.get("context", {})
	if context is Dictionary and context.get("reason") != null:
		return StringName(str(context["reason"]))
	return StringName(code) if not code.is_empty() else StringName(ERR_COMMAND_FAILED)
