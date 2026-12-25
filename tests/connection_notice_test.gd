extends SceneTree
## Exercise the initialized template's real on_failed handler before admission.
## Only the terminal service response is injected; the scene and HUD are unchanged.

func _initialize() -> void: _run.call_deferred()

func _run() -> void:
	var scene := load("res://scenes/Main.tscn").instantiate() as Node
	root.add_child(scene)
	current_scene = scene
	await process_frame
	await process_frame
	if scene.session == null: scene.join()
	var session: GameSession = scene.session
	if session == null:
		printerr("FAIL: template did not start a session")
		quit(1)
		return
	session._fail_from({"error": {"code": "CLIENT_RELAUNCH_REQUIRED"}}, true)
	var handled := session.has_failure_notice()
	var hud: Control = scene._hud
	var clean: bool = handled and hud._error_code.is_empty() and hud._join.disabled
	print("TEMPLATE_CONNECTION_NOTICE_RESULT failures=", 0 if clean else 1)
	session.close()
	quit(0 if clean else 1)
