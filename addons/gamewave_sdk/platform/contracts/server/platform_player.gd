class_name PlatformPlayer
extends RefCounted

const PlayerIdentity := preload("res://addons/gamewave_sdk/platform/contracts/common/game_player_identity.gd")
## Validated game identity; undeclared legacy records have declared=false.
var identity: PlayerIdentity.Record

var peer_id: int = 0
var user_id: String = ""
var client_instance_id: String = ""
var display_name: String = ""
var joined_at_unix_ms: int = 0
var client_platform: String = ""
var is_bot: bool = false
var _commerce_session_id := ""
var _commerce_connection_epoch := 0
var _commerce_active := false

static func from_wire(value: Variant, required: bool = false) -> PlatformPlayer:
	var decoded := PlayerIdentity.decode(value, required)
	if decoded == null: return null
	var player := PlatformPlayer.new()
	player.identity = decoded
	if value is Dictionary:
		player.peer_id = int(value.get("peer_id", 0))
		player.user_id = decoded.player_id
		player.client_instance_id = str(value.get("client_instance_id", ""))
		player.display_name = str(value.get("display_name", ""))
		player.joined_at_unix_ms = int(value.get("joined_at_unix_ms", 0))
		if value.get("client_platform") is String:
			player.client_platform = str(value.get("client_platform", ""))
		if value.get("is_bot") is bool:
			player.is_bot = bool(value.get("is_bot", false))
	return player

func to_wire() -> Dictionary:
	var wire := {
		"schema_version": 1,
		"peer_id": peer_id,
		"user_id": user_id,
		"client_instance_id": client_instance_id,
		"display_name": display_name,
		"joined_at_unix_ms": joined_at_unix_ms,
	}
	if not client_platform.is_empty():
		wire["client_platform"] = client_platform
	if is_bot:
		wire["is_bot"] = true
	if identity != null: wire.merge(identity.fields(), true)
	return wire
