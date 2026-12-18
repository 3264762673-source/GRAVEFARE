extends "res://tests/seven/rolling_contact.gd"
## Compare both original rows of plates to the cast steps from the same camera.
## Run rendered with CHECK_OUT, tier=medium or tier=low, optionally images.

const SHOTS: Dictionary = {
	"tread": [13.0, Vector3(-2.33, 1.31, 1.67), Vector3(-1.34, 0.84, 0.70), 37.0],
	"seat": [13.0, Vector3(2.34, 0.55, 1.87), Vector3(1.34, 0.85, 1.21), 36.0],
	"side": [13.0, Vector3(4.21, 0.57, 0.27), Vector3(1.27, 0.61, 0.09), 47.0],
	"bridge": [26.0, Vector3(-2.24, 0.82, 3.4), Vector3(-0.65, 0.22, 0), 58.0],
	"curve": [42.0, Vector3(-4.4, 0.85, 3.6), Vector3(-0.65, 0.22, 0), 58.0],
}

var _cart: AnimatableBody3D
var _drums: MultiMeshInstance3D
var _steps: Array[MultiMeshInstance3D] = []
var _mounts: Array[Transform3D] = []
var _spacing: Array[Transform3D] = []
var _shoe: Mesh
var _steel: Material
var _former: BoxMesh


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Use a rendered viewport for step coverage and tractive movement.")
		quit(2)
		return
	await _enter_phone()
	game.settings.can_save = false
	await load("res://tests/seven/night_ticket.gd").open(game)
	_save_pairs = OS.get_cmdline_user_args().has("images")
	if await _arrive(5):
		await _examine()
	game.open_main_menu()
	await u.frames(4)
	u.finish("COACH_STEP_RESULT")


func _examine() -> void:
	var rig: Node3D = load("res://tests/induction/field_visual.tscn").instantiate()
	level.add_child(rig)
	_lens = rig.get_node("Camera")
	_lens.make_current()
	game._set_gameplay_hud_visible(false)
	_cart = level.get_node("Track/Cart")
	_drums = _cart.get_node("RunningGear/Drums")
	_steps = [_cart.get_node("SeatRail/LeftSteps"), _cart.get_node("SeatRail/RightSteps")]
	_shoe = _steps[0].multimesh.mesh
	_steel = _steps[0].material_override
	_reference()
	level.get_node("Bridge").snap_open()
	for row in _steps:
		u.check(row.cast_shadow == 0 and row.get_child_count() == 0, "passive board")
		u.check(row.multimesh.mesh == _shoe and row.material_override == _steel, "shared casting")
		u.check(row.multimesh.instance_count == 12, "twelve steps per side")
		_mounts.append(row.transform)
		for i in 12:
			_spacing.append(row.multimesh.get_instance_transform(i))
	var count: int = _shoe.get_faces().size() * 8
	u.data["triangles"] = count
	u.data["tier"] = game.graphics.tier
	u.data["viewport"] = str(root.size)
	u.check(count > 0 and count <= 6840, "tread budget")
	_check_mounts("arrival")
	for tag: String in SHOTS:
		var view: Array = SHOTS[tag]
		_cart.halt()
		_cart.snap_to(float(view[0]))
		await u.frames(3)
		paused = true
		_lens.look_at_from_position(_cart.to_global(view[1]), _cart.to_global(view[2]))
		_lens.fov = float(view[3])
		_lens.reset_physics_interpolation()
		_lens.force_update_transform()
		await process_frame
		_compare_row(tag)
		paused = false
	_cart.restore_state(39.0, true)
	await u.frames(2)
	var start: float = _cart.progress_m
	var forward: Vector3 = _cart.global_basis.z
	var angle: Basis = _drums.multimesh.get_instance_transform(0).basis
	for frame in 180:
		await physics_frame
		if _cart.progress_m > start + 0.84:
			break
	var sweep: float = _cart.global_basis.z.angle_to(forward)
	var rolled: Basis = _drums.multimesh.get_instance_transform(0).basis
	u.check(sweep > 0.02 and not rolled.is_equal_approx(angle), "rolling through the bend")
	u.data["turn_degrees"] = rad_to_deg(sweep)
	_check_mounts("corner")
	player.camera.make_current()
	game._set_gameplay_hud_visible(true)
	rig.queue_free()
	await u.frames(2)


