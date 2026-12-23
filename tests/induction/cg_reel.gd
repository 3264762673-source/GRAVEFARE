extends "res://tests/d54/m1_check.gd"
## Sample the real film track. The isolated viewport shares the game's 3D world
## and never imports its 2D overlays or changes the current gameplay camera.

const P15_IN: int = 1533
const FPS: float = 30.0

var film: Node
var gate: SubViewport
var copy: Camera3D
var lens: Camera3D


func _run() -> void:
	u = Util.new(self)
	seed(122315)
	if DisplayServer.get_name() == "headless" or _arg("view", "") != "baseline":
		u.check(false, "Rendered check requires explicit view=baseline")
		u.finish("CG_REEL_RESULT")
		return
	await u.enter_main(false)
	game = u.game_root()
	for i: int in 900:
		if not game.boot_loading():
			break
		await process_frame
	await game.start_induction(1)
	player = game.player
	film = game.level.get_node("Orders")
	lens = film.get_node("Camera")
	for i: int in 180:
		if film.active and not film.preparing:
			break
		await process_frame
	u.check(film.active and film.index == 0 and not film.preparing, "Opening film is live")
	film.set_process(false)
	var width: int = _arg("width", "640").to_int()
	_open_gate(Vector2i(width, width * 9 / 16))
	var path: String = u.out_dir.path_join("baseline")
	DirAccess.make_dir_recursive_absolute(path)
	for token: String in _arg("frames", "0,77,108,146").split(","):
		var frame: int = P15_IN + token.to_int()
		var clock: float = (frame + 0.5) / FPS
		await process_frame
		film.elapsed = clock
		film._sample_timeline(clock, false)
		var picture: Image = await _expose()
		u.check(picture.get_size() == gate.size, "Native viewport size")
		u.check(picture.save_png(path.path_join("%06d.png" % frame)) == OK, "Frame saved")
	u.data["capture"] = path
	gate.queue_free()
	game.open_main_menu()
	await u.frames(5)
	u.finish("CG_REEL_RESULT")


func _open_gate(size: Vector2i) -> void:
	gate = SubViewport.new()
	gate.size = size
	gate.world_3d = root.world_3d
	gate.msaa_3d = root.msaa_3d
	gate.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(gate)
	copy = Camera3D.new()
	gate.add_child(copy)
	copy.make_current()


func _expose() -> Image:
	copy.global_transform = lens.global_transform
	copy.cull_mask = lens.cull_mask
	copy.environment = lens.environment
	copy.attributes = lens.attributes
	copy.keep_aspect = lens.keep_aspect
	copy.set_perspective(lens.fov, lens.near, lens.far)
	gate.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	return gate.get_texture().get_image()
