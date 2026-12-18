extends "res://tests/seven/throw_lantern.gd"
## Inspect each supply gate against the inherited room on the same frame.
## The level owns the warning, the moving stop and the timed spawn record.

const MAP: String = "res://game/d54/m5_dawn/D54Dawn.tscn"
const FACES: Dictionary = {
	"WallN": "North",
	"WallS": "South",
	"WallE": "East",
	"Roof": "Roof",
}
const VIEWS: Dictionary = {
	"Lintel": [Vector3(22.1, 1.51, -6.2), Vector3(27.21, 1.79, -6.0)],
	"Wall": [Vector3(25.8, 1.56, -5.8), Vector3(27.9, 1.79, -6.0)],
	"Cross": [Vector3(25.8, 1.47, -7.4), Vector3(25.9, 1.69, -3.5)],
	"Return": [Vector3(25.31, 1.12, -4.13), Vector3(26.91, 2.16, -8.5)],
	"Throat": [Vector3(26.83, 1.84, -6.76), Vector3(27.93, 2.31, -7.1)],
	"Roof": [Vector3(24.81, 1.34, -5.97), Vector3(26.28, 3.81, -6.0)],
	"Floor": [Vector3(23.09, 1.52, -5.93), Vector3(25.22, 0.04, -6.0)],
	"Run": [Vector3(24.38, 1.29, -5.68), Vector3(22.96, 1.63, -7.96)],
	"Reverse": [Vector3(27.28, 1.63, -5.02), Vector3(22.5, 1.82, -6.04)],
}

var _source: SceneState
var _faces: Dictionary
var _retired: Array[MeshInstance3D] = []
var _family: Dictionary
var _guide: MeshInstance3D


func _run() -> void:
	u = Util.new(self)
	if DisplayServer.get_name() == "headless" or u.out_dir.is_empty():
		push_error("A rendered viewport and CHECK_OUT are required")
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
	u.check(not game.boot_loading(), "boot completed")
	if not game.boot_loading():
		var low: bool = _grade == &"low"
		var width: int = _arg("width", "640" if low else "844").to_int()
		var height: int = _arg("height", "360" if low else "390").to_int()
		root.size = Vector2i(width, height)
		u.data["viewport"] = str(root.size)
		game.settings.can_save = false
		game.graphics.apply(_grade)
		u.data["tier"] = _grade
		await load("res://tests/seven/night_ticket.gd").open(game)
		await game.start_induction(5)
		level = game.level
		u.check(game.field_chapter() == 5, "dawn loaded")
		if game.field_chapter() == 5:
			await _inspect_rooms()
		game.open_main_menu()
		for i in 5:
			await RenderingServer.frame_post_draw
			await process_frame
	u.finish("DRAFT_ROOM_RESULT")


func _inspect_rooms() -> void:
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
	u.check(stager.is_done() and not paused and not orders.active, "active courtyard")
	u.check(game.graphics.tier == _grade, "requested quality")
	mission = level.get_node("Mission")
	mission.set_physics_process(false)
	mission.set_process(false)
	var lens_rig: Node3D = load("res://tests/induction/field_visual.tscn").instantiate()
	level.add_child(lens_rig)
	var camera: Camera3D = lens_rig.get_node("Camera")
	camera.fov = 65.0
	camera.make_current()
	game._set_gameplay_hud_visible(false)
	paused = true
	_source = (load(MAP) as PackedScene).get_state()
	await process_frame
	await _inspect_room(camera, "GateE", -6)
	await _inspect_room(camera, "GateSE", 14)
	u.check(_family.size() == 7, "two intakes from seven meshes")
	paused = false
	game.player.camera.make_current()
	lens_rig.queue_free()


func _inherited(path: String) -> Dictionary:
	var fields: Dictionary = {}
	for i in _source.get_node_count():
		if String(_source.get_node_path(i)).trim_prefix("./") == path:
			for j in _source.get_node_property_count(i):
				fields[_source.get_node_property_name(i, j)] = _source.get_node_property_value(i, j)
			break
	return fields


func _register_plate(path: String, family: String) -> void:
	var part: MeshInstance3D = level.get_node(path)
	var source: Dictionary = _inherited(path)
	var box: AABB = part.mesh.get_aabb()
	var slab: Mesh = source[&"mesh"]
	var origin: Transform3D = source[&"transform"]
	u.check(part.transform.is_equal_approx(origin), path + " original centre")
	var role: StringName = &"scene_ground" if family == "Floor" else &"scene_surface"
	u.check(part.is_visible_in_tree() and part.is_in_group(role), path + " staged")
	u.check(part.mesh.get_surface_count() == 1, path + " single surface")
	u.check(
			part.mesh.resource_path == FITTINGS_ROOT + "Draft" + family + ".tres",
			path + " casting"
	)
	u.check(part.material_override.resource_path == FITTINGS_ROOT + "Livery.tres", path + " finish")
	u.check(box.get_center().length() < 0.0001, path + " centred")
	if family != "Shutter":
		u.check(box.size.distance_to(slab.get_aabb().size) < 0.0001, path + " same envelope")
	if family != "Roof":
		var shape: CollisionShape3D = (
				part.get_node("../Body/Shape") if family == "Shutter"
				else part.get_node("Collision/Shape")
		)
		u.check(shape.global_transform.is_equal_approx(part.global_transform), path + " stop")
		var stop := shape.shape as BoxShape3D
		u.check(box.size.distance_to(stop.size) < 0.0001, path + " within solid")
	if _family.has(family):
		u.check(part.mesh == _family[family], path + " reused")
	_family[family] = part.mesh
	_faces[part] = [slab, source[&"material_override"], part.mesh, part.material_override]


