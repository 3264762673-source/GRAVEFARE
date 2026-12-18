extends "res://tests/induction/field_touch.gd"
## Exercise the real HUD and compare the bearing with eight compass points.

const Bearing = preload("res://game/induction/field_bearing.gd")


func _run() -> void:
	u = Util.new(self)
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/dusk/bearing")
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	await u.enter_main(false)
	game = u.game_root()
	menus = game.menus
	if DisplayServer.get_name() == "headless":
		game.open_main_menu()
	else:
		while game.boot_loading():
			await process_frame
	pad = game.touch
	pad.force_visible = true
	game.start_induction()
	level = game.level
	mission = level.get_node("Mission")
	player = game.player
	var hud: Control = game.hud
	film = level.get_node("Orders")
	await u.frames(24)
	film.skip()
	await u.frames(6)
	u.check(player.alive and hud.visible and pad.visible, "live player and touch HUD")
	var bus: Node = root.get_node("CombatEvents")
	for yaw: float in [0.0, 1.2, -2.9]:
		var frame := Basis(Vector3.UP, yaw)
		for i: int in 8:
			var expected: float = i * PI / 4.0
			var contact := Vector3(cos(expected), 0.0, sin(expected))
			var back: Vector3 = frame * Vector3(0.0, 0.8, 0.6)
			var relative: float = Bearing.bearing(back, frame * contact)
			u.check(
					absf(angle_difference(expected, relative)) < 0.001,
					"bearing %d yaw %.1f" % [i, yaw]
			)
	for screen: Vector2i in [Vector2i(640, 360), Vector2i(844, 390), Vector2i(1024, 768)]:
		pad.safe_insets_override = Vector4(68, 0, 68, 24) if screen.x == 640 else Vector4.ZERO
		root.size = screen
		pad.refresh_layout()
		await u.frames(5)
		var view: Vector2 = hud.get_viewport_rect().size
		var buttons: Array[Rect2] = []
		for action: StringName in pad.SLOTS:
			buttons.append(pad.button(action).get_global_rect())
		var clear: bool = true
		for i: int in 360:
			var angle: float = deg_to_rad(i - 180)
			var reach: float = Bearing.radius_for(view, angle, hud._bearing_clearance)
			for offset: float in [-0.51, -0.31, 0.0, 0.31, 0.51]:
				var point: Vector2 = (
						view * 0.5
						+ Vector2.from_angle(angle + offset) * (reach + 28.0)
				)
				for bounds: Rect2 in buttons:
					if bounds.has_point(point) or reach < 76.0:
						clear = false
		u.check(clear, "touch cluster clear %s %s" % [view, hud._bearing_clearance])
		var basis: Basis = player.camera.global_basis
		bus.player_damaged.emit(4.0, basis.x, &"test")
		bus.player_damaged.emit(5.0, basis.x, &"test")
		u.check(
				hud._arcs.size() == 1 and hud._arcs[0].plated,
				"repeat contact merges while armored"
		)
		bus.player_damaged.emit(3.0, -basis.z, &"test")
		bus.player_damaged.emit(1.0, basis.z, &"test")
		u.check(not hud.get_node("%BehindCue").showing(), "no fixed arrow behind a live bearing")
		await u.frames(3)
		await u.screenshot("armor_%d" % screen.x)
		bus.player_damaged.emit(4.0, -basis.x, &"test")
		u.check(hud._arcs.size() == 3 and hud._arcs[0].dir.dot(basis.x) < 0.1, "oldest replaced")
		hud.hide()
		hud.show()
		u.check(hud._arcs.is_empty(), "no stale markers across a cut")
	bus.player_damaged.emit(1.0, Vector3.ZERO, &"test")
	u.check(hud._arcs.is_empty(), "no invented direction")
	player.armor = 0.0
	player.take_damage(2.0, player.global_position - player.camera.global_basis.z, &"test")
	u.check(hud._arcs.size() == 1 and not hud._arcs[0].plated, "exposed state")
	await u.frames(4)
	await u.screenshot("exposed")
	await create_timer(1.1, true, false, false).timeout
	u.check(hud._arcs.is_empty(), "contacts decay")
	bus.player_damaged.emit(2.0, Vector3.RIGHT, &"test")
	await _enter(false)
	await u.frames(3)
	u.check(not hud.field_mode and hud._arcs.is_empty(), "cleared on campaign load")
	bus.player_damaged.emit(2.0, Vector3.RIGHT, &"test")
	u.check(hud._arcs.size() == 1 and not hud._arcs[0].has("plated"), "campaign arc unaltered")
	bus.player_damaged.emit(2.0, root.get_camera_3d().global_basis.z, &"test")
	u.check(hud.get_node("%BehindCue").showing(), "campaign rear label restored")
	u.finish("FIELD_BEARING_RESULT")
