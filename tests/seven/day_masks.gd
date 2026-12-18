extends "res://tests/seven/alloy_budget.gd"
## Compare both face castings with the actual head pin, player pose and room.
## Never use image readbacks in the uncapped timing pass.

const SOURCE: String = "res://tmp/seven/day24/rivetForge/base/"
const MOUNT: NodePath = ^"Model/PressureMask/Valve"

var _images: bool
var _original: Shader
var _pairs: Dictionary = {}


func _run() -> void:
	_images = OS.get_cmdline_user_args().has("images")
	var args: PackedStringArray = OS.get_cmdline_args()
	var out: String = OS.get_environment("CHECK_OUT")
	if (
			DisplayServer.get_name() == "headless"
			or (not _images and (args.has("--fixed-fps") or args.has("--write-movie")))
			or not out.is_absolute_path()
			or not OS.get_user_data_dir().begins_with(out.path_join("home") + "/")
			or not FileAccess.file_exists(SOURCE + "salt_glass.gdshader")
	):
		push_error("Use the isolated field profile and prepare the reference fittings first.")
		quit(2)
		return
	u = Util.new(self)
	_original = Shader.new()
	_original.code = FileAccess.get_file_as_string(SOURCE + "salt_glass.gdshader")
	_draw = true
	_viewport = root.get_viewport_rid()
	await u.enter_main(false)
	game = u.game_root()
	for tick: int in 1500:
		if not game.boot_loading():
			break
		await process_frame
	var tier: StringName = _arg("tier", "low")
	u.check(not game.boot_loading() and game.graphics.tier == tier, "boot on requested tier")
	game.settings.camera_strength = 0.0
	game.settings.changed.emit(&"camera_strength")
	var canvas: int = root.canvas_cull_mask
	if not _images:
		RenderingServer.viewport_set_measure_render_time(_viewport, true)
	for chapter: int in [1, 2]:
		if not await _enter_field(chapter):
			break
		var here := Vector3(30.14, 0, 35.42) if chapter == 1 else Vector3(23.18, 0, 30.24)
		await _teleport(here, here + Vector3(0, 1.53, -4.5))
		for id: StringName in KINDS:
			await _face_pair(chapter, id, here)
		_lens.environment = null
		root.canvas_cull_mask = canvas
		game.open_main_menu()
		await u.frames(6)
	RenderingServer.viewport_set_measure_render_time(_viewport, false)
	u.data["pictures"] = _images
	u.data["stations"] = _pairs
	u.data["tier"] = tier
	u.data["scale"] = root.scaling_3d_scale
	u.data["renderer"] = RenderingServer.get_current_rendering_method()
	u.data["device"] = RenderingServer.get_video_adapter_name()
	u.data["size"] = [root.size.x, root.size.y]
	u.data["warmup"] = WARM
	u.data["samples"] = 0 if _images else SAMPLES
	u.data["cap"] = Engine.max_fps
	u.data["vsync"] = DisplayServer.window_get_vsync_mode()
	u.check(_pairs.size() == 8, "both rooms and all four hinges")
	u.finish("DAY_MASKS_RESULT")