func _check_guide(gate: Node3D) -> void:
	_guide = gate.get_node("DraftRunner")
	u.check(_guide.mesh.resource_path == FITTINGS_ROOT + "DraftRunner.tres", "original guides")
	u.check(_guide.cast_shadow == 0 and _guide.visibility_range_end == 12.0, "near guide only")
	u.check(_guide.get_child_count() == 0 and _guide.mesh.get_surface_count() == 1, "one surface")
	if _family.has("Runner"):
		u.check(_guide.mesh == _family["Runner"], "shared return casting")
	_family["Runner"] = _guide.mesh
	var arrays: Array = _guide.mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var clear: bool = true
	for p: Vector3 in points:
		var v: Vector3 = _guide.transform * p
		clear = clear and v.y >= -0.001 and v.y <= 3.601 and absf(v.z - 0.5) < 0.951
		clear = clear and (absf(v.x) >= 1.951 or (v.y > 3.55 and absf(v.z) > 0.22))
	u.check(clear, "both returns outside the moving shutter envelope")


func _inspect_room(camera: Camera3D, key: String, z: int) -> void:
	_faces.clear()
	_retired.clear()
	var gate: Node3D = level.get_node("Gates/" + key)
	var shutter: Node3D = gate.get_node("Shutter")
	var panel: MeshInstance3D = shutter.get_node("Panel")
	var light: MeshInstance3D = gate.get_node("Lamp")
	var vent: MeshInstance3D = level.get_node("Gates/AlcoveWallE_%d" % z)
	var spawn: Node3D = gate.get_node("Spawn")
	var start := Vector3(25.5, 0, z)
	u.check(spawn.global_position.distance_to(start) < 0.0001, key + " spawn axis")
	u.check(shutter.open_offset.is_equal_approx(Vector3(0, 3.1, 0)), key + " stroke")
	u.check(not shutter.is_open() and not shutter.is_moving(), key + " initially closed")
	u.check(light.is_visible_in_tree() and _lamp_gain(light) == 1.0, key + " quiet lamp")
	_check_guide(gate)
	_register_plate("Gates/" + key + "/Shutter/Panel", "Shutter")
	_register_plate("Generated/Navigation/Geometry/Ground/AlcoveFloor_%d" % z, "Floor")
	for role: String in FACES:
		_register_plate("Gates/Alcove" + role + "_%d" % z, FACES[role])
	for n in [8, 17, 26]:
		var bar: MeshInstance3D = shutter.get_node("Slat_%d" % n)
		u.check(not bar.visible, key + " no duplicate strap %d" % n)
		_retired.append(bar)
	var approach := Vector3(17.79, 1.54, z - 0.235)
	var target := Vector3(22.5, 1.91, z)
	if z < 0:
		await _lod_cost(camera, panel, "door")
		await _lod_cost(camera, vent, "rotor")
	await _sight(camera, level, approach, target)
	_exposure(key + "_closed", true)
	await _travel(camera, gate, approach, target, start)
	if z < 0:
		for label: String in VIEWS:
			await _sight(camera, level, VIEWS[label][0], VIEWS[label][1])
			_exposure(label, false)
	else:
		await _sight(camera, level, Vector3(24.55, 1.49, 13.6), Vector3(27.99, 1.96, 14.2))
		_exposure("South", false)
	mission._reset_gates()
	u.check(shutter.get_node("Body").collision_layer == 1, key + " restored barrier")
	u.check(_lamp_gain(light) == 1.0 and not shutter.is_open(), key + " cold reset")
	u.check(is_equal_approx(panel.global_position.y, 1.7), key + " restored panel")


func _lamp_gain(lamp: MeshInstance3D) -> float:
	var mat := lamp.material_override as StandardMaterial3D
	return mat.emission_energy_multiplier


