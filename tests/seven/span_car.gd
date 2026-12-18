extends "res://tests/seven/line_fittings.gd"
## Compare the actual Afterdeck at a standstill. Only its new surface
## changes within each pair. Run dawn_pilot.gd for the moving route.
## Render with CHECK_OUT, tier=medium or tier=low and images.

const DECK_VIEWS: Dictionary = {
	"boarding": [Vector3(0, 2.7, 2.9), Vector3(0, 2.7, -1)],
	"recorder": [Vector3(-0.14, 2.79, 3.11), Vector3(0, 2.3, 1.533)],
	"bell": [Vector3(-0.34, 3.37, 1.26), Vector3(-0.1, 2.21, -0.82)],
	"story": [Vector3(-2.37, 3.83, 5.65), Vector3(0.14, 1.924, 0.56)],
	"shutter": [Vector3(0, 2.03, 3.937), Vector3(0, 1.534, 2.454)],
	"rails": [Vector3(3.906, 1.442, 3.198), Vector3(0, 1.41, 0.16)],
	"window": [Vector3(-3.343, 1.671, -2.619), Vector3(-1.14, 2.041, -1.988)],
	"cockpit": [Vector3(2.834, 1.572, -5.634), Vector3(0, 1.836, -2.68)],
	"roof": [Vector3(1.713, 4.019, -0.514), Vector3(0.11, 2.721, -2.054)],
	"running": [Vector3(-0.091, 2.7, 2.97), Vector3(-0.525, 2.493, 1.393)],
}


func _run() -> void:
	u = Util.new(self)
	if DisplayServer.get_name() == "headless" or u.out_dir.is_empty():
		push_error("A rendered viewport with CHECK_OUT is required")
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	_record = OS.get_cmdline_user_args().has("images")
	_grade = StringName(_arg("tier", "medium"))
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
		u.data["tier"] = _grade
		u.data["viewport"] = str(root.size)
		await game.start_induction(5)
		level = game.level
		var live: bool = is_instance_valid(level) and game.field_chapter() == 5
		u.check(live, "dawn loaded")
		if live:
			await _inspect_deck()
		game.open_main_menu()
		await u.frames(6)
	u.finish("SPAN_CAR_RESULT")


func _inspect_deck() -> void:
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
	u.check(released and game.graphics.tier == _grade, "first light handover")
	u.check(stager.is_done(), "station staging complete")
	var cart: Node3D = level.get_node("Track/Cart")
	var iron: Node3D = cart.get_node_or_null("Afterdeck/SpanCar")
	u.check(is_instance_valid(iron) and iron.is_visible_in_tree(), "cladding visible")
	if not released or not is_instance_valid(iron):
		return
	_inspect_shell(iron, cart)
	var seats: Node3D = cart.get_node("SeatRail")
	var pins: MultiMeshInstance3D = seats.get_node("Pins")
	var stamp: Node3D = seats.get_node("Seal")
	var step: Node3D = seats.get_node("Step")
	u.check(not stamp.visible and step.visible, "unsealed platform")
	var original: Transform3D = camera.global_transform
	var fov: float = camera.fov
	paused = true
	camera.fov = 63.0
	for label: String in DECK_VIEWS:
		var view: Array = DECK_VIEWS[label]
		var eye: Vector3 = cart.to_global(view[0])
		var aim: Vector3 = cart.to_global(view[1])
		camera.look_at_from_position(eye, aim)
		if label == "shutter":
			seats.pose(true, 0.54, false)
			u.check(stamp.visible and step.visible, "seal and step")
			u.check(pins.multimesh.visible_instance_count == 3, "half hold")
		if label == "running":
			seats.pose(true, 1.0, true)
			u.check(stamp.visible and not step.visible, "sealed and step unlit")
			u.check(pins.multimesh.visible_instance_count == 6, "six shutters")
		await _pair(iron, camera, label)
		if label == "shutter":
			_check_signals(iron, cart, camera)
	seats.restore()
	u.check(not stamp.visible and step.visible, "intake restored")
	u.check(pins.multimesh.visible_instance_count == 0, "shutters reset")
	camera.global_transform = original
	camera.fov = fov
	camera.reset_physics_interpolation()
	_last = null
	paused = false
	u.check(iron.is_visible_in_tree() and camera.is_current(), "deck camera restored")


