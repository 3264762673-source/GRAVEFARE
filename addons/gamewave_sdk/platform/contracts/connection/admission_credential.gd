class_name AdmissionCredential
extends RefCounted

const PlayerIdentity := preload("res://addons/gamewave_sdk/platform/contracts/common/game_player_identity.gd")
## Validated game identity; undeclared legacy records have declared=false.
var identity: PlayerIdentity.Record

const Fields := preload("res://addons/gamewave_sdk/platform/contracts/common/wire_fields.gd")
var game_session_id: String = ""
var connection_attempt_id: String = ""
var ticket_id: String = ""
var token: String = ""
var ticket_generation: int = 0
var user_id: String = ""
var client_instance_id: String = ""
var operation_id: String = ""
const STRING_FIELDS := ["game_session_id", "connection_attempt_id", "ticket_id", "token", "user_id", "client_instance_id", "operation_id"]

static func from_wire(value: Variant) -> AdmissionCredential:
	var exposed := PlayerIdentity.decode(value)
	if exposed == null: return null
	value = value.merged(exposed.fields(), true)
	if not Fields.strings(value, STRING_FIELDS, STRING_FIELDS.slice(0, 6)) or not Fields.unsigned(value.get("ticket_generation"), 1):
		return null
	var credential := AdmissionCredential.new()
	credential.identity = exposed
	for field: String in STRING_FIELDS: credential.set(field, value.get(field, ""))
	credential.ticket_generation = int(value.ticket_generation)
	return credential

func to_wire() -> Dictionary:
	var wire := {"ticket_generation": ticket_generation}
	for field: String in STRING_FIELDS:
		var value: String = get(field)
		if not value.is_empty(): wire[field] = value
	if identity != null: wire.merge(identity.fields(), true)
	return wire

## Compose already-decoded material and SDK-authenticated identity. Credential
## validation is identical for construction and inbound server JSON.
static func from_context(context: ConnectionContext, user: String, instance_id: String) -> AdmissionCredential:
	if context == null or not context.is_complete() or context.player_id != user: return null
	var ticket := context.join_ticket
	var wire := {"game_session_id": context.game_session_id,
		"connection_attempt_id": context.connection_attempt_id,
		"ticket_id": ticket.ticket_id, "token": ticket.token,
		"ticket_generation": context.ticket_generation, "user_id": user, "client_instance_id": instance_id}
	if context.identity != null: wire.merge(context.identity.fields(), true)
	return from_wire(wire)

func copy() -> AdmissionCredential:
	var record := AdmissionCredential.new()
	record.game_session_id = game_session_id
	record.connection_attempt_id = connection_attempt_id
	record.ticket_id = ticket_id
	record.token = token
	record.ticket_generation = ticket_generation
	record.user_id = user_id
	record.identity = PlayerIdentity.decode(identity.fields()) if identity != null else null
	record.client_instance_id = client_instance_id
	record.operation_id = operation_id
	return record
