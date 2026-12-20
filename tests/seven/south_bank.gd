extends SceneTree
## Deterministic framing checks against the same clock as the live prologue.
const Util = preload("res://tests/doom/check_util.gd")

func _initialize() -> void:
	_play.call_deferred()


func _play() -> void:
	var u := Util.new(self)
	await u.enter_main(false)
	var game: Node = u.game_root()
	while game.boot_loading():
		await process_frame
	game.touch.force_visible = false
	await game.start_induction(1)
	var film: Node = game.level.get_node("Orders")
	await u.frames(25)
	film.set_process(false)
	var lens: Camera3D = film.get_node("Camera")
	print("FRONT ", film._duration, " spawn ", game.player.camera.global_transform, " battle ", film._battle.global_transform)
	if "preview" in OS.get_cmdline_user_args():
		await _preview(film, u)
	for arg: String in OS.get_cmdline_user_args():
		if not arg.is_valid_float():
			continue
		film._sample_timeline(arg.to_float(), false)
		await u.frames(2)
		await u.screenshot("t" + arg)
		print("FRAME ", arg, " ", lens.global_position)
	film._sample_timeline(18.3, false)
	for ally: String in ["Finn", "Bell", "Hayes"]:
		u.check(film._battle.get_node(ally).basis.y.z > 0.92, "down " + ally)
	u.check(film._battle.visible and not film._battle.get_node("Brute").visible, "wake at the beach")
	film._sample_timeline(1.3, false)
	u.check(film._battle.get_node("Bell").basis.y.y > 0.99, "reverse seek")
	film._sample_timeline(film._duration - 0.001, false)
	u.check(lens.global_transform.is_equal_approx(game.player.camera.global_transform), "camera handoff")
	film._finish()
	game.open_main_menu()
	await u.frames(3)
	u.finish("SOUTH_BANK_RESULT")


func _preview(film: Node, u: RefCounted) -> void:
	# Stream raw frames directly to the encoder. No on-disk frame sequence.
	var dest: String = u.out_dir.path_join("take.mp4")
	var skip: Button = film.get_node("HudLayer/Film/Skip")
	skip.hide()
	var dim := root.get_texture().get_image().get_size()
	var cmd := PackedStringArray(["-hide_banner","-loglevel","error","-y","-f","rawvideo",
		"-pix_fmt","rgb24","-s","%dx%d" % [dim.x,dim.y],"-r","24","-i","pipe:0",
		"-an","-vcodec","libx264","-threads","4","-preset","veryfast","-crf","17","-pix_fmt","yuv420p",dest])
	var pipe := OS.execute_with_pipe("ffmpeg.exe",cmd)
	u.check(pipe.has("stdio"),"preview encoder")
	if pipe.has("stdio"):
		var wire: FileAccess = pipe.stdio
		for step in ceili(film._duration * 24):
			film._sample_timeline(step / 24.0, false)
			await RenderingServer.frame_post_draw
			var frame := root.get_texture().get_image()
			frame.convert(Image.FORMAT_RGB8)
			if not wire.store_buffer(frame.get_data()):
				u.check(false, "write frame " + str(step))
				break
		wire.close()
		while OS.is_process_running(pipe.pid):
			await process_frame
		u.check(FileAccess.file_exists(dest),"preview output")
	skip.show()
