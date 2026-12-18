class_name JoinTicket
extends RefCounted

const Fields := preload("res://addons/gamewave_sdk/platform/contracts/common/wire_fields.gd")
var ticket_id: String = ""
var token: String = ""
var generation: int = 0
var expires_at: String = ""
var state: String = ""
var consumed: bool = false

## Token-only tickets are valid for legacy custom session transports. Managed
## admission and transport setup validate their additional required fields.
static func from_wire(value: Variant) -> JoinTicket:
	if not value is Dictionary or not Fields.strings(value,
		["ticket_id", "token", "expires_at", "ticket_state"], ["token"]):
		return null
	var number: Variant = value.get("generation", value.get("ticket_generation", 0))
	if not Fields.unsigned(number) or (value.has("consumed") and not value.consumed is bool):
		return null
	if value.has("ticket_generation") and (not Fields.unsigned(value.ticket_generation) or value.ticket_generation != number):
		return null
	var ticket := JoinTicket.new()
	ticket.ticket_id = value.get("ticket_id", "")
	ticket.token = value.token
	ticket.generation = int(number)
	ticket.expires_at = value.get("expires_at", "")
	ticket.state = value.get("ticket_state", "")
	ticket.consumed = value.get("consumed", false)
	return ticket

func to_wire() -> Dictionary:
	var wire := {"ticket_id": ticket_id, "token": token}
	if generation > 0: wire["generation"] = generation
	if not expires_at.is_empty(): wire["expires_at"] = expires_at
	if not state.is_empty(): wire["ticket_state"] = state
	if consumed: wire["consumed"] = true
	return wire

func copy() -> JoinTicket:
	var record := JoinTicket.new()
	record.ticket_id = ticket_id
	record.token = token
	record.generation = generation
	record.expires_at = expires_at
	record.state = state
	record.consumed = consumed
	return record
