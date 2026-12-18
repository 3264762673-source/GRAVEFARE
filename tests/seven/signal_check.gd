extends SceneTree
## Render the two chapter actors through their actual timeline. Compare only the
## clock area with the moving hardware removed, keeping the pose and lamps still.

const Util = preload("res://tests/doom/check_util.gd")
const MARKER: String = "SEVEN_SIGNAL_RESULT"
const CLOSE: Dictionary[StringName, float] = {
	&"call": 0.48,
	&"promise": 0.48,
	&"window": 0.55,
	&"correction": 0.46,
	&"heat": 0.48,
	&"late": 0.36,
	&"home": 0.24,
}

var u: RefCounted
var answer: Node3D
var metal: MeshInstance3D
var pairs: int
var lines: int


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	if DisplayServer.get_name() == "headless" or u.out_dir.is_empty():
		u.check(false, "requires a renderer and CHECK_OUT")
		u.finish(MARKER)
		return
	await u.enter_main(false)
	var game: Node = u.game_root()
	for step: int in 900:
		if not game.boot_loading():
			break
		await process_frame
	var tier: StringName = &"low" if OS.get_cmdline_user_args().has("low") else &"high"
	game.get_node("EffectsDirector").set_quality(tier)
	game.touch.force_visible = true
	game.touch.safe_insets_override = Vector4(68, 0, 68, 24)
	for chapter: int in [1, 2]:
		game.start_induction(chapter)
		var shot: Node = game.level.get_node("Orders")
		for step: int in 180:
			await process_frame
			if shot.active and not shot.preparing and shot.elapsed > 0.05:
				break
		u.check(shot.active and not shot.preparing, "real opening")
		u.check(not is_instance_valid(answer), "previous chapter freed")
		shot.set_process(false)
		answer = shot._rig.get_node("Answer")
		metal = answer.get_node("Plate/Shutters")
		var glass: ShaderMaterial = shot._rig.get_node("Plate/Belltower").material_override
		var enamel: ShaderMaterial = shot._rig.get_node("Plate/Chest/Enamel").material_override
		u.check(glass != enamel and glass.resource_local_to_scene, "film-only lamp")
		var lit: float = glass.get_shader_parameter(&"light_gain")
		u.check(lit > 0.0, "lamp starts on")
		u.check(metal.mesh.get_surface_count() == 1, "one opaque surface")
		u.check(metal.material_override.resource_local_to_scene, "independent portrait material")
		u.check(not answer.is_processing() and not answer.is_physics_processing(), "no idle work")
		for order: int in shot._story.sequences:
			if (chapter == 1) != (order < 20):
				continue
			shot.play_order(order, game.player)
			var start: float = 0.0
			for beat: RefCounted in shot._story.sequences[order]:
				var id: StringName = StringName(beat.id)
				var t: float = CLOSE.get(id, 0.3)
				shot.elapsed = start + t * beat.duration
				shot._sample_timeline(shot.elapsed)
				var live: Vector3 = _drive()
				u.check(answer.is_visible_in_tree() and live.z > 0.2, "voice " + beat.id)
				if CLOSE.has(id):
					await _compare(shot, beat.id)
				if id == &"home":
					await _last_light(shot, start, glass, lit)
				answer.frame(id, 1.0)
				u.check(is_zero_approx(_drive().z), "released " + beat.id)
				shot._sample_timeline(shot.elapsed)
				u.check(live.is_equal_approx(_drive()), "seek " + beat.id)
				start += beat.duration
				lines += 1
		_replay()
		answer.frame(&"home", 0.91)
		shot._skip_age = shot.skip_guard
		shot.skip()
		u.check(not shot.active and not answer.visible and is_zero_approx(_drive().z), "skip")
		u.check(is_equal_approx(glass.get_shader_parameter(&"light_gain"), lit), "restore lamp")
		game.open_main_menu()
		await u.frames(5)
		u.check(not is_instance_valid(answer) or not answer.is_visible_in_tree(), "menu")
	u.check(pairs == CLOSE.size(), "all close shots")
	print("SEVEN_SIGNAL lines=%d pairs=%d tier=%s" % [lines, pairs, tier])
	u.finish(MARKER)


