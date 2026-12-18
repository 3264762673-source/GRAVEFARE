extends "res://tests/seven/throw_lantern.gd"
## Render both live postmarks. For a comparison an optional former=res://tmp/...
## can point to the previous ArrayMesh in a local review directory.

const YARD: String = "res://game/greyline/yard/"
const SIGN_VIEWS: Dictionary = {
	"close": [Vector3(0.162, 2.166, 1.119), Vector3(0.412, 2.295, -0.038)],
	"stand": [Vector3(-0.161, 1.65, 1.765), Vector3(0.287, 2.101, -0.063)],
	"profile": [Vector3(1.137, 1.822, 0.854), Vector3(0.325, 2.121, -0.136)],
	"approach": [Vector3(0.526, 1.65, 3.19), Vector3(0.729, 2.055, -0.073)],
	"reach": [Vector3(0.0, 1.65, 1.78), Vector3(0.0, 1.55, 0.32)],
}

var _former: Mesh
var _former_paint: ShaderMaterial


func _run() -> void:
	u = Util.new(self)
	if DisplayServer.get_name() == "headless" or u.out_dir.is_empty():
		push_error("A rendered viewport with CHECK_OUT is required")
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	_record = OS.get_cmdline_user_args().has("images")
	_grade = StringName(_arg("tier", "medium"))
	var previous: String = _arg("former", "")
	if not previous.is_empty():
		if (
				previous.begins_with("res://tmp/")
				and previous.ends_with(".tres")
				and not previous.contains("..")
		):
			_former = load(previous) as ArrayMesh
		u.check(_former != null, "local comparison mesh loaded")
		_former_paint = load(YARD + "metal.tres").duplicate() as ShaderMaterial
	await u.enter_main(false)
	game = u.game_root()
	for frame in 1500:
		if not game.boot_loading():
			break
		await process_frame
	u.check(not game.boot_loading(), "boot complete")
	if not game.boot_loading():
		game.settings.can_save = false
		game.graphics.apply(_grade)
		game.touch.force_visible = true
		game.touch.safe_insets_override = Vector4(68, 0, 68, 24)
		await load("res://tests/seven/night_ticket.gd").open(game)
		var low: bool = _grade == &"low"
		root.size = Vector2i(640, 360) if low else Vector2i(844, 390)
		u.data["tier"] = _grade
		u.data["viewport"] = str(root.size)
		await game.start_induction(3)
		level = game.level
		var live: bool = is_instance_valid(level) and game.field_chapter() == 3
		u.check(live, "mail yard loaded")
		if live:
			await _inspect_pair()
		game.open_main_menu()
		await u.frames(6)
	u.finish("POSTAL_SEAL_RESULT")


func _inspect_pair() -> void:
	var orders: Node = level.get_node("Orders")
	for frame in 600:
		await process_frame
		if orders.active and not orders.preparing:
			orders.skip()
			if not orders.active:
				break
	var stager: Node = level.get_node("LoadStager")
	for frame in 420:
		if stager.is_done():
			break
		await process_frame
	await u.frames(12)
	var camera: Camera3D = game.player.camera
	var released: bool = camera.is_current() and not orders.active and not paused
	u.check(released and game.graphics.tier == _grade, "live yard")
	u.check(stager.is_done(), "staging complete")
	if not released:
		return
	var west: Node3D = level.get_node("Switches/LeverS1")
	var east: Node3D = level.get_node("Switches/LeverS2")
	var a: MeshInstance3D = west.get_node("Postmark")
	var b: MeshInstance3D = east.get_node("Postmark")
	u.check(a.mesh == b.mesh and a.mesh.resource_path == YARD + "Postmark.tres", "one shared die")
	u.check(a.material_override != b.material_override, "independent states")
	var pose: Transform3D = camera.global_transform
	var fov: float = camera.fov
	paused = true
	camera.fov = 63.0
	await _inspect_sign("west", west, b, camera)
	await _inspect_sign("east", east, a, camera)
	camera.global_transform = pose
	camera.fov = fov
	camera.reset_physics_interpolation()
	paused = false
	u.check(
			camera.is_current() and a.is_visible_in_tree() and b.is_visible_in_tree(),
			"yard restored"
	)


