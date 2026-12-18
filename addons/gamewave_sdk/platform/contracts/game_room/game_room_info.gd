## Detached platform-room observation. Listing does not reserve a seat.
## Gameplay mode and map are game-owned data, never inferred by the SDK.
class_name GameRoomInfo
extends RefCounted

## Supported backend lifecycle assemblies, independent of gameplay mode.
enum Kind {
	## Preparation Lobby with a frozen roster after start.
	PREPARATION,
	## Continuous public World allowing authoritative late admission.
	CONTINUOUS,
}

## Opaque platform identity, not a process-local RoomService ID.
var id := ""
## Published game scope.
var game_id := ""
## Client release binding used for admission.
var release_id := ""
## Selected network region, empty when regional routing is disabled.
var region_id := ""
## Display title; World rows currently use their platform ID.
var name := ""
## Lifecycle assembly selected from published runtime policy.
var kind: Kind = Kind.PREPARATION
## Backend phase or directory status; not gameplay readiness.
var phase := ""
## Observed revision; authority revalidates all mutations.
var revision := 0
## Observed online/Lobby membership count, not a reservation count.
var player_count := 0
## Published room/server capacity.
var capacity := 0
## Current Lobby host. Empty for World rows, which expose no host role.
var host_id := ""
## Detached public member observations.
var players: Array[GameRoomMember] = []
## Game-owned public settings. Empty when the backend has no settings contract.
var data: Dictionary = {}
## Distinguishes unavailable settings from a confirmed empty settings object.
var data_available := false
## Observed directory eligibility; backend admission is still authoritative.
var can_join := false
## Whether the current member may request readiness in this lifecycle.
var can_ready := false
## Backend-observed host start eligibility.
var can_start := false
var _data_required := false
var _target: WorldEntryTarget
var _session_id := ""

## Returns a detached record, including its opaque selected-target binding.
func copy() -> GameRoomInfo:
	var value := GameRoomInfo.new()
	for key: String in ["id", "game_id", "release_id", "region_id", "name", "kind", "phase", "revision", "player_count", "capacity", "host_id", "data_available", "can_join", "can_ready", "can_start", "_session_id", "_data_required"]:
		value.set(key, get(key))
	value.data = data.duplicate(true)
	for player: GameRoomMember in players: value.players.append(player.copy())
	value._target = _target.copy() if _target != null else null
	return value
