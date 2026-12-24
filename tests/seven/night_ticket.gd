extends "res://game/greyline/ticket/access_policy.gd"
## The traversal fixtures run outside a Host. Only tests install this policy.
## Tests and their scripts are excluded by all client and server presets.

signal answered(allow: bool)

var pending: bool
var preview: bool
var calls: Array[String] = []
var approved: bool = true


static func open(game: Node) -> RefCounted:
	var fixture: RefCounted = load("res://tests/seven/night_ticket.gd").new()
	game.get_node("MenuLayer/ThroughTicket").policy = fixture
	return fixture


func check(stage: String) -> bool:
	calls.append(stage)
	if pending:
		return await answered
	return approved


func rehearsal() -> bool:
	return preview


signal plus_answered(status: String)

var plus_enabled: bool = false
var dialogs: int = 0


func offers_plus() -> bool:
	return plus_enabled


func request_plus() -> String:
	dialogs += 1
	return await plus_answered
