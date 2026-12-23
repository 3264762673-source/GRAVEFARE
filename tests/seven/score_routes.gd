extends SceneTree
## Check mounted music voices, including the paused menu's background level.
const Util = preload("res://tests/doom/check_util.gd")

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	await u.enter_main(false)
	var game: Node = u.game_root()
	game.settings.can_save = false
	game.open_main_menu()
	await preload("res://tests/seven/night_ticket.gd").open(game)
	await u.frames(4)
	var base := "res://audio/greyline_music/"
	var score: AudioStreamPlayer = game.get_node("CampaignScore")
	u.check(_playing() == [base + "menu.ogg"], "menu alone")
	for chapter in [1, 3, 2, 4, 5]:
		await game.start_induction(chapter)
		await u.frames(4)
		u.check(game.level.chapter == chapter, "loaded chapter %d" % chapter)
		if chapter == 1:
			u.check(_playing() == ["res://audio/last_train/shore_score.ogg"], "opening alone")
			game.level.get_node("Orders")._finish()
			await u.frames(3)
			u.check(_playing() == ["res://audio/music/belfry_235332.ogg"], "song alone")
		else:
			var track: String = ["foundry", "yard", "dispatch", "bridge"][chapter - 2]
			u.check(_playing() == [base + track + ".ogg"], "only chapter %d" % chapter)
			u.check(score.stream.loop and score.can_process(), "continuous song")
			var handle := score.get_stream_playback()
			paused = true
			await u.frames(5)
			u.check(score.get_stream_playback() == handle and score.volume_db == -10.0, "map preserves song")
			paused = false
			score.result(false)
			u.check(_playing() == [base + "death.ogg"] and not score.stream.loop, "death once")
			score.enter(chapter)
			if chapter == 5:
				game.level.get_node("Mission").roll_call_started.emit()
				handle = score.get_stream_playback()
				score.result(true)
				u.check(score.get_stream_playback() == handle and _playing() == [base + "home.ogg"], "unbroken finale")
			else:
				score.result(true)
				u.check(_playing() == [base + "clear.ogg"] and not score.stream.loop, "clear once")
		game.open_main_menu()
		await u.frames(4)
		u.check(_playing() == [base + "menu.ogg"], "no menu spill from %d" % chapter)
	var squad := preload("res://audio/squad/SquadAudioDirector.tscn").instantiate()
	u.check(not squad.has_node("Music"), "no squad music")
	squad.free()
	u.finish("SCORE_ROUTES_RESULT")


func _playing() -> Array[String]:
	var paths: Array[String] = []
	for node in root.find_children("*", "AudioStreamPlayer", true, false):
		if node.bus == &"Music" and node.playing:
			paths.append(node.stream.resource_path)
	return paths
