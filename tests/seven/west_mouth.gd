extends "res://tests/seven/keeper.gd"
## The western raiders must leave their courtyard after the actual moving
## shutter clears. Inspect the two scheduled pushes and the checkpoint reset.
## Pass images=on for the closed gate, warning light, lift and both waves.

const PORT := ^"Gates/GateW1"
const LANES := {
	"W1": Vector3(-26, 0, -23),
	"E1": Vector3(26, 0, 59),
	"E2": Vector3(26, 0, -7),
	"N1": Vector3(19, 0, -40),
}

var _photos: bool
var _ports: Dictionary = {}


func _run() -> void:
	await _enter_phone()
	game.settings.can_save = false
	_photos = DisplayServer.get_name() != "headless" and _arg("images", "off") == "on"
	await load("res://tests/seven/night_ticket.gd").open(game)
	if await _arrive(3):
		u.data["chapter"] = game.field_chapter()
		player.global_position = Vector3(-24.15, 0.01, -22.5)
		player.velocity = Vector3.ZERO
		_face(Vector3(-30.5, 1.42, -23))
		await u.frames(6)
		_inspect_route()
		_closed("start")
		if _photos:
			await u.screenshot("west_closed")
		await _raid(&"yard")
		await _raid(&"door")
		mission._reset_gates()
		await u.frames(5)
		_closed("reset")
		u.data["lanes"] = _ports
		game.open_main_menu()
		await u.frames(5)
	u.finish("WEST_MOUTH_RESULT")


func _shot_at(z: float, y: float) -> String:
	var query := PhysicsRayQueryParameters3D.create(Vector3(-27, y, z), Vector3(-33, y, z), 1)
	var contact: Dictionary = player.get_world_3d().direct_space_state.intersect_ray(query)
	return "" if contact.is_empty() else String(level.get_path_to(contact.collider))


func _inspect_route() -> void:
	var region: NavigationRegion3D = level.get_node("Generated/Navigation")
	var south: MeshInstance3D = region.get_node("Geometry/Walls/W_a")
	var north: MeshInstance3D = region.get_node("Geometry/Walls/W_b")
	var shape: BoxShape3D = south.get_node("Collision/Shape").shape
	var a: AABB = south.global_transform * south.get_aabb()
	var b: AABB = north.global_transform * north.get_aabb()
	u.check(
			a.is_equal_approx(AABB(Vector3(-31, 0, -20), Vector3(1, 6, 100))),
			"retaining wall terminates at southern post"
	)
	u.check(shape.size.is_equal_approx(a.size), "wall collision follows the brickwork")
	u.check(is_equal_approx(b.end.z, -26.0), "opposite edge of six-metre opening")
	u.check(
			region.navigation_mesh.resource_path == "res://game/greyline/yard/YardRoute.tres",
			"field routes independent of the original map"
	)
	var nav: RID = player.get_world_3d().navigation_map
	for name: String in LANES:
		var spawn: Node3D = level.get_node("Gates/Gate" + name + "/Spawn")
		var start: Vector3 = spawn.global_position
		var target: Vector3 = LANES[name]
		_route(nav, start, target, name)
		_route(nav, target, start, name + "_return")
	# Match both extremes of the existing spawn jitter on both axes.
	var at: Vector3 = level.get_node("Gates/GateW1/Spawn").global_position
	for x in [-0.8, 0.8]:
		for z in [-0.8, 0.8]:
			_route(nav, at + Vector3(x, 0, z), LANES["W1"], "W1_%.1f_%.1f" % [x, z])


func _route(nav: RID, a: Vector3, b: Vector3, label: String) -> void:
	var path: PackedVector3Array = NavigationServer3D.map_get_path(nav, a, b, true)
	u.check(path.size() >= 2, label + " connected")
	if path.size() < 2:
		return
	var distance: float = 0.0
	for i in range(1, path.size()):
		distance += path[i - 1].distance_to(path[i])
	u.check(
			path[0].distance_to(a) < 0.55 and path[-1].distance_to(b) < 0.55,
			label + " reaches both sides"
	)
	u.check(distance < a.distance_to(b) + 1.0, label + " direct path")
	_ports[label] = [str(path[0]), str(path[-1]), distance]


func _closed(label: String) -> void:
	var gate: Node3D = level.get_node(PORT)
	var body: StaticBody3D = gate.get_node("Shutter/Body")
	u.check(not gate.get_node("Shutter").is_open() and body.collision_layer == 1, label + " closed")
	for z: float in [-25.0, -23.0, -21.0]:
		u.check(_shot_at(z, 1.4) == "Gates/GateW1/Shutter/Body", label + " held by shutter")


