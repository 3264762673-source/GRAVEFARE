extends SceneTree
## Drive the game's real Orders track. CHECK_OUT keeps every review image out of the shipped scene.

const Util = preload("res://tests/doom/check_util.gd")
var u: RefCounted
var film: Node
var study: Node3D
var lens: Camera3D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	await u.enter_main(false)
	var game: Node = u.game_root()
	while game.boot_loading():
		await process_frame
	var previous: StringName = game.graphics.setting
	game.graphics.apply(&"high")
	game.start_induction()
	film = game.level.get_node("Orders")
	study = film.get_node("RailDrama/Defence/KnockStudy")
	lens = film.get_node("Camera")
	for i: int in 600:
		if film.active and not film.preparing and film._skip_age >= film.skip_guard:
			break
		await process_frame
	u.check(film.active and lens.current, "opening camera")
	film.set_process(false)
	var hud: CanvasLayer = film.get_node("HudLayer")
	hud.hide()
	for i: int in [0, 35, 72, 77, 79, 99, 108, 130, 146]:
		_pose(51.1 + (i + 0.5) / 30.0)
		await process_frame
		await u.screenshot("pov_%03d" % i)
	study.review_mode(true, false)
	for shot: String in ["Side", "Front"]:
		study.get_node(shot).make_current()
		for i: int in [77, 99, 108, 136]:
			_pose(51.1 + (i + 0.5) / 30.0)
			await process_frame
			await u.screenshot("%s_%03d" % [shot, i])
	lens.make_current()
	study.review_mode(false, true)
	hud.show()
	film.skip()
	u.check(not film.active and game.player.camera.current, "skip returns control")
	u.check(not study.visible, "cleared on skip")
	film.set_process(true)
	game.graphics.apply(previous)
	game.open_main_menu()
	await u.frames(3)
	u.finish("CG_KNOCK_RESULT")


func _pose(t: float) -> void:
	film.elapsed = t
	film._sample_timeline(t, false)
	u.check(study.is_visible_in_tree(), "visible %.6f" % t)
	u.check(is_equal_approx(lens.fov, 66.0), "fixed lens %.6f" % t)
