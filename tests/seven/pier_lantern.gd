extends "res://tests/seven/line_fittings.gd"
## Render the two original rows of box lamps and their profiled replacements
## from the same stopped camera. The amber core must remain legible at dusk.

const VIEWS: Dictionary = {
	"pier": [Vector3(1.96, 1.84, -36), Vector3(3.803, 0.71, -33.716), 34.0],
	"zenith": [Vector3(3.63, 2.64, -33.94), Vector3(3.803, 0.85, -33.716), 43.0],
	"fall": [Vector3(0, 2.92, -41.8), Vector3(0, 0.2, -28), 59.0],
	"window": [Vector3(49.83, 1.05, -50.98), Vector3(51.21, 0.43, -52.805), 34.0],
	"last": [Vector3(51.84, 2.956, -49.14), Vector3(51.21, 0.44, -47.195), 51.0],
	"dusk": [Vector3(49.83, 1.05, -50.98), Vector3(51.21, 0.43, -52.805), 34.0],
}

var _lamps: MultiMeshInstance3D
var _north: MultiMesh
var _way: MultiMesh
var _anchors: Array[Transform3D] = []
var _locators: Array[Color] = []


func _run() -> void:
	u = Util.new(self)
	if DisplayServer.get_name() == "headless" or u.out_dir.is_empty():
		push_error("Use a rendered viewport and CHECK_OUT to inspect the pier lanterns.")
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
		root.size = Vector2i(_arg("width", "844").to_int(), _arg("height", "390").to_int())
		game.settings.can_save = false
		game.graphics.apply(_grade)
		game.touch.force_visible = true
		await load("res://tests/seven/night_ticket.gd").open(game)
		await game.start_induction(5)
		level = game.level
		u.check(game.field_chapter() == 5, "dawn loaded")
		await _inspect()
		game.open_main_menu()
		await u.frames(6)
	u.finish("PIER_LANTERN_RESULT")


func _inspect() -> void:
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
	await u.frames(8)
	u.check(stager.is_done() and not paused and not orders.active, "active platform")
	var hall: Node3D = level.get_node("SignalHouse")
	_lamps = hall.get_node("PierLanterns")
	_north = hall.get_node("NorthSignal").multimesh
	_way = hall.get_node("Viaduct").multimesh
	_verify_layout()
	var rig: Node3D = load("res://tests/induction/field_visual.tscn").instantiate()
	level.add_child(rig)
	var camera: Camera3D = rig.get_node("Camera")
	camera.make_current()
	game._set_gameplay_hud_visible(false)
	var road: Node3D = level.get_node("DepartureRoad")
	var hinge: Node3D = level.get_node("Bridge")
	var leaf: Node3D = hinge.get_node("Leaf")
	var sun: DirectionalLight3D = level.get_node("Lights/Sun")
	var original: bool = sun.visible
	var env: WorldEnvironment = level.get_node("WorldEnvironment")
	paused = true
	hinge.snap_open()
	road.pose(true, true, true, true, true)
	u.data["tier"] = game.graphics.tier
	u.data["viewport"] = str(root.size)
	for label: String in VIEWS:
		if label == "fall":
			leaf.snap_open()
		if label == "dusk":
			var dim: Environment = env.environment.duplicate()
			dim.ambient_light_energy = 0.035
			dim.background_energy_multiplier = 0.12
			camera.environment = dim
			sun.hide()
		var view: Array = VIEWS[label]
		camera.fov = float(view[2])
		camera.look_at_from_position(view[0], view[1])
		await _sample(camera, label)
	sun.visible = original
	camera.environment = null
	leaf.snap_closed()
	hinge.snap_closed()
	road.pose(false, false, false, false, false)
	game.player.camera.make_current()
	game._set_gameplay_hud_visible(true)
	rig.queue_free()
	paused = false
	await u.frames(3)
	u.check(game.player.camera.is_current() and _lamps.visible, "game camera and lamps restored")


func _verify_layout() -> void:
	var batch: MultiMesh = _lamps.multimesh
	var faces: int = roundi(batch.mesh.get_faces().size() / 3.0)
	u.check(batch.mesh.resource_path == FITTINGS_ROOT + "PierLantern.tres", "single cast")
	u.check(batch.instance_count == 28 and faces * 28 <= 12000, "all fixtures in one batch")
	u.check(_north.instance_count == 416 and _way.instance_count == 814, "source IDs stable")
	u.check(_lamps.cast_shadow == 0 and _lamps.get_child_count() == 0, "no lights or shadow pass")
	for i in batch.instance_count:
		var t: Transform3D = batch.get_instance_transform(i)
		var mm: MultiMesh = _north if i < 4 else _way
		var shoe: int = _index(i)
		var foot: Transform3D = mm.get_instance_transform(shoe)
		var slit: Transform3D = mm.get_instance_transform(shoe + 1)
		_anchors.append(foot)
		_anchors.append(slit)
		_locators.append(mm.get_instance_custom_data(shoe + 1))
		u.check(_locators.back().a < 0.30, "dim locator window %d" % i)
		var source := Vector2(foot.origin.x, foot.origin.z)
		var base := Vector2(t.origin.x, t.origin.z)
		var cap: float = 1.0395 if i < 4 else 0.6715
		var top: Vector3 = t * Vector3.UP
		u.check(source.distance_to(base) < 0.001, "same station %d" % i)
		u.check(absf(top.y - cap) < 0.001, "original cap height %d" % i)
		u.check(foot.basis.y.length() < 0.08 and slit.basis.x.length() < 0.07, "thin seats %d" % i)
		if i < 4:
			var post: Transform3D = mm.get_instance_transform(shoe - 1)
			var bottom: float = foot.origin.y - 0.5 * foot.basis.y.length()
			var lap: float = post.origin.y + post.basis.y.length() * 0.5 - bottom
			u.check(lap > 0.0 and lap < 0.015, "load on pier %d" % i)
	u.data["triangles"] = faces * batch.instance_count