func _inspect_sign(label: String, lever: Node3D, other: MeshInstance3D, camera: Camera3D) -> void:
	var sign: MeshInstance3D = lever.get_node("Postmark")
	var glass: ShaderMaterial = sign.material_override
	var neighbour: ShaderMaterial = other.material_override
	var original_ready: float = neighbour.get_shader_parameter(&"ready")
	var original_trouble: float = neighbour.get_shader_parameter(&"trouble")
	var running: bool = sign.is_processing()
	var enabled: bool = lever.enabled
	var used: bool = lever.used
	var faces: int = _inspect_die(sign, glass)
	lever.reset_lever()
	lever.set_enabled(true)
	sign._process(0.0)
	_check_postmark_state(glass, 0.0, 0.0)
	for name: String in SIGN_VIEWS:
		var view: Array = SIGN_VIEWS[name]
		await _sight(camera, lever, view[0], view[1])
		await _compare_sign(sign, camera, label + "_" + name, faces)
	var front: Array = SIGN_VIEWS["stand"]
	await _sight(camera, lever, front[0], front[1])
	var amber: Color = _read_tube(camera, lever, label + "_amber")
	lever.set_enabled(false)
	sign._process(0.0)
	_check_postmark_state(glass, 0.0, 0.66)
	var red: Color = _read_tube(camera, lever, label + "_locked")
	lever.set_enabled(true)
	lever.mark_used()
	sign._process(0.0)
	_check_postmark_state(glass, 1.0, 0.0)
	var blue: Color = _read_tube(camera, lever, label + "_used")
	u.check(amber.r > amber.b + 0.09 and amber.g > red.g + 0.05, "ready differs from locked")
	u.check(blue.b > blue.r + 0.09 and blue.b > amber.b + 0.09, "delivery acknowledged in cyan")
	u.check(not sign.is_processing() and lever.interact_prompt().is_empty(), "spent switch quiet")
	u.data[label + "_statuses"] = [red.to_html(false), amber.to_html(false), blue.to_html(false)]
	_check_postmark_state(neighbour, original_ready, original_trouble)
	lever.set_enabled(enabled)
	if not used:
		lever.reset_lever()
	sign._process(0.0)
	sign.set_process(running)
	u.check(lever.used == used and lever.enabled == enabled, "switch restored")


func _check_postmark_state(glass: ShaderMaterial, done: float, trouble: float) -> void:
	var ready: float = glass.get_shader_parameter(&"ready")
	var warning: float = glass.get_shader_parameter(&"trouble")
	u.check(
			is_equal_approx(ready, done) and is_equal_approx(warning, trouble),
			"signal follows switch"
	)


