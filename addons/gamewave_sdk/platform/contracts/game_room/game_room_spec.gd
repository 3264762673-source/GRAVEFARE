## Public platform-room creation request. Creation also joins the creator.
## Unsupported fields fail explicitly before any remote creation is sent.
class_name GameRoomSpec
extends RefCounted

## Lobby display name. Empty uses the backend default; World naming is unavailable.
var name := ""
## Requested seats; zero uses published policy. World overrides are unavailable.
var capacity := 0
## Public visibility. Current platform creation supports public rooms only.
var public := true
## Game-owned public settings. Opt-in World player rooms validate and freeze them;
## preparation Lobby data is still unsupported.
var data: Dictionary = {}

## Detaches the request before asynchronous work begins.
func copy() -> GameRoomSpec:
	var value := GameRoomSpec.new()
	value.name = name
	value.capacity = capacity
	value.public = public
	value.data = data.duplicate(true)
	return value
