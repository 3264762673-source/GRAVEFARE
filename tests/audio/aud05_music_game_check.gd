extends SceneTree
## AUD-05 in-game music check: starts the real C1M1 through the menu, fires the real
## starting firearm, explodes a real power cabinet and starts a real execution / overclock.
## Verifies the MusicPlayer instance under AudioDirector/MusicSlot receives those events and
## ducks; Dummy audio driver, so routing/timing only.
##   engine-cli check run --project <game> --script <game>/tests/audio/aud05_music_game_check.gd --label AUD-05
## Prints AUD05_MUSIC_GAME_RESULT checks=N failures=M.

const Util = preload("res://tests/doom/check_util.gd")

var _weapon_fired: int = 0
var _explosions: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _on_weapon_fired(_weapon_id: StringName, _muzzle: Transform3D) -> void:
	_weapon_fired += 1


func _on_explosion(_position: Vector3, _radius: float) -> void:
	_explosions += 1


func _run() -> void:
	var u := Util.new(self)
	await u.enter_main(false)
	var game: Node = u.game_root()
	u.check(game != null, "GameRoot loaded")
	var music: Node = game.get_node_or_null(^"AudioDirector/MusicSlot/MusicPlayer") if game != null else null
	u.check(music != null and music is MusicPlayer, "MusicPlayer under GameRoot/AudioDirector/MusicSlot")
	if music == null:
		u.finish("AUD05_MUSIC_GAME_RESULT")
		return
	music.call(&"set_active_for_tests")
	var menus: Node = game.get_node("MenuLayer/Menus")
	game.call(&"open_main_menu")
	await u.frames(3)
	menus.call(&"choose_and_start", &"root")
	await u.frames(8)
	u.check(music.call(&"current_chapter") == 1, "chapter 1 started")
	u.check(music.call(&"current_layer") == &"explore", "explore layer in C1M1")
	var player: Node = game.get(&"player")
	var level: Node = game.get(&"level")
	u.check(player != null and level != null, "player and level exist")
	if player == null or level == null:
		u.finish("AUD05_MUSIC_GAME_RESULT")
		return
	var events: Node = _events()
	events.connect(&"weapon_fired", _on_weapon_fired)
	events.connect(&"explosion", _on_explosion)

	# Real firearm path: input intent -> WeaponSystem -> CombatEvents.weapon_fired.
	player.call(&"set_input_owner", &"script")
	var intent: RefCounted = player.get(&"intent") as RefCounted
	intent.set(&"fire_pressed", true)
	intent.set(&"fire", true)
	await u.frames(4)
	intent.set(&"fire", false)
	await _wait_frames(8)
	u.check(_weapon_fired > 0, "real weapon fired (%d)" % _weapon_fired)
	u.check(float(music.call(&"duck_depth_db")) < -1.0, "weapon_fired ducked music (%.2f)" % float(music.call(&"duck_depth_db")))
	await _wait_seconds(1.8)
	u.check(absf(float(music.call(&"duck_depth_db"))) < 0.12, "music recovered after fire")

	# Real power-cabinet explosion path.
	var boxes: Array = level.call(&"members", &"power_box")
	u.check(not boxes.is_empty(), "C1M1 has power boxes")
	if not boxes.is_empty():
		(boxes[0] as Node).call(&"explode", player)
		await _wait_frames(8)
		u.check(_explosions > 0, "real power box emitted explosion")
		u.check(float(music.call(&"duck_depth_db")) < -3.2, "explosion ducked music (%.2f)" % float(music.call(&"duck_depth_db")))
		await _wait_seconds(1.8)

	# Real execution path (the test makes the enemy executable, then uses FpsPlayer).
	var enemies: Array = level.call(&"members", &"enemy")
	u.check(not enemies.is_empty(), "C1M1 has enemies")
	if not enemies.is_empty():
		var enemy: Node3D = enemies[0]
		enemy.set(&"health", 0.01)
		player.call(&"start_execution", enemy)
		await _wait_frames(6)
		u.check(bool(music.call(&"current_layer") != &"stinger"), "execution does not play death stinger")
		u.check(float(music.call(&"duck_depth_db")) < -2.8, "execution ducked music (%.2f)" % float(music.call(&"duck_depth_db")))
		await _wait_seconds(1.8)

	# Real overclock entry.
	var balance: Resource = player.get(&"balance")
	player.set(&"overclock", balance.get(&"overclock_max"))
	var started: bool = bool(player.call(&"start_overclock"))
	u.check(started, "real overclock started")
	await _wait_frames(4)
	u.check(float(music.call(&"duck_depth_db")) < -0.8, "overclock entry ducked music")
	var t0: int = Time.get_ticks_msec()
	while music.call(&"current_layer") != &"overclock" and Time.get_ticks_msec() - t0 < 2500:
		await process_frame
	u.check(music.call(&"current_layer") == &"overclock", "overclock music layer")

	music.call(&"stop_music")
	await u.frames(2)
	u.finish("AUD05_MUSIC_GAME_RESULT")


func _events() -> Node:
	return root.get_node(^"CombatEvents")


func _wait_frames(count: int) -> void:
	for i in count:
		await process_frame


func _wait_seconds(seconds: float) -> void:
	var end: int = Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < end:
		await process_frame
