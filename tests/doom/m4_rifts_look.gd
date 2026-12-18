extends SceneTree
## Rendered chapter rifts in the real player camera at first-wave gameplay.

const Util = preload("res://tests/doom/check_util.gd")

var u: Object


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	await u.enter_main(true, &"root")
	var game: Node = u.game_root()
	game.get_node("TutorialLayer/Tutorial").call(&"stop")
	for chapter in range(1, 5):
		if chapter > 1:
			var path := "res://game/levels/C%dM1.tscn" % chapter
			game.call(&"start_level", load(path) as PackedScene, false)
			await u.frames(5)
		root.size = Vector2i(1280, 720)
		var player: Node3D = game.get("player")
		player.call(&"set_input_owner", &"script")
		player.set("invulnerable", true)
		var level: Node3D = game.get("level")
		for enemy in level.call(&"members", &"enemy"):
			(enemy as Node).process_mode = Node.PROCESS_MODE_DISABLED
		var arena: Node3D = level.get_node("ChallengeArena")
		arena.call(&"enter", player)
		await u.frames(72)
		u.check(
				arena.get("live_enemies").size() > 0,
				"chapter %d has a visible first wave" % chapter
		)
		var decor: Node = arena.get_node("Decor")
		u.check(
				decor.get_child(chapter - 1).visible,
				"chapter %d uses its own arena dressing" % chapter
		)
		var camera := player.get("camera") as Camera3D
		u.check(
				camera.is_position_in_frustum(arena.get_node("WaveBanner").global_position),
				"chapter %d wave banner is readable from arrival" % chapter
		)
		if chapter == 4:
			root.size = Vector2i(844, 390)
			var touch: Control = game.get_node("HudLayer/TouchControls")
			touch.set(&"force_visible", true)
			touch.visible = true
			game.get_node("HudLayer/Hud").call(&"apply_touch_mode", true, true)
			await u.frames(5)
		u.data["chapter_%d" % chapter] = await u.screenshot("rift_c%d" % chapter)
	u.finish("M4_RIFTS_LOOK_RESULT")