func _travel(camera: Camera3D, gate: Node3D, eye: Vector3, target: Vector3, start: Vector3) -> void:
	var key: String = gate.name
	var shutter: Node3D = gate.get_node("Shutter")
	var stop: CollisionShape3D = shutter.get_node("Body/Shape")
	var plate: MeshInstance3D = shutter.get_node("Panel")
	var lamp: MeshInstance3D = gate.get_node("Lamp")
	var duration: float = mission.warn_seconds
	u.check(is_equal_approx(duration, 1.25), key + " warning time")
	mission._send_gate(&"lever", "../Gates/" + key, 1, &"elite", 0.0)
	u.check(_lamp_gain(lamp) == 4.0 and lamp.is_visible_in_tree(), key + " red warning")
	u.check(shutter.get_node("Body").collision_layer == 0, key + " collision released")
	var ticket: Dictionary = mission._queue[-1]
	u.check(ticket["pos"].distance_to(start) < 0.0001, key + " spawn order")
	u.check(is_equal_approx(ticket["at"] - mission._clock, duration), key + " interrupt lead")
	var ticks: int = 0
	var tracked: bool = true
	var half: bool = false
	var previous: float = 1.7
	while ticks < 90 and shutter.is_moving():
		shutter._physics_process(1.0 / 60.0)
		ticks += 1
		tracked = tracked and stop.global_transform.is_equal_approx(plate.global_transform)
		tracked = tracked and plate.global_position.y >= previous - 0.0001
		previous = plate.global_position.y
		if shutter.progress() >= 0.5 and not half:
			half = true
			shutter.reset_physics_interpolation()
			await _sight(camera, level, eye, target)
			_exposure(key + "_half", false)
	u.check(half and tracked and shutter.is_open(), key + " tracks the physical panel")
	u.check(absi(ticks - roundi(duration * 60)) <= 1, key + " completes on time")
	var sill: AABB = plate.global_transform * plate.mesh.get_aabb()
	u.check(is_equal_approx(sill.position.y, 3.1), key + " passage open")
	shutter.reset_physics_interpolation()
	await _sight(camera, level, eye, target)
	_exposure(key + "_open", false)


func _lod_cost(camera: Camera3D, item: MeshInstance3D, label: String) -> void:
	var costs: Array[int] = []
	var calls: Array = []
	var pair: Array = _faces[item]
	for metres: float in [2.8, 13.8, 37.0]:
		var p: Vector3 = item.global_position
		await _sight(camera, level, p + Vector3.LEFT * metres, p)
		RenderingServer.force_draw(false)
		item.hide()
		RenderingServer.force_draw(false)
		var before: Vector2i = _counts()
		# Visible call counts include the additional light passes at this
		# gate. Compare the old block in the same frame, separately from
		# the submitted triangle count and each mesh's one actual surface.
		item.mesh = pair[0]
		item.material_override = pair[1]
		item.show()
		RenderingServer.force_draw(false)
		var old: Vector2i = _counts() - before
		item.mesh = pair[2]
		item.material_override = pair[3]
		RenderingServer.force_draw(false)
		var cost: Vector2i = _counts() - before
		costs.append(cost.y)
		calls.append([old.x, cost.x])
		u.check(cost.x > 0 and cost.x <= old.x and cost.y > 0, label + " passes at %s m" % metres)
	u.data[label] = costs
	u.data[label + "_calls"] = calls
	u.check(costs[0] >= costs[1] and costs[1] >= costs[2], label + " monotone detail")
	if root.size.y <= 420:
		u.check(costs[0] > 1100 and costs[1] < 520 and costs[2] < 160, label + " phone budget")


func _exchange(original: bool) -> void:
	_guide.hide()
	for part: MeshInstance3D in _faces:
		var pair: Array = _faces[part]
		part.mesh = pair[0 if original else 2]
		part.material_override = pair[1 if original else 3]
	for bar: MeshInstance3D in _retired:
		bar.visible = original


func _exposure(label: String, closed: bool) -> void:
	_exchange(true)
	RenderingServer.force_draw(false)
	var off: Vector2i = _counts()
	var before: Image = root.get_texture().get_image()
	var bars := Vector2i.ZERO
	if closed:
		for bar: MeshInstance3D in _retired:
			bar.hide()
		RenderingServer.force_draw(false)
		bars = off - _counts()
	_exchange(false)
	RenderingServer.force_draw(false)
	var basic: Vector2i = _counts()
	_guide.show()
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
	u.check(changed > 512, label + " visible frame")
	u.check(basic.x <= off.x and on.y - off.y < 6500, label + " within draw budget")
	u.check(on.x - basic.x <= 1 and on.y - basic.y <= 204, label + " guide budget")
	if closed:
		u.check(bars.y == 36 and bars.x >= 3, label + " replaces three full straps")
		u.check(on.x <= off.x - 2, label + " net draw reduction")
	u.data[label] = {
		"calls": [off.x, on.x],
		"straps": [bars.x, bars.y],
		"guide": [on.x - basic.x, on.y - basic.y],
		"primitives": [off.y, on.y],
		"changed": changed,
		"luma": [original / maxi(1, changed), painted / maxi(1, changed)],
	}
	_keep(before, label + "_old")
	_keep(after, label)
