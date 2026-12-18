extends "res://tests/d54/m1_check.gd"
## Test a contact crossing the near plane between simulation and a queued draw.


func _run() -> void:
	u = Util.new(self)
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/oath/impact")
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	if DisplayServer.get_name() == "headless":
		u.check(false, "requires real draw calls")
		u.finish("FIELD_IMPACT_RESULT")
		return
	await u.enter_main(false)
	game = u.game_root()
	while game.boot_loading():
		await process_frame
	var previous: StringName = game.graphics.setting
	game.graphics.apply(&"high")
	game.start_induction()
	level = game.level
	player = game.player
	var marks: Node2D = level.get_node("FieldHit")
	var film: Node = level.get_node("Orders")
	var lens: Camera3D = player.camera
	var hit: RefCounted = load("res://game/core/hit_info.gd").new()
	hit.is_melee = true
	hit.killed = true
	hit.tier = 2
	hit.attacker = player
	hit.position = lens.to_global(Vector3(0, 0, -2.0))
	# Cold cue preparation can take longer than the authored skip guard.
	# Exercise the real opening as well as the first fully playable frame.
	for wait: int in 480:
		if film.active and not film.preparing and not lens.current:
			break
		await process_frame
	u.check(film.active and not lens.current, "orders own the opening camera")
	marks.call(&"_on_hit", hit)
	u.check(not marks.visible, "no impact fan during an opening shot")
	for wait: int in 480:
		if not film.active and lens.current and not player.locked:
			break
		film.skip()
		await process_frame
	u.check(not film.active and lens.current and not player.locked, "playable camera")
	var center: Vector2 = get_root().get_visible_rect().get_center()
	hit.position = lens.to_global(Vector3(0, 0, -2.0))
	var on_screen: Vector2 = marks.call(&"_project_contact", hit.position)
	u.check(on_screen.distance_to(center) < 2.0, "centre projects consistently")
	for offset: Vector3 in [Vector3.ZERO, Vector3(0, 0, 1), Vector3(0, 0, -0.0001),
			Vector3(0.1, 0, -0.00001), Vector3(0, -1e6, -1), Vector3(100, 0, -1), Vector3(-100, 0, -1)]:
		var off_screen: Vector2 = marks.call(&"_project_contact", lens.to_global(offset))
		u.check(not off_screen.is_finite(), "reject clipped impact %s" % offset)
	marks.call(&"_on_hit", hit)
	await u.screenshot("initial")
	u.check(marks.visible and marks._strength == 3, "first high-tier flash")
	for offset: Vector3 in [Vector3(0, 0, 0.1), Vector3(1.5, 0, -0.01), Vector3(0, 0, -2)]:
		marks._contact = lens.to_global(offset)
		marks._age = 0.0
		marks.show()
		marks.queue_redraw()
		await RenderingServer.frame_post_draw
	marks._age = marks.duration * 1.81818
	marks.queue_redraw()
	await u.frames(6)
	u.check(not marks.visible, "expired drawing is discarded")
	game.graphics.apply(&"low")
	marks.call(&"_on_hit", hit)
	await u.frames(3)
	u.check(not marks.visible, "low preset omits the extra contact fan")
	game.graphics.apply(previous)
	game.open_main_menu()
	await u.frames(3)
	u.finish("FIELD_IMPACT_RESULT")
