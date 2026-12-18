extends "res://tests/seven/west_mouth.gd"
## Use the four original gate callbacks with the player on the yard side.
## Inspect all three warning cells and the raised panel from the same eye.
## Pass images=on to keep the actual first-person frames and range test.

const METAL: String = "res://assets/client/greyline/fittings/"
const EYES := {
	"E1": Vector3(24.17, 0.015, 59.48),
	"E2": Vector3(24.17, 0.015, -6.52),
	"W1": Vector3(-24.15, 0.015, -22.5),
	"N1": Vector3(19.41, 0.015, -38.19),
}
const CELLS: Array[float] = [-0.182, 0.0, 0.182]
const MODELS := {
	"PortHead": "YardPortHead",
	"Shutter/Panel": "YardPortLeaf",
	"Lamp": "DraftLens",
}
var _family: Dictionary[String, Mesh] = {}
var _circuits: Array[Material] = []
var _render: bool


func _run() -> void:
	await _enter_phone()
	game.settings.can_save = false
	_render = DisplayServer.get_name() != "headless"
	_photos = _render and _arg("images", "off") == "on"
	var tier := StringName(_arg("tier", "medium"))
	game.graphics.apply(tier)
	await load("res://tests/seven/night_ticket.gd").open(game)
	if await _arrive(3):
		u.data["chapter"] = game.field_chapter()
		u.data["tier"] = game.graphics.tier
		u.check(game.graphics.tier == tier, "requested quality")
		_inspect_route()
		for key: String in EYES:
			await _inspect_port(key)
		u.check(_family.size() == 3 and _circuits.size() == 4, "common parts and isolated glass")
		_closed("after inspection")
		game.open_main_menu()
		await u.frames(5)
	u.finish("YARD_PORT_RESULT")


func _register(gate: Node3D, key: String) -> void:
	var lamp: MeshInstance3D = gate.get_node("Lamp")
	var panel: MeshInstance3D = gate.get_node("Shutter/Panel")
	var body: StaticBody3D = gate.get_node("Shutter/Body")
	var shape: BoxShape3D = body.get_node("Shape").shape
	var liner: MeshInstance3D = gate.get_node("PortHead")
	var glass := lamp.material_override as StandardMaterial3D
	u.check(
			glass.resource_local_to_scene
			and glass.vertex_color_use_as_albedo
			and not glass in _circuits,
			key + " independent transmission"
	)
	_circuits.append(glass)
	u.check(
			shape.size.is_equal_approx(Vector3(5.8, 3.4, 0.3)) and body.collision_layer == 1,
			key + " original stop"
	)
	u.check(liner.cast_shadow == 0 and liner.get_script() == null, key + " stationary metalwork")
	u.check(
			panel.material_override.resource_path == METAL + "Livery.tres"
			and panel.material_override == liner.material_override,
			key + " common enamel"
	)
	for band: String in ["Slat_8", "Slat_17", "Slat_26"]:
		u.check(not gate.get_node("Shutter/" + band).visible, key + " folded into plate " + band)
	for path: String in MODELS:
		var part: MeshInstance3D = gate.get_node(path)
		var file: String = MODELS[path]
		u.check(
				part.is_visible_in_tree() and part.mesh.resource_path == METAL + file + ".tres",
				key + " fitted " + file
		)
		if _family.has(file):
			u.check(_family[file] == part.mesh, key + " reuses " + file)
		else:
			u.check(part.mesh.get_surface_count() == 1, file + " one surface")
			_family[file] = part.mesh
			_limits(part, file)


func _limits(part: MeshInstance3D, file: String) -> void:
	var arrays: Array = part.mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var legal: bool = points.size() > 0
	for point: Vector3 in points:
		match file:
			"YardPortLeaf":
				(
						legal
				) = (
						legal
						and absf(point.z) <= 0.15
						and absf(point.y) <= 1.7001
						and absf(point.x) <= 2.901
				)
			"YardPortHead":
				if point.z < 0.0:
					legal = legal and point.z < -3.419
				else:
					legal = legal and point.z > 0.45 and (point.y >= 3.4 or absf(point.x) >= 2.5)
			"DraftLens":
				legal = legal and point.z >= -0.125 and absf(point.y) < 0.125
	var limits := { "YardPortLeaf": 2650, "YardPortHead": 3100, "DraftLens": 280 }
	var ceiling: int = limits[file]
	u.check(legal and indices.size() <= ceiling * 3, file + " travel and triangle budget")


func _ray(a: Vector3, b: Vector3) -> String:
	var query := PhysicsRayQueryParameters3D.create(a, b, 1)
	var contact: Dictionary = player.get_world_3d().direct_space_state.intersect_ray(query)
	return "" if contact.is_empty() else String(level.get_path_to(contact.collider))


