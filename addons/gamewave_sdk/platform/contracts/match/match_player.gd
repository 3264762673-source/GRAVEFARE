## Stable identity within a frozen match; never an account ID or peer address.
class_name MatchPlayer
extends RefCounted

## Stable player identity within the match (see [method identity]).
var id: String = ""
## Name shown for the player in the match.
var display_name: String = ""
## Current connection address; zero means offline. Identity remains id.
var peer_id: int = 0

## Returns a detached copy.
func copy() -> MatchPlayer:
	var player := MatchPlayer.new()
	player.id = id
	player.display_name = display_name
	player.peer_id = peer_id
	return player

## Serializes [member id], [member display_name] and [member peer_id] to a Dictionary.
func to_wire() -> Dictionary:
	return {"id": id, "display_name": display_name, "peer_id": peer_id}

## Derives the stable match player ID from the session, user and client IDs: [code]participant_[/code] followed by the SHA-256 of their JSON array.
static func identity(session_id: String, user_id: String, client_id: String) -> String:
	return "participant_" + JSON.stringify([session_id, user_id, client_id]).sha256_text()
