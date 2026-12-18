extends SceneTree
## Compare the same paused, seekable shot with and without its lamp trims.
## Set CHECK_OUT and select low, medium or high on a rendered client.

const Util = preload("res://tests/doom/check_util.gd")
const MARKER: String = "SEVEN_GRADE_RESULT"
const TAKES: Dictionary[StringName, float] = {
	&"flood": 0.81,
	&"rising": 0.48,
	&"escape": 0.15,
	&"dark": 0.81,
	&"here": 0.69,
	&"ticket": 0.81,
}

# Prior trims. Low used to leave both lamps at full power.
const PREVIOUS: Dictionary[StringName, Vector2] = {
	&"dark": Vector2(0.47, 1.0),
	&"escape": Vector2(1.29, 1.52),
	&"flood": Vector2(0.42, 0.52),
	&"here": Vector2(0.31, 0.86),
	&"rising": Vector2(0.56, 0.65),
	&"ticket": Vector2(0.55, 0.95),
}

var u: RefCounted
var quality: StringName = &"high"
var pairs: int
var grade: Node
var key: OmniLight3D
var rim: OmniLight3D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	if DisplayServer.get_name() == "headless" or u.out_dir.is_empty():
		print("SEVEN_GRADE requires a renderer and CHECK_OUT")
		quit(1)
		return
	await u.enter_main(false)
	var game: Node = u.game_root()
	var deadline: int = Time.get_ticks_msec() + 60000
	while game.boot_loading() and Time.get_ticks_msec() < deadline:
		await process_frame
	if game.boot_loading():
		u.check(false, "menu load timed out")
		u.finish(MARKER)
		return
	for choice: StringName in [&"low", &"medium"]:
		if OS.get_cmdline_user_args().has(String(choice)):
			quality = choice
	game.graphics.apply(quality)
	u.data["tier"] = String(game.graphics.tier)
	u.data["scale"] = root.scaling_3d_scale
	u.data["aa"] = root.msaa_3d
	u.data["viewport"] = [root.size.x, root.size.y]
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
		u.check(game.graphics.tier == quality and game.get_node("EffectsDirector").quality_level == quality, "retained quality")
		shot.set_process(false)
		grade = shot.get_node("Grade")
		key = shot.get_node("Stage/Key")
		rim = shot.get_node("Stage/Rim")
		u.check(grade.get_child_count() == 0 and not grade.is_processing(), "no extra passes")
		shot._drama.reset()
		var neutral: Vector2 = _energy()
		var orders: Array = range(0, 13) if chapter == 1 else range(20, 25)
		for order: int in orders:
			shot.play_order(order, game.player)
			if not shot._story.sequences.has(order):
				await _take(shot, StringName("order_%d" % order), 0.0, shot._duration)
				continue
			var start: float = 0.0
			for beat: RefCounted in shot._story.sequences[order]:
				await _take(shot, StringName(beat.id), start, beat.duration)
				start += beat.duration
		shot._finish()
		u.check(_energy().is_equal_approx(neutral), "reset at exit")
		u.check(shot.get_node("Contact").reflected_light == 0.0, "reset material gain")
		game.open_main_menu()
		await u.frames(5)
	u.check(pairs == TAKES.size(), "all trims exercised")
	u.finish(MARKER)


func _energy() -> Vector2:
	return Vector2(key.light_energy, rim.light_energy)


