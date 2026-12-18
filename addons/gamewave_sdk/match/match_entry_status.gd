## Detached progress view of a [MatchEntry] (client side), for waiting-screen presentation.
class_name MatchEntryStatus
extends RefCounted

## Entry progress. [code]ACTIVE[/code] means the match is playing; [code]FAILED[/code] keeps the cause in [member error].
enum Phase {
	## Ready for a Play request.
	IDLE,
	## Establishing platform identity and control.
	CONNECTING,
	## Waiting for the required players.
	WAITING,
	## Waiting for a game assignment.
	STARTING,
	## Connecting to the assigned match.
	JOINING,
	## The match is playable.
	ACTIVE,
	## Returning from the current entry.
	LEAVING,
	## Entry failed. Inspect [member error].
	FAILED,
	## Waiting for the server to release the previous solo match.
	CLEANING_UP,
}
## Current phase.
var phase: Phase = Phase.IDLE
## Players currently waiting, as reported by the platform.
var players := 0
## Player capacity of the waiting room.
var capacity := 0
## Seconds left before the match starts anyway; 0 once starting.
var seconds_remaining := 0
## Failure cause when [member phase] is [code]FAILED[/code], otherwise [code]null[/code].
var error: SdkError
## Returns an independent copy.
func copy() -> MatchEntryStatus:
	var value := MatchEntryStatus.new()
	value.phase = phase
	value.players = players
	value.capacity = capacity
	value.seconds_remaining = seconds_remaining
	value.error = error.copy() if error != null else null
	return value
