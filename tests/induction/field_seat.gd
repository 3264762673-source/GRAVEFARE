extends SceneTree
## Isolated inspection. Run rendered to test the glass, lamp curves,
## draw budget and frame reproducibility. CHECK_OUT enables stills.

const RIG: String = "res://tests/induction/field_visual.tscn"
const COACH: String = "res://game/greyline/coach/LastSeat.tscn"

var checks: int = 0
var failures: int = 0
var worst: int = 0
var primitives: int = 0
var lens: Camera3D
var scene: Node3D
var levels: Dictionary[StringName, Vector2] = {}


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, note: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FIELD_SEAT_FAIL ", note)


func _run() -> void:
	var rig: Node3D = (load(RIG) as PackedScene).instantiate()
	root.add_child(rig)
	lens = rig.get_node("Camera")
	lens.make_current()
	var pack: PackedScene = load(COACH)
	if not pack:
		quit(1)
		return
	scene = pack.instantiate()
	scene.position = Vector3(-230.0, -90.0, 210.0)
	root.add_child(scene)
	if not scene.has_method(&"frame"):
		quit(1)
		return
	_inspect_motion()
	var screen: bool = DisplayServer.get_name() != "headless"
	for view: StringName in [&"tunnel", &"window", &"seat", &"home"]:
		await _inspect_view(view, screen)
	if screen:
		_check(worst > 0 and worst <= 24, "draw budget")
		_check(primitives > 0 and primitives < 75000, "visible triangle budget")
		_check(levels[&"tunnel"].x > levels[&"tunnel"].y * 1.3, "platform blackout")
		_check(levels[&"seat"].y > levels[&"seat"].x * 1.19, "lamps return")
		_check(levels[&"home"].y > levels[&"home"].x * 1.2, "daybreak")
		print("FIELD_SEAT_LUMA ", levels)
	var stats: Array[int] = [checks, failures, worst, primitives]
	print("FIELD_SEAT_RESULT checks=%d failures=%d draws=%d primitives=%d" % stats)
	quit(0 if failures == 0 else 1)


func _inspect_motion() -> void:
	var standin: Node3D = (load(RIG) as PackedScene).instantiate()
	root.add_child(standin)
	var spare: Camera3D = standin.get_node("Camera")
	scene.call(&"frame", spare, &"home", 0.75)
	_check(not spare.current and lens.current, "coach may not claim the camera")
	var local_eye: Vector3 = scene.to_local(spare.global_position)
	scene.rotation.y = 1.13
	scene.call(&"frame", spare, &"home", 0.75)
	_check(local_eye.distance_to(scene.to_local(spare.global_position)) < 0.0001, "local mount")
	scene.rotation = Vector3.ZERO
	standin.free()

	var pier: Node3D = scene.get_node("Viaduct")
	var bag: Node3D = scene.get_node("Bag")
	var hand: Node3D = scene.get_node("Hand")
	var stub: Node3D = scene.get_node("Ticket")
	var sling: ShaderMaterial = scene.get_node("Bag/Shoulder").material_override
	var left: Node3D = scene.get_node("RearLeft")
	var right: Node3D = scene.get_node("RearRight")
	var mark: Node3D = scene.get_node("Seventh")
	var company: MeshInstance3D = scene.get_node("Passengers")
	var riders: ShaderMaterial = company.material_override
	_check(company.mesh.get_surface_count() == 1, "all coach passengers share a surface")
	var light: ShaderMaterial = scene.get_node("LampGlow").material_override
	scene.call(&"frame", lens, &"tunnel", 0.0)
	var beginning: float = pier.position.x
	scene.call(&"frame", lens, &"tunnel", 0.5)
	_check(company.visible and riders.get_shader_parameter(&"arrival") == 0.0, "seated at stop")
	_check(pier.position.x > beginning * 0.5 and pier.position.x < 0.0, "braking")
	scene.call(&"frame", lens, &"tunnel", 0.93)
	_check(is_zero_approx(pier.position.x), "at rest")
	_check(is_zero_approx(light.get_shader_parameter(&"current")), "lights out")
	scene.call(&"frame", lens, &"window", 0.0)
	var resting: float = bag.position.y
	_check(bag.visible and not hand.visible and not mark.visible, "before reach")
	scene.call(&"frame", lens, &"window", 0.4)
	_check(not company.visible, "the reaching hand owns the close insert")
	var grip: Vector3 = bag.to_global(Vector3(0.0, 0.33, 0.0))
	_check(hand.visible and hand.global_position.distance_to(grip) < 0.001, "handle remains held")
	_check(bag.position.y > resting + 0.19 and stub.position.y > 0.55, "luggage and ticket lift")
	_check(absf(sling.get_shader_parameter(&"swing")) > 0.045, "strap trails")
	scene.call(&"frame", lens, &"window", 1.0)
	_check(not bag.visible and not hand.visible and stub.position.y < 0.49, "empty seat")
	var pos: Vector2 = lens.unproject_position(stub.global_position) / root.get_visible_rect().size
	_check(
			pos.x > 0.555 and pos.x < 0.93 and pos.y < 0.81 and pos.y > 0.34,
			"ticket clear of captions"
	)
	scene.call(&"frame", lens, &"seat", 0.05)
	_check(right.position.x - left.position.x > 1.5, "boarding")
	scene.call(&"frame", lens, &"seat", 0.98)
	_check(is_equal_approx(right.position.x - left.position.x, 0.666), "sliding doors shut")
	_check(is_equal_approx(light.get_shader_parameter(&"current"), 1.0), "lighting restored")
	scene.call(&"frame", lens, &"home", 0.84)
	_check(mark.visible and not bag.visible, "Seven appears in the glass")
	scene.call(&"frame", lens, &"seat", 0.5)
	_check(company.visible and riders.get_shader_parameter(&"arrival") == 1.0, "satchel on lap")
	_check(is_equal_approx(riders.get_shader_parameter(&"clock"), 2.25), "wave follows the cut")
	_check(company.get_aabb().position.x > 0.7, "ticket and window bench remain clear")


