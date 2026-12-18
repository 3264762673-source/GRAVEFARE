extends SceneTree
## Windowed, paired frames from chapter two's live Orders camera. The isolated
## scene can be tested here before the director has installed it.

const Util = preload("res://tests/doom/check_util.gd")
const PATH: String = "res://effects/seven_exhaust/FurnaceAir.tscn"
const TAKES: Array[StringName] = [&"dark", &"heat", &"asks", &"down", &"above", &"welcome"]
const SAMPLES: Array[int] = [8, 34, 49, 61, 84]

var u: RefCounted
var shot: Node
var air: Node3D
var injected: bool = false
var peak_draws: int = 0
var max_area: float = 0.0
var samples: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	if DisplayServer.get_name() == "headless" or u.out_dir.is_empty():
		u.check(false, "needs a renderer and CHECK_OUT")
		u.finish("EXHAUST_RENDER_RESULT")
		return
	await u.enter_main(false)
	var game: Node = u.game_root()
	for i: int in 600:
		if not game.boot_loading():
			break
		await process_frame
	u.check(not game.boot_loading(), "boot")
	game.touch.force_visible = true
	game.touch.safe_insets_override = Vector4(68, 0, 68, 24)
	game.start_induction(2)
	shot = game.level.get_node("Orders")
	for i: int in 180:
		await process_frame
		if shot.active and not shot.preparing:
			break
	u.check(shot.active and not shot.preparing, "orders active")
	shot.set_process(false)
	var quay: Node3D = shot.get_node("RailDrama/Quay")
	air = quay.get_node_or_null("FurnaceAir")
	if not air:
		injected = true
		air = load(PATH).instantiate()
		quay.add_child(air)
	u.check(air.scene_file_path == PATH, "exhaust installed")
	var rig: Node3D = air.get_node("Regulator")
	var regulator: Node3D = quay.get_node("PressureWalk/Regulator")
	u.check(rig.global_transform.is_equal_approx(regulator.global_transform), "flange alignment")
	for order: int in [20, 22, 21, 23]:
		shot.play_order(order, game.player)
		var start: float = 0.0
		for beat: RefCounted in shot._story.sequences[order]:
			if beat.id in TAKES:
				for percent: int in SAMPLES:
					var t: float = percent * 0.01
					shot.elapsed = start + t * beat.duration
					shot._sample_timeline(shot.elapsed, false)
					if injected:
						air.frame(beat.id, t)
					await _capture(beat.id, percent)
			start += beat.duration
	shot._finish()
	u.check(not air.is_visible_in_tree(), "cleared on exit")
	game.open_main_menu()
	await u.frames(5)
	u.check(samples == SAMPLES.size() * TAKES.size(), "every regulator shot")
	u.data["samples"] = samples
	u.data["peak_draws"] = peak_draws
	u.data["max_area"] = max_area
	u.data["injected"] = injected
	print("EXHAUST samples=", samples, " peak_draws=", peak_draws, " max_area=", max_area)
	u.finish("EXHAUST_RENDER_RESULT")


func _draws() -> int:
	return root.get_render_info(
			Viewport.RENDER_INFO_TYPE_VISIBLE,
			Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME
	)


func _capture(id: StringName, percent: int) -> void:
	var label: String = "%s_%02d" % [id, percent]
	var metal: ShaderMaterial = air.get_node("../PressureWalk/Regulator").material_override
	var glass: Vector2 = metal.get_shader_parameter(&"returns")
	var flecks: ShaderMaterial = air.get_node("Regulator/Flecks").material_override
	var state: Vector3 = flecks.get_shader_parameter(&"flow")
	u.check(is_equal_approx(metal.get_shader_parameter(&"seconds"), state.x), "clock " + label)
	u.check(glass.is_equal_approx(Vector2(state.z, state.y)), "glass " + label)
	u.check(air.is_visible_in_tree(), "visible " + label)
	u.check(air.get_node("Regulator/High").visible == (glass.y < 1.0), "high seal " + label)
	u.check(air.get_node("Regulator/Low").visible == (glass.x < 1.0), "low seal " + label)
	await process_frame
	await RenderingServer.frame_post_draw
	var image: Image = root.get_texture().get_image()
	var draws: int = _draws()
	image.save_png(u.out_dir.path_join(label + ".png"))
	air.hide()
	await RenderingServer.frame_post_draw
	var clear: Image = root.get_texture().get_image()
	clear.save_png(u.out_dir.path_join(label + "_clear.png"))
	draws -= _draws()
	air.show()
	var area: float = _delta(image, clear)
	u.check(draws > 0 and draws <= 3, "draws " + label)
	u.check(area < 0.08, "local exhaust " + label)
	if id != &"welcome":
		u.check(area > 0.00025, "readable plume " + label)
	if percent == 49:
		air.frame(&"welcome" if id != &"welcome" else &"heat", 0.87)
		air.frame(id, 0.49)
		await RenderingServer.frame_post_draw
		var again: Image = root.get_texture().get_image()
		u.check(_delta(image, again) < 0.0001, "repeat seek " + label)
	peak_draws = maxi(peak_draws, draws)
	max_area = maxf(max_area, area)
	samples += 1
	print("EXHAUST_FRAME ", label, " draws=", draws, " area=", area)


func _delta(a: Image, b: Image) -> float:
	var changed: int = 0
	var total: int = 0
	for y: int in range(0, a.get_height(), 3):
		for x: int in range(0, a.get_width(), 3):
			var diff: Color = a.get_pixel(x, y) - b.get_pixel(x, y)
			if absf(diff.r) + absf(diff.g) + absf(diff.b) > 0.11:
				changed += 1
			total += 1
	return float(changed) / total
