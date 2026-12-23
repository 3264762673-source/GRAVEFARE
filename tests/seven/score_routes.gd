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
		var player: AudioStreamPlayer = game.level.get_node("FieldScore/CombatSong") if chapter == 1 else score
		var track: String = ["belfry", "foundry", "yard", "dispatch", "bridge"][chapter - 1]
		u.check(_playing() == [base + track + ".ogg"], "only chapter %d" % chapter)
		u.check(player.stream.loop and player.can_process(), "continuous song")
		var handle := player.get_stream_playback()
		paused = true
		await u.frames(5)
		u.check(player.get_stream_playback() == handle and player.volume_db == -10.0, "map preserves song")
		paused = false
		var band := player.get_children()
		u.check(band.size() == 3, "three combat stems")
		var handles := []
		for part in band:
			handles.append(part.get_stream_playback())
			u.check(part.playing and part.stream.loop and absf(part.stream.get_length() - player.stream.get_length()) < 0.001, "same loop length")
		var foe: Node3D = game.level.get_node("Mission")._spawn_enemy(game.player.global_position + Vector3.RIGHT * 6, &"xeno", &"audio_probe", false)
		foe.set("state", &"chase")
		for tick in 10:
			player._process(0.08)
		for i in band.size():
			u.check(band[i].volume_db == -10.0 and handles[i] == band[i].get_stream_playback() and handle == player.get_stream_playback(), "combat adds layers without restart")
		foe.set("state", &"idle")
		for tick in 76:
			player._process(0.08)
		for i in band.size():
			u.check(band[i].volume_db == -80.0 and handles[i] == band[i].get_stream_playback() and handle == player.get_stream_playback(), "calm releases only the band")
		foe.queue_free()
		if chapter != 1:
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
		if node.bus == &"Music" and node.playing and node.volume_db > -79.0:
			paths.append(node.stream.resource_path)
	return paths
