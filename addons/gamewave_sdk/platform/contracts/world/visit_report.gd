class_name VisitReport
extends RefCounted

const Fields := preload("res://addons/gamewave_sdk/platform/contracts/common/wire_fields.gd")
const STATES := ["PREPARING", "ACTIVE", "CLOSING", "CLOSED", "EXPIRED"]
var visit_id: String = ""
var room_seat_until_ms := 0
var sequence: int = 0
var state: String = "PREPARING"

static func from_wire(value: Variant) -> VisitReport:
	if not value is Dictionary or not Fields.strings(value, ["visit_id", "state"], ["visit_id", "state"]) or value.state not in STATES or not Fields.unsigned(value.get("sequence")):
		return null
	var report := create(value.visit_id, int(value.sequence), value.state)
	var seat_until: Variant = value.get("room_seat_until_ms")
	if Fields.unsigned(seat_until) and int(seat_until) > 0:
		report.room_seat_until_ms = int(seat_until)
	return report

static func create(id: String, number: int, phase: String) -> VisitReport:
	var report := VisitReport.new()
	report.visit_id = id
	report.sequence = number
	report.state = phase
	return report

func terminal() -> bool:
	return state in ["CLOSED", "EXPIRED"]

func to_wire() -> Dictionary:
	var report := {"visit_id": visit_id, "sequence": sequence, "state": state}
	if room_seat_until_ms > 0: report["room_seat_until_ms"] = room_seat_until_ms
	return report
