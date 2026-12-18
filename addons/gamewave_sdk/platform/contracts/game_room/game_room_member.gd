## Detached public member description. This is not an authorization handle.
class_name GameRoomMember
extends RefCounted

## Public member identifier supplied by the platform.
var id := ""
## Player-selected display name; may be empty on older records.
var display_name := ""
## Whether the directory or Lobby currently reports this member online.
var online := false
## Preparation-Lobby readiness; false when not applicable.
var ready := false

## Creates an independent public view.
func copy() -> GameRoomMember:
	var value := GameRoomMember.new()
	value.id = id
	value.display_name = display_name
	value.online = online
	value.ready = ready
	return value