func _clearance() -> void:
	var gate: Node3D = level.get_node(PORT)
	var body: StaticBody3D = gate.get_node("Shutter/Body")
	u.check(body.collision_layer == 0, "shutter releases")
	for z: float in [-25.0, -24.0, -23.0, -22.0, -21.0]:
		for y: float in [0.28, 1.42, 2.82]:
			u.check(_shot_at(z, y).is_empty(), "clear lane %.1f at %.2f" % [z, y])
	for z: float in [-27.0, -25.75, -20.25, -19.0]:
		u.check(not _shot_at(z, 1.4).is_empty(), "retain flanking wall %.2f" % z)
	u.check("W_gate_Lintel" in _shot_at(-23, 4.15), "wall remains above gate")
	for x: float in [-33.1, -31.5, -30.4, -29.6, -27.0]:
		var ray := PhysicsRayQueryParameters3D.create(Vector3(x, 1, -23), Vector3(x, -1, -23), 1)
		var hit: Dictionary = player.get_world_3d().direct_space_state.intersect_ray(ray)
		u.check(not hit.is_empty() and absf(hit.position.y) < 0.01, "floor at %.1f" % x)


func _raid(segment: StringName) -> void:
	# Stage the cart just past each trigger. Use the normal physics tick for
	# dispatch, timing, jitter, the active enemy limit and the moving gate.
	var first: bool = segment == &"yard"
	var trigger: float = (
			mission._yard_raid_m if first
			else mission._stop_s2_m + mission.door_wave_after_s2
	)
	var cart: Node3D = level.get_node("Track/Cart")
	cart.restore_state(trigger + 0.15, false)
	mission._queue.clear()
	mission._start_left = 0.0
	mission.s1_thrown = true
	mission.s2_thrown = not first
	for beat: StringName in [&"lane", &"roof", &"s2_guard", &"s2", &"yard", &"door"]:
		mission._fired[beat] = true
	mission._fired.erase(segment)
	var gate: Node3D = level.get_node(PORT)
	var shutter: Node3D = gate.get_node("Shutter")
	var expected: int = 0
	var from_west: Dictionary = {}
	var threshold: Dictionary = {}
	var crossed: Dictionary = {}
	var time: float = mission._clock
	var open_at: float = -1.0
	var queued: bool = false
	var warning: bool = false
	mission.set_physics_process(true)
	for frame in 440:
		await physics_frame
		var elapsed: float = mission._clock - time
		if not queued and mission._fired.has(segment):
			for order: Dictionary in mission._queue:
				if order["segment"] == segment and order["gate"] == "../Gates/GateW1":
					expected += 1
			queued = true
		if first and not warning and shutter.is_moving() and shutter.progress() >= 0.45:
			warning = true
			if _photos:
				await u.screenshot("west_warning")
		if open_at < 0.0 and shutter.is_open():
			open_at = elapsed
			if first:
				_clearance()
				if _photos:
					await u.screenshot("west_raised")
		for unit: Node3D in get_nodes_in_group(&"v2b_raider"):
			if unit.get_meta(&"segment", &"") != segment:
				continue
			var p: Vector3 = unit.global_position
			var id: int = unit.get_instance_id()
			if not from_west.has(id) and p.x < -31.1:
				from_west[id] = [elapsed, str(p)]
				u.check(unit.decoy == cart, "western runner pursues the active cart")
			if not from_west.has(id) or crossed.has(id):
				continue
			# A raider can turn tightly along the south post immediately
			# after clearing the jamb. Inspect its width inside the aperture.
			if not threshold.has(id) and absf(p.x + 30.5) < 0.12:
				u.check(open_at >= 0.0, "clears the moving door")
				u.check(absf(p.y) < 0.12 and absf(p.z + 23.0) < 2.5, "crosses the intended opening")
				threshold[id] = [elapsed, str(p)]
			if p.x < -29.38:
				continue
			u.check(threshold.has(id) and absf(p.y) < 0.12, "leaves by the open gate at grade")
			crossed[id] = [elapsed, str(p)]
		if expected > 0 and crossed.size() == expected:
			if _photos:
				await u.screenshot("west_" + String(segment))
			break
	mission.set_physics_process(false)
	u.check(queued and expected >= 1, String(segment) + " western orders")
	u.check(shutter.is_open() and (not first or warning), "physical shutter completed")
	u.check(
			from_west.size() == expected and crossed.size() == expected,
			String(segment) + " no trapped units"
	)
	u.data[String(segment)] = {
		"orders": expected,
		"spawn": from_west.values(),
		"threshold": threshold.values(),
		"exit": crossed.values(),
		"open_at": open_at,
	}
	for foe: Node in get_nodes_in_group(&"enemy"):
		foe.queue_free()
	await u.frames(5)
