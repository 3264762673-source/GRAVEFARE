extends RefCounted

const Story = preload("res://game/induction/last_train_story.gd")

var sequences: Dictionary[int, Array] = {
	30: [
		Story.Beat.new("hitch", 3.7, &"radio", &"driver", &"distant", "Dispatch is dark. All twelve switches are locked.", null),
		Story.Beat.new("points", 4.0, &"radio", &"ray", &"radio", "That cart can power the yard. Stay close and she'll fly.", null),
	],
	31: [
		Story.Beat.new("locked", 3.1, &"radio", &"dean", &"radio", "West switch is set. I'll cover you on the east side.", null),
	],
	32: [
		Story.Beat.new("steady", 3.0, &"radio", &"ray", &"gate", "Brakes? What for? Let her hit the gate!", null),
	],
	33: [
		Story.Beat.new("below", 3.5, &"radio", &"driver", &"distant", "Eleven switches clear. We're moving!", null),
		Story.Beat.new("river", 2.8, &"radio", &"seven", &"reply", "Twelve. You missed the one by my boot.", null),
	],
	40: [
		Story.Beat.new("weight", 3.4, &"radio", &"driver", &"radio", "We're at Eastgate. The bridge is up. No response.", null),
		Story.Beat.new("clerk", 3.5, &"radio", &"driver", &"", "The tower takes a brass cylinder. Little bridge stamped on it.", null),
	],
	41: [
		Story.Beat.new("drawer", 3.2, &"radio", &"seven", &"gate", "I can see the rack through the grate. Someone's down there.", null),
	],
	42: [
		Story.Beat.new("glint", 3.2, &"radio", &"seven", &"reply", "Got it. She jammed the gears so it wouldn't go back.", null),
	],
	43: [
		Story.Beat.new("socket", 3.3, &"radio", &"driver", &"radio", "Seven? Come in. We're at the bridge.", null),
		Story.Beat.new("wake", 3.6, &"radio", &"seven", &"reply", "Back her up to the tower. Save that window for Dean.", null),
	],
	50: [
		Story.Beat.new("clock", 2.65, &"radio", &"dean", &"distant", "Tower straight ahead, Seven. I've got your left.", null),
		Story.Beat.new("mine", 3.7, &"radio", &"ray", &"radio", "That west counterweight could buy you three seconds.", null),
	],
	51: [
		Story.Beat.new("waking", 2.25, &"radio", &"driver", &"gate", "Tower's live! They're all over the east lever!", null),
		Story.Beat.new("stand", 2.55, &"radio", &"seven", &"", "Go when the bridge drops. I'll hold them.", null),
		Story.Beat.new("refuse", 2.55, &"radio", &"driver", &"radio", "Seven, you're not my commanding officer.", null),
	],
	52: [
		Story.Beat.new("left", 1.95, &"radio", &"dean", &"", "Seven! On your left! Door's open!", null),
		Story.Beat.new("return", 2.1, &"radio", &"seven", &"reply", "Wait for me.", null),
	],
	53: [
		Story.Beat.new("lastcall", 3.4, &"radio", &"ray", &"fare", "Sit down, Jack. I put two braces under it.", null),
		Story.Beat.new("answerme", 3.6, &"radio", &"driver", &"", "Forty-six. Forty-seven. Passenger forty-eight?", null),
		Story.Beat.new("fortyeight", 4.3, &"radio", &"seven", &"reply", "Passenger forty-eight. Present.", preload("res://audio/rail_english/fortyeight.wav")),
		Story.Beat.new("spring", 5.4, &"home", &"child", &"train", "Look. The sun's coming in through your window.", preload("res://audio/rail_english/spring.wav")),
	],
}