func _take(shot: Node, id: StringName, start: float, duration: float) -> void:
	var t: float = TAKES.get(id, 0.48)
	var target: bool = TAKES.has(id)
	shot.elapsed = start + duration * t
	var contact: Node = shot.get_node("Contact")
	grade.enabled = false
	shot._sample_timeline(shot.elapsed)
	var energy: Vector2 = _energy()
	u.check(contact.reflected_light == 0.0, "disabled reflection " + id)
	var warm: Color = key.light_color
	var cool: Color = rim.light_color
	var before: Image
	if target:
		# Settle the scene once. In particular the last coach has staged
		# geometry. Hold the process clock fixed across all material changes.
		await process_frame
		await process_frame
		RenderingServer.force_draw(false)
		before = root.get_texture().get_image()
		var previous: Vector2 = Vector2.ONE if quality == &"low" else PREVIOUS[id]
		key.light_energy = energy.x * previous.x
		rim.light_energy = energy.y * previous.y
		RenderingServer.force_draw(false)
		_save(id, "previous")
	grade.enabled = true
	shot._sample_timeline(shot.elapsed)
	var live: Vector2 = _energy()
	u.check(live.is_equal_approx(energy) == (not target), "scope " + id)
	var reflected: float = contact.reflected_light
	u.check((reflected > 0.0) == target, "return scope " + id)
	u.check(key.light_color == warm and rim.light_color == cool, "hue " + id)
	shot._sample_timeline(shot.elapsed)
	u.check(_energy().is_equal_approx(live), "repeat seek " + id)
	u.check(contact.reflected_light == reflected, "repeat return " + id)
	if not target:
		return
	u.check(live.x < energy.x and live.y < energy.y, "softer key and rim " + id)
	var body: MeshInstance3D = shot.get_node("Stage/Marine/Model/Armature/Skeleton3D/char1")
	var finish: ShaderMaterial = body.get_active_material(0)
	u.check(is_equal_approx(finish.get_shader_parameter(&"reflected_light"), reflected), "pose finish " + id)
	RenderingServer.force_draw(false)
	var after: Image = root.get_texture().get_image()
	var calls: int = _draws()
	contact.reflected_light = 0.0
	contact.frame(id, t)
	RenderingServer.force_draw(false)
	u.check(_draws() == calls, "same draw count %s %d/%d" % [id, calls, _draws()])
	_save(id, "lamps")
	shot._sample_timeline(shot.elapsed)
	RenderingServer.force_draw(false)
	_save(id, "restored")
	var actor: Node3D = shot.get_node("Stage/Marine")
	actor.hide()
	RenderingServer.force_draw(false)
	var empty: Image = root.get_texture().get_image()
	key.light_energy = energy.x
	rim.light_energy = energy.y
	RenderingServer.force_draw(false)
	var clean: Image = root.get_texture().get_image()
	u.check(empty.save_png(u.out_dir.path_join(id + "_empty.png")) == OK, "empty " + id)
	u.check(clean.save_png(u.out_dir.path_join(id + "_clean.png")) == OK, "clean " + id)
	actor.show()
	_measure(id, before, after, empty, clean)
	u.data[id]["calls"] = calls
	if id == &"flood":
		shot._sample_timeline(start + 0.48 * duration)
		u.check(_energy().is_equal_approx(energy), "full size before cab cut")
		u.check(contact.reflected_light == 0.0, "full size before cab reflection")
	pairs += 1


func _save(id: StringName, label: String) -> void:
	var frame: Image = root.get_texture().get_image()
	u.check(frame.save_png(u.out_dir.path_join(id + "_" + label + ".png")) == OK, label + " " + id)


func _draws() -> int:
	return root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)


func _measure(id: StringName, before: Image, after: Image, empty: Image, clean: Image) -> void:
	var samples: int = 0
	var delta: float = 0.0
	var spill: float = 0.0
	var background: int = 0
	var cyan: int = 0
	var old_clips: int = 0
	var new_clips: int = 0
	var step: int = maxi(1, floori(before.get_height() / 260.0))
	for y: int in range(
			roundi(0.17 * before.get_height()),
			roundi(0.70 * before.get_height()),
			step
	):
		for x: int in range(0, before.get_width(), step):
			var bg: Color = clean.get_pixel(x, y)
			var diff: Color = bg - empty.get_pixel(x, y)
			spill += maxf(absf(diff.r), maxf(absf(diff.g), absf(diff.b)))
			background += 1
			var a: Color = before.get_pixel(x, y)
			if absf(a.get_luminance() - bg.get_luminance()) < 0.04:
				continue
			var b: Color = after.get_pixel(x, y)
			if b.b > 0.75 and b.g > 0.65 and b.r < 0.53:
				cyan += 1
			delta += b.get_luminance() - a.get_luminance()
			if a.get_luminance() > 0.92:
				old_clips += 1
			if b.get_luminance() > 0.92:
				new_clips += 1
			samples += 1
	u.check(samples > 200, "visible upper body " + id)
	delta = 255.0 * delta / maxi(samples, 1)
	# Adjacent identical renders still differ at isolated subpixels.
	spill = 255.0 * spill / maxi(background, 1)
	u.check(spill < 0.05, "untouched background " + id)
	if id != &"escape":
		u.check(cyan > 5, "blue-white signal glass " + id)
	if id == &"escape":
		u.check(delta > 1.0, "backlight " + id)
	else:
		u.check(delta < -2.0 and new_clips < old_clips, "highlight recovery " + id)
	u.data[id] = {
		"actor_samples": samples,
		"luma_change": delta,
		"highlights_before": old_clips,
		"highlights_after": new_clips,
		"background_mean_max_channel_error": spill,
		"cyan_samples": cyan,
	}
	u.check(before.save_png(u.out_dir.path_join(id + "_before.png")) == OK, "before " + id)
	u.check(after.save_png(u.out_dir.path_join(id + "_after.png")) == OK, "after " + id)