func _face_pair(chapter: int, kind: StringName, stand: Vector3) -> void:
	var label: String = "c%d_%s" % [chapter, kind]
	var gap: float = 1.86 if kind in [&"elite", &"bloater"] else 1.46
	var at: Vector3 = stand + Vector3(-0.28, 0, -gap)
	var actor: Node3D = mission._spawn_enemy(at, kind, &"test", false)
	actor.set_physics_process(false)
	actor.look_at(Vector3(stand.x, at.y, stand.z))
	var mask: MeshInstance3D = actor.get_node(MOUNT)
	var room: Node = actor.get_node("RoomLight")
	var tissue: Node = actor.get_node_or_null("BodyLight")
	u.check((tissue != null) == (kind == &"bloater"), label + " body receiver scope")
	var current: Mesh = mask.mesh
	var live: ShaderMaterial = mask.material_override
	var file: String = current.resource_path.get_file()
	var old: Mesh = load(SOURCE + file)
	var prior: ShaderMaterial = ShaderMaterial.new()
	prior.shader = _original
	u.check(old != null and current.get_surface_count() == 1, label + " two fittings")
	if old == null:
		actor.queue_free()
		return
	await u.frames(16)
	_face(mask.to_global(current.get_aabb().get_center()))
	await u.frames(8)
	paused = true
	var pose: Transform3D = mask.global_transform
	var camera: Transform3D = _lens.global_transform
	var initial: Vector4 = live.get_shader_parameter(&"bellows")
	for key: StringName in [&"bellows", &"hinge", &"finishable", &"weathering"]:
		prior.set_shader_parameter(key, live.get_shader_parameter(key))
	u.check(live.get_shader_parameter(&"alloy_region") == chapter, label + " live room")
	var faces: int = current.surface_get_array_index_len(0) / 3
	var before: int = old.surface_get_array_index_len(0) / 3
	u.check(faces > before and faces <= 1000, label + " cost limit")
	var blocks: Array[Dictionary] = []
	if _images:
		mask.visible = false
		await _picture(label + "_bare")
		mask.visible = true
		mask.mesh = old
		mask.material_override = prior
		await _picture(label + "_old")
		mask.mesh = current
		await _picture(label + "_cast")
		mask.material_override = live
		await _picture(label + "_new")
		var opened: bool = room.window_active
		room.set_window_enabled(false)
		await _picture(label + "_shade")
		live.set_shader_parameter(&"alloy_preview", 8)
		await _picture(label + "_black")
		live.set_shader_parameter(&"alloy_preview", 9)
		await _picture(label + "_area")
		live.set_shader_parameter(&"alloy_preview", 0)
		room.set_window_enabled(opened)
		await _picture(label + "_restore")
		if tissue != null:
			await _skin_pair(label, tissue, chapter)
	else:
		for enabled: bool in [false, true, true, false]:
			mask.mesh = current if enabled else old
			mask.material_override = live if enabled else prior
			if tissue != null:
				tissue.set_enabled(enabled)
			var block: Dictionary = await _batch(enabled)
			u.check(block.wall_ms.median > 0 and block.calls > 0, label + " measured")
			blocks.append(block)
		for b: Dictionary in blocks:
			u.check(b.calls == blocks[0].calls, label + " same draw count")
			var extra: int = (faces - before) if b.active else 0
			u.check(b.faces == blocks[0].faces + extra, label + " measured face difference")
		mask.mesh = current
		mask.material_override = live
		if tissue != null:
			tissue.set_enabled(true)
	u.check(mask.global_transform.is_equal_approx(pose), label + " frozen pin")
	u.check(_lens.global_transform.is_equal_approx(camera), label + " frozen lens")
	u.check(mask.material_override == live and mask.mesh == current, label + " restored rig")
	u.check(initial == live.get_shader_parameter(&"bellows"), label + " no changed hinge")
	u.check(live.get_shader_parameter(&"alloy_preview") == 0, label + " no preview")
	_pairs[label] = {
		"eye": _xyz(camera.origin),
		"pin": _xyz(pose.origin),
		"triangles": [before, faces],
		"blocks": blocks,
	}
	paused = false
	actor.queue_free()
	await u.frames(5)


func _skin_pair(label: String, tissue: Node, chapter: int) -> void:
	var surface: MeshInstance3D = tissue.get_node(tissue.recipients[0])
	var current: ShaderMaterial = surface.material_override
	var previous: Material = surface.material_overlay
	u.check(tissue.region == chapter, label + " same room as the face")
	tissue.set_enabled(false)
	var imported: StandardMaterial3D = surface.get_active_material(0)
	u.check(
			imported.albedo_texture == current.get_shader_parameter(&"pigment"),
			label + " original paint"
	)
	u.check(
			is_equal_approx(imported.roughness, current.get_shader_parameter(&"roughness")),
			label + " imported roughness"
	)
	await _picture(label + "_skin_before")
	tissue.set_enabled(true)
	tissue.set_window_enabled(false)
	tissue.show_mask(8)
	await _picture(label + "_skin_black")
	tissue.show_mask(9)
	await _picture(label + "_skin_area")
	tissue.show_mask(0)
	tissue.set_window_enabled(true)
	await _picture(label + "_skin_after")
	u.check(surface.material_override == current, label + " correct coat restored")
	u.check(surface.material_overlay == previous, label + " contact layer unchanged")


func _picture(label: String) -> void:
	for tick: int in 4:
		await RenderingServer.frame_post_draw
	var view: Image = root.get_texture().get_image()
	u.check(view.save_png(u.out_dir.path_join(label + ".png")) == OK, label + " saved")
