extends RefCounted
## Authored timings in seconds. The gameplay state machine still owns each order.
## Only the two continuous film tracks can be skipped. Field calls play in motion.

class Beat:
	var id: String
	var duration: float
	var view: StringName
	var role: StringName
	var cue: StringName
	var line: String
	var stream: AudioStreamWAV

	func _init(key: String, seconds: float, lens: StringName, speaker: StringName, fx: StringName, subtitle: String, english: AudioStreamWAV) -> void:
		id = key
		duration = seconds
		view = lens
		role = speaker
		cue = fx
		line = subtitle
		stream = english

# The first part of the pickup is a breath, before Seven speaks.
const FINN_DELAY := 2.68
const FINN_FIRST_WORD := 1.39
const LABELS: Dictionary[StringName, String] = {
	&"driver": "NAT SHAW / DRIVER",
	&"seven": "SEVEN / JACK WARD",
	&"child": "ELLIE / REAR COACH",
	&"ray": "RAY / FITTER",
	&"dean": "DEAN / SPOTTER",
	&"finn": "SIX / FINN WALSH",
	&"command": "COMMAND",
}
const HEADINGS: Dictionary[int, String] = {
	0: "South Bank",
	5: "Footbridge",
	7: "Signal Relay",
	9: "Green Light",
	12: "One Short",
	20: "Mercer Works",
	21: "Steam Clears",
	22: "Service Ramp",
	23: "Cooling",
	24: "Save My Seat",
	30: "South Yard",
	31: "Eyes on the Yard",
	32: "Ram the Gate",
	33: "Power Restored",
	40: "Central Dispatch",
	41: "Behind the Grate",
	42: "Last on Duty",
	43: "Back in Range",
	50: "Eastgate Bridge",
	51: "East Tower",
	52: "Last Stand",
	53: "Passenger Forty-Eight",
}
const HINTS: Dictionary[int, String] = {
	20: "Follow either pipe",
	21: "Cross below to the pump room",
	22: "Use the ramp to reach the upper valve",
	23: "Go through the central door",
	24: "Main line down. Divert to South Yard",
	30: "Stay close to the cart or run ahead to a switch",
	31: "Throw the other switch",
	32: "Escort the cart to the lift",
	33: "Descend to Central Dispatch",
	40: "Follow the grooves to the floor grate",
	41: "Descend to the clearance cylinder",
	42: "Bring the clearance cylinder to the lift",
	43: "Ride to the east tower",
	50: "Insert the clearance cylinder",
	51: "Clear the guards and lower the bridge",
	52: "Board the train and hold your footing",
	53: "All forty-eight aboard",
}
var sequences: Dictionary[int, Array] = {
	0: [
		Beat.new("contact", 3.0, &"combat", &"finn", &"gate", "Seven! On your left!", preload("res://audio/rail_english/prologue/contact.wav")),
		Beat.new("command", 4.0, &"combat", &"command", &"radio", "Seventh, hold ten more minutes. Convoy's still moving.", preload("res://audio/rail_english/prologue/command.wav")),
		Beat.new("hit", 6.8, &"combat", &"seven", &"flood", "Copy. We can hold.", preload("res://audio/rail_english/prologue/hit.wav")),
		Beat.new("vitals", 15.6, &"visor", &"seven", &"", "Finn? Come in, Finn.", preload("res://audio/rail_english/prologue/vitals.wav")),
		Beat.new("link", 7.6, &"visor", &"seven", &"", "South Bank. Six dead. Requesting pickup.", preload("res://audio/rail_english/prologue/link.wav")),
		Beat.new("lost", 7.1, &"visor", &"seven", &"", "Mercer Depot, do you copy?", preload("res://audio/rail_english/prologue/lost.wav")),
		Beat.new("call", 3.2, &"original", &"driver", &"radio", "Grey Line calling South Bank. This is Natalie Shaw.", preload("res://audio/rail_english/prologue/call.wav")),
		Beat.new("flood", 3.8, &"train", &"driver", &"", "We got a freight train running. Forty-seven of us aboard.", preload("res://audio/rail_english/prologue/flood.wav")),
		Beat.new("knockback", 4.9, &"radio", &"child", &"knock", "Still alive? If you can't talk, tap twice.", preload("res://audio/rail_english/prologue/knockback.wav")),
		Beat.new("route", 3.6, &"landmark", &"driver", &"", "Lowbank's flooding. We need a green light at the belfry.", preload("res://audio/rail_english/prologue/route.wav")),
		Beat.new("promise", 4.2, &"radio", &"seven", &"reply", "Seven here. I'm alive. I'm heading to the station.", preload("res://audio/rail_english/prologue/promise.wav")),
	],
	1: [
		Beat.new("howmany", 3.5, &"radio", &"driver", &"radio", "Seven, how many of you are left?", preload("res://audio/rail_english/howmany.wav")),
		Beat.new("alone", 2.2, &"radio", &"seven", &"reply", "Just me.", preload("res://audio/rail_english/alone.wav")),
	],
	5: [
		Beat.new("winch", 3.9, &"radio", &"seven", &"reply", "Nat, when you hear that bell, go.", preload("res://audio/rail_english/winch.wav")),
	],
	7: [
		Beat.new("arrival", 3.3, &"radio", &"driver", &"radio", "I see you, Seven! Hit the relay under the bell.", preload("res://audio/rail_english/arrival.wav")),
	],
	9: [
		Beat.new("rear", 3.8, &"radio", &"seven", &"reply", "I'll hold the south bank. Don't wait for me.", preload("res://audio/rail_english/rear.wav")),
	],
	12: [
		Beat.new("count", 5.5, &"train", &"driver", &"distant", "Seven, we're out of the tunnel. All forty-seven safe.", preload("res://audio/rail_english/count.wav")),
		Beat.new("correction", 4.3, &"radio", &"child", &"radio", "Forty-eight! You forgot to count Seven.", preload("res://audio/rail_english/correction.wav")),
		Beat.new("terminus", 2.9, &"original", &"seven", &"reply", "Where's the next stop?", preload("res://audio/rail_english/terminus.wav")),
	],
	20: [
		Beat.new("dark", 3.6, &"radio", &"driver", &"distant", "Mercer Works. That furnace is about to blow.", preload("res://audio/rail_english/dark.wav")),
		Beat.new("heat", 3.2, &"radio", &"ray", &"radio", "Jack, left pipe to the pumps. Right one goes up.", preload("res://audio/rail_english/heat.wav")),
		Beat.new("two", 4.5, &"core", &"seven", &"", "One valve up top. One in the pump room. I'll close both.", preload("res://audio/rail_english/two.wav")),
	],
	21: [
		Beat.new("vent", 3.55, &"radio", &"ray", &"flood", "Steam's clear. Back down the ramp, then across to the pumps.", preload("res://audio/rail_english/vent.wav")),
	],
	22: [
		Beat.new("above", 3.3, &"radio", &"ray", &"gate", "Jack, take the side door. I got the ramp up for you.", preload("res://audio/rail_english/above.wav")),
	],
	23: [
		Beat.new("cool", 3.2, &"radio", &"ray", &"flood", "Water's flowing! Center door's opening, Jack.", preload("res://audio/rail_english/cool.wav")),
	],
	24: [
		Beat.new("returning", 4.05, &"walk", &"dean", &"distant", "Dean Cole, rear coach. I can see you through this busted window.", preload("res://audio/rail_english/returning.wav")),
		Beat.new("here", 4.1, &"window", &"child", &"fare", "Over here! By the window. I moved my bag.", preload("res://audio/rail_english/here.wav")),
		Beat.new("ticket", 4.0, &"seat", &"driver", &"gate", "Main line's gone. We'll have to cut through South Yard.", preload("res://audio/rail_english/ticket.wav")),
		Beat.new("late", 3.0, &"radio", &"seven", &"reply", "Ellie, save that seat for me.", preload("res://audio/rail_english/late.wav")),
	],
}


# Keep the two fields separate for both the HUD and the pause journal.
# Only legacy text consumers need the combined one-line representation.
class Caption:
	var speaker: String
	var body: String

	func _init(name: String, line: String) -> void:
		speaker = name
		body = line

	func joined() -> String:
		return speaker + "    " + body


static func title(role: StringName) -> String:
	return GameText.text("train." + String(role), LABELS[role])


static func short_name(role: StringName) -> String:
	return title(role).get_slice(" / ", 0).get_slice(" · ", 0).strip_edges()


static func caption(part: Beat) -> Caption:
	return Caption.new(short_name(part.role), GameText.text("train.line." + part.id, part.line))


static func transcript(part: Beat) -> String:
	return caption(part).joined()


func length_of(order: int) -> float:
	var total: float = 0.0
	for beat: Beat in sequences[order]:
		total += beat.duration
	return total