func _luma(image: Image) -> float:
	var thumbnail: Image = image.duplicate()
	thumbnail.resize(32, 18, Image.INTERPOLATE_BILINEAR)
	var total: float = 0.0
	for x: int in range(32):
		for y: int in range(18):
			total += thumbnail.get_pixel(x, y).get_luminance()
	return total / (32 * 18)


func _inspect_view(view: StringName, screen: bool) -> void:
	var out: String = OS.get_environment("CHECK_OUT")
	var first: Transform3D
	var midpoint: Transform3D
	var sample: PackedByteArray
	var held: Array
	var luma: Vector2
	for step: int in [0, 15, 27, 40, 50, 60, 84, 100]:
		scene.call(&"frame", lens, view, 0.01 * step)
		_check(lens.global_transform.is_finite() and lens.current, "%s lens %d" % [view, step])
		if step == 0:
			first = lens.global_transform
		if step == 40:
			midpoint = lens.global_transform
			held = _pose()
		if not screen:
			continue
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var image: Image = root.get_texture().get_image()
		if not out.is_empty():
			var path: String = out.path_join("%s_%02d.png" % [view, step])
			_check(image.save_png(path) == OK, "save %s %d" % [view, step])
		if step == 0:
			luma.x = _luma(image)
		elif step == 100:
			luma.y = _luma(image)
		elif step == 40:
			sample = image.get_data()
		var r: int = Viewport.RENDER_INFO_TYPE_VISIBLE
		var draws: int = root.get_render_info(r, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
		var count: int = root.get_render_info(r, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)
		worst = maxi(worst, draws)
		primitives = maxi(primitives, count)
	levels[view] = luma
	var last: Transform3D = lens.global_transform
	scene.call(&"frame", lens, view, 2.0)
	_check(lens.global_transform.is_equal_approx(last), "clamp %s" % view)
	scene.call(&"frame", lens, view, -1.0)
	_check(lens.global_transform.is_equal_approx(first), "seek %s" % view)
	scene.call(&"frame", lens, view, 0.4)
	_check(lens.global_transform.is_equal_approx(midpoint), "replay %s" % view)
	_check(held == _pose(), "identical props and shader clock on replay %s" % view)
	if screen:
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		_check(
				_pixels(sample, view),
				"stable image on reverse %s" % view
		)
		await RenderingServer.frame_post_draw
		_check(held == _pose(), "unchanged state while held %s" % view)
		_check(_pixels(sample, view), "stable image on hold %s" % view)


func _pose() -> Array:
	var state: Array = [lens.global_transform, lens.fov]
	for key: String in [
		"Hand",
		"Bag",
		"Ticket",
		"Viaduct",
		"Greyport",
		"Seventh",
		"RearLeft",
		"RearRight",
		"Passengers",
	]:
		var item: Node3D = scene.get_node(key)
		state.append(item.transform)
		state.append(item.visible)
	for key: String in [
		"Pane",
		"Greyport",
		"Bag/Shoulder",
		"Ticket",
		"Seat0",
		"Saloon",
		"Straphangers",
		"Seventh",
		"LampGlow",
		"Passengers",
	]:
		var mesh: MeshInstance3D = scene.get_node(key)
		var skin: ShaderMaterial = mesh.material_override
		for uniform: Dictionary in skin.shader.get_shader_uniform_list():
			var name: StringName = uniform["name"]
			state.append(skin.get_shader_parameter(name))
	return state


func _pixels(sample: PackedByteArray, view: StringName) -> bool:
	var pixels: PackedByteArray = root.get_texture().get_image().get_data()
	if sample == pixels:
		return true
	if sample.size() != pixels.size():
		return false
	# The M2 compatibility driver occasionally rounds a few edge samples
	# differently on static frames, even with MSAA disabled. Require an exact
	# pose above and bound both area and absolute error in the readback.
	var changed: int = 0
	var error: int = 0
	var biggest: int = 0
	for i: int in pixels.size():
		var diff: int = absi(pixels[i] - sample[i])
		if diff > 0:
			changed += 1
			error += diff
			biggest = maxi(biggest, diff)
	var area: float = float(changed) / pixels.size()
	var mean: float = float(error) / pixels.size()
	print("FIELD_SEAT_DELTA ", [view, area, mean, biggest])
	return area < 0.001 and mean < 0.002 and biggest < 48
