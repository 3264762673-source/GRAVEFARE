extends "res://tests/induction/field_economy.gd"
## A late tap should finish the first reload before the next pack is called.


func _run() -> void:
	u = Util.new(self)
	await u.enter_main(false)
	game = u.game_root()
	if DisplayServer.get_name() == "headless":
		game.open_main_menu()
	else:
		for frame in 800:
			if not game.boot_loading():
				break
			await process_frame
	game.settings.can_save = false
	pad = game.touch
	pad.force_visible = true
	pad.easy_fire = false
	await _late_reload()
	await _ignore_or_interrupt(false)
	await _ignore_or_interrupt(true)
	game.open_main_menu()
	await u.frames(4)
	u.finish("GALLERY_GRACE_RESULT")


func _late_reload() -> void:
	await _begin_run()
	_press(&"swap")
	await u.frames(20)
	_kit.magazine[&"rail"] = 3
	await _lesson_boundary()
	var expires: float = mission._reload_start + mission.reload_practice_seconds
	for tick in 500:
		if mission._clock >= expires - 0.24:
			break
		await physics_frame
	_press(&"reload")
	await u.frames(4)
	u.check(_kit.reloading and mission._clock < expires, "late touch starts in time")
	for tick in 360:
		if not _kit.reloading:
			break
		await physics_frame
	var completed: float = mission._clock
	u.check(mission._reloaded and _kit.rounds() == 5, "actual rail reload acknowledged")
	await u.frames(4)
	u.check(mission.spawned_segments.has(&"gallery3"), "last pack called once")
	var cue: float = mission._beat_at[&"gallery3"]
	u.check(cue >= completed - 0.02 and cue <= completed + 0.04, "cue follows the magazine")
	u.data["cue_vs_finish_s"] = cue - completed
	u.data["contact_vs_finish_s"] = cue + mission.cue_lead - completed
	u.data["grace_s"] = cue - expires
