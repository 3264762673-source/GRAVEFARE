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
	u.check(_playing().is_empty(), "silent menu backdrop")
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
			u.check(_playing().is_empty(), "silent chapter %d" % chapter)
		game.open_main_menu()
		await u.frames(4)
		u.check(_playing().is_empty(), "no menu spill from %d" % chapter)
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