func _inspect_die(sign: MeshInstance3D, glass: ShaderMaterial) -> int:
	u.check(sign.transform.is_equal_approx(Transform3D.IDENTITY), "original mounting")
	u.check(sign.mesh.get_surface_count() == 1 and sign.get_child_count() == 0, "single surface")
	u.check(sign.get_script().resource_path == YARD + "postmark.gd", "existing state owner")
	u.check(
			glass.resource_local_to_scene
			and glass.shader.resource_path == YARD + "postal_seal.gdshader",
			"local enamel"
	)
	u.check(sign.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "no extra shadow")
	var data: Array = sign.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var paints: PackedVector2Array = data[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = data[Mesh.ARRAY_INDEX]
	var fits: bool = true
	var signal_count: int = 0
	var wax: float = 0.0
	var rim: float = 0.0
	var recess: float = 0.0
	var collar := AABB(Vector3(-0.081, 1.488, -0.284), Vector3(0.162, 0.305, 0.183))
	for i in vertices.size():
		var p: Vector3 = vertices[i]
		var radius: float = Vector2(p.x, p.y - 2.268).length()
		var finish: int = roundi(paints[i].x)
		if finish != 1 and radius > 0.494:
			fits = fits and collar.has_point(p)
		elif finish != 1:
			fits = fits and p.z > -0.287 and p.z <= 0.103
		if finish == 8:
			signal_count += 1
			fits = fits and absf(p.x) <= 0.272 and p.y > 2.085 and p.y < 2.452
		elif finish == 6:
			wax = maxf(wax, p.z)
		elif finish == 2 and radius > 0.37:
			rim = maxf(rim, p.z)
		elif finish == 0 and radius > 0.33 and radius < 0.37:
			recess = minf(recess, p.z)
	u.check(fits and signal_count > 0, "tray and tube within original silhouette")
	u.check(wax > 0.08 and rim - recess > 0.05, "raised wax and hollow tray")
	var count: int = roundi(indices.size() / 3.0)
	u.check(count > 0 and count <= 3900, "single-stamp mobile budget")
	return count


func _compare_sign(sign: MeshInstance3D, camera: Camera3D, label: String, faces: int) -> void:
	var model: Mesh = sign.mesh
	var paint: ShaderMaterial = sign.material_override
	if _former:
		_former_paint.set_shader_parameter(&"ready", 0.0)
		_former_paint.set_shader_parameter(&"trouble", 0.0)
		sign.mesh = _former
		sign.material_override = _former_paint
		RenderingServer.force_draw(false)
		_keep(root.get_texture().get_image(), label + "_old")
		sign.mesh = model
		sign.material_override = paint
	sign.hide()
	RenderingServer.force_draw(false)
	var off: Vector2i = _counts()
	var without: Image = root.get_texture().get_image()
	sign.show()
	RenderingServer.force_draw(false)
	var on: Vector2i = _counts()
	var with_sign: Image = root.get_texture().get_image()
	_keep(with_sign, label)
	u.check(on.x - off.x == 1 and on.y - off.y == faces, label + " one draw")
	var different: int = 0
	for y in range(0, with_sign.get_height(), 2):
		for x in range(0, with_sign.get_width(), 2):
			var d: Color = with_sign.get_pixel(x, y) - without.get_pixel(x, y)
			if absf(d.r) + absf(d.g) + absf(d.b) > 0.06:
				different += 1
	u.check(different > 80, label + " visible geometry")
	u.data[label] = { "calls": [off.x, on.x], "primitives": [off.y, on.y], "samples": different }
	if label.ends_with("_reach"):
		var lens: Node3D = sign.get_node("../Lamp")
		var a: Color = _glass_color(camera, without, lens)
		var b: Color = _glass_color(camera, with_sign, lens)
		u.check(absf(a.r - b.r) + absf(a.g - b.g) + absf(a.b - b.b) < 0.035, "lamp uncovered")
	if label.ends_with("_close"):
		var centre: Vector2i = _pixel(camera, with_sign, sign.to_global(Vector3(0, 2.213, 0.079)))
		var reds: int = 0
		for y in range(centre.y - 18, centre.y + 19):
			for x in range(centre.x - 18, centre.x + 19):
				var c: Color = with_sign.get_pixel(x, y)
				if c.r > c.g + 0.15 and c.r > c.b + 0.14:
					reds += 1
		u.check(reds > 100, label + " readable red wax")
	await process_frame


func _read_tube(camera: Camera3D, lever: Node3D, label: String) -> Color:
	RenderingServer.force_draw(false)
	var frame: Image = root.get_texture().get_image()
	_keep(frame, label)
	var mean := Color(0, 0, 0, 0)
	for p: Vector3 in [
		Vector3(-0.255, 2.268, 0.033),
		Vector3(0.255, 2.268, 0.033),
		Vector3(0, 2.436, 0.033),
		Vector3(0.124, 2.1, 0.033),
	]:
		var pos: Vector2i = _pixel(camera, frame, lever.to_global(p))
		mean += frame.get_pixelv(pos)
	return mean / 4.0
