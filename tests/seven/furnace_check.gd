extends SceneTree
## Inspect the live Foundry radio over gameplay. Keep the pressure rig seek
## check separate. Only a cinematic layout can run the original framing test.

const Util = preload("res://tests/doom/check_util.gd")
const WALK: String = "res://game/seven/furnace/PressureWalk.tscn"
const TAKES: Array[StringName] = [&"dark", &"heat", &"asks", &"down", &"above", &"welcome"]
const TIMES: Array[int] = [3, 26, 48, 72, 97]

var u: RefCounted
var shot: Node
var walk: Node3D
var largest_addition: int = 0
var smallest_change: float = 1.0
var count: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	if DisplayServer.get_name() == "headless" or u.out_dir.is_empty():
		u.check(false, "requires a renderer and CHECK_OUT")
		u.finish("FURNACE_RENDER_RESULT")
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
	var started_usec := Time.get_ticks_usec()
	await game.start_induction(2)
	shot = game.level.get_node("Orders")
	if shot.scene_file_path == "res://game/induction/FieldChannel.tscn":
		await preload("res://tests/seven/foundry_handoff.gd").verify(self, game, u, started_usec)
		# This prop survives in the archive. It is not a cinematic in the live scene.
		walk = (load(WALK) as PackedScene).instantiate()
		walk.hide()
		root.add_child(walk)
		_check_seek()
		walk.queue_free()
		game.open_main_menu()
		await u.frames(5)
		u.finish("FURNACE_RENDER_RESULT")
		return
	for step: int in 180:
		await process_frame
		if shot.active and not shot.preparing:
			break
	u.check(shot.active and not shot.preparing, "chapter two opening")
	shot.set_process(false)
	var place: Node3D = shot.get_node_or_null("RailDrama/Quay")
	if place == null:
		u.check(false, "missing cinematic layout")
		u.finish("FURNACE_RENDER_RESULT")
		return
	walk = place.get_node_or_null("PressureWalk") as Node3D
	u.check(walk != null and walk.scene_file_path == WALK, "director installed pressure rig")
	if not walk:
		u.finish("FURNACE_RENDER_RESULT")
		return
	_check_seek()
	for order: int in [20, 21, 22, 23]:
		shot.play_order(order, game.player)
		var start: float = 0.0
		for beat: RefCounted in shot._story.sequences[order]:
			if beat.id in TAKES:
				for fraction: int in TIMES:
					var t: float = fraction * 0.01
					shot.elapsed = start + beat.duration * t
					shot._sample_timeline(shot.elapsed, false)
					await _capture(beat.id, fraction)
			start += beat.duration
	shot._finish()
	game.open_main_menu()
	await u.frames(5)
	u.check(count == TIMES.size() * TAKES.size(), "all exterior takes")
	u.data["render_count"] = count
	u.data["peak_added_draws"] = largest_addition
	u.data["min_coverage"] = smallest_change
	print(
			"FURNACE_WALK shots=",
			count,
			" extra_draws=",
			largest_addition,
			" min_area=",
			smallest_change
	)
	u.finish("FURNACE_RENDER_RESULT")


func _check_seek() -> void:
	var mat: ShaderMaterial = walk.get_node("Regulator").material_override
	var needle: Node3D = walk.get_node("Regulator/Needle")
	var wheel: Node3D = walk.get_node("Regulator/Handwheel")
	var gear: Node3D = walk.get_node("Regulator/Flywheel")
	walk.call(&"frame", &"dark", 0.0)
	var before: float = gear.rotation.z
	walk.call(&"frame", &"dark", 1.0)
	var end: float = gear.rotation.z
	u.check(absf(before - end) > 0.3, "regulator moves through opening")
	walk.call(&"frame", &"heat", 0.0)
	u.check(is_equal_approx(gear.rotation.z, end), "regulator joins first reply")
	walk.call(&"frame", &"down", 0.82)
	var dial: float = needle.rotation.z
	var grip: float = wheel.rotation.z
	u.check(mat.get_shader_parameter(&"returns") == Vector2.DOWN, "high valve opens lower passage")
	walk.call(&"frame", &"above", 0.82)
	u.check(mat.get_shader_parameter(&"returns") == Vector2.RIGHT, "low valve opens upper passage")
	walk.call(&"frame", &"welcome", 0.82)
	var spin: float = gear.rotation.z
	u.check(
			needle.rotation.z > dial and mat.get_shader_parameter(&"returns") == Vector2.ONE,
			"stable pressure"
	)
	walk.call(&"frame", &"welcome", 0.92)
	u.check(absf(gear.rotation.z - spin) > 0.10, "restored flywheel speed")
	walk.call(&"frame", &"heat", 0.14)
	u.check(
			needle.rotation.z < dial and mat.get_shader_parameter(&"returns") == Vector2.ZERO,
			"hot rewind"
	)
	walk.call(&"frame", &"down", 0.82)
	u.check(
			is_equal_approx(needle.rotation.z, dial) and is_equal_approx(wheel.rotation.z, grip),
			"repeat branch on seek"
	)


