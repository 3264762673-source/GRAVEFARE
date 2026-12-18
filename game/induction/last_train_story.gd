extends RefCounted
## Authored timings in seconds. The gameplay state machine still owns each order.
## A whole exchange is one skip, regardless of the number of cuts.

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

const LABELS: Dictionary[StringName, String] = {
	&"driver": "GREY LINE  /  XU LAN",
	&"seven": "SPANWATCH  /  SEVEN",
	&"child": "REAR COACH  /  YOUNG PASSENGER",
}
const HEADINGS: Dictionary[int, String] = {
	0: "The Last Train",
	5: "Rising Water",
	7: "A Window Seat",
	9: "The Toll",
	12: "Until We Meet",
	20: "Lights Out",
	21: "Steam Clears",
	22: "A Way Up",
	23: "Return Flow",
	24: "Window Seat",
	30: "The Mail Cart",
	31: "Lines Crossed",
	32: "Return Address",
	33: "The Last Delivery",
	40: "The Night Shift",
	41: "Undelivered",
	42: "Two Short, One Long",
	43: "The Only Player",
	50: "The Dark Window",
	51: "The East Tower",
	52: "A Coat of Blue",
	53: "Passenger Forty-Eight",
}
const HINTS: Dictionary[int, String] = {
	20: "Follow either pipe",
	21: "Cross below to the pump room",
	22: "Use the ramp to reach the upper valve",
	23: "Go through the central door",
	24: "All forty-eight accounted for",
	30: "Stay close to the cart or run ahead to a switch",
	31: "Throw the other switch",
	32: "Escort the cart to the lift",
	33: "Descend to the Registry",
	40: "Follow the grooves to the floor grate",
	41: "Reach the cylinder on the lower floor",
	42: "Bring the voices back to the lift",
	43: "Ride to the dawn tower",
	50: "Load the cylinder at the cradle",
	51: "Clear the guards and lower the bridge",
	52: "Hold the rear deck until departure",
	53: "All forty-eight aboard",
}
var sequences: Dictionary[int, Array] = {
	0: [
		Beat.new("call", 3.2, &"original", &"driver", &"radio", "Grey Line to Belfry. They're knocking again.", preload("res://audio/rail_english/call.wav")),
		Beat.new("flood", 4.5, &"train", &"driver", &"knock", "Forty-seven aboard. The dead want a seat.", preload("res://audio/rail_english/flood.wav")),
		Beat.new("promise", 4.5, &"radio", &"seven", &"reply", "Spanwatch Seven. Tell them we're full. Leave on the bell.", preload("res://audio/rail_english/promise.wav")),
		Beat.new("route", 2.9, &"landmark", &"seven", &"", "Bridge is out. I'll go left.", preload("res://audio/rail_english/route.wav")),
	],
	5: [
		Beat.new("asking", 2.4, &"original", &"driver", &"radio", "Seven, was that the gate?", preload("res://audio/rail_english/asking.wav")),
		Beat.new("rising", 2.5, &"train", &"driver", &"flood", "It's almost up to the doors!", preload("res://audio/rail_english/rising.wav")),
		Beat.new("winch", 3.3, &"radio", &"seven", &"reply", "Just the winch. I still have to cross.", preload("res://audio/rail_english/winch.wav")),
	],
	7: [
		Beat.new("arrival", 2.4, &"original", &"seven", &"reply", "I'm under the bell.", preload("res://audio/rail_english/arrival.wav")),
		Beat.new("passenger", 3.7, &"radio", &"driver", &"radio", "Seven, a little girl wants a word.", preload("res://audio/rail_english/passenger.wav")),
		Beat.new("window", 3.9, &"landmark", &"child", &"", "Coming to the next stop? I saved you a window seat.", preload("res://audio/rail_english/window.wav")),
	],
	9: [
		Beat.new("listen", 4.3, &"original", &"seven", &"gate", "Hear that? Go!", preload("res://audio/rail_english/listen.wav")),
		Beat.new("escape", 4.7, &"train", &"driver", &"train", "The gate's open! We're moving!", preload("res://audio/rail_english/escape.wav")),
		Beat.new("rear", 3.3, &"radio", &"seven", &"reply", "I'll hold the south bank. Don't wait for me.", preload("res://audio/rail_english/rear.wav")),
	],
	12: [
		Beat.new("count", 5.1, &"train", &"driver", &"distant", "Seven, we're out of the tunnel. All forty-seven safe.", preload("res://audio/rail_english/count.wav")),
		Beat.new("correction", 4.3, &"radio", &"child", &"radio", "Forty-eight! You forgot to count Seven.", preload("res://audio/rail_english/correction.wav")),
		Beat.new("terminus", 3.7, &"original", &"seven", &"reply", "One light stays on till we're all home.", preload("res://audio/rail_english/terminus.wav")),
	],
	20: [
		Beat.new("dark", 4.8, &"radio", &"driver", &"distant", "Seven, we're at the last stop. The stairs are pitch-black.", preload("res://audio/rail_english/dark.wav")),
		Beat.new("heat", 3.9, &"radio", &"seven", &"reply", "I smell rust. The furnace is leaking.", preload("res://audio/rail_english/heat.wav")),
		Beat.new("two", 4.5, &"core", &"seven", &"", "One valve up top. One in the pump room. I'll close both.", preload("res://audio/rail_english/two.wav")),
		Beat.new("asks", 3.5, &"walk", &"child", &"radio", "Will you make it? It's so dark.", preload("res://audio/rail_english/asks.wav")),
	],
	21: [
		Beat.new("vent", 3.1, &"steam", &"driver", &"flood", "The hissing under the platform stopped.", preload("res://audio/rail_english/vent.wav")),
		Beat.new("down", 3.8, &"radio", &"seven", &"reply", "I can get through. I'll shut the lower valve.", preload("res://audio/rail_english/down.wav")),
	],
	22: [
		Beat.new("steel", 3.2, &"deck", &"driver", &"gate", "What was that crash?", preload("res://audio/rail_english/steel.wav")),
		Beat.new("above", 4.1, &"radio", &"seven", &"reply", "The ramp's in place. I can reach the upper valve.", preload("res://audio/rail_english/above.wav")),
	],
	23: [
		Beat.new("cool", 3.9, &"core", &"seven", &"flood", "Both lines are running. The furnace is cooling.", preload("res://audio/rail_english/cool.wav")),
		Beat.new("stairs", 3.7, &"gate", &"child", &"radio", "The lights are on! I can see the stairs!", preload("res://audio/rail_english/stairs.wav")),
		Beat.new("welcome", 3.6, &"radio", &"driver", &"", "Seven, take the middle door to the platform.", preload("res://audio/rail_english/welcome.wav")),
	],
	24: [
		Beat.new("returning", 4.2, &"walk", &"driver", &"distant", "Please wait a moment. One more passenger.", preload("res://audio/rail_english/returning.wav")),
		Beat.new("late", 3.6, &"radio", &"seven", &"reply", "Sorry. Had to check a few tickets.", preload("res://audio/rail_english/late.wav")),
		Beat.new("here", 4.1, &"window", &"child", &"fare", "Over here! By the window. I moved my bag.", preload("res://audio/rail_english/here.wav")),
		Beat.new("ticket", 4.5, &"seat", &"driver", &"", "Last train on the Grey Line. All forty-eight accounted for.", preload("res://audio/rail_english/ticket.wav")),
		Beat.new("home", 5.2, &"home", &"seven", &"train", "Everyone's home. You can turn out the light.", preload("res://audio/rail_english/home.wav")),
	],
}


func length_of(order: int) -> float:
	var total: float = 0.0
	for beat: Beat in sequences[order]:
		total += beat.duration
	return total
