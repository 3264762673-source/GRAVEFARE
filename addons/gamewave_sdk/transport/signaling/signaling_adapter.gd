## Control-plane boundary. Implementations own wire format, authentication and routing.
## Only normalized WebRTC information crosses into the transport.
## An instance is injected into [WebRTCTransport] through its `signaling_adapter` option and serves one transport connection at a time.
class_name WebRTCSignalingAdapter
extends RefCounted

## Emitted when signaling is attached. [param local_peer_id] is this end's peer id (the dedicated server is always 1); [param ice_servers] is the ICE server list to use.
signal session_ready(local_peer_id: int, ice_servers: Array)
## Emitted when a remote peer can be negotiated with. [param initiate_offer] tells this end to create the SDP offer.
signal peer_available(peer_id: int, initiate_offer: bool)
## Emitted when the service removed the signaling binding of [param peer_id].
signal peer_removed(peer_id: int)
## Emitted when an SDP description arrives from [param peer_id]; [param description_type] is `offer` or `answer`.
signal description_received(peer_id: int, description_type: String, sdp: String)
## Emitted when an ICE candidate arrives from [param peer_id] ([param media] is the SDP media id, [param index] the m-line index).
signal candidate_received(peer_id: int, media: String, index: int, candidate: String)
## Emitted when signaling failed; [param code] is the dialect's error code and [param error] the Godot [enum Error].
signal failed(code: StringName, error: Error)
## Emitted when the signaling channel closed; [param reason] describes why.
signal closed(reason: String)
## Emitted when a transient attach rejection is retried instead of failing the
## transport. A dedicated server attaches its RTC listener before RuntimeReady,
## so a control plane that has not reached the ready phase yet answers the first
## attach with a state error that is expected to clear on its own.
signal attach_deferred(reason: StringName, attempt: int)

## Error code of the last failed [method validate_options] or [method start]; empty when none.
var last_error_code: StringName = &""
var _owner_id := 0
var _entry_diagnostic: RefCounted

func _entry_mark(stage: String, values: Dictionary = {}) -> void:
	if _entry_diagnostic != null: _entry_diagnostic.mark(stage, values)

## Attach retry budget. Dialects declare which of their rejections are transient
## (the platform dialect uses RUNTIME_NOT_READY / RATE_LIMITED) and the shared
## helper below turns them into a bounded backoff instead of a terminal failure.
## The interval has to respect the control plane's attach rate limit, so it is
## deliberately configurable per deployment.
const DEFAULT_ATTACH_RETRY_LIMIT := 6
const DEFAULT_ATTACH_RETRY_INTERVAL := 5.0
## Ceiling for the retry budget the transport should allow inside its own
## connect timeout, so a slow-but-successful attach is not cut short.
const MAX_ATTACH_RETRY_BUDGET := 60.0

## Maximum number of deferred attach attempts (0-100); set by [method configure_attach_retry].
var attach_retry_limit := DEFAULT_ATTACH_RETRY_LIMIT
## Seconds to wait before the next attach attempt (0-60); set by [method configure_attach_retry].
var attach_retry_interval := DEFAULT_ATTACH_RETRY_INTERVAL
## Number of attach attempts deferred so far on this connection.
var attach_retries := 0

var _attach_retry_reasons: Array[StringName] = []
var _attach_retry_after := 0.0


## Read the retry policy for one connection. `default_reasons` are the rejections
## the dialect considers transient; `attach_retry_reasons` in options extends them.
func configure_attach_retry(options: Dictionary, default_reasons: Array) -> void:
	attach_retry_limit = clampi(int(options.get("attach_retry_limit", DEFAULT_ATTACH_RETRY_LIMIT)), 0, 100)
	attach_retry_interval = clampf(float(options.get("attach_retry_interval", DEFAULT_ATTACH_RETRY_INTERVAL)), 0.0, 60.0)
	attach_retries = 0
	_attach_retry_after = 0.0
	_attach_retry_reasons.clear()
	for reason in default_reasons:
		_attach_retry_reasons.append(StringName(str(reason)))
	var configured: Variant = options.get("attach_retry_reasons", [])
	if configured is Array:
		for reason in configured:
			var typed := StringName(str(reason))
			if not _attach_retry_reasons.has(typed):
				_attach_retry_reasons.append(typed)


## True while a deferred attach is waiting out its backoff.
func attach_retry_pending() -> bool:
	return _attach_retry_after > 0.0


## True once the backoff elapsed and the dialect may send attach again.
func attach_retry_window_open() -> bool:
	return _attach_retry_after <= 0.0 or _now_seconds() >= _attach_retry_after


## True when `reason` is a transient attach rejection with budget left.
func can_defer_attach(reason: StringName) -> bool:
	return attach_retries < attach_retry_limit and _attach_retry_reasons.has(reason)


## Schedule the next attach attempt. Callers keep their own "attach sent" flag
## cleared so the next poll re-arms it.
func defer_attach(reason: StringName) -> void:
	attach_retries += 1
	_attach_retry_after = _now_seconds() + attach_retry_interval
	attach_deferred.emit(reason, attach_retries)


## The attach was accepted: clear the backoff and the budget.
func note_attach_accepted() -> void:
	attach_retries = 0
	_attach_retry_after = 0.0


## Seconds the transport should keep trying before its own timeout fires. Used to
## widen a server connect timeout so the retry budget fits inside it. Zero when
## the dialect has no retryable attach rejection, so adapters that never defer do
## not inflate anyone's timeout.
func attach_retry_budget() -> float:
	if attach_retry_limit <= 0 or _attach_retry_reasons.is_empty():
		return 0.0
	return minf(float(attach_retry_limit) * attach_retry_interval, MAX_ATTACH_RETRY_BUDGET)


func _now_seconds() -> float:
	return float(Time.get_ticks_msec()) / 1000.0


## An adapter instance belongs to one transport connection at a time. Returns [constant ERR_ALREADY_IN_USE] if another owner holds it.
func acquire(owner: Object) -> Error:
	if _owner_id != 0:
		return ERR_ALREADY_IN_USE
	_owner_id = owner.get_instance_id()
	return OK


## Releases the adapter if [param owner] currently holds it, so another transport can [method acquire] it.
func release(owner: Object) -> void:
	if _owner_id == owner.get_instance_id():
		_owner_id = 0


## Validate without network I/O. Do not emit signals here.
func validate_options(_role: StringName, _options: Dictionary) -> Error:
	last_error_code = &""
	return OK


## Called after signals are connected. May emit session_ready synchronously.
func start(_role: StringName, _options: Dictionary) -> Error:
	last_error_code = &"SIGNALING_NOT_IMPLEMENTED"
	return ERR_UNAVAILABLE


## Called every frame by the transport to drive I/O. The base implementation does nothing.
func poll(_delta: float) -> void:
	pass


## Cancel pending work, close owned resources, and clear credentials/state.
## Late completions from a previous start must not emit into a new session.
func stop() -> void:
	pass


## Sends an SDP description to [param peer_id]. Dialects override it; the base returns [constant ERR_UNAVAILABLE].
func send_description(_peer_id: int, _description_type: String, _sdp: String) -> Error:
	return ERR_UNAVAILABLE


## Sends an ICE candidate to [param peer_id]. Dialects override it; the base returns [constant ERR_UNAVAILABLE].
func send_candidate(_peer_id: int, _media: String, _index: int, _candidate: String) -> Error:
	return ERR_UNAVAILABLE
