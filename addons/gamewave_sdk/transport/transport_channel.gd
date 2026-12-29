## Registered logical byte channel. Delivery policy and queues belong to SessionTransport.
## A channel is shared by peers; callbacks include the sender identity on both client and server.
class_name TransportChannel
extends RefCounted

## Complete reassembled payload; gameplay validation remains the receiver's responsibility.
signal received(peer: int, bytes: PackedByteArray)
## Window-mode batch fully submitted to the native peer, not remotely received or installed.
signal submitted(peer: int, batch: int)
var _owner: WeakRef
var _key: String
var _policy: DeliveryPolicy

## Stable logical wire key, independent of local registration order.
var key: String:
	get: return _key

## Stage an owned payload copy. OK does not mean remote receipt or application.
func send(peer: int, bytes: PackedByteArray) -> Error:
	var owner = _owner.get_ref() if _owner != null else null
	if not is_instance_valid(owner) or owner.is_queued_for_deletion(): return ERR_UNAVAILABLE
	return owner.send(peer, _key, bytes)

## Advanced window-mode submission identifier for correlating submitted events.
## Returns a negative Error on failure; native reliable mode uses send instead.
func submit(peer: int, bytes: PackedByteArray) -> int:
	var owner = _owner.get_ref() if _owner != null else null
	if not is_instance_valid(owner) or owner.is_queued_for_deletion(): return -ERR_UNAVAILABLE
	if _policy.mode == DeliveryPolicy.Mode.RELIABLE: return -ERR_UNAVAILABLE
	return owner._send_batch(peer, _key, bytes)

## Cancel pending window-mode sends without recycling wire sequence numbers.
## Accepted native reliable messages cannot be canceled; returns ERR_UNAVAILABLE for that mode.
func cancel_pending(peer: int) -> Error:
	var owner = _owner.get_ref() if _owner != null else null
	if not is_instance_valid(owner) or owner.is_queued_for_deletion(): return ERR_UNAVAILABLE
	if _policy.mode == DeliveryPolicy.Mode.RELIABLE: return ERR_UNAVAILABLE
	owner._window.discard_outgoing(peer, _key)
	return OK


## Internal selective window cancellation: discard only batches whose coverage
## fails the current permission check, preserving unrelated in-flight baselines.
func _cancel_pending_matching(peer: int, should_discard: Callable) -> Error:
	var owner = _owner.get_ref() if _owner != null else null
	if not is_instance_valid(owner) or owner.is_queued_for_deletion(): return ERR_UNAVAILABLE
	if _policy.mode == DeliveryPolicy.Mode.RELIABLE: return ERR_UNAVAILABLE
	owner._window.discard_outgoing_matching(peer, _key, should_discard)
	return OK

## Internal scoped State replacement; only an unsent payload with identical coverage can be superseded.
func _submit_latest(peer: int, bytes: PackedByteArray, replacement_key: PackedByteArray) -> int:
	var owner = _owner.get_ref() if _owner != null else null
	if not is_instance_valid(owner) or owner.is_queued_for_deletion(): return -ERR_UNAVAILABLE
	if _policy.mode != DeliveryPolicy.Mode.WINDOW_ACK or replacement_key.is_empty(): return -ERR_INVALID_PARAMETER
	return owner._send_batch(peer, _key, bytes, replacement_key)

## Internal recovery deduplication or an exact unstarted replacement candidate.
func _has_pending_coverage(peer: int, replacement_key: PackedByteArray, unstarted_batch: int = -1) -> bool:
	var owner = _owner.get_ref() if _owner != null else null
	if not is_instance_valid(owner) or owner.is_queued_for_deletion(): return false
	return owner._window.has_pending_coverage(peer, _key, replacement_key, Time.get_ticks_msec(), unstarted_batch)

func _has_pending_coverage_matching(peer: int, matches: Callable) -> bool:
	var owner = _owner.get_ref() if _owner != null else null
	if not is_instance_valid(owner) or owner.is_queued_for_deletion(): return false
	return owner._window.has_pending_coverage_matching(peer, _key, matches, Time.get_ticks_msec())

## Internal recovery window capacity check; prevents staging another batch when sequence distance would evict an unexpired in-flight baseline.
func _recovery_window_full(peer: int) -> bool:
	var owner = _owner.get_ref() if _owner != null else null
	if not is_instance_valid(owner) or owner.is_queued_for_deletion() or _policy == null: return false
	return owner._window.recovery_window_full(peer, _key, Time.get_ticks_msec())

func _batch_window() -> int:
	return _policy.batch_window if _policy != null else 0

func _snapshot_backlogged(peer: int) -> bool:
	var owner = _owner.get_ref() if _owner != null else null
	return is_instance_valid(owner) and not owner.is_queued_for_deletion() and owner._window.snapshot_backlogged(peer, _key)

func _can_stage_progress(peer: int, event_due: bool) -> bool:
	var owner = _owner.get_ref() if _owner != null else null
	if not is_instance_valid(owner) or owner.is_queued_for_deletion(): return false
	# Beyond the eligible send window another watermark cannot reach the
	# observer until an ACK arrives. Keep coalescing instead of filling staging.
	var limit: int = owner._reliable.MAX_UNCONFIRMED if event_due else 1
	return owner._reliable.pending_count(peer, _key) < limit
