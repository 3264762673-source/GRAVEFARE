extends RefCounted

## Server-side wallet state for one Character. Every wallet read and coin save goes
## through [method run], so busy tracking, retries and the legacy coin move have one
## implementation. The Player only resolves the Store and publishes confirmed counts.
##
## | Trigger | Storage call | Result | Next |
## | Entry, or wallet unknown, or a version 1 coin still to move | `get_entry()`; `update(collect)` while a version 1 coin is pending | Count | Publish it; a version 1 coin is cleared once the wallet holds it |
## | Collected coin not saved | `update(collect)` | Count (stored, or cancelled because the wallet already held it) | Publish it |
## | Any of the above | | Failure, `OUTCOME_UNKNOWN`, no player | Keep the last confirmed count; retry after 5, 10, 20, 40, then 60 s |
## | Any of the above | | Unsupported value | Stop: never read or write this wallet again |
## | Publishing the count | | Command rejected | Retry with the same backoff; a published count resets it to 5 s |
const Wallet := preload("wallet.gd")
const RETRY_SECONDS := 5.0
const RETRY_MAX_SECONDS := 60.0
## [method run] results besides a coin count.
const UNREAD := -2 # Not confirmed now (failure, unknown outcome or no player); retried later.
const UNSUPPORTED := -1 # A value this example cannot read; the wallet is left untouched.

## False after an unsupported value: no further reads or writes.
var enabled := true
## Loaded version 1 progress whose coin still has to move to the wallet. While set,
## its record keeps the version 1 shape (progress.gd), so the coin cannot be lost.
var legacy: RefCounted
var busy := false
var retry_at := 0
var retry_delay := RETRY_SECONDS
var _last := UNREAD

## Whether a read or save may start at [param now] (ticks in ms).
func can_run(now: int) -> bool:
	return enabled and not busy and now >= retry_at

## Read the wallet, or with [param collect] save the collected coin, through the
## Player Store handle [param store] (null when the player cannot be resolved).
## Returns the confirmed count, [constant UNREAD] or [constant UNSUPPORTED]; the
## retry schedule and [member enabled] are already updated. The caller publishes a
## count, then always calls [method finish]; [member busy] stays set until then.
func run(store: RefCounted, collect: bool) -> int:
	busy = true
	var count := UNREAD
	var reason := "PLAYER_UNAVAILABLE"
	if store != null:
		# Collecting, or moving a version 1 coin, uses the same idempotent transform:
		# cancelled means the wallet already held the coin and nothing was written.
		var result: SdkStorageResult
		if collect or legacy != null: result = await store.update(Wallet.collect)
		else: result = await store.get_entry()
		if result.ok:
			count = Wallet.coins(result.record)
			if count < 0: count = UNSUPPORTED
		else:
			reason = result.error.code # OUTCOME_UNKNOWN: the next update confirms it first.
	if count > 0 and legacy != null:
		legacy.legacy_coins = 0 # The next checkpoint writes version 2 without the coin.
		legacy = null
	if count == UNSUPPORTED:
		enabled = false
		push_warning("Unsupported wallet value; coins are not saved")
	elif count == UNREAD:
		push_warning("Wallet not confirmed: " + reason)
		_back_off()
	_last = count
	return count

## End the [method run] call. [param published] is whether a confirmed count reached
## the replicated State; a count that did not is retried with the same backoff.
func finish(published: bool) -> void:
	busy = false
	if _last < 0: return # Already scheduled (UNREAD) or stopped (UNSUPPORTED).
	if published: retry_delay = RETRY_SECONDS
	else: _back_off()

func _back_off() -> void:
	retry_at = Time.get_ticks_msec() + int(retry_delay * 1000)
	retry_delay = minf(retry_delay * 2.0, RETRY_MAX_SECONDS)
