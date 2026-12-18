class_name NetworkRegionSelection
extends RefCounted

const _Fields := preload("res://addons/gamewave_sdk/platform/contracts/common/wire_fields.gd")

## Lifecycle-owned, identity-bound entry proof. Never persist or log token.
var game_id: String
var release_id: String
var id: String
var version: String
var token: String
var expires_msec: int
var _refresh_margin_msec := 30000

## Converts an authenticated directory's positive integral lifetime to milliseconds.
## The portable integer bound prevents overflow without fixing a deployment TTL.
static func _lifetime_msec(directory: Dictionary) -> int:
	var seconds: Variant = directory.get("expires_in_seconds")
	if not _Fields.unsigned(seconds, 1) or seconds > 2147483647:
		return 0
	return int(seconds) * 1000

func _set_expiry(deadline_msec: int, lifetime: int) -> void:
	expires_msec = deadline_msec
	_refresh_margin_msec = mini(30000, maxi(1, lifetime / 10))

func to_wire() -> Dictionary:
	return {"network_region_id": id, "network_region_protocol_version": 1, "directory_version": version, "directory_token": token}

func read_query() -> String:
	return "network_region_id=%s&network_region_protocol_version=1&directory_version=%s" % [id.uri_encode(), version.uri_encode()]
