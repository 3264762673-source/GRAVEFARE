extends SceneTree
## After an overclock jump, the normal Exit Area3D must still accept the live player body.


func _init() -> void:
	if not OS.is_debug_build():
		return
	call_deferred("_run")


func _key(event: InputEventKey, key: Key, pressed: bool) -> void:
	event.physical_keycode = key
	event.keycode = key
	event.pressed = pressed


func _run() -> void:
	change_scene_to_file("res://scenes/Main.tscn")
	await process_frame
	await process_frame
	await process_frame
	var game := current_scene.get_node("GameRoot")
	paused = false
	game.get_node("MenuLayer/Menus").call("hide_all")
	game.call("_set_gameplay_blocked", false)
	game.call("_set_gameplay_hud_visible", true)
	game.call("start_level", load("res://game/levels/C1M1.tscn") as PackedScene, false)
	await create_timer(0.2).timeout
	var current_level: Node3D = game.get("level")
	assert(current_level != null, "current_level")
	var player := get_first_node_in_group("player")
	assert(player != null, "player")
	player.set("pitch", -PI * 0.5)
	player.get_node("Head").rotation.x = -PI * 0.5
	player.set("overclock", player.get("balance").get("overclock_max"))
	var space_press := InputEventKey.new()
	_key(space_press, KEY_SPACE, true)
	var space_release := InputEventKey.new()
	_key(space_release, KEY_SPACE, false)
	Input.parse_input_event(space_press)
	await create_timer(0.04).timeout
	Input.parse_input_event(space_release)
	var jump_w := InputEventKey.new()
	_key(jump_w, KEY_W, true)
	Input.parse_input_event(jump_w)
	var overclock_press := InputEventKey.new()
	_key(overclock_press, KEY_X, true)
	Input.parse_input_event(overclock_press)
	await create_timer(0.24).timeout
	assert(player.overclock_on, "X activates overclock")
	assert(player.velocity.y > 0.0, "overclock jump rises")
	var jump_release := InputEventKey.new()
	_key(jump_release, KEY_W, false)
	Input.parse_input_event(jump_release)
	var overclock_release := InputEventKey.new()
	_key(overclock_release, KEY_X, false)
	Input.parse_input_event(overclock_release)

	var exits := get_nodes_in_group("exit")
	assert(exits.size() == 1, "one exit")
	var exit: Node3D = exits[0]
	# Generated/Actors is the real parent. Rotating the fixture to the wrong side must still
	# recover the map's open approach through the GameLevel ancestor.
	var expected_basis := exit.global_basis
	exit.rotate_y(PI)
	exit.call("_face_open_side")
	assert(exit.global_basis.is_equal_approx(expected_basis), "exit orientation uses owning GameLevel")
	# Approach from the open (-Z) side using ordinary forward input, never teleporting through
	# the doorway. This catches a visual door whose collision remains closed.
	player.set("pitch", 0.0)
	player.get_node("Head").rotation.x = 0.0
	var approach_position := exit.global_position + exit.global_basis * Vector3(0, 0.05, -4.0)
	var approach_direction := (exit.global_position - approach_position).normalized()
	player.global_transform = Transform3D(Basis.IDENTITY, approach_position)
	player.rotation.y = atan2(-approach_direction.x, -approach_direction.z)
	player.set("velocity", Vector3.ZERO)
	# Exercise the overlap fallback independently of the signal path; the full campaign check
	# covers the normal body_entered connection.
	var trigger: Area3D = exit.get_node("Model/ExitTrigger")
	trigger.body_entered.disconnect(Callable(exit, "_on_body_entered"))
	var forward := InputEventKey.new()
	_key(forward, KEY_W, true)
	Input.parse_input_event(forward)
	await create_timer(2.2).timeout
	var forward_up := InputEventKey.new()
	_key(forward_up, KEY_W, false)
	Input.parse_input_event(forward_up)
	print("EXIT_APPROACH paused=%s pos=%s door=%s left=%s right=%s" % [paused,
		player.global_position, exit.get("door_openness"),
		exit.get_node("Model/Model/DoorL").global_position,
		exit.get_node("Model/Model/DoorR").global_position])
	assert(paused, "ordinary forward input enters the open exit")
	# Keep a direct overlap check as a diagnostic control if the approach above fails.
	player.global_transform = Transform3D(Basis.IDENTITY, exit.global_position)
	await physics_frame
	await physics_frame
	await physics_frame
	assert(paused, "live player body triggers exit pause")
	assert(exit.get_node("Model/ExitTrigger").get_overlapping_bodies().has(player),
			"exit area contains live player")
	assert(player.get("invulnerable") == true, "exit grants invulnerability")
	var result_path := OS.get_environment("CHECK_OUT").path_join("result.json")
	var result_file := FileAccess.open(result_path, FileAccess.WRITE)
	result_file.store_string(JSON.stringify({"ok": true, "data": {"passes": 10, "checks": 10, "failures": 0}}))
	result_file.close()
	print("M4_EXIT_ENTRY_RESULT checks=10 failures=0")
	current_scene.queue_free()
	await process_frame
	call_deferred("_finish")


func _finish() -> void:
	quit()