func _capture(id: StringName, fraction: int) -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	var tag: String = "%s_%02d" % [id, fraction]
	u.check(walk.is_visible_in_tree(), "set visible " + tag)
	var needle: MeshInstance3D = walk.get_node("Regulator/Needle")
	var finish: ShaderMaterial = needle.material_override as ShaderMaterial
	var projection: Vector4 = finish.get_shader_parameter(&"dial")
	var pivot: Vector3 = needle.position
	var axis: Vector3 = Vector3.UP.rotated(Vector3.BACK, needle.rotation.z)
	u.check(
			projection.is_equal_approx(Vector4(pivot.x, pivot.y, axis.x, axis.y)),
			"dial shadow follows the live needle " + tag
	)
	var camera: Camera3D = shot.get_node("Camera")
	var control: Node3D = walk.get_node("Regulator/Handwheel")
	var loc: Vector2 = (
			camera.unproject_position(control.global_position)
			/ root.get_visible_rect().size
	)
	u.check(
			loc.x > 0.1 and loc.x < 0.56 and loc.y > 0.2 and loc.y < 0.7,
			"wheel in shot " + tag + " " + str(loc)
	)
	img.save_jpg(u.out_dir.path_join(tag + ".jpg"), 0.97)
	var cost: int = root.get_render_info(
			Viewport.RENDER_INFO_TYPE_VISIBLE,
			Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME
	)
	walk.hide()
	await RenderingServer.frame_post_draw
	var clear: Image = root.get_texture().get_image()
	(
			cost
	) -= root.get_render_info(
			Viewport.RENDER_INFO_TYPE_VISIBLE,
			Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME
	)
	walk.show()
	if fraction == 97:
		var mat: ShaderMaterial = walk.get_node("Regulator").material_override
		var circuit: Vector2 = mat.get_shader_parameter(&"returns")
		var expected: Vector2 = Vector2.ZERO
		if id == &"down":
			expected = Vector2.DOWN
		elif id == &"above":
			expected = Vector2.RIGHT
		elif id == &"welcome":
			expected = Vector2.ONE
		u.check(expected == circuit, "director applied return state " + tag)
	var area: float = _delta(img, clear)
	smallest_change = minf(smallest_change, area)
	largest_addition = maxi(largest_addition, cost)
	print(tag, " center=", loc, " area=", area, " draws=", cost)
	u.check(area > 0.025 and area < 0.50, "scenery coverage " + tag)
	u.check(cost > 0 and cost <= 8, "draw budget " + tag)
	if fraction == 48:
		shot.get_node("Stage/Marine").hide()
		shot.get_node("HudLayer").hide()
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_jpg(u.out_dir.path_join(tag + "_set.jpg"), 0.97)
		shot.get_node("Stage/Marine").show()
		shot.get_node("HudLayer").show()
	count += 1


func _delta(a: Image, b: Image) -> float:
	var changed: int = 0
	var total: int = 0
	for y: int in range(0, a.get_height(), 4):
		for x: int in range(0, a.get_width(), 4):
			var diff: Color = a.get_pixel(x, y) - b.get_pixel(x, y)
			if absf(diff.r) + absf(diff.g) + absf(diff.b) > 0.15:
				changed += 1
			total += 1
	return float(changed) / total