func _check_mounts(tag: String) -> void:
	var local: Transform3D = _cart.global_transform.affine_inverse()
	var fitted: bool = true
	var joined: bool = true
	var clearance: float = INF
	var flange: float = 0.0
	var hub: Transform3D = _drums.multimesh.get_instance_transform(0)
	for vertex in _drums.multimesh.mesh.get_faces():
		flange = maxf(flange, absf((hub * vertex).x))
	for j in 2:
		var sign_x: float = -1.0 if j == 0 else 1.0
		var row: MultiMeshInstance3D = _steps[j]
		for i in row.multimesh.instance_count:
			var t: Transform3D = (
					local
					* row.global_transform
					* row.multimesh.get_instance_transform(i)
			)
			var desired := Vector3(sign_x * 1.344, 0.84, -2.944 + 0.52 * i)
			(
					fitted
			) = fitted and t.origin.distance_to(desired) < 0.0002 and t.basis.z.x * sign_x > 0.999
			var plate: MeshInstance3D = _cart.get_node("Cab" if i <= 3 else "Deck")
			var wall: AABB = plate.transform * plate.get_aabb()
			var seated: int = 0
			for p in t * _shoe.get_faces():
				clearance = minf(clearance, absf(p.x) - flange)
				if wall.has_point(p):
					seated += 1
			joined = joined and seated >= 4
	u.check(fitted and joined, tag + " each shoe bears on the body at the original centre")
	u.check(clearance >= 0.04, tag + " running clearance")
	u.data[tag + "_mm"] = snappedf(clearance * 1000.0, 0.01)


func _reference() -> void:
	var paint := StandardMaterial3D.new()
	paint.albedo_color = Color(0.67, 0.257, 0.091, 1)
	paint.albedo_texture = load("res://assets/v2_hall/textures/v2_iron_albedo.png")
	paint.metallic = 0.39
	paint.roughness = 0.65
	paint.uv1_scale = Vector3.ONE * 0.44
	paint.uv1_triplanar = true
	_former = BoxMesh.new()
	_former.size = Vector3(0.073, 0.246, 0.416)
	_former.material = paint


func _install(forged: bool) -> void:
	for j in 2:
		var row: MultiMeshInstance3D = _steps[j]
		var target: Transform3D = _mounts[j]
		if not forged:
			target.basis = Basis.IDENTITY
		row.transform = target
		row.reset_physics_interpolation()
		row.force_update_transform()
		row.material_override = _steel if forged else null
		row.multimesh.mesh = _shoe if forged else _former
		for i in 12:
			var t := Transform3D(Basis.IDENTITY, Vector3(0, 0, 0.52 * i))
			row.multimesh.set_instance_transform(i, _spacing[j * 12 + i] if forged else t)
	RenderingServer.force_draw(false)
	RenderingServer.force_draw(false)


func _compare_row(tag: String) -> void:
	var pose: Transform3D = _lens.global_transform
	_install(false)
	var before: Image = root.get_texture().get_image()
	var calls: int = _draw_calls()
	var budget: Vector2i = _draw_profile()
	var prior: int = _wheel_samples(before)
	_install(true)
	var after: Image = root.get_texture().get_image()
	var extra: int = _draw_calls() - calls
	var triangles: int = _draw_profile().x - budget.x
	var now: int = _wheel_samples(after)
	var changes: int = _distance(before, after)
	u.check(_lens.global_transform == pose and extra == 0, tag + " unchanged draws and camera")
	u.check(changes > 35 and triangles > 0 and triangles <= 6000, tag + " visible tread")
	if tag in ["side", "bridge", "curve"]:
		u.check(prior > 50 and now >= prior * 0.96, tag + " rolling face remains visible")
	u.data[tag] = { "calls": extra, "changes": changes, "old": prior, "wheel": now }
	if _save_pairs:
		var dest: String = u.out_dir.path_join(tag)
		u.check(before.save_jpg(dest + "_box.jpg", 0.96) == OK, tag + " prior")
		u.check(after.save_jpg(dest + "_steel.jpg", 0.96) == OK, tag + " steel")


func _wheel_samples(with_wheels: Image) -> int:
	_drums.hide()
	RenderingServer.force_draw(false)
	var absent: Image = root.get_texture().get_image()
	_drums.show()
	return _distance(with_wheels, absent)


func _distance(a: Image, b: Image) -> int:
	var changed: int = 0
	for y in range(0, a.get_height(), 2):
		for x in range(0, a.get_width(), 2):
			var d: Color = a.get_pixel(x, y) - b.get_pixel(x, y)
			if absf(d.r) + absf(d.g) + absf(d.b) > 0.047:
				changed += 1
	return changed
