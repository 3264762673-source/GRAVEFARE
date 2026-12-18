extends RefCounted
## The mail run. Keep spoken lines, cue timing and shipped English takes together.

const Story = preload("res://game/induction/last_train_story.gd")

var sequences: Dictionary[int, Array] = {
	30: [
		Story.Beat.new(
				"hitch",
				4.0,
				&"radio",
				&"driver",
				&"knock",
				"Seven? Something just coupled to the rear.",
				preload("res://audio/rail_english/hitch.wav")
		),
		Story.Beat.new(
				"mail",
				4.4,
				&"walk",
				&"seven",
				&"reply",
				"A mail cart. Every letter's addressed to the dead.",
				preload("res://audio/rail_english/mail.wav")
		),
		Story.Beat.new(
				"crayon",
				4.2,
				&"radio",
				&"child",
				&"radio",
				"Is there one with a blue roof? I drew it myself.",
				preload("res://audio/rail_english/crayon.wav")
		),
		Story.Beat.new(
				"points",
				4.2,
				&"radio",
				&"seven",
				&"",
				"I see it. Two switches, then we can take it down.",
				preload("res://audio/rail_english/points.wav")
		),
	],
	31: [
		Story.Beat.new(
				"locked",
				3.5,
				&"radio",
				&"driver",
				&"gate",
				"One set locked. Can you reach the other?",
				preload("res://audio/rail_english/locked.wav")
		),
		Story.Beat.new(
				"steady",
				3.6,
				&"radio",
				&"seven",
				&"reply",
				"Keep her steady. I'll meet you at the lift.",
				preload("res://audio/rail_english/steady.wav")
		),
	],
	32: [
		Story.Beat.new(
				"address",
				3.2,
				&"radio",
				&"child",
				&"radio",
				"I didn't know where to send it.",
				preload("res://audio/rail_english/address.wav")
		),
		Story.Beat.new(
				"below",
				3.8,
				&"radio",
				&"seven",
				&"distant",
				"I do. The Registry. Right under our feet.",
				preload("res://audio/rail_english/below.wav")
		),
	],
	33: [
		Story.Beat.new(
				"river",
				4.4,
				&"radio",
				&"driver",
				&"flood",
				"That lift hasn't moved since the river came in.",
				preload("res://audio/rail_english/river.wav")
		),
		Story.Beat.new(
				"weight",
				3.7,
				&"radio",
				&"seven",
				&"gate",
				"Guess it was waiting for the mail.",
				preload("res://audio/rail_english/weight.wav")
		),
	],
	40: [
		Story.Beat.new(
				"clerk",
				4.0,
				&"radio",
				&"driver",
				&"distant",
				"They used to record the replies down here.",
				preload("res://audio/rail_english/clerk.wav")
		),
		Story.Beat.new(
				"brass",
				4.6,
				&"walk",
				&"seven",
				&"reply",
				"On brass cylinders. See those grooves in the floor?",
				preload("res://audio/rail_english/brass.wav")
		),
		Story.Beat.new(
				"lastday",
				4.4,
				&"radio",
				&"child",
				&"radio",
				"Mum worked there. She was on the last shift.",
				preload("res://audio/rail_english/lastday.wav")
		),
	],
	41: [
		Story.Beat.new(
				"drawer",
				4.2,
				&"radio",
				&"seven",
				&"gate",
				"Forty-seven replies. All marked undelivered.",
				preload("res://audio/rail_english/drawer.wav")
		),
		Story.Beat.new(
				"glint",
				3.8,
				&"radio",
				&"driver",
				&"",
				"There's still one cylinder. Below the grate.",
				preload("res://audio/rail_english/glint.wav")
		),
	],
	42: [
		Story.Beat.new(
				"code",
				3.7,
				&"radio",
				&"seven",
				&"",
				"Two short. One long. You know that sound?",
				preload("res://audio/rail_english/code.wav")
		),
		Story.Beat.new(
				"latch",
				4.6,
				&"radio",
				&"child",
				&"radio",
				"That's how Mum knocked. So I'd know it was her.",
				preload("res://audio/rail_english/latch.wav")
		),
		Story.Beat.new(
				"takeit",
				3.7,
				&"radio",
				&"seven",
				&"reply",
				"Get the lift ready. We're taking them up.",
				preload("res://audio/rail_english/takeit.wav")
		),
	],
	43: [
		Story.Beat.new(
				"socket",
				4.6,
				&"radio",
				&"driver",
				&"train",
				"One player left on the line. The dawn tower.",
				preload("res://audio/rail_english/socket.wav")
		),
		Story.Beat.new(
				"wake",
				4.2,
				&"radio",
				&"seven",
				&"reply",
				"Then wake the whole train. They've got mail.",
				preload("res://audio/rail_english/wake.wav")
		),
	],
	50: [
		Story.Beat.new(
				"clock",
				4.8,
				&"radio",
				&"driver",
				&"distant",
				"Count the windows, Seven. One for each seat.",
				preload("res://audio/rail_english/clock.wav")
		),
		Story.Beat.new(
				"empty",
				3.7,
				&"radio",
				&"child",
				&"radio",
				"But the last one's dark. Who sits there?",
				preload("res://audio/rail_english/empty.wav")
		),
		Story.Beat.new(
				"mine",
				4.5,
				&"radio",
				&"seven",
				&"reply",
				"I do. Keep it for me. I'll load the cylinder.",
				preload("res://audio/rail_english/mine.wav")
		),
	],
	51: [
		Story.Beat.new(
				"waking",
				4.4,
				&"radio",
				&"driver",
				&"gate",
				"The clock's turning! Guards at the east tower!",
				preload("res://audio/rail_english/waking.wav")
		),
		Story.Beat.new(
				"hear",
				3.5,
				&"radio",
				&"seven",
				&"reply",
				"Open every window. Let them hear.",
				preload("res://audio/rail_english/hear.wav")
		),
	],
	52: [
		Story.Beat.new(
				"paint",
				4.2,
				&"radio",
				&"child",
				&"knock",
				"She said she'd paint the roof blue in spring.",
				preload("res://audio/rail_english/paint.wav")
		),
		Story.Beat.new(
				"promiseback",
				4.4,
				&"radio",
				&"seven",
				&"reply",
				"I've got a day off in spring. I'll bring a ladder.",
				preload("res://audio/rail_english/promiseback.wav")
		),
		Story.Beat.new(
				"boarding",
				3.5,
				&"radio",
				&"driver",
				&"train",
				"Seven! Bridge coming down. Get aboard!",
				preload("res://audio/rail_english/boarding.wav")
		),
	],
	53: [
		Story.Beat.new(
				"lastcall",
				4.6,
				&"radio",
				&"driver",
				&"fare",
				"Forty-seven delivered. One window still dark.",
				preload("res://audio/rail_english/lastcall.wav")
		),
		Story.Beat.new(
				"answerme",
				4.1,
				&"radio",
				&"child",
				&"",
				"Seven? This one's for you. Knock back.",
				preload("res://audio/rail_english/answerme.wav")
		),
		Story.Beat.new(
				"fortyeight",
				4.3,
				&"radio",
				&"seven",
				&"reply",
				"Passenger forty-eight. Present.",
				preload("res://audio/rail_english/fortyeight.wav")
		),
		Story.Beat.new(
				"spring",
				5.4,
				&"radio",
				&"child",
				&"train",
				"Look. The sun's coming in through your window.",
				preload("res://audio/rail_english/spring.wav")
		),
	],
}