func _inspect_shell(iron: Node3D, cart: Node3D) -> void:
	u.check(iron.get_child_count() == 1 and iron.get_script() == null, "one batch")
	var car: MeshInstance3D = iron.get_node("Cladding")
	u.check(car.get_child_count() == 0 and car.get_script() == null, "passive surface")
	u.check(car.global_transform.is_equal_approx(cart.global_transform), "cart space")
	u.check(car.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "no shadows")
	u.check(car.gi_mode == GeometryInstance3D.GI_MODE_DISABLED, "no GI")
	var paint: ShaderMaterial = car.material_override as ShaderMaterial
	u.check(paint.resource_path == FITTINGS_ROOT + "Livery.tres", "carriage lacquer")
	u.check(car.mesh.resource_path == FITTINGS_ROOT + "SpanCar.tres", "authored model")
	u.check(car.mesh.get_surface_count() == 1, "one surface")
	var arrays: Array = car.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var finishes: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var valid: bool = vertices.size() == normals.size() and vertices.size() == finishes.size()
	u.check(valid and indices.size() % 3 == 0, "indexed geometry")
	var triangles: int = roundi(float(indices.size()) / 3.0)
	u.check(triangles > 0 and triangles <= 12000, "carriage triangle budget")
	if not valid:
		return
	var aligned: float = 1.0
	var rolled: int = 0
	var worn: int = 0
	for i in range(0, indices.size(), 3):
		var a: int = indices[i]
		var b: int = indices[i + 1]
		var c: int = indices[i + 2]
		var p: Vector3 = vertices[c] - vertices[a]
		var q: Vector3 = vertices[b] - vertices[a]
		var n: Vector3 = p.cross(q).normalized()
		for k in range(i, i + 3):
			var v: int = indices[k]
			aligned = minf(aligned, n.dot(normals[v]))
			valid = valid and finishes[v].x == finishes[a].x
		if normals[a].dot(normals[b]) < 0.99 or normals[a].dot(normals[c]) < 0.99:
			rolled += 1
	for uv: Vector2 in finishes:
		valid = valid and uv.x >= 0.0 and uv.x < 10.5 and uv.y > 0.0 and uv.y <= 1.201
		if uv.y > 1.1:
			worn += 1
	u.check(valid, "uniform coating per face, no live lamps")
	u.check(aligned > 0.83 and rolled > 2000, "smooth fillets with outward normals")
	u.check(worn > 200, "scuffs follow exposed edges")
	u.data["SpanCar"] = {
		"triangles": triangles,
		"rolled_faces": rolled,
		"worn_vertices": worn,
		"normal_min_dot": aligned,
	}


func _check_signals(iron: Node3D, cart: Node3D, camera: Camera3D) -> void:
	# Sample the real lenses against the exact matching pose before mounting
	# the cladding. The dark shutters must also stay visible during the hold.
	var size: Vector2 = camera.get_viewport().get_visible_rect().size
	iron.hide()
	RenderingServer.force_draw(false)
	var off: Image = root.get_texture().get_image()
	iron.show()
	RenderingServer.force_draw(false)
	var on: Image = root.get_texture().get_image()
	var marks: Array[Vector3] = [Vector3(-0.081, 1.454, 2.559)]
	for i in 6:
		var depth: float = 2.579 if i < 3 else 2.5475
		marks.append(Vector3(-0.47 + 0.188 * i, 1.89, depth))
	for spot: Vector3 in marks:
		var uv: Vector2 = camera.unproject_position(cart.to_global(spot)) / size
		var x: int = roundi(uv.x * on.get_width())
		var y: int = roundi(uv.y * on.get_height())
		var visible: bool = Rect2i(Vector2i.ZERO, on.get_size()).grow(-2).has_point(Vector2i(x, y))
		u.check(visible, "lens in sampled frame")
		if not visible:
			continue
		var largest: float = 0.0
		for row in range(y - 1, y + 2):
			for column in range(x - 1, x + 2):
				var d: Color = on.get_pixel(column, row) - off.get_pixel(column, row)
				largest = maxf(largest, absf(d.r) + absf(d.g) + absf(d.b))
		u.check(largest <= 0.048, "seal and pin pixels unaffected")
