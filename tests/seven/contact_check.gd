extends SceneTree
## Compare the static basecoat, the unmodified enamel and the shaded enamel
## in one process frame. Keep both lamps, the camera and the timeline fixed.

const Util = preload("res://tests/doom/check_util.gd")
const BASE: ShaderMaterial = preload("res://game/seven/helm/Porcelain.tres")
const MARKER: String = "SEVEN_CONTACT_RESULT"
const TAKES: Array[StringName] = [&"call", &"promise", &"window", &"heat", &"down", &"home"]

var u: RefCounted
var count: int
var contact: Node3D
var body: MeshInstance3D
var finishes: Dictionary[Mesh, Material] = {}
var last_draw: int = -1


func _process(_delta: float) -> bool:
	# macOS can withhold presentation while another window covers this one.
	# Keep the staged boot's frame_post_draw waits moving in that case.
	var drawn: int = Engine.get_frames_drawn()
	if drawn == last_draw and DisplayServer.get_name() != "headless":
		RenderingServer.force_draw(false)
	last_draw = drawn
	return false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	if DisplayServer.get_name() == "headless" or u.out_dir.is_empty():
		print("SEVEN_CONTACT requires a renderer and CHECK_OUT")
		quit(1)
		return
	await u.enter_main(false)
	var game: Node = u.game_root()
	for step: int in 3000:
		if not game.boot_loading():
			break
		await process_frame
	u.check(not game.boot_loading(), "menu loaded")
	game.touch.force_visible = true
	game.touch.safe_insets_override = Vector4(68, 0, 68, 24)
	for chapter: int in [1, 2]:
		game.start_induction(chapter)
		var shot: Node = game.level.get_node("Orders")
		for step: int in 180:
			await process_frame
			if shot.active and not shot.preparing and shot.elapsed > 0.05:
				break
		u.check(shot.active and not shot.preparing, "live opening")
		shot.set_process(false)
		contact = shot.get_node("Contact")
		body = shot.get_node("Stage/Marine/Model/Armature/Skeleton3D/char1")
		u.check(contact.get_child_count() == 0 and not contact.is_processing(), "no extra passes")
		finishes.clear()
		var orders: Array = [0, 7] if chapter == 1 else [20, 21, 24]
		for order: int in orders:
			shot.play_order(order, game.player)
			var start: float = 0.0
			for beat: RefCounted in shot._story.sequences[order]:
				if beat.id in TAKES:
					await _take(shot, beat.id, start, beat.duration)
				start += beat.duration
		u.check(finishes.size() == 2, "both hand poses")
		shot._finish()
		u.check(body.get_surface_override_material(0) == BASE, "restore basecoat at exit")
		game.open_main_menu()
		await u.frames(5)
	u.check(count == TAKES.size(), "all takes")
	u.finish(MARKER)


func _take(shot: Node, id: StringName, start: float, duration: float) -> void:
	var t: float = 0.48
	shot.elapsed = start + duration * t
	shot._sample_timeline(shot.elapsed, false)
	var finish: ShaderMaterial = body.get_active_material(0) as ShaderMaterial
	if finish == null:
		u.check(false, "director installed the contact finish " + id)
		return
	var source: StandardMaterial3D = body.mesh.surface_get_material(0)
	u.check(
			finish.get_shader_parameter(&"contact") != null and not source.ao_enabled,
			"local occlusion " + id
	)
	u.check(finish.get_shader_parameter(&"paint") == source.albedo_texture, "original enamel " + id)
	u.check(BASE.get_shader_parameter(&"paint") == source.albedo_texture, "body UVs " + id)
	u.check(finish != BASE and contact.basecoat == BASE, "local contact copy " + id)
	if finishes.has(body.mesh):
		u.check(finish == finishes[body.mesh], "reuse finish " + id)
	finishes[body.mesh] = finish
	contact.enabled = false
	u.check(body.get_active_material(0) == BASE, "bypass " + id)
	await process_frame
	await process_frame
	RenderingServer.force_draw(false)
	var before: Image = root.get_texture().get_image()
	var original: int = _draws()
	contact.enabled = true
	contact.frame(id, t)
	contact.frame(id, t)
	u.check(body.get_active_material(0) == finish, "repeat seek " + id)
	var strength: float = finish.get_shader_parameter(&"strength")
	finish.set_shader_parameter(&"strength", 0.0)
	RenderingServer.force_draw(false)
	var neutral: Image = root.get_texture().get_image()
	finish.set_shader_parameter(&"strength", strength)
	RenderingServer.force_draw(false)
	var after: Image = root.get_texture().get_image()
	var extra: int = _draws() - original
	u.check(extra == 0, "zero additional draws " + id)
	_measure(id, before, neutral, after, original, extra)
	count += 1


func _draws() -> int:
	return root.get_render_info(
			Viewport.RENDER_INFO_TYPE_VISIBLE,
			Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME
	)


func _measure(
		id: StringName,
		before: Image,
		neutral: Image,
		after: Image,
		original: int,
		extra: int
) -> void:
	var changed: int = 0
	var lift: int = 0
	var control: int = 0
	var total: float = 0.0
	for y: int in before.get_height():
		for x: int in before.get_width():
			var base: float = before.get_pixel(x, y).get_luminance()
			var reference: float = neutral.get_pixel(x, y).get_luminance()
			if absf(base - reference) > 3.0 / 255.0:
				control += 1
			var delta: float = reference - after.get_pixel(x, y).get_luminance()
			if delta > 3.0 / 255.0:
				changed += 1
				total += delta
			elif delta < -3.0 / 255.0:
				lift += 1
	var share: float = float(changed) / (before.get_width() * before.get_height())
	var mean: float = 255.0 * total / maxi(changed, 1)
	u.check(share > 0.001 and share < 0.10, "visible local shade " + id)
	# A few glints can move between renders. Bound that noise using the
	# same material with the shadow set to zero.
	u.check(control < changed * 0.02, "unmodified enamel matches source " + id)
	u.check(lift < changed * 0.01, "no light spill " + id)
	var stats: Dictionary = {
		"control": control,
		"fraction": share,
		"darkened": changed,
		"lifted": lift,
		"mean_drop": mean,
		"draws": original,
		"extra": extra,
	}
	u.data[id] = stats
	print("SEVEN_CONTACT ", id, " ", stats)
	u.check(before.save_png(u.out_dir.path_join(id + "_before.png")) == OK, "before " + id)
	u.check(after.save_png(u.out_dir.path_join(id + "_after.png")) == OK, "after " + id)
