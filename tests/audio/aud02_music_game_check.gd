extends SceneTree
## AUD-02 in-game music check: launches the real main scene (menu shown at launch), then
## starts C1M1 through the menu and follows the music through real game signals:
## main menu -> menu theme; level start -> chapter explore; an enemy chasing -> combat;
## player death -> death stinger. The MusicPlayer is the instance under
## GameRoot/AudioDirector/MusicSlot. Dummy audio driver: routing and state only.
##   engine-cli check run --project <game> --script <game>/tests/audio/aud02_music_game_check.gd --label AUD-02
## Prints AUD02_MUSIC_GAME_RESULT checks=N failures=M.

const Util = preload("res://tests/doom/check_util.gd")


func _initialize() -> void:
	_run.call_deferred()


func _music(u: Object) -> Node:
	var game: Node = u.call(&"game_root")
	return game.get_node_or_null(^"AudioDirector/MusicSlot/MusicPlayer") if game != null else null


func _run() -> void:
	var u := Util.new(self)
	await u.enter_main(false)
	var game: Node = u.game_root()
	u.check(game != null, "GameRoot loaded")
	var music: Node = _music(u)
	u.check(music != null and music is MusicPlayer, "MusicPlayer under GameRoot/AudioDirector/MusicSlot")
	if music == null:
		u.finish("AUD02_MUSIC_GAME_RESULT")
		return
	# The player is inert under the Dummy driver (no playback objects); force it active
	# so playback state can be observed, then reopen the menu so the theme starts.
	music.call(&"set_active_for_tests")
	var menus: Node = game.get_node("MenuLayer/Menus")
	game.call(&"open_main_menu")
	await u.frames(3)
	var menu_open: bool = bool(menus.call(&"main_menu_visible"))
	u.data["menu_shown_at_launch"] = menu_open
	await u.frames(5)
	u.check(music.get(&"_menus") != null, "MusicPlayer found the menus node (menus_path)")
	u.check(menu_open, "main menu open")
	u.check(music.call(&"current_layer") == &"menu", "menu theme while the main menu is open (layer %s)" % music.call(&"current_layer"))
	u.check(bool(music.call(&"is_playing_voice", &"menu")), "menu voice playing")
	# Start C1M1 through the menu.
	menus.call(&"choose_and_start", &"root")
	await u.frames(6)
	u.check(music.call(&"current_chapter") == 1, "chapter 1 after starting C1M1")
	u.check(music.call(&"current_layer") == &"explore", "explore layer in C1M1 (layer %s)" % music.call(&"current_layer"))
	u.check(bool(music.call(&"is_playing_voice", &"explore")), "explore voice playing in C1M1")
	# An enemy of the level reports chase through the real enemy state machine.
	var level: Node = game.get(&"level")
	var enemies: Array = level.call(&"members", &"enemy") if level != null else []
	u.check(not enemies.is_empty(), "C1M1 has enemies")
	if not enemies.is_empty():
		var enemy: Node3D = enemies[0]
		var player: Node3D = game.get(&"player")
		# Put the camera near the enemy so it is inside engage_radius, then alert it.
		player.global_position = enemy.global_position + Vector3(0, 0, 6)
		await u.frames(2)
		enemy.call(&"hear_noise", player.global_position, player)
		await u.frames(3)
		u.check(int(music.call(&"engaged_count")) >= 1, "enemy chase counted as engaged (%d)" % int(music.call(&"engaged_count")))
		var t0: int = Time.get_ticks_msec()
		while music.call(&"current_layer") != &"combat" and Time.get_ticks_msec() - t0 < 4000:
			await process_frame
		u.check(music.call(&"current_layer") == &"combat", "combat layer after an enemy engages")
	# Player death -> death stinger.
	CombatEvents_emit(&"player_died", [&"check"])
	await u.frames(2)
	u.check(music.call(&"current_layer") == &"stinger", "death stinger after player_died")
	music.call(&"stop_music")
	await u.frames(2)
	u.finish("AUD02_MUSIC_GAME_RESULT")


func CombatEvents_emit(signal_name: StringName, args: Array) -> void:
	root.get_node("CombatEvents").callv(&"emit_signal", [signal_name] + args)
