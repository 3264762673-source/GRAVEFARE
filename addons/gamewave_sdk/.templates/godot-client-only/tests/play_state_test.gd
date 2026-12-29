extends SceneTree

var _failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	if not ok:
		_failures += 1
		push_error(label)

func _run() -> void:
	var observer: Node = root.get_node("Platform")._playtime
	var scene: Node = load("res://scenes/Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	_check(scene.cover.visible and observer._play_state == GameWave.PlayState.WAITING, "Wait before the title screen draws")
	scene.open_board.pressed.emit()
	await process_frame
	_check(scene.results.visible and observer._play_state == GameWave.PlayState.WAITING, "Viewing rankings does not start a run")
	scene.restart.pressed.emit()
	_check(scene.course.phase == "running" and not scene.results.visible and observer._play_state == GameWave.PlayState.PLAYING, "Play begins when the courier can move")
	scene.course.foot.x = scene.course.FINISH_X
	await physics_frame
	await process_frame
	_check(scene.results.visible and observer._play_state == GameWave.PlayState.WAITING, "Results end the play interval")
	scene.restart.pressed.emit()
	_check(observer._play_state == GameWave.PlayState.PLAYING, "A new run resumes play")
	scene.queue_free()
	await process_frame
	scene = load("res://scenes/Main.tscn").instantiate()
	root.add_child(scene)
	_check(observer._play_state == GameWave.PlayState.WAITING, "Reentry starts on the title screen")
	scene.queue_free()
	await process_frame
	_check(observer._play_state == GameWave.PlayState.PLAYING, "Leaving the title screen restores the default")
	print("CLIENT_PLAY_STATE_RESULT failures=%d" % _failures)
	quit(1 if _failures else 0)
