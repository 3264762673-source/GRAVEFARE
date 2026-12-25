class_name WorldVisit
extends RefCounted

const Fields := preload("res://addons/gamewave_sdk/platform/contracts/common/wire_fields.gd")
var visit_id: String = ""
var state: String = "PREPARING"
var desired: String = "PREPARING"
var sequence: int = 0
var pending: VisitReport
var disconnect_seat_until_ms := 0

static func from_admission(value: Dictionary) -> WorldVisit:
	if not Fields.strings(value, ["visit_id", "visit_state"], ["visit_id"]) or value.get("visit_state", "PREPARING") not in VisitReport.STATES or not Fields.unsigned(value.get("visit_sequence", 0)):
		return null
	var visit := WorldVisit.new()
	visit.visit_id = value.visit_id
	visit.state = value.get("visit_state", "PREPARING")
	visit.desired = visit.state
	visit.sequence = int(value.get("visit_sequence", 0))
	return visit

func to_wire() -> Dictionary:
	return {"visit_id": visit_id, "state": state, "desired": desired, "sequence": sequence,
		"pending": pending.to_wire() if pending != null else {}}
