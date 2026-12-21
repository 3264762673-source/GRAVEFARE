extends "res://tests/induction/field_phone.gd"
## Test real viewport contacts, an interrupted turn and a quiet hand-off.
## Only this fixture stops encounter progression to isolate the look input.

var radar: Control
var focus: Node
var track: MultiMeshInstance3D


func _run() -> void:
	await _enter_phone()
	radar = film.get_node("HudLayer/Minimap")
	focus = film.get_node("MissionFocus")
	track = film.get_node("RouteLights")
	u.check(radar.visible and track.trails[0].size() > 1, "live route at spawn")
	u.check(radar._floor._decks.size() > 0, "baked floor cached")
	mission.set_physics_process(false)
	mission._queue.clear()
	for e in mission.enemies.get_children():
		e.queue_free()
	await u.frames(3)
	_check_space()
	await _touch_map()
	await _keyboard_turn()
	await _interruptions()
	await _automatic()
	await _retire_route()
	game.open_main_menu()
	await u.frames(4)
	u.finish("WAYFINDING_RESULT")


func _check_space() -> void:
	var rect := radar.get_global_rect()
	var safe: Vector4 = pad.safe_insets()
	var glass: Control = game.v2_hud.get_node(^"FlightInstruments/Canopy")
	u.check(glass._map_rect == rect, "visor follows map bounds")
	radar.position.x -= 4.0
	u.check(glass._map_rect == radar.get_global_rect(), "visor follows a moved map immediately")
	radar.position = rect.position
	u.check(glass._map_rect == rect, "visor follows restored bounds")
	u.check(rect.end.x < pad.size.x - safe.z and rect.position.y >= safe.y, "within safe area")
	u.check(not rect.intersects(game.v2_hud.get_node("ObjectiveZone").get_global_rect()), "clear objective")
	u.check(not rect.intersects(pad.pause_button().get_global_rect()), "clear pause")
	for action: StringName in pad.SLOTS:
		u.check(not rect.intersects(pad.button(action).get_global_rect()), "clear of " + action)


func _touch_map() -> void:
	var spot := radar.get_global_rect().get_center()
	var yaw := player.rotation.y
	var ammo: int = player.weapons.rounds()
	_tap(6, spot, true)
	_tap(6, spot, false, true)
	_tap(6, spot, true)
	_drag(6, spot + Vector2(40, 0), Vector2(40, 0))
	_tap(6, spot, false)
	_tap(6, spot, true)
	radar.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	_tap(6, spot, false)
	await u.frames(3)
	u.check(not paused and is_equal_approx(player.rotation.y, yaw), "no turn or menu on drag/cancel/focus loss")
	u.check(pad._look_index < 0 and pad._fingers.is_empty(), "map touch never becomes a weapon or look")
	_tap(0, Vector2(190, 380), true)
	_drag(0, Vector2(190, 315), Vector2(0, -65))
	_tap(6, spot, true)
	await u.frames(2)
	u.check(intent.move.length() > 0.25 and not paused, "stick works before release")
	_tap(6, spot, false)
	_tap(0, Vector2(190, 315), false)
	await u.frames(5)
	var logbook: Control = game.pause_menu._pause.root.get_node("QuestLog/Sheet")
	u.check(paused and logbook.is_visible_in_tree() and not radar.visible, "short tap opens route sheet")
	u.check(not game.v2_hud.get_node(^"FlightInstruments/Canopy")._map_rect.has_area(), "no stale map rim")
	game.resume()
	await u.frames(5)
	u.check(radar.visible and radar._finger < 0, "resume drops old touch")
	player.rotation.y = 0.0
	spot = radar.get_global_rect().get_center()
	_tap(6, spot, true)
	await u.frames(27)
	u.check(focus.guiding() and absf(player.rotation.y) > 0.004, "long press starts a turn")
	_tap(6, spot, false)
	await u.frames(75)
	u.check(not paused and not focus.guiding(), "long release never opens the chart")
	_check_aligned("touch")
	u.check(player.weapons.rounds() == ammo and not player.locked, "no shot or lock from map")


func _face_key() -> void:
	var key := InputEventKey.new()
	key.physical_keycode = KEY_V
	key.keycode = KEY_V
	key.pressed = true
	root.push_input(key, true)
	key.pressed = false
	root.push_input(key, true)


func _check_aligned(label: String) -> void:
	var expected: Vector2 = focus._angles(player, 0)
	var error := absf(angle_difference(player.rotation.y, expected.x))
	u.data[label + "_error"] = error
	u.check(error < 0.016, label + " faces approach, not camera origin")
	u.check(root.get_camera_3d() == player.camera and not player.locked, "FPS owns camera " + label)


