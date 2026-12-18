## Server-side whole-match rules. [SessionServer] owns hook ordering and closing.
## Subclasses may keep their visual scenes as children, including 2D or 3D nodes.
## Pass an instance as the [code]match_game[/code] start option of [SessionServer]; never
## combine it with [code]world_state[/code]. Emit [signal completed] once to finish the
## whole game and do not call [method SessionServer.finish_match] as well. Clients never
## request start or completion. Published [code]min_players[/code]/[code]max_players[/code]
## bound the allocation and a roster of four waits for all four: publish min equal to max for
## a fixed-size game. When the match starts closing, the server freezes movement
## synchronization, keeps the RPC peer for the final Match view and calls [method stop];
## pending preparation cannot publish readiness afterwards. Terminal notification before host
## retirement may be lost on forced expiry and is not a durable receipt; a client that missed
## it recovers the result from the session. The base is a Node, so campaigns, levels and
## turns stay in the game.
class_name MatchGame
extends Node

## Emit when the match is decided. [SessionServer] then finishes the match with [param outcome] (see [method SessionServer.finish_match]).
signal completed(outcome: MatchOutcome)

## Server hook awaited before the match starts (before players arrive, within the startup
## budget; it may await required initialization), with a detached [param _info]. Return [method SessionResult.success] when ready; any other value, including a non-[SessionResult], is treated as a failed preparation. Default returns success.
func prepare(_info: MatchInfo) -> SessionResult:
	return SessionResult.success()

## Server hook called once when the match starts, after all frozen participants are admitted,
## with a detached [param _info]. A reconnect does not call it again. Default does nothing.
func start(_info: MatchInfo) -> void:
	pass

## Server hook called when the match information changes while the match is still open, with a detached [param _info]. Not called once the match is finishing. Default does nothing.
func players_changed(_info: MatchInfo) -> void:
	pass

## Server hook called when the match stops accepting gameplay (finishing, finished or cancelled). The default disables this node's processing ([constant Node.PROCESS_MODE_DISABLED]); keep that call when overriding.
func stop() -> void:
	process_mode = Node.PROCESS_MODE_DISABLED

## Optional whole-match persistence, after stop and before runtime completion.
## 204 means no game-owned save was requested. Errors do not change the outcome. Runs after
## the SDK freezes gameplay; resolve per-player data with [method SessionServer.match_player].
## [member MatchInfo.persistence_status], [member MatchInfo.persistence_requested] and
## [member MatchInfo.result_confirmed] report save and receipt state separately from the
## outcome; a written result is not backend confirmation.
func save(_info: MatchInfo, _outcome: MatchOutcome) -> SdkResult:
	return SdkResult.new(204)

# Godot includes inherited script methods, including overridden declarations.
# Distinguish the base no-op before tightening existing raw Storage budgets.
func _has_save_override() -> bool:
	var declarations := 0
	for method: Dictionary in get_script().get_script_method_list():
		if method.name == "save": declarations += 1
	return declarations > 1
