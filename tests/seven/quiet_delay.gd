extends "res://tests/induction/field_phone.gd"
## Belfry, --fixed-fps 60. Open the transcript during the quiet gap before
## Seven's call, then advance before its delayed voice has a chance to begin.


func _run() -> void:
	await _enter_phone()
	if u.data["chapter"] != 1:
		u.check(false, "run with chapter=1")
		u.finish("QUIET_DELAY_RESULT")
		return
	game.settings.can_save = false
	game.settings.set_volume(&"Master", 1.0)
	game.settings.set_volume(&"SFX", 1.0)
	game.settings.set_volume(&"Voice", 0.0)
	mission.set_physics_process(false)
	mission.set_process(false)
	var radio: Control = film.get_node("HudLayer/Film/Radio")
	var line: Label = film.get_node("HudLayer/Film/Caption/Line")
	var source: AudioStreamPlayer = film.get_node("Dialogue")
	var replay: AudioStreamPlayer = radio.get_node("Memory")
	var channel: int = AudioServer.get_bus_index(&"Voice")
	mission._begin(mission.Step.BELL)
	await u.frames(16)
	var spoken: String = line.text
	var clock: float = film.elapsed
	u.check(film._beat.id == "listen" and film._next_voice and not source.playing, "delayed call")
	u.check(line.is_visible_in_tree() and not spoken.is_empty(), "caption precedes the voice")
	_choose(radio.get_node("Top/Record"))
	await u.frames(4)
	var index: int = radio._history.find(film._beat) - radio._page * radio.PAGE
	if not radio.reviewing() or index < 0 or index >= radio.PAGE:
		u.check(false, "current line in the transcript")
		u.finish("QUIET_DELAY_RESULT")
		return
	var row: Button = radio._rows[index]
	u.check(row.get_node("Flow/Speech").text == spoken, "same sentence in the log")
	_choose(row)
	await u.frames(3)
	u.check(replay.playing and replay.stream == film._beat.stream, "selected the current call")
	u.check(replay.bus == &"Voice" and AudioServer.is_bus_mute(channel), "replay respects mute")
	await u.frames(40)
	u.check(film.elapsed == clock and film._next_voice and not source.playing, "hold past onset")
	_choose(radio.get_node("Review/Sheet/Titlebar/Back"))
	await u.frames(13)
	u.check(not replay.playing and film._next_voice and line.text == spoken, "same pending line")
	_choose(radio.get_node("Advance"))
	u.check(film._beat.id == "escape" and line.text != spoken, "single advance changes the caption")
	game.settings.set_volume(&"Voice", 0.2)
	var early: bool = false
	for tick: int in 24:
		await physics_frame
		early = early or source.playing
	u.check(not early and not replay.playing, "no old voice as the bus comes back")
	await u.frames(12)
	u.check(source.playing and source.stream == film._beat.stream, "only the driver speaks")
	u.check(source.bus == &"Voice" and not AudioServer.is_bus_mute(channel), "voice isolated")
	u.check(
			is_equal_approx(AudioServer.get_bus_volume_db(channel), linear_to_db(0.2)),
			"quiet gain"
	)
	_choose(film.get_node("HudLayer/Film/Skip"))
	await u.frames(4)
	u.check(not paused and not source.playing and not replay.playing, "no voice after skip")
	u.check(pad.visible and not intent.fire and not pad._pulse_enabled(), "new touch required")
	game.open_main_menu()
	await u.frames(4)
	u.finish("QUIET_DELAY_RESULT")


func _choose(button: Button) -> void:
	var at: Vector2 = button.get_global_rect().get_center()
	_tap(4, at, true)
	_tap(4, at, false)
