extends SceneTree
## Render the actual Orders cuts with and without the two weather batches.
## Keep the voice clock, performer and camera still while testing time jumps.

const Util = preload("res://tests/doom/check_util.gd")
const RAIN: Array[StringName] = [&"call", &"promise", &"asking", &"window", &"rear"]
const DAWN: Array[StringName] = [&"correction", &"terminus", &"returning", &"late"]
const TIMES: Array[int] = [14, 48, 82]

var u: RefCounted
var shot: Node
var weather: Node3D
var count: int = 0
var peak_draws: int = 0
var smallest: float = 1.0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	if DisplayServer.get_name() == "headless" or u.out_dir.is_empty():
		u.check(false, "requires a renderer and CHECK_OUT")
		u.finish("SEVEN_WEATHER_RESULT")
		return
	await u.enter_main(false)
	var game: Node = u.game_root()
	for step: int in 600:
		if not game.boot_loading():
			break
		await process_frame
	u.check(not game.boot_loading(), "boot")
	game.touch.force_visible = true
	game.touch.safe_insets_override = Vector4(68, 0, 68, 24)
	for chapter: int in [1, 2]:
		game.start_induction(chapter)
		shot = game.level.get_node("Orders")
		for step: int in 180:
			await process_frame
			if shot.active and not shot.preparing:
				break
		u.check(shot.active and not shot.preparing, "live opening")
		shot.set_process(false)
		weather = shot.get_node_or_null("RailDrama/Quay/Weather")
		u.check(weather != null, "weather installed in the exterior set")
		if not weather:
			u.finish("SEVEN_WEATHER_RESULT")
			return
		var orders: Array = [0, 5, 7, 9, 12] if chapter == 1 else [20, 24]
		for order: int in orders:
			shot.play_order(order, game.player)
			var start: float = 0.0
			for beat: RefCounted in shot._story.sequences[order]:
				var key := StringName(beat.id)
				if key in RAIN or key in DAWN:
					for fraction: int in TIMES:
						shot.elapsed = start + beat.duration * fraction * 0.01
						shot._sample_timeline(shot.elapsed, false)
						await _capture(key, fraction)
				elif key in [&"heat", &"here"]:
					shot._sample_timeline(start + beat.duration * 0.5, false)
					u.check(not weather.is_visible_in_tree(), "indoor cut " + key)
				start += beat.duration
		shot._finish()
		u.check(not weather.is_visible_in_tree(), "clears on skip")
		game.open_main_menu()
		await u.frames(5)
	u.check(count == (RAIN.size() + DAWN.size()) * TIMES.size(), "complete set of exteriors")
	u.data["samples"] = count
	u.data["max_draws"] = peak_draws
	u.data["min_change"] = smallest
	print("WEATHER frames=%d extra_draws=%d min_area=%.5f" % [count, peak_draws, smallest])
	u.finish("SEVEN_WEATHER_RESULT")


func _draws() -> int:
	return root.get_render_info(
			Viewport.RENDER_INFO_TYPE_VISIBLE,
			Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME
	)


func _capture(key: StringName, fraction: int) -> void:
	var tag: String = "%s_%02d" % [key, fraction]
	await process_frame
	await RenderingServer.frame_post_draw
	u.check(weather.is_visible_in_tree(), "exterior active " + tag)
	var frame: Image = root.get_texture().get_image()
	var draws: int = _draws()
	var helm: Node3D = shot._rig.get_node("Helm")
	var point: Vector2 = (
			shot._camera.unproject_position(helm.global_position)
			/ root.get_visible_rect().size
	)
	weather.hide()
	await RenderingServer.frame_post_draw
	var clear: Image = root.get_texture().get_image()
	draws -= _draws()
	weather.show()
	var delta: Vector3 = _difference(frame, clear, point)
	peak_draws = maxi(draws, peak_draws)
	smallest = minf(smallest, delta.x)
	u.check(draws > 0 and draws <= 3, "draw budget " + tag)
	u.check(delta.x > 0.005 and delta.x < 0.20, "visible atmosphere " + tag)
	u.check(delta.y < 0.05, "clear visor " + tag)
	u.check(delta.z < 0.05, "clear dialogue " + tag)
	count += 1
	if fraction == 48:
		frame.save_png(u.out_dir.path_join(tag + ".png"))
		clear.save_png(u.out_dir.path_join(tag + "_clear.png"))
		weather.frame(key, 0.63, key in DAWN)
		await RenderingServer.frame_post_draw
		var moved: Image = root.get_texture().get_image()
		u.check(_difference(frame, moved, point).x > 0.0005, "wind moves " + tag)
		weather.frame(key, 0.48, key in DAWN)
		await RenderingServer.frame_post_draw
		var restored: Image = root.get_texture().get_image()
		u.check(_difference(frame, restored, point).x < 0.0001, "repeatable seek " + tag)
	print(tag, " draws=", draws, " changed=", delta.x, " visor=", delta.y, " dialogue=", delta.z)


# Fraction of pixels changing by over 12/255 in any channel, plus peak
# changes at the helmet centre and across the lower dialogue area.
func _difference(a: Image, b: Image, point: Vector2) -> Vector3:
	var changed: int = 0
	var total: int = 0
	var visor: float = 0.0
	var caption: float = 0.0
	var center: Vector2 = point * Vector2(a.get_size())
	var radius: float = a.get_height() * 0.04
	for y: int in range(0, a.get_height(), 4):
		for x: int in range(0, a.get_width(), 4):
			var diff: Color = a.get_pixel(x, y) - b.get_pixel(x, y)
			var value: float = maxf(absf(diff.r), maxf(absf(diff.g), absf(diff.b)))
			if value > 12.0 / 255.0:
				changed += 1
			if absf(x - center.x) < radius and absf(y - center.y) < radius:
				visor = maxf(visor, value)
			if y > 0.72 * a.get_height():
				caption = maxf(caption, value)
			total += 1
	return Vector3(float(changed) / total, visor, caption)
