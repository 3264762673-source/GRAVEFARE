## Server-side rules for one Pod-local run, created by [method RoomRules.create_game]. Completion never retires [SessionServer].
## Emit [signal completed] when the run is decided.
class_name RoomGame
extends Node

## Emit when the run is decided. A valid [param outcome] ends the run while it is running; an invalid one ends it with the reason [code]outcome_invalid[/code].
signal completed(outcome: RoomOutcome)

## Server hook awaited after the run map opens and before arrivals are dispatched. Return [method SessionResult.success] when ready; any other value ends the run with the reason [code]prepare_failed[/code]. Default returns success.
func prepare(_run: RoomRun) -> SessionResult:
	return SessionResult.success()

## Server hook called when the run enters [code]RUNNING[/code]. Use [method RoomRun.players] to find participants. Default does nothing.
## Every seated member's Character has arrived on the run map and been loaded by its client when this is called; a later reconnect brings a new Character without another call.
## A disconnected member is absent from [method RoomRun.players] until it reconnects; one offline longer than [member RoomRules.reconnect_seconds] loses its seat (rooms/README.md, "Round state, spawns and disconnects").
##
## Place actors with [method SessionServer.character] and read teams with [method RoomRun.players]. Game RPCs must validate the actual sender with [method SessionServer.player_for_peer], the run phase and [method SessionServer.map_of]; never trust an account ID, map name or run ID sent by a client. Emit [signal completed] to end a run; never call [code]server.stop[/code] or [code]finish_match[/code].
func start(_run: RoomRun) -> void:
	pass

## Server hook called when the run is retired. The default disables this node's processing ([constant Node.PROCESS_MODE_DISABLED]); keep that call when overriding.
func stop() -> void:
	process_mode = Node.PROCESS_MODE_DISABLED
