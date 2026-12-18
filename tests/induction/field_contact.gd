extends "res://tests/induction/field_visual.gd"
## Isolate the transmitted light on the actual stone, grate and metal ramp.
## Re-render the same pose with only the projection hidden.

var _results: Array[Dictionary] = []


func _run() -> void:
	u = Util.new(self)
	if DisplayServer.get_name() == "headless" or u.out_dir.is_empty():
		u.check(false, "requires render and output directory")
		u.finish("FIELD_CONTACT_RESULT")
		return
	await u.enter_main(false)
	game = u.game_root()
	while game.boot_loading():
		await process_frame
	game.settings.can_save = false
	for chapter: int in [1, 2]:
		await game.start_induction(chapter)
		level = game.level
		mission = level.get_node("Mission")
		var orders: Node = level.get_node("Orders")
		# Opening preparation depends on staged geometry and the renderer.
		# The skip guard can still be active after a fixed physics wait.
		var entered: bool = false
		for frame in 480:
			await process_frame
			if orders.active and not orders.preparing:
				orders.skip()
				if not orders.active:
					entered = true
					break
		u.check(entered and not paused, "chapter %d ready for floor samples" % chapter)
		if not entered or paused:
			break
		await u.frames(6)
		game._set_gameplay_hud_visible(false)
		game._set_gameplay_blocked(true)
		rig = (load("res://tests/induction/field_visual.tscn") as PackedScene).instantiate()
		level.add_child(rig)
		lens = rig.get_node("Camera")
		lens.make_current()
		paused = true
		for i: int in 4:
			await _subject(i, chapter)
		paused = false
		game.open_main_menu()
		await u.frames(5)
	u.data["shadows"] = _results
	u.finish("FIELD_CONTACT_RESULT")


func _subject(i: int, chapter: int) -> void:
	var pos: Vector3 = Vector3(30, 0, 35) if chapter == 1 else Vector3(20, 2, 45)
	var marker: Vector3 = pos + Vector3(0, HEIGHTS[i] * 0.26, 0)
	lens.look_at_from_position(pos + Vector3(-1.7, 2.61, HEIGHTS[i] * 1.55), marker, Vector3.UP)
	var actor: Node3D = mission._spawn_enemy(pos, KINDS[i], &"inspection", false)
	actor.look_at(Vector3(lens.global_position.x, pos.y, lens.global_position.z))
	var clip: AnimationPlayer = actor.get_node("Model/AnimationPlayer")
	var shadow: MeshInstance3D = actor.get_node("Contact") as MeshInstance3D
	var tag: String = "%d_%s" % [chapter, KINDS[i]]
	u.check(shadow.is_in_group(&"no_hit_flash"), tag + " not hit material")
	u.check(shadow._mat.resource_local_to_scene, tag + " own pose buffer")
	var last: Vector4
	for cursor: float in [0.08, 0.48]:
		clip.play(&"idle")
		clip.seek(clip.get_animation(&"idle").length*cursor, true)
		clip.pause()
		await u.frames(3)
		u.check(shadow._left >= 0 and shadow._right >= 0 and shadow._spine >= 0, tag + " valid anchor")
		u.check(shadow._last.is_finite() and shadow._last.length_squared() > 0.002, tag + " sampled")
		u.check(shadow._last_torso.length_squared() > 0.035, tag + " torso")
		last = shadow._last
	var lifts: Vector2 = shadow._last_lift
	await process_frame
	RenderingServer.force_draw(false)
	var image_on: Image = root.get_texture().get_image()
	image_on.save_png(u.out_dir.path_join(tag + "_on.png"))
	var draws: int = _calls()
	shadow.hide()
	RenderingServer.force_draw(false)
	var image_off: Image = root.get_texture().get_image()
	image_off.save_png(u.out_dir.path_join(tag + "_off.png"))
	var saved: int = draws - _calls()
	var sum: int
	var beyond: int
	var loc: Vector2 = lens.unproject_position(pos)
	var radius: float = lens.unproject_position(pos + lens.global_basis.x).distance_to(loc)
	var view: Vector2 = lens.get_viewport().get_visible_rect().size
	for y: int in range(0, image_on.get_height(), 2):
		for x: int in range(0, image_on.get_width(), 2):
			var probe: Vector2 = Vector2(x, y) * view / Vector2(image_on.get_size())
			var d: float = probe.distance_to(loc)/radius
			if d > 2.2:
				continue
			var delta: float = image_off.get_pixel(x,y).g - image_on.get_pixel(x,y).g
			if delta > 0.032:
				if d < 1.3:
					sum += 1
				else:
					beyond += 1
	u.check(sum > 14, tag + " darkens at support")
	u.check(beyond < sum, tag + " change local to feet")
	u.check(saved <= 2, tag + " single proxy draw, allowing transient effects")
	_results.append({"subject":tag, "darker":sum,"outer":beyond,"gain":saved, "feet":str(last),"height":str(lifts)})
	actor.queue_free()
	await u.frames(2)


func _calls() -> int:
	return root.get_render_info(
		Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME
	)
