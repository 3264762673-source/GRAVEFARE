extends SceneTree
## D-26 input precision, native action portraits and real animation-state evidence.

const Util = preload("res://tests/doom/check_util.gd")
const ACTION_FACES: Array[StringName] = [&"jump", &"sprint", &"interact", &"empty", &"victory", &"land"]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	await u.enter_main(true, &"root")
	var game: Node = u.game_root()
	var player: Node3D = game.get("player")
	var hud: Control = game.get_node("HudLayer/Hud")
	var touch: Control = game.get_node("HudLayer/TouchControls")
	var menus: Node = game.get_node("MenuLayer/Menus")
	var PortraitScript: Script = load("res://game/hud/portrait_state.gd")
	game.get_node("TutorialLayer/Tutorial").call(&"stop")
	_disable_enemies(game)
	await u.frames(8)

	# Real mouse events apply immediately and never accumulate a second copy in intent.look.
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	player.call(&"set_input_owner", &"desktop")
	player.rotation.y = 0.0
	player.set("pitch", 0.0)
	_mouse(Vector2(2, 0))
	var two_px := float(player.rotation.y)
	_mouse(Vector2(2, 0))
	var four_px := float(player.rotation.y)
	u.check(absf(four_px - two_px * 2.0) < 0.00001, "two small mouse events are equivalent to one doubled delta")
	u.check((player.get("intent").get("look") as Vector2).is_zero_approx(), "immediate mouse path leaves no queued duplicate")
	player.rotation.y = 0.0
	_mouse(Vector2(4, 0))
	u.check(absf(float(player.rotation.y) - four_px) < 0.00001, "one four-pixel event matches the two-event path")
	var before_blocked := float(player.rotation.y)
	game.call(&"_set_gameplay_blocked", true)
	_mouse(Vector2(20, 10))
	u.check(is_equal_approx(float(player.rotation.y), before_blocked), "blocked gameplay ignores immediate mouse motion")
	game.call(&"_set_gameplay_blocked", false)

	# Touch response is radial: deadzone, precise small movement and unchanged full-push magnitude.
	touch.set(&"_stick_vec", Vector2(0.05, 0.0))
	u.check((touch.call(&"shaped_stick") as Vector2).is_zero_approx(), "touch stick rejects sub-deadzone jitter")
	touch.set(&"_stick_vec", Vector2(0.30, 0.0))
	var shaped: Vector2 = touch.call(&"shaped_stick")
	u.check(shaped.length() > 0.0 and shaped.length() < 0.30, "small stick movement has a finer response curve")
	u.check(absf(shaped.normalized().x - 1.0) < 0.0001, "touch response preserves direction")
	touch.set(&"_stick_vec", Vector2(0.0, 1.0))
	u.check((touch.call(&"shaped_stick") as Vector2).is_equal_approx(Vector2(0.0, 1.0)), "full stick remains full magnitude")
	touch.set(&"force_visible", true)
	touch.visible = true
	touch.set(&"_look_index", 7)
	player.get("intent").set(&"look", Vector2.ZERO)
	_touch_drag(touch, Vector2(4, 0))
	var small_look := float((player.get("intent").get("look") as Vector2).x)
	var expected_small := 4.0 * float(touch.get("look_sensitivity")) * lerpf(0.72, 1.0, 4.0 / 12.0)
	u.check(absf(small_look - expected_small) < 0.00001, "small touch drag uses the calibrated micro gain")
	player.get("intent").set(&"look", Vector2.ZERO)
	_touch_drag(touch, Vector2(16, 0))
	var large_look := float((player.get("intent").get("look") as Vector2).x)
	u.check(absf(large_look - 16.0 * float(touch.get("look_sensitivity"))) < 0.00001, "large touch drag keeps the original sensitivity")
	touch.set(&"_look_index", -1)
	touch.set(&"force_visible", false)
	touch.visible = false
	player.get("intent").set(&"look", Vector2.ZERO)

	# Pure state rules: new action priorities and real expiration.
	var rules: RefCounted = PortraitScript.new()
	rules.call(&"on_victory")
	u.check(rules.call(&"expression", true, false) == &"victory", "victory expression is native to the state machine")
	rules.call(&"on_execute")
	u.check(rules.call(&"expression", true, false) == &"execute", "execute still outranks victory")
	rules.set(&"execute_left", 0.0)
	rules.set(&"victory_left", 0.0)
	rules.call(&"on_empty")
	u.check(rules.call(&"expression", true, false) == &"empty", "empty magazine selects the empty face")
	u.check(rules.call(&"expression", true, false, false, true) == &"reload", "reload outranks the empty face")
	rules.set(&"empty_left", 0.0)
	rules.call(&"on_interact")
	u.check(rules.call(&"expression", true, false) == &"interact", "interaction selects its own face")
	rules.set(&"interact_left", 0.0)
	rules.call(&"on_jump")
	u.check(rules.call(&"expression", true, false) == &"jump", "takeoff selects jump")
	rules.call(&"on_land")
	u.check(rules.call(&"expression", true, false) == &"land", "landing outranks the earlier jump")
	rules.set(&"land_left", 0.0)
	rules.set(&"jump_left", 0.0)
	rules.set(&"sprinting", true)
	u.check(rules.call(&"expression", true, false) == &"sprint", "sustained sprint selects sprint")
	rules.call(&"update", 0.2, false, false, false, 100.0)
	u.check(rules.call(&"expression", true, false) == &"sprint", "sprint remains while locomotion is active")
	rules.set(&"sprinting", false)
	u.check(rules.call(&"expression", true, false) == &"idle", "stopping sprint restores idle")

	# Both protagonists: native RGBA files, aligned canvas and clean transparent corners.
	var shots: Array[String] = []
	for protagonist in [&"root", &"sudo"]:
		menus.call(&"choose_and_start", protagonist, "c1_m1")
		await u.frames(12)
		player = game.get("player")
		hud = game.get_node("HudLayer/Hud")
		touch = game.get_node("HudLayer/TouchControls")
		touch.visible = false
		game.get_node("TutorialLayer/Tutorial").call(&"stop")
		_disable_enemies(game)
		player.call(&"set_input_owner", &"script")
		for expr in ACTION_FACES:
			u.check(bool(hud.call(&"expression_is_native", expr)), "%s has native %s" % [protagonist, expr])
			var path := "res://assets/portraits/%s/%s.png" % [protagonist, expr]
			var texture := load(path) as Texture2D
			var image := texture.get_image()
			u.check(not image.is_empty() and image.get_width() == 1024 and image.get_height() == 1024,
					"%s %s is a 1024 RGBA canvas" % [protagonist, expr])
			if not image.is_empty():
				u.check(image.get_pixel(0, 0).a <= 0.001 and image.get_pixel(1023, 1023).a <= 0.001,
						"%s %s has transparent outer corners" % [protagonist, expr])
			hud.set("portrait_rules", PortraitScript.new())
			if expr == &"sprint":
				player.get("intent").set("move", Vector2(0, 1))
				player.get("intent").set("sprint", true)
				await u.frames(12)
			else:
				_drive_expression(hud.get("portrait_rules"), expr)
				await u.frames(4)
			u.check(hud.call(&"current_expression") == expr, "%s HUD reaches %s" % [protagonist, expr])
			shots.append(await u.screenshot("%s_%s" % [protagonist, expr]))
			player.get("intent").set("move", Vector2.ZERO)
			player.get("intent").set("sprint", false)
			hud.get_node("%Badge").call(&"reset_action_motion")
			hud.get_node("%BarBadge").call(&"reset_action_motion")
	u.data["shots"] = shots

	# Real jump, landing, interaction and sprint drive the first-person model.
	var level: Node3D = game.get("level")
	player.global_transform = level.call(&"spawn_transform")
	player.set("velocity", Vector3.ZERO)
	player.call(&"set_input_owner", &"script")
	player.get("intent").set("move", Vector2.ZERO)
	await u.frames(20)
	player.get("intent").set("jump", true)
	await u.frames(2)
	var vm: Node3D = player.get("view_model")
	u.check(float(player.velocity.y) > 0.0, "real jump input lifts the player")
	u.check(bool((vm.call(&"action_state") as Dictionary).get("jump_active", false)), "takeoff starts the first-person jump animation")
	var landed := false
	for frame in 90:
		if bool((vm.call(&"action_state") as Dictionary).get("land_active", false)):
			landed = true
			break
		await u.frames(1)
	u.check(landed, "gravity and floor contact produce the landing animation")
	var doors: Array = level.call(&"members", &"door")
	root.get_node("CombatEvents").emit_signal(&"door_opened", doors[0])
	await u.frames(2)
	u.check(bool((vm.call(&"action_state") as Dictionary).get("interact_active", false)), "real door event plays the interaction reach")
	u.check(hud.call(&"current_expression") == &"interact", "the same interaction drives the portrait")
	player.get("intent").set("move", Vector2(0, 1))
	player.get("intent").set("sprint", true)
	await u.frames(12)
	u.check(float((vm.call(&"action_state") as Dictionary).get("sprint_blend", 0.0)) > 0.1, "real sprint movement blends the sprint animation")
	player.get("intent").set("move", Vector2.ZERO)
	player.get("intent").set("sprint", false)
	await u.frames(18)
	u.check(float((vm.call(&"action_state") as Dictionary).get("sprint_blend", 1.0)) < 0.1, "sprint animation releases after movement stops")

	# Badge gestures have non-zero midpoints and return to neutral instead of sticking.
	var badge: Control = hud.get_node("%Badge")
	for action in [&"jump", &"land", &"interact", &"empty", &"victory"]:
		badge.call(&"play_action", action)
		await u.frames(7)
		u.check(badge.call(&"action_kind") == action, "badge gesture %s is active" % action)
		u.check((badge.call(&"motion_offset") as Vector2).length() > 0.01 or not (badge.call(&"action_scale") as Vector2).is_equal_approx(Vector2.ONE),
				"badge gesture %s has a visible animated midpoint" % action)
		badge.call(&"reset_action_motion")
		u.check(badge.call(&"action_kind") == &"", "badge gesture %s resets cleanly" % action)
	u.finish("M4_D26_ACTIONS_RESULT")


func _disable_enemies(game: Node) -> void:
	var level: Node3D = game.get("level")
	for enemy in level.call(&"members", &"enemy"):
		(enemy as Node3D).process_mode = Node.PROCESS_MODE_DISABLED


func _mouse(delta: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.screen_relative = delta
	event.relative = delta
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _touch_drag(touch: Control, delta: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = 7
	event.position = Vector2(900, 250)
	event.relative = delta
	event.screen_relative = delta
	touch.call(&"_input", event)


func _drive_expression(rules: Object, expr: StringName) -> void:
	match expr:
		&"sprint":
			rules.set(&"sprinting", true)
		_:
			rules.call(&"on_%s" % expr)
