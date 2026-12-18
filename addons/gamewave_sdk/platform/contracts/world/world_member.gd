class_name WorldMember
extends RefCounted

const PlayerIdentity := preload("res://addons/gamewave_sdk/platform/contracts/common/game_player_identity.gd")
## Validated game identity; undeclared legacy records have declared=false.
var identity: PlayerIdentity.Record

const Fields := preload("res://addons/gamewave_sdk/platform/contracts/common/wire_fields.gd")
const STRING_FIELDS := ["user_id", "client_instance_id", "joined_at", "reservation_expires_at", "visit_id"]
var user_id: String = ""
var client_instance_id: String = ""
var joined_at: String = ""
var reservation_expires_at: String = ""
var visit_id: String = ""
var reenter: bool = false

static func from_wire(value: Variant, required: bool = false) -> WorldMember:
	var exposed := PlayerIdentity.decode(value, required)
	if exposed == null: return null
	value = value.merged(exposed.fields(), true)
	if not value is Dictionary or not Fields.strings(value, STRING_FIELDS, ["user_id", "client_instance_id"]): return null
	if value.has("reenter") and not value.reenter is bool: return null
	var member := WorldMember.new()
	member.identity = exposed
	for field: String in STRING_FIELDS: member.set(field, value.get(field, ""))
	member.reenter = value.get("reenter", false)
	return member

func to_wire() -> Dictionary:
	var wire := {"user_id": user_id, "client_instance_id": client_instance_id, "joined_at": joined_at}
	if not reservation_expires_at.is_empty(): wire["reservation_expires_at"] = reservation_expires_at
	if not visit_id.is_empty(): wire["visit_id"] = visit_id
	if reenter: wire["reenter"] = true
	if identity != null: wire.merge(identity.fields(), true)
	return wire
