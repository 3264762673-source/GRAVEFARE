## One player's bounded close, not a shutdown of the shared World or Storage.
## Passed to the `world_transfer_prepare` hook, which runs once: freeze custom
## input and simulation, join the player's tasks and save its data within
## `remaining_ms()` (at most 30 seconds). Store handles belong to that
## GamePlayer; shared Storage and Leaderboards stay open for other players. A
## timeout does not turn an unknown write into a confirmed one. Declare
## `world_transfer_task_scope` `RUNTIME_LOCAL` only when every player task runs
## in this Runtime and is stopped by the hook; `UNKNOWN` and `EXTERNAL` cannot
## clear isolation by an SDK callback alone, and an invalid value fails with
## WORLD_TRANSFER_TASK_SCOPE_INVALID.
class_name WorldTransferCloseContext
extends RefCounted

## Identifier of the World transfer being closed.
var transfer_id: String
## World shard the player is leaving.
var source_world_shard_id: String
## World shard the player is moving to.
var destination_world_shard_id: String
## Effective protocol frozen by MPS for this Transfer (0 legacy, 3 handoff).
var checkpoint_protocol := 0
var _deadline_ticks_ms := 0
var _cancelled := false

## Milliseconds left before the close deadline; zero once it has passed.
func remaining_ms() -> int:
	return maxi(0, _deadline_ticks_ms - Time.get_ticks_msec())

## [code]true[/code] when the transfer was cancelled or the deadline has passed.
func is_cancelled() -> bool:
	return _cancelled or remaining_ms() == 0

## Returns a copy with the same deadline and cancellation state.
func copy() -> WorldTransferCloseContext:
	var result := WorldTransferCloseContext.new()
	result.transfer_id = transfer_id
	result.source_world_shard_id = source_world_shard_id
	result.destination_world_shard_id = destination_world_shard_id
	result.checkpoint_protocol = checkpoint_protocol
	result._deadline_ticks_ms = _deadline_ticks_ms
	result._cancelled = _cancelled
	return result
