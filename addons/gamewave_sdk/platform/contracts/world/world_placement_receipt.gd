## A committed placement receipt returned by [code]world_enter[/code] when the
## platform reserves a seat before the runtime is Ready. The client must poll the
## same [member client_request_id] until a [WorldSnapshot] is returned; a receipt
## is not a routing credential and never creates membership on its own.
class_name WorldPlacementReceipt
extends RefCounted

## Every state the platform may persist for an operation.
const STATES := ["PENDING", "ALLOCATING", "WAITING_READY", "SUCCEEDED", "FAILED_RETRYABLE", "FAILED_FINAL", "EXPIRED", "CANCELLED"]
## States from which the operation can never bind a player again.
const TERMINAL := ["SUCCEEDED", "FAILED_FINAL", "EXPIRED", "CANCELLED"]

## Durable identifier of this placement operation.
var placement_operation_id := ""
## Client-generated idempotency key; reuse it for every poll.
var client_request_id := ""
## Persisted operation state, one of [constant STATES].
var state := ""
## Requested policy: [code]idle[/code] or [code]fixed[/code].
var shard_policy := ""
## Logical World (root WorldShard) the seat belongs to.
var world_instance_id := ""
## Logical MapShard routing group the seat belongs to.
var map_shard := ""
## Selected runtime replica; empty until the decision commits one.
var world_shard_id := ""
## Runtime epoch of the selected replica when the replica already exists.
var runtime_epoch := 0
## Absolute operation deadline (ISO-8601, as sent by the platform).
var deadline := ""
## Server-suggested delay before the next poll.
var retry_after_ms := 0
## Cleanup state of Provider resources when a late failure left them behind.
var resource_cleanup_state := ""
## Whether the platform reports no surviving Provider resource for this try.
var resources_released := false
## Stable failure code when [member state] is terminal without a snapshot.
var error_code := ""

## Parses a receipt from a [code]world_placement[/code] payload; returns
## [code]null[/code] for malformed data so callers never trust a partial receipt.
static func from_wire(value: Variant) -> WorldPlacementReceipt:
	if not value is Dictionary:
		return null
	var raw: Dictionary = value
	var operation := str(raw.get("placement_operation_id", ""))
	var request := str(raw.get("client_request_id", ""))
	var state := str(raw.get("state", ""))
	if operation.is_empty() or request.is_empty() or not (state in STATES):
		return null
	var receipt := WorldPlacementReceipt.new()
	receipt.placement_operation_id = operation
	receipt.client_request_id = request
	receipt.state = state
	receipt.shard_policy = str(raw.get("shard_policy", ""))
	receipt.world_instance_id = str(raw.get("world_instance_id", ""))
	receipt.map_shard = str(raw.get("map_shard", ""))
	receipt.world_shard_id = str(raw.get("world_shard_id", ""))
	receipt.deadline = str(raw.get("deadline", ""))
	receipt.resource_cleanup_state = str(raw.get("resource_cleanup_state", ""))
	receipt.error_code = str(raw.get("error_code", ""))
	receipt.resources_released = bool(raw.get("resources_released", false))
	receipt.runtime_epoch = maxi(int(raw.get("runtime_epoch", 0)), 0)
	receipt.retry_after_ms = clampi(int(raw.get("retry_after_ms", 0)), 0, 60000)
	return receipt

## Whether polling can no longer produce a snapshot.
func terminal() -> bool:
	return state in TERMINAL

## Whether the receipt still expects another poll of the same request id.
func pending() -> bool:
	return not terminal()
