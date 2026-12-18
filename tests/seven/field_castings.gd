extends "res://tests/seven/alloy_budget.gd"
## Isolate the same body camera, renderer and quality settings for field castings.

const SOURCE_MAP: String = "res://game/d54/m1_belfry/D54Belfry.tscn"

var _pictures: bool
var _parts: Array[MeshInstance3D] = []
var _before: Array[Mesh] = []
var _after: Array[Mesh] = []
var _coats: Array[Material] = []
var _inherited: Array[Material] = []


func _run_castings(eyes: Dictionary, marker: String, chapter: int = 1) -> void:
	_pictures = OS.get_cmdline_user_args().has("images")
	var out: String = OS.get_environment("CHECK_OUT")
	if (
			DisplayServer.get_name() == "headless"
			or not out.is_absolute_path()
			or not OS.get_user_data_dir().begins_with(out.path_join("home") + "/")
			or (
					not _pictures
					and (Engine.max_fps != 0 or OS.get_cmdline_args().has("--write-movie"))
			)
	):
		push_error("Use an isolated rendered profile and uncapped timing.")
		quit(2)
		return
	u = Util.new(self)
	_draw = true
	_viewport = root.get_viewport_rid()
	await u.enter_main(false)
	game = u.game_root()
	for i in 1500:
		if not game.boot_loading():
			break
		await process_frame
	var tier: StringName = _arg("tier", "low")
	u.check(not game.boot_loading() and game.graphics.tier == tier, "ready at requested tier")
	game.settings.camera_strength = 0.0
	game.settings.changed.emit(&"camera_strength")
	var layers: int = root.canvas_cull_mask
	if await _enter_field(chapter):
		_bind()
		if u.failures.is_empty():
			if not _pictures:
				RenderingServer.viewport_set_measure_render_time(_viewport, true)
			for label: String in eyes:
				await _pair(label, eyes[label][0], eyes[label][1])
			RenderingServer.viewport_set_measure_render_time(_viewport, false)
			await _motion_check()
		_lens.environment = null
		root.canvas_cull_mask = layers
		game.open_main_menu()
		await u.frames(6)
	u.data["device"] = RenderingServer.get_video_adapter_name()
	u.data["renderer"] = RenderingServer.get_current_rendering_method()
	u.data["size"] = [root.size.x, root.size.y]
	u.data["tier"] = tier
	u.data["scale"] = root.scaling_3d_scale
	u.data["pictures"] = _pictures
	u.data["stations"] = _budget
	u.data["samples"] = 0 if _pictures else SAMPLES
	u.data["warmup"] = WARM
	u.data["cap"] = Engine.max_fps
	u.data["vsync"] = DisplayServer.window_get_vsync_mode()
	u.check(_budget.size() == eyes.size(), "all field views")
	u.finish(marker)


func _picture(label: String) -> void:
	for j in 5:
		await RenderingServer.frame_post_draw
	var shot: Image = root.get_texture().get_image()
	u.check(shot.save_png(u.out_dir.path_join(label + ".png")) == OK, "saved " + label)


func _bind() -> void:
	u.check(false, "expected a test-specific scene binding")


func _pair(_label: String, _position: Vector3, _target_point: Vector3) -> void:
	u.check(false, "expected a test-specific comparison")


func _motion_check() -> void:
	pass
