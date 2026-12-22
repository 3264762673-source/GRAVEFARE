extends "res://tests/d54/m1_check.gd"
## Confirm the relief is a single surface on the first-person prop. Compare
## the same frozen frame with and without it. Exercise real swaps and exit.

const RESULT := "FIELD_GILT_RESULT"


func _run() -> void:
	u = Util.new(self)
	var rendered: bool = DisplayServer.get_name() != "headless"
	var suffix: String = str(root.size.x) if rendered else "static"
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/dusk/gilt/" + suffix)
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	await u.enter_main(false)
	game = u.game_root()
	if not rendered:
		game.open_main_menu()
	else:
		for frame in 800:
			if not game.boot_loading():
				break
			await process_frame
	game.touch.force_visible = true
	game.start_induction()
	player = game.player
	intent = player.intent
	await u.frames(25)
	game.level.get_node("Orders").skip()
	player.set_input_owner(&"script")
	await u.frames(32)
	for path: NodePath in [^"ViewFill", ^"ViewRim"]:
		u.check(not player.camera.get_node(path).visible, "Field camera light disabled " + str(path))
	var model: Node3D = player.view_model.weapon_model
	var relief: MeshInstance3D = model.get_node_or_null("Wing") as MeshInstance3D
	u.check(is_instance_valid(relief), "winged relief installed on held prop")
	if not is_instance_valid(relief):
		u.finish(RESULT)
		return
	u.check(relief.is_visible_in_tree() and relief.layers == 2, "visible on hand layer")
	u.check(relief.cast_shadow == 0 and relief.mesh.get_surface_count() == 1, "single opaque surface")
	u.check(relief.material_override is ShaderMaterial, "view depth material")
	u.check(relief.transform == Transform3D.IDENTITY, "local registration")
	var vertices: PackedVector3Array = relief.mesh.get_faces()
	u.data.triangles = vertices.size() / 3.0
	u.check(not vertices.is_empty() and u.data.triangles <= 420.0, "mobile triangle budget")
	var bounds: Vector2 = root.get_visible_rect().size
	var corner: float = INF
	var crest: Vector2 = Vector2.ZERO
	var swap: Rect2 = game.touch.button(&"swap").get_global_rect()
	var clearance: float = INF
	for v: Vector3 in vertices:
		var screen: Vector2 = player.camera.unproject_position(relief.to_global(v))
		corner = minf(corner, screen.distance_to(bounds * 0.5) / bounds.y)
		if v.x < -0.039 and v.z < -0.084:
			clearance = minf(clearance, screen.distance_to(swap.get_center()) - swap.size.x * 0.5)
	var pin: Vector3 = Vector3(-0.049, 0.138, -0.170)
	crest = player.camera.unproject_position(relief.to_global(pin)) / bounds
	u.data.crest = str(crest)
	u.data.reticle_clearance = corner
	u.data.swap_clearance = clearance
	u.check(crest.x > 0.55 and crest.y > 0.51 and crest.y < 0.88, "crest in near field")
	u.check(corner > 0.085 and clearance > 0.0, "clear of reticle and swap button")
	if rendered:
		await _compare(relief)
	intent.fire_pressed = true
	intent.fire = true
	await u.frames(3)
	intent.fire = false
	await u.screenshot("pulse")
	intent.reload = true
	await u.frames(38)
	await u.screenshot("lift")
	u.check(relief.global_transform.is_equal_approx(model.global_transform), "relief follows arm")
	await u.frames(92)
	for id: StringName in [&"rail", &"chainsword", &"bolter"]:
		intent.weapon_cycle = 1
		await u.frames(36)
		u.check(player.weapons.current.id == id, "swap to " + String(id))
		var held: Node3D = player.view_model.weapon_model
		u.check(held.has_node("Wing") == (id == &"bolter"), "correct prop " + String(id))
	u.check(not is_instance_valid(relief), "released with previous model")
	game.start_campaign_mission(0)
	await u.frames(28)
	for path: NodePath in [^"ViewFill", ^"ViewRim"]:
		u.check(player.camera.get_node(path).visible, "campaign light restored " + str(path))
	u.check(not player.view_model.weapon_model.has_node("Wing"), "campaign unchanged")
	game.open_main_menu()
	await u.frames(5)
	if AudioServer.get_driver_name() == "Dummy":
		game.queue_free()
		await preload("res://tests/induction/film_audio.gd").release_mix(self)
	u.finish(RESULT)


func _compare(relief: MeshInstance3D) -> void:
	paused = true
	for shot: String in ["before", "after"]:
		relief.visible = shot == "after"
		var calls: Array[int] = []
		for frame in 11:
			await RenderingServer.frame_post_draw
			calls.append(root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME))
		calls.sort()
		u.data[shot] = calls[5]
		await u.screenshot(shot)
	paused = false
	u.check(u.data.after == u.data.before + 1, "one extra draw")
