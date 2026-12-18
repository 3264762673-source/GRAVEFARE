class_name ClientReplacement
extends RefCounted

const PlayerIdentity := preload("res://addons/gamewave_sdk/platform/contracts/common/game_player_identity.gd")
## Validated game identity; undeclared legacy records have declared=false.
var identity: PlayerIdentity.Record

var old_visit_id: String = ""
var retire_only: bool = false
var status: String
var id: String
var user_id: String
var old_client_instance_id: String
var client_instance_id: String

static func from_wire(value: Variant, required: bool = false) -> ClientReplacement:
	var exposed := PlayerIdentity.decode(value, required)
	if exposed == null: return null
	value = value.merged(exposed.fields(), true)
	if not value is Dictionary: return null
	for field in ["id", "user_id", "old_client_instance_id", "client_instance_id"]:
		if not value.get(field) is String or value[field].is_empty(): return null
	if value.get("status") not in ["pending", "ready"]: return null
	if value.has("retire_only") and not value.retire_only is bool: return null
	if value.has("old_visit_id") and not value.old_visit_id is String: return null
	var record := ClientReplacement.new()
	record.identity = exposed
	record.old_visit_id = value.get("old_visit_id", "")
	record.retire_only = value.get("retire_only", false)
	record.status = value.status
	record.id = value.id
	record.user_id = value.user_id
	record.old_client_instance_id = value.old_client_instance_id
	record.client_instance_id = value.client_instance_id
	return record
