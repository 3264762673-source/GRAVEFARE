## Optional platform-room directory query. Omission follows SDK regional selection.
class_name GameRoomQuery
extends RefCounted

## Empty uses the current SDK region. Switching regions is not supported yet.
var region_id := ""
## Opaque next-page cursor from the same directory and region.
var cursor := ""
## World page size, between one and 100. Lobby reads use their backend limit.
var limit := 100

## Captures caller options before an asynchronous read.
func copy() -> GameRoomQuery:
	var value := GameRoomQuery.new()
	value.region_id = region_id
	value.cursor = cursor
	value.limit = limit
	return value
