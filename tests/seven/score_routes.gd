extends SceneTree
## Check mounted music voices, including the paused menu's background level.
## Pass android_loading_test and android_audio_test together for the mobile
## path. The audio flag alone exercises a desktop loader with a mobile mixer.
const Util = preload("res://tests/doom/check_util.gd")

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	await u.enter_main(false)
	var game: Node = u.game_root()
	var args := OS.get_cmdline_user_args()
	var mobile := (
			"android_audio_test" in args or "android_loading_test" in args
			or OS.has_feature("android") or OS.has_feature("ios")
			or OS.has_feature("web_android") or OS.has_feature("web_ios")
			or (OS.has_feature("web") and "--field-touch" in args)
	)
	var web := "web_audio_test" in OS.get_cmdline_user_args() or OS.has_feature("web")
	if mobile or web:
		for frame in 1800:
			if not game._loading_audio_scene and (not game._booting or DisplayServer.get_name() == "headless"):
				break
			if web:
				u.check(not game.get_node("CampaignScore").playing, "quiet during Web boot")
			await process_frame
	if web:
		u.check(not game._booting and game.get_node("CampaignScore").playing, "menu starts after warm-up")
	game.settings.can_save = false
	await game.open_main_menu()
	await preload("res://tests/seven/night_ticket.gd").open(game)
	await u.frames(4)
	var base := "res://audio/greyline_music/"
	var score: AudioStreamPlayer = game.get_node("CampaignScore")
	if web:
		u.check(score.playback_type == AudioServer.PLAYBACK_TYPE_SAMPLE, "browser owns menu playback")
	u.check(_playing() == [base + "menu.ogg"], "menu alone")
	var menu_handle := score.get_stream_playback()
	score.show_menu()
	u.check(menu_handle == score.get_stream_playback(), "menu refresh preserves playback")
	menu_handle = null
	if mobile:
		_check_stall(u, score)
	for chapter in [1, 3, 2, 4, 5]:
		await game.start_induction(chapter)
		await u.frames(4)
		if web:
			u.check(score.playback_type == AudioServer.PLAYBACK_TYPE_STREAM, "restore chapter streams")
		u.check(game.level.chapter == chapter, "loaded chapter %d" % chapter)
		if chapter == 1:
			var orders := game.level.get_node("Orders") as Node
			if orders.get("preparing"):
				await orders.opening_ready
				await process_frame
			u.check(_playing() == ["res://audio/last_train/shore_score.ogg"], "opening alone %s" % str(_playing()))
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
		if mobile:
			u.check(not band[1].playing and not band[2].playing, "no redundant mobile decoders")
			u.check(band[0].stream.resource_path == base + track + "_band.ogg", "matching premix")
			band = [band[0]]
		var handles := []
		for part in band:
			handles.append(part.get_stream_playback())
			u.check(part.playing and part.stream.loop and absf(part.stream.get_length() - player.stream.get_length()) < 0.001, "same loop length")
		var foe: Node3D = game.level.get_node("Mission")._spawn_enemy(game.player.global_position + Vector3.RIGHT * 1.5, &"xeno", &"audio_probe", false)
		var camera := game.get_viewport().get_camera_3d() as Camera3D
		foe.set("state", &"alert")
		u.check(not player._threat(camera, foe), "alert alone stays calm")
		foe.set("state", &"chase")
		var near := foe.global_position
		foe.global_position = camera.global_position + Vector3.RIGHT * 19
		u.check(not player._threat(camera, foe), "outside music radius")
		foe.global_position = near
		u.check(player._threat(camera, foe), "nearby chase")

		# Time the 0.8 s fade from a threat scan. The opening can leave up
		# to 0.1 s on the scan clock, longer than the first synthetic step.
		player._scan = 0.0
		for tick in 10:
			player._physics_process(0.08)
		for i in band.size():
			u.check(band[i].volume_db == -10.0 and handles[i] == band[i].get_stream_playback() and handle == player.get_stream_playback(), "combat adds layers without restart")
		if mobile:
			_check_stall(u, player)
		foe.set("state", &"idle")
		player._damaged(1.0, Vector3.ZERO, &"probe")
		u.check(player._hold == 1.5, "hit refreshes hold")
		for tick in 15:
			player._physics_process(0.1)
		u.check(player._blend > 0.999, "full mix through 1.5 seconds")
		for tick in 9:
			player._physics_process(0.1)
		u.check(absf(player._blend - 0.5) < 0.001, "halfway through 1.8 second fade")
		for tick in 9:
			player._physics_process(0.1)
		for i in band.size():
			u.check(band[i].volume_db == -80.0 and handles[i] == band[i].get_stream_playback() and handle == player.get_stream_playback(), "calm releases only the band")
		var wall := StaticBody3D.new()
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(0.1, 3, 3)
		shape.shape = box
		wall.add_child(shape)
		game.add_child(wall)
		wall.global_position = camera.global_position.lerp(foe.aim_point(), 0.5)
		await physics_frame
		await physics_frame
		foe.set("state", &"chase")
		u.check(not player._threat(camera, foe), "wall blocks chase cue")
		wall.queue_free()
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
		await game.open_main_menu()
		await u.frames(4)
		u.check(_playing() == [base + "menu.ogg"], "no menu spill from %d" % chapter)
	var squad := preload("res://audio/squad/SquadAudioDirector.tscn").instantiate()
	u.check(not squad.has_node("Music"), "no squad music")
	squad.free()
	game.queue_free()
	await preload("res://tests/induction/film_audio.gd").release_mix(self)
	u.finish("SCORE_ROUTES_RESULT")


func _check_stall(u: RefCounted, player: AudioStreamPlayer) -> void:
	# Stall only this test's main thread while the independent mixer runs.
	var before := player.get_playback_position()
	OS.delay_msec(250)
	var advanced := player.get_playback_position() - before
	print("Audio advance during 250ms main-thread stall: ", advanced)
	u.check(advanced > 0.12, "audio advances during main-thread stall")


func _playing() -> Array[String]:
	var paths: Array[String] = []
	for node in root.find_children("*", "AudioStreamPlayer", true, false):
		if node.bus == &"Music" and node.playing and node.volume_db > -79.0:
			paths.append(node.stream.resource_path)
	return paths
