extends "res://docs/execution/CG-AFTER/lowbank/lowbank.gd"
## Read-only witness angles sampled from the exact film clock and setup.
## These observations never enter the edit or the playable project.

const FRONTS := [0, 8, 26, 46, 72, 113, 114, 196, 278, 279, 292, 324, 349, 407]


func _run() -> void:
	seed(122507)
	take = _arg("take", "witness")
	width = 960
	dest = ProjectSettings.globalize_path("res://tmp/checks/CG-AFTER-ACT/" + take)
	u.check(take.is_valid_identifier() and not DirAccess.dir_exists_absolute(dest), "Fresh folder")
	u.check(DisplayServer.get_name() != "headless", "Hardware rendering")
	if not u.failures.is_empty():
		u.finish("CG_AFTER_WITNESS_RESULT")
		return
	DirAccess.make_dir_recursive_absolute(dest)
	_build()
	await process_frame
	for view: String in ["front", "side", "toll", "plan", "plain"]:
		var frames: Array = FRONTS
		if view == "toll":
			frames = [6, 7, 8, 9, 10, 27]
		if view == "plan":
			frames = [8, 114, 278, 324]
		if view == "plain":
			depot.glow_enabled = false
			depot.tonemap_mode = Environment.TONE_MAPPER_LINEAR
			frames = [8, 113, 114, 278, 279, 292, 324, 349, 407]
		for n: int in frames:
			_sample(n, "picture" if view == "plain" else view)
			if view in ["front", "side"]:
				var at := actor.origin + Vector3.UP * 1.08
				var line := Vector3.RIGHT if view == "side" else Vector3.FORWARD
				lens.look_at_from_position(at + line * 2.46, at, Vector3.UP)
				lens.set_orthogonal(2.52, 0.024, 90.0)
			elif view == "plan":
				var aim := actor.origin + Vector3(1.35, 0, 0)
				lens.look_at_from_position(aim + Vector3.UP * 4.4, aim, Vector3.BACK)
				lens.set_orthogonal(5.75, 0.024, 90.0)
			else:
				lens.projection = Camera3D.PROJECTION_PERSPECTIVE
			gate.render_target_update_mode = SubViewport.UPDATE_ONCE
			await RenderingServer.frame_post_draw
			var capture := gate.get_texture().get_image()
			capture.convert(Image.FORMAT_RGB8)
			var name := "%s%03d.png" % [view, n]
			u.check(capture.save_png(dest.path_join(name)) == OK, name)
	gate.queue_free()
	actor = null
	field = null
	tail = null
	tint = null
	spill = null
	depot = null
	for i: int in 5:
		await process_frame
	u.finish("CG_AFTER_WITNESS_RESULT")
