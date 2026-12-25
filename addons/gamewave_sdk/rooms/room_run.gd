## Server-side context of one room run, passed to [RoomGame] hooks. Mutation belongs only to [RoomService].
class_name RoomRun
extends RefCounted

## Internal per-member bookkeeping of a run.
class Seat extends RefCounted:
	var account := ""
	var peer := 0
	var connection_generation := 0
	var origin_map := "main"
	var origin_state: Dictionary = {}
	var arrived := false
	var loaded := false
	var returned := false
	var transferring := false
	var departure_at := 0
	var departure_grace_ms := 0
	var reconnect_load_deadline := 0
	var operation := 0
	var early_return := false
	var return_deadline := 0
	var released := false

var _dedicated := ""
var _view: RoomRunView
var _plan: RoomLaunchPlan
var _seats: Array[Seat] = []
var _game: RoomGame
var _deadline := 0
var _prepared := false
var _retired := false
var _aborted := false
var _owner: WeakRef
## Run identifier.
var id: String:
	get: return _view.id
## Frozen launch facts of this run.
var plan: RoomLaunchPlan:
	get: return _plan
## Returns a detached copy of the run view.
func view() -> RoomRunView:
	return _view.copy()

## Current verified members still owned by this run; zero selects every team.
## Frozen historical members remain in view(); lookup does not grant input.
func players(team := 0) -> Array[GamePlayer]:
	var result: Array[GamePlayer] = []
	var owner: Node = _owner.get_ref() if _owner != null else null
	if owner == null or not owner._live(self): return result
	for i in _seats.size():
		if team != 0 and _view.members[i].team != team: continue
		var player: GamePlayer = owner._server.player(_seats[i].account)
		if owner._valid_player(player) and owner.run_id_for(player) == id: result.append(player)
	return result
