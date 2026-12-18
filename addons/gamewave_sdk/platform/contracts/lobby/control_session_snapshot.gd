class_name LobbyGameSessionSnapshot
extends RefCounted

const Fields := preload("res://addons/gamewave_sdk/platform/contracts/common/wire_fields.gd")
var session_id: String
var lobby_id: String
var game_id: String
var release_id: String
var state: String
var revision: int

static func from_wire(value: Dictionary) -> LobbyGameSessionSnapshot:
	if not Fields.strings(value, ["id", "lobby_id", "state"], ["id", "lobby_id", "state"]) or not Fields.unsigned(value.get("revision")):
		return null
	var release: Variant = value.get("release")
	if not release is Dictionary or not Fields.strings(release, ["game_id", "release_id"], ["game_id", "release_id"]):
		return null
	var snapshot := LobbyGameSessionSnapshot.new()
	snapshot.session_id = value.id
	snapshot.lobby_id = value.lobby_id
	snapshot.game_id = release.game_id
	snapshot.release_id = release.release_id
	snapshot.state = value.state
	snapshot.revision = int(value.revision)
	return snapshot

func copy() -> LobbyGameSessionSnapshot:
	var snapshot := LobbyGameSessionSnapshot.new()
	snapshot.session_id = session_id
	snapshot.lobby_id = lobby_id
	snapshot.game_id = game_id
	snapshot.release_id = release_id
	snapshot.state = state
	snapshot.revision = revision
	return snapshot