func _inspect_port(key: String) -> void:
	mission._reset_gates()
	mission._queue.clear()
	var path: String = "Gates/Gate" + key
	var gate: Node3D = level.get_node(path)
	var shutter: Node3D = gate.get_node("Shutter")
	var panel: MeshInstance3D = shutter.get_node("Panel")
	var body: StaticBody3D = shutter.get_node("Body")
	var lamp: MeshInstance3D = gate.get_node("Lamp")
	var glass := lamp.material_override as StandardMaterial3D
	var cage: MeshInstance3D = gate.get_node("PortHead")
	var camera: Camera3D = player.camera
	var start: Transform3D = cage.global_transform
	var marker: Transform3D = lamp.global_transform
	var toe: Vector3 = panel.global_position
	player.global_position = EYES[key]
	player.velocity = Vector3.ZERO
	_face(gate.global_position + Vector3(0, 1.85, 0))
	await u.frames(8)
	_register(gate, key)
	var eye: Vector3 = camera.global_position
	var target: Vector3 = gate.get_node("Spawn").global_position + Vector3.UP * 1.55
	for x: float in CELLS:
		var p: Vector3 = lamp.to_global(Vector3(x, -0.028, -0.122))
		u.check(_ray(eye, p).is_empty(), key + " optic faces the yard")
	u.check(_ray(eye, target) == path + "/Shutter/Body", key + " held by shutter")
	if _render and key == "W1":
		await _costs(camera, cage, panel, lamp)
	var cold: Array[float] = await _cells(key + "_closed", camera, lamp)
	mission._send_raiders(&"yard", "../" + path, 1, 0.0)
	var next: Dictionary = mission._queue[-1]
	u.check(
			is_equal_approx(next["at"] - mission._clock, mission.warn_seconds)
			and next["gate"] == "../" + path,
			key + " warning cue unchanged"
	)
	u.check(body.collision_layer == 0 and glass.albedo_color.r > 0.99, key + " active alert")
	for peer: String in EYES:
		if key != peer:
			var other: MeshInstance3D = level.get_node("Gates/Gate" + peer + "/Lamp")
			var paint := other.material_override as StandardMaterial3D
			u.check(paint.albedo_color.r < 0.4, key + " other gate remains cold " + peer)
	var previous: float = 0.0
	var lifted: Array[float] = []
	var continuous: bool = true
	for frame in 160:
		await physics_frame
		var y: float = panel.global_position.y - toe.y
		continuous = continuous and y >= previous - 0.0001 and y <= 3.1001
		continuous = continuous and absf(body.global_position.y - y) < 0.0001
		previous = y
		if _render and lifted.is_empty() and shutter.progress() >= 0.49:
			lifted = await _cells(key + "_lift", camera, lamp)
		if shutter.is_open():
			break
	await u.frames(4)
	u.check(
			continuous and is_equal_approx(previous, 3.1) and shutter.is_open(),
			key + " full travel"
	)
	u.check(_ray(eye, target).is_empty(), key + " open passage")
	u.check(
			cage.global_transform.is_equal_approx(start)
			and lamp.global_transform.is_equal_approx(marker),
			key + " fixed housing"
	)
	var hot: Array[float] = await _cells(key + "_raised", camera, lamp)
	if _render:
		for i in CELLS.size():
			var rise: float = minf(hot[i], lifted[i]) - cold[i]
			u.check(rise > 0.2 and hot[i] > 0.49, key + " cell %d visible during dispatch" % i)
	u.data[key] = { "eye": str(eye), "stroke": previous, "cold": cold, "lift": lifted, "hot": hot }
	mission._reset_gates()
	await u.frames(4)
	u.check(not shutter.is_open() and glass.albedo_color.r < 0.4, key + " warning reset")
	u.check(
			body.collision_layer == 1 and _ray(eye, target) == path + "/Shutter/Body",
			key + " shut"
	)


func _cells(label: String, camera: Camera3D, lamp: MeshInstance3D) -> Array[float]:
	var result: Array[float] = []
	if not _render:
		return result
	await RenderingServer.frame_post_draw
	var image: Image = root.get_texture().get_image()
	if _photos:
		u.check(image.save_png(u.out_dir.path_join(label + ".png")) == OK, label + " captured")
	var scale: Vector2 = Vector2(image.get_size()) / root.get_visible_rect().size
	for cell: float in CELLS:
		var mark: Vector3 = lamp.to_global(Vector3(cell, -0.028, -0.122))
		var center := Vector2i(camera.unproject_position(mark) * scale)
		var red: float = 0.0
		if Rect2i(Vector2i.ZERO, image.get_size()).grow(-2).has_point(center):
			for x in range(center.x - 1, center.x + 2):
				for y in range(center.y - 1, center.y + 2):
					var c: Color = image.get_pixel(x, y)
					if c.r > 2 * c.g and c.r > 2 * c.b:
						red += c.r
		result.append(red / 9.0)
	return result


func _costs(
		camera: Camera3D,
		cage: MeshInstance3D,
		sheet: MeshInstance3D,
		lamp: MeshInstance3D
) -> void:
	var origin: Transform3D = camera.global_transform
	var prices: Array[int] = []
	paused = true
	for distance: float in [3.3, 14.5, 42.0]:
		var target: Vector3 = sheet.global_position + Vector3.UP * 0.61
		camera.look_at_from_position(target + Vector3.RIGHT * distance, target)
		camera.force_update_transform()
		camera.reset_physics_interpolation()
		await process_frame
		RenderingServer.force_draw(false)
		var kind: int = Viewport.RENDER_INFO_TYPE_VISIBLE
		var total: int = root.get_render_info(kind, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)
		if _photos:
			var image: Image = root.get_texture().get_image()
			var path: String = u.out_dir.path_join("W1_range_%d.jpg" % roundi(distance))
			u.check(image.save_jpg(path, 0.94) == OK, "range capture")
		for part: MeshInstance3D in [cage, sheet, lamp]:
			part.hide()
		RenderingServer.force_draw(false)
		prices.append(total - root.get_render_info(kind, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME))
		for part: MeshInstance3D in [cage, sheet, lamp]:
			part.show()
	camera.global_transform = origin
	camera.reset_physics_interpolation()
	paused = false
	await u.frames(4)
	u.check(
			prices[0] > prices[1] and prices[1] > prices[2] and prices[2] > 0,
			"three distance levels"
	)
	u.check(prices[0] <= 6030 and prices[1] < 1750 and prices[2] < 250, "gate mobile budget")
	u.data["faces"] = prices