func _keyboard_turn() -> void:
	# Leave the desktop pointer free. The test injects its own immediate
	# look delta instead of consuming unrelated host mouse movement.
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	player.set_input_owner(&"desktop")
	player.rotation.y = -1.1
	_face_key()
	await u.frames(10)
	u.check(focus.guiding(), "V starts route turn")
	player.apply_look_delta(Vector2(0.05, -0.02))
	var yaw := player.rotation.y
	await u.frames(7)
	u.check(not focus.guiding() and is_equal_approx(player.rotation.y, yaw), "desktop look cancels guidance instantly")
	_face_key()
	await u.frames(6)
	_tap(2, _free, true)
	_drag(2, _free + SWIPE, SWIPE)
	_tap(2, _free + SWIPE, false)
	await u.frames(4)
	u.check(not focus.guiding(), "thumb look cancels guidance")
	_face_key()
	await u.frames(8)
	_tap(2, _point(&"fire"), true)
	await u.frames(4)
	u.check(not focus.guiding(), "fire cancels guidance")
	_tap(2, _point(&"fire"), false)
	await u.frames(10)
	_face_key()
	await u.frames(4)
	game.pause()
	await u.frames(4)
	u.check(not focus.guiding() and not radar.visible, "pause ends focus")
	yaw = player.rotation.y
	_face_key()
	game.resume()
	await u.frames(5)
	u.check(not focus.guiding() and is_equal_approx(yaw, player.rotation.y), "no stale turn after pause")
	_face_key()
	await u.frames(86)
	_check_aligned("key")


func _interruptions() -> void:
	player.set_input_owner(&"touch")
	player.rotation.y = -0.92
	intent.aim = true
	_face_key()
	u.check(not focus.guiding(), "aim owns the camera")
	intent.aim = false
	_face_key()
	await u.frames(5)
	u.check(focus.guiding(), "focus available after aim release")
	var yaw := player.rotation.y
	var hp: float = player.health
	player.health -= 1.0
	await u.frames(3)
	u.check(not focus.guiding() and is_equal_approx(player.rotation.y, yaw), "damage cancels the pending turn")
	player.health = hp
	_face_key()
	await u.frames(5)
	yaw = player.rotation.y
	focus.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	await u.frames(4)
	u.check(not focus.guiding() and is_equal_approx(yaw, player.rotation.y), "no continued look after focus loss")
	_face_key()
	await u.frames(5)
	yaw = player.rotation.y
	film.restore(film.index)
	await u.frames(5)
	u.check(not focus.guiding() and is_equal_approx(yaw, player.rotation.y), "restore clears a live turn")


func _automatic() -> void:
	var heard: int = film.transmission.received_lines().size()
	await u.frames(48)
	player.set_input_owner(&"script")
	# Let the actual ObjectiveState switch from the approach to the winch.
	mission.gallery_entered = true
	for segment: StringName in [&"gallery", &"gallery2", &"gallery3"]:
		mission.spawned_segments[segment] = true
	await u.frames(2)
	var angle: Vector2 = focus._angles(player, 0)
	player.rotation.y = angle.x + 0.85
	player.set_input_owner(&"touch")
	await u.frames(33)
	u.check(focus.guiding() and not player.locked, "quiet winch hand-off frames the route")
	var channel: Label = film.transmission
	u.check(channel.current_key() == "field.winch" and channel.visible, "landmark call in play")
	u.check(not radar.get_global_rect().intersects(channel.get_global_rect()), "radio clears live chart")
	await u.screenshot("winch_call")
	await u.frames(40)
	_check_aligned("auto")
	mission.gallery_entered = false
	await u.frames(5)
	u.check(channel.current_key() != "field.winch", "obsolete prompt retires immediately")
	u.check(channel.received_lines().size() == heard + 1, "only heard message in journal")
	player.rotation.y = angle.x + 0.45
	var yaw := player.rotation.y
	mission.gallery_entered = true
	await u.frames(56)
	u.check(not focus.guiding() and is_equal_approx(player.rotation.y, yaw), "no repeat on re-entry")
	u.check(channel.current_key().is_empty(), "no repeated request")
	# A charge just ended on the far bank. Reduced camera motion must keep
	# the current framing while the real objective moves to the relay.
	await u.frames(70)
	game.settings.camera_strength = 0.0
	mission.spawned_segments[&"bridgehead"] = true
	mission._set_phase(&"relay")
	await u.frames(60)
	u.check(game.objective.step_id == &"d54_m1_relay", "relay became actionable")
	u.check(not focus.guiding() and is_equal_approx(yaw, player.rotation.y), "zero camera motion suppresses automatic turn")


func _retire_route() -> void:
	# Keep the old plan alive across the gap before the next route update.
	track.set_physics_process(false)
	var marker := Marker3D.new()
	level.add_child(marker)
	marker.global_position = player.global_position + Vector3.FORWARD * 3.0
	track.stops[0] = marker
	await u.frames(3)
	u.check(radar._last_pin.is_finite(), "live pin before checkpoint replacement")
	marker.queue_free()
	u.check(track.live_stop(0) == null, "queued route target is retired immediately")
	await u.frames(4)
	u.check(not is_instance_valid(marker) and not radar._last_pin.is_finite(), "freed pin leaves map")
	u.check(not focus._eligible(0), "camera ignores freed route target")
