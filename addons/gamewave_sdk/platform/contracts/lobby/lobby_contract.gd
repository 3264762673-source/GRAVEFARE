extends RefCounted

const STATE_IDLE := "idle"
const STATE_PARTY := "party"
const STATE_ROOM := "room"
const STATE_MATCHMAKING := "matchmaking"
const STATE_STARTING := "starting"
const STATE_CONNECTABLE := "connectable"
const STATE_ACTIVE := "active"

const ROOM_STATUS_OPEN := "open"
const ROOM_STATUS_READY := "ready"
const ROOM_STATUS_STARTING := "starting"
const ROOM_STATUS_CONNECTABLE := "connectable"
const ROOM_STATUS_ACTIVE := "active"
const ROOM_STATUS_CLOSED := "closed"

static func game_context(room: Dictionary, party: Dictionary = {}, options: Dictionary = {}) -> Dictionary:
	var mode := str(options.get("mode", room.get("mode", "multiplayer")))
	var region := str(options.get("region", room.get("region", "local")))
	var members: Variant = options.get("members", room.get("members", party.get("members", [])))
	if not (members is Array):
		members = []
	return {
		"source": "lobby",
		"room_id": str(room.get("room_id", "")),
		"party_id": str(party.get("party_id", "")),
		"match_id": str(room.get("match_id", room.get("room_id", ""))),
		"game_session_id": str(room.get("game_session_id", options.get("game_session_id", ""))),
		"mode": mode,
		"region": region,
		"members": members.duplicate(true),
		"metadata": room.get("metadata", {}).duplicate(true),
	}