func _last_light(shot: Node, start: float, glass: ShaderMaterial, lit: float) -> void:
	shot._sample_timeline(start + 3.63, false)
	u.check(is_equal_approx(glass.get_shader_parameter(&"light_gain"), lit), "hold to last word")
	shot._sample_timeline(start + 3.825, false)
	u.check(is_equal_approx(glass.get_shader_parameter(&"light_gain"), lit * 0.5), "filament decay")
	shot._sample_timeline(start + 4.06, false)
	u.check(is_zero_approx(glass.get_shader_parameter(&"light_gain")), "out before camera fade")
	await process_frame
	await RenderingServer.frame_post_draw
	var dark: Image = root.get_texture().get_image()
	# Restore only the filament for an identical view of the visor and brass.
	glass.set_shader_parameter(&"light_gain", lit)
	await RenderingServer.frame_post_draw
	var on: Image = root.get_texture().get_image()
	glass.set_shader_parameter(&"light_gain", 0.0)
	var camera: Camera3D = shot.get_node("Camera")
	var uv: Vector2 = camera.unproject_position(metal.global_position) / root.get_visible_rect().size
	var center: Vector2i = Vector2i(uv * Vector2(on.get_size()))
	var half: int = ceili(on.get_height() * 0.05)
	var area: Rect2i = Rect2i(center - Vector2i.ONE * half, Vector2i.ONE * half * 2)
	area = area.intersection(Rect2i(Vector2i.ZERO, on.get_size()))
	var dimmed: int = 0
	for y: int in range(area.position.y, area.end.y):
		for x: int in range(area.position.x, area.end.x):
			if on.get_pixel(x, y).r - dark.get_pixel(x, y).r > 0.15:
				dimmed += 1
	u.data["last_light"] = dimmed
	u.check(dimmed > 0, "chest glass visibly dims")
	shot._sample_timeline(shot.elapsed, false)
	u.check(is_equal_approx(glass.get_shader_parameter(&"light_gain"), lit), "rewind to voice")


func _replay() -> void:
	answer.frame(&"call", 0.35)
	var listen: Vector3 = _drive()
	answer.frame(&"promise", 0.35)
	var reply: Vector3 = _drive()
	answer.frame(&"window", 0.64)
	var child: Vector3 = _drive()
	u.check(listen.y < child.y and child.y < reply.y, "three distinct shutter positions")
	answer.frame(&"home", 0.52)
	u.check(_drive().z > 0.25, "long release")
	answer.frame(&"home", 0.83)
	u.check(is_zero_approx(_drive().z), "last silent hold")
	answer.frame(&"home", NAN)
	u.check(not answer.visible, "invalid time")
	answer.frame(&"window", 0.64)
	answer.frame(&"order_3", 0.22)
	u.check(not answer.visible and is_zero_approx(_drive().z), "silent insert")
	answer.frame(&"window", 0.64)
	u.check(child.is_equal_approx(_drive()), "jump back to the child")


func _drive() -> Vector3:
	return metal.material_override.get_shader_parameter(&"drive")


func _compare(shot: Node, tag: String) -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	var plate: Node3D = shot._rig.get_node("Plate")
	u.check(
			plate.global_transform.is_equal_approx(metal.get_parent().global_transform),
			"bone " + tag
	)
	var live: Image = root.get_texture().get_image()
	var camera: Camera3D = shot.get_node("Camera")
	var uv: Vector2 = (
			camera.unproject_position(metal.global_position)
			/ root.get_visible_rect().size
	)
	var center: Vector2i = Vector2i(uv * Vector2(live.get_size()))
	var half: int = ceili(live.get_height() * 0.09)
	var area: Rect2i = Rect2i(center - Vector2i.ONE * half, Vector2i.ONE * half * 2)
	area = area.intersection(Rect2i(Vector2i.ZERO, live.get_size()))
	metal.hide()
	await RenderingServer.frame_post_draw
	var base: Image = root.get_texture().get_image()
	metal.show()
	var changed: int = 0
	for y: int in range(area.position.y, area.end.y):
		for x: int in range(area.position.x, area.end.x):
			var diff: Color = live.get_pixel(x, y) - base.get_pixel(x, y)
			if diff.r > 0.24 and diff.g > 0.11:
				changed += 1
	u.check(changed > 4, "amber visible " + tag)
	if area.has_area():
		base.get_region(area).save_png(u.out_dir.path_join(tag + "_before.png"))
		live.get_region(area).save_png(u.out_dir.path_join(tag + "_after.png"))
	u.data[tag] = changed
	pairs += 1
