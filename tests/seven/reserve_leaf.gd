extends "res://tests/seven/throw_lantern.gd"
## Compare the reserve shutter with the original red slab under the same
## camera. Drive the untouched mover on actual ticks, then test the open sill.

const REGISTRY: String = "res://game/d54/m4_reliquary/D54Reliquary.tscn"
const INSPECTION: Dictionary = {
	"Gate": [Vector3(-6.51, -3.36, 1.36), Vector3(-10.0, -3.36, 0.15)],
	"Seal": [Vector3(-8.97, -3.36, -0.32), Vector3(-10.35, -3.28, 0.03)],
	"Inside": [Vector3(-13.47, -3.36, 0.4), Vector3(-10.65, -3.25, 0.0)],
	"Corner": [Vector3(-7.92, -3.36, 2.68), Vector3(-10.36, -3.51, 0.61)],
}

var _stock: Mesh
var _crimson: Material
var _gate: AnimatableBody3D
var _leaf: MeshInstance3D
var _stop: CollisionShape3D


func _run() -> void:
	u = Util.new(self)
	if DisplayServer.get_name() == "headless" or u.out_dir.is_empty():
		push_error("Use a rendered viewport with CHECK_OUT")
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
		var low: bool = _grade == &"low"
		var width: int = _arg("width", "640" if low else "844").to_int()
		var height: int = _arg("height", "360" if low else "390").to_int()
		root.size = Vector2i(width, height)
		u.data["tier"] = _grade
		u.data["viewport"] = str(root.size)
		await game.start_induction(4)
		level = game.level
		var live: bool = is_instance_valid(level) and game.field_chapter() == 4
		u.check(live, "registry loaded")
		if live:
			await _inspect_shutter()
		game.open_main_menu()
		for i in 5:
			await RenderingServer.frame_post_draw
			await process_frame
	u.finish("RESERVE_LEAF_RESULT")


func _inspect_shutter() -> void:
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
	var ready: bool = camera.is_current() and not orders.active and not paused
	u.check(ready and game.graphics.tier == _grade, "field handover")
	u.check(stager.is_done(), "staging complete")
	_gate = level.get_node("Machines/SideDoor")
	_leaf = _gate.get_node("Leaf")
	_stop = _gate.get_node("Shape")
	u.check(_leaf.is_visible_in_tree(), "shutter visible at handover")
	if not ready:
		return
	var stock: PackedScene = load(REGISTRY)
	var plate: Dictionary = _source(stock, "Leaf")
	var shape: Dictionary = _source(stock, "Shape")
	_stock = plate[&"mesh"]
	_crimson = plate[&"material_override"]
	_check_attachment(plate, shape)
	var pose: Transform3D = camera.global_transform
	paused = true
	for label: String in INSPECTION:
		await _sight(camera, level, INSPECTION[label][0], INSPECTION[label][1])
		_exposure(label)
	await _lod_range(camera)
	await _travel(camera)
	_check_attachment(plate, shape)
	camera.global_transform = pose
	camera.force_update_transform()
	camera.reset_physics_interpolation()
	paused = false
	u.check(camera.is_current() and camera.global_transform.is_equal_approx(pose), "view restored")


func _source(stock: PackedScene, label: String) -> Dictionary:
	var state: SceneState = stock.get_state()
	var fields: Dictionary = {}
	for i in state.get_node_count():
		if String(state.get_node_path(i)).trim_prefix("./") == "Machines/SideDoor/" + label:
			for j in state.get_node_property_count(i):
				fields[state.get_node_property_name(i, j)] = state.get_node_property_value(i, j)
			break
	return fields


func _check_attachment(plate: Dictionary, shape: Dictionary) -> void:
	u.check(_gate.get_child_count() == 2 and _leaf.get_child_count() == 0, "one leaf and one stop")
	u.check(_leaf.is_in_group(&"scene_surface"), "original surface role")
	u.check(_gate.open_offset.is_equal_approx(Vector3(0.0, -3.6, 0.0)), "inherited 3.6 m stroke")
	u.check(_leaf.transform.is_equal_approx(plate[&"transform"]), "existing pivot")
	u.check(_leaf.mesh.get_aabb().is_equal_approx(_stock.get_aabb()), "original full bounds")
	u.check(_leaf.mesh.resource_path == FITTINGS_ROOT + "ReserveLeaf.tres", "actual shutter")
	u.check(_leaf.material_override.resource_path == FITTINGS_ROOT + "Livery.tres", "shared enamel")
	u.check(_leaf.mesh.get_surface_count() == 1, "one submitted surface")
	u.check(_stop.shape == shape[&"shape"] and not _stop.disabled, "original stop")
	u.check(_stop.transform.is_equal_approx(shape[&"transform"]), "original stop position")
	var box := _stop.shape as BoxShape3D
	u.check(box.size.is_equal_approx(_stock.get_aabb().size), "visual and physical profiles")