func _index(i: int) -> int:
	if i < 4:
		return (171 if i < 2 else 365) + (i % 2) * 10
	return (335 if i < 16 else 694) + ((i - 4) % 12) * 2


func _pose_lamps(cast: bool) -> void:
	_lamps.visible = cast
	for i in 28:
		var mm: MultiMesh = _north if i < 4 else _way
		var shoe: int = _index(i)
		if cast:
			mm.set_instance_transform(shoe, _anchors[2 * i])
			mm.set_instance_transform(shoe + 1, _anchors[2 * i + 1])
			mm.set_instance_custom_data(shoe + 1, _locators[i])
			continue
		var p: Vector3 = _anchors[2 * i].origin
		var size := Vector3(0.68, 0.881, 0.729) if i < 4 else Vector3(0.625, 0.601, 0.449)
		var lens := Vector3(0.472, 0.139, 0.54) if i < 4 else Vector3(0.388, 0.089, 0.34)
		p.y = 0.53 if i < 4 else 0.319
		mm.set_instance_transform(shoe, Transform3D(Basis.from_scale(size), p))
		p.y = 0.97 if i < 4 else 0.627
		mm.set_instance_transform(shoe + 1, Transform3D(Basis.from_scale(lens), p))
		mm.set_instance_custom_data(shoe + 1, Color(1.0, 0.363, 0.058, 1.54))


func _sample(camera: Camera3D, label: String) -> void:
	camera.force_update_transform()
	camera.reset_physics_interpolation()
	await process_frame
	var pose: Transform3D = camera.global_transform
	_pose_lamps(false)
	RenderingServer.force_draw(false)
	var off: Vector2i = _counts()
	var before: Image = root.get_texture().get_image()
	_pose_lamps(true)
	RenderingServer.force_draw(false)
	var cost: Vector2i = _counts() - off
	var after: Image = root.get_texture().get_image()
	u.check(cost.x == 1 and cost.y == u.data["triangles"], label + " one visible draw")
	u.check(pose.is_equal_approx(camera.global_transform), label + " lens fixed")
	var changed: int = 0
	var warm: int = 0
	for y in range(0, after.get_height(), 2):
		for x in range(0, after.get_width(), 2):
			var pixel: Color = after.get_pixel(x, y)
			if absf(pixel.g - before.get_pixel(x, y).g) > 0.035:
				changed += 1
				if pixel.r > 0.69 and pixel.g > 0.27 and pixel.g > pixel.b + 0.09:
					warm += 1
	u.check(changed > 35, label + " visible change")
	u.check(warm > 5, label + " amber core")
	if label == "window" or label == "dusk":
		_check_glass(after, label)
	u.data[label] = { "calls": cost.x, "changed": changed, "warm": warm }
	if _record:
		var dest: String = u.out_dir.path_join(label)
		u.check(before.save_jpg(dest + "_box.jpg", 0.96) == OK, label + " source frame")
		u.check(after.save_jpg(dest + "_lamp.jpg", 0.96) == OK, label + " finished frame")


## Sample inside the sleeve and either side of the lower rim. These two
## shots share the same vertical FOV regardless of the display aspect.
func _check_glass(image: Image, label: String) -> void:
	var core: Color = _patch(image, Vector2(0, 17))
	var amber: Color = _patch(image, Vector2(-22, 27))
	var slot: Color = _patch(image, Vector2(22, 69))
	var rib: Color = _patch(image, Vector2(-38, 31))
	u.check(core.r > 0.85 and core.g > 0.82 and core.b > 0.64, label + " pale filament")
	u.check(amber.r > 0.68 and amber.r > amber.g + 0.19, label + " amber sleeve")
	u.check(core.g > amber.g + 0.23 and slot.r < 0.60, label + " distinct core and locator")
	u.check(rib.r > 0.08 and rib.r < amber.r, label + " visible cage on the unlit side")
	u.data[label + "_swatches"] = [
		core.to_html(false),
		amber.to_html(false),
		slot.to_html(false),
		rib.to_html(false),
	]


func _patch(image: Image, offset: Vector2) -> Color:
	var size := Vector2(image.get_size())
	var centre := Vector2i(size * 0.5 + offset * (size.y / 390.0))
	var sample := Color(0, 0, 0, 0)
	for y in range(centre.y - 2, centre.y + 3):
		for x in range(centre.x - 2, centre.x + 3):
			sample += image.get_pixel(x, y)
	return sample / 25.0
