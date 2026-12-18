extends SceneTree
## AUD-02 demo scene smoke check: opens audio/music/MusicDemo.tscn, presses 2 (chapter 2),
## A (enemy chase) through real key events, and screenshots the HUD. Dummy audio driver.
##   engine-cli check run --project <game> --script <game>/tests/audio/aud02_demo_shot.gd --label AUD-02
## Prints AUD02_DEMO_RESULT checks=N failures=M.

var _checks: int = 0
var _failures: PackedStringArray = []


func _initialize() -> void:
	_run.call_deferred()


func _expect(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(what)


func _key(code: Key) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.physical_keycode = code
	ev.pressed = true
	Input.parse_input_event(ev)
	var up := ev.duplicate() as InputEventKey
	up.pressed = false
	Input.parse_input_event(up)


func _run() -> void:
	change_scene_to_file("res://audio/music/MusicDemo.tscn")
	while current_scene == null:
		await process_frame
	await process_frame
	var player: MusicPlayer = current_scene.get_node("MusicPlayer") as MusicPlayer
	player.set_active_for_tests()
	_expect(player.current_layer() == &"explore", "demo starts in explore (%s)" % player.current_layer())
	_key(KEY_2)
	for i in 4:
		await process_frame
	_expect(player.current_chapter() == 2, "key 2 -> chapter 2")
	_key(KEY_A)
	var t0: int = Time.get_ticks_msec()
	while player.current_layer() != &"combat" and Time.get_ticks_msec() - t0 < 4000:
		await process_frame
	_expect(player.current_layer() == &"combat", "key A -> combat")
	for i in 30:
		await process_frame
	var label: Label = current_scene.get_node("UI/Panel/Label") as Label
	_expect(label.text.contains("章节 2"), "HUD shows chapter 2")
	var out_dir: String = OS.get_environment("CHECK_OUT")
	var shot: String = out_dir.path_join("music_demo.png") if not out_dir.is_empty() else "user://music_demo.png"
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(shot)
	player.stop_music()
	await process_frame
	print("AUD02_DEMO_RESULT checks=%d failures=%d" % [_checks, _failures.size()])
	for f in _failures:
		print("  FAIL: ", f)
	if not out_dir.is_empty():
		var file := FileAccess.open(out_dir.path_join("result.json"), FileAccess.WRITE)
		file.store_string(JSON.stringify({"ok": _failures.is_empty(), "data": {"failures": _failures, "screenshot": shot}}))
		file.close()
	quit(0 if _failures.is_empty() else 1)