func _exposure(label: String) -> void:
	var metal: Material = _leaf.material_override
	var model: Mesh = _leaf.mesh
	_leaf.mesh = _stock
	_leaf.material_override = _crimson
	RenderingServer.force_draw(false)
	var off: Vector2i = _counts()
	var before: Image = root.get_texture().get_image()
	_leaf.mesh = model
	_leaf.material_override = metal
	RenderingServer.force_draw(false)
	var on: Vector2i = _counts()
	var after: Image = root.get_texture().get_image()
	var changed: int = 0
	var original: float = 0.0
	var painted: float = 0.0
	for y in range(0, after.get_height(), 2):
		for x in range(0, after.get_width(), 2):
			var a: Color = before.get_pixel(x, y)
			var b: Color = after.get_pixel(x, y)
			var delta: Color = b - a
			if absf(delta.r) + absf(delta.g) + absf(delta.b) > 0.047:
				changed += 1
				original += a.get_luminance()
				painted += b.get_luminance()
	u.check(on.x == off.x and on.y - off.y < 3700, label + " no extra draw")
	if label == "Clear":
		u.check(changed == 0, "no metal exposed in the open walkway")
	else:
		u.check(changed > 150, label + " visible replacement")
	if label == "Gate":
		u.check(painted > original * 1.24, "closed shutter legible against the well")
	u.data[label] = {
		"calls": [off.x, on.x],
		"primitives": [off.y, on.y],
		"changed": changed,
		"luma": [original / maxi(1, changed), painted / maxi(1, changed)],
	}
	_keep(before, label + "_old")
	_keep(after, label)


func _lod_range(camera: Camera3D) -> void:
	var costs: Array[int] = []
	for metres: float in [2.8, 10.1, 23.0]:
		await _sight(camera, _leaf, Vector3.RIGHT * metres, Vector3.ZERO)
		_leaf.hide()
		RenderingServer.force_draw(false)
		var base: Vector2i = _counts()
		_leaf.show()
		RenderingServer.force_draw(false)
		var change: Vector2i = _counts() - base
		costs.append(change.y)
		u.check(change.x > 0 and change.y > 0, "gate never disappears at %s m" % metres)
	u.check(costs[0] <= 3700 and costs[0] > 800, "full near detail")
	u.check(costs[0] >= costs[1] and costs[1] >= costs[2], "monotone triangle budget")
	if root.size.y <= 420:
		u.check(costs[1] <= 800 and costs[2] <= 160, "phone medium and far detail")
	u.data["lod"] = costs


func _travel(camera: Camera3D) -> void:
	var closed: Transform3D = _gate.global_transform
	var open: Transform3D = _gate.open_global_transform()
	var duration: float = level.get_node("Mission").door_seconds
	var expected: int = ceili(duration * Engine.physics_ticks_per_second)
	var ticks: int = 0
	var previous: float = 0.0
	var tracked: bool = true
	var middle: bool = false
	u.check(not _gate.is_open() and not _gate.is_moving(), "parked before power")
	u.check(is_equal_approx(duration, 1.2), "mission opening time")
	_gate.move_to_open(duration)
	paused = false
	for i in expected + 8:
		await physics_frame
		ticks += 1
		var progress: float = _gate.progress()
		tracked = tracked and progress >= previous and _leaf.visible
		tracked = tracked and _stop.global_transform.is_equal_approx(_leaf.global_transform)
		tracked = tracked and not _stop.disabled
		previous = progress
		if progress >= 0.5 and not middle:
			middle = true
			paused = true
			await _sight(camera, level, INSPECTION["Gate"][0], INSPECTION["Gate"][1])
			_exposure("Half")
			paused = false
		if _gate.is_open():
			break
	await u.frames(3)
	paused = true
	u.check(middle and tracked, "leaf tracks the actual moving stop")
	u.check(absi(ticks - expected) <= 3, "inherited travel time")
	u.check(_gate.is_open() and not _gate.is_moving(), "open state reached")
	u.check(open.is_equal_approx(_gate.global_transform), "fully seated")
	var bounds: AABB = _leaf.global_transform * _leaf.mesh.get_aabb()
	u.check(is_equal_approx(bounds.end.y, -5.1), "top clears the floor by 10 cm")
	u.data["ticks"] = ticks
	u.data["top"] = bounds.end.y
	await _sight(camera, level, Vector3(-7.85, -3.36, 0.16), Vector3(-10.98, -5.04, 0))
	_exposure("Clear")
	_gate.snap_closed()
	u.check(_gate.global_transform.is_equal_approx(closed), "restored closed state")
