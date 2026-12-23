extends RefCounted

const Story = preload("res://game/induction/last_train_story.gd")

var sequences: Dictionary[int, Array] = {
	30: [
		Story.Beat.new("hitch", 3.75, &"radio", &"driver", &"distant", "Dispatch is dark. All twelve switches are locked.", preload("res://audio/rail_english/hitch.wav")),
		Story.Beat.new("points", 4.15, &"radio", &"ray", &"radio", "That cart can power the yard. Stay close and she'll fly.", preload("res://audio/rail_english/points.wav")),
	],
	31: [
		Story.Beat.new("locked", 3.2, &"radio", &"dean", &"radio", "West switch is set. I'll cover you on the east side.", preload("res://audio/rail_english/locked.wav")),
	],
	32: [
		Story.Beat.new("steady", 3.1, &"radio", &"ray", &"gate", "Brakes? What for? Let her hit the gate!", preload("res://audio/rail_english/steady.wav")),
	],
	33: [
		Story.Beat.new("below", 3.5, &"radio", &"driver", &"distant", "Eleven switches clear. We're moving!", preload("res://audio/rail_english/below.wav")),
		Story.Beat.new("river", 3.15, &"radio", &"seven", &"reply", "Twelve. You missed the one by my boot.", preload("res://audio/rail_english/river.wav")),
	],
	40: [
		Story.Beat.new("weight", 3.6, &"radio", &"driver", &"radio", "We're at Eastgate. The bridge is up. No response.", preload("res://audio/rail_english/weight.wav")),
		Story.Beat.new("clerk", 3.7, &"radio", &"driver", &"", "The tower takes a brass cylinder. Little bridge stamped on it.", preload("res://audio/rail_english/clerk.wav")),
	],
	41: [
		Story.Beat.new("drawer", 3.35, &"radio", &"seven", &"gate", "I can see the rack through the grate. Someone's down there.", preload("res://audio/rail_english/drawer.wav")),
	],
	42: [
		Story.Beat.new("glint", 3.35, &"radio", &"seven", &"reply", "Got it. She jammed the gears so it wouldn't go back.", preload("res://audio/rail_english/glint.wav")),
	],
	43: [
		Story.Beat.new("socket", 3.4, &"radio", &"driver", &"radio", "Seven? Come in. We're at the bridge.", preload("res://audio/rail_english/socket.wav")),
		Story.Beat.new("wake", 3.75, &"radio", &"seven", &"reply", "Back her up to the tower. Save that window for Dean.", preload("res://audio/rail_english/wake.wav")),
	],
	50: [
		Story.Beat.new("clock", 2.8, &"radio", &"dean", &"distant", "Tower straight ahead, Seven. I've got your left.", preload("res://audio/rail_english/clock.wav")),
		Story.Beat.new("mine", 3.7, &"radio", &"ray", &"radio", "That west counterweight could buy you three seconds.", preload("res://audio/rail_english/mine.wav")),
	],
	51: [
		Story.Beat.new("waking", 3.0, &"radio", &"driver", &"gate", "Tower's live! They're all over the east lever!", preload("res://audio/rail_english/waking.wav")),
		Story.Beat.new("stand", 2.7, &"radio", &"seven", &"", "Go when the bridge drops. I'll hold them.", preload("res://audio/rail_english/stand.wav")),
		Story.Beat.new("refuse", 3.05, &"radio", &"driver", &"radio", "Seven, you're not my commanding officer.", preload("res://audio/rail_english/refuse.wav")),
	],
	52: [
		Story.Beat.new("left", 2.45, &"radio", &"dean", &"", "Seven! On your left! Door's open!", preload("res://audio/rail_english/left.wav")),
		Story.Beat.new("return", 2.1, &"radio", &"seven", &"reply", "Wait for me.", preload("res://audio/rail_english/return.wav")),
	],
	53: [
		Story.Beat.new("lastcall", 3.4, &"radio", &"ray", &"fare", "Sit down, Jack. I put two braces under it.", preload("res://audio/rail_english/lastcall.wav")),
		Story.Beat.new("answerme", 3.6, &"radio", &"driver", &"", "Forty-six. Forty-seven. Passenger forty-eight?", preload("res://audio/rail_english/answerme.wav")),
		Story.Beat.new("fortyeight", 4.3, &"radio", &"seven", &"reply", "Passenger forty-eight. Present.", preload("res://audio/rail_english/fortyeight.wav")),
		Story.Beat.new("spring", 5.4, &"home", &"child", &"train", "Look. The sun's coming in through your window.", preload("res://audio/rail_english/spring.wav")),
	],
}
