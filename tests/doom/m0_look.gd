extends SceneTree
## Rendered snapshot of the opening view (no input). Pass --resolution to test other windows.
##   engine-cli check run --project <game> --script <game>/tests/doom/m0_look.gd --label IMP-01 [--resolution 2560x1080]

const Util = preload("res://tests/doom/check_util.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	await u.enter_main(false)
	var game: Node = u.game_root()
	u.check(game != null, "single-player GameRoot is running under Main")
	if game == null:
		u.finish("M0_LOOK_RESULT")
		return
	var menus: Node = game.get_node("MenuLayer/Menus")
	await u.frames(3)
	u.check(bool(menus.call(&"main_menu_visible")), "main menu shows at launch")
	u.data["shot_menu"] = await u.screenshot("main_menu")
	menus.call(&"choose_and_start", &"root")
	await u.frames(20)
	var player: Node3D = game.get("player")
	u.data["player_position"] = str(player.global_position)
	u.data["viewport"] = str(root.get_visible_rect().size)
	u.data["fov"] = (player.get_node("Head/Camera") as Camera3D).fov
	u.data["shot"] = await u.screenshot("opening")
	# A second angle so the room itself (not only the door side) can be inspected.
	player.rotation.y += PI * 0.5
	await u.frames(3)
	u.data["shot_left"] = await u.screenshot("turned_left")
	player.rotation.y -= PI * 0.5
	# Bring the nearest Scroller into view 4 m ahead to check the enemy model and head marker.
	var level: Node = game.get("level")
	var enemies: Array = level.call(&"members", &"enemy")
	if not enemies.is_empty():
		var e: Node3D = enemies[0]
		var forward := -player.global_basis.z
		forward.y = 0.0
		e.global_position = player.global_position + forward.normalized() * 4.0
		e.rotation.y = atan2(forward.x, forward.z)
		await u.frames(8)
		u.data["shot_enemy"] = await u.screenshot("enemy_4m")
	# Death results screen (fixture: lethal damage applied directly).
	player.call(&"take_damage", 999.0, player.global_position + Vector3(1, 0, 0), &"scroller")
	var waited := 0
	while not bool(menus.call(&"death_visible")) and waited < 200:
		await process_frame
		waited += 1
	await u.frames(3)
	u.data["shot_death"] = await u.screenshot("death_results")
	u.finish("M0_LOOK_RESULT")
