extends "res://tests/seven/alloy_route.gd"
## Exercise the real residue allocator against the three field instruments.
## Check the physical receiver first so a missed ray cannot pass the test.

const Meter = preload("res://tests/seven/terminal_check.gd")


func _run() -> void:
	var out: String = OS.get_environment("CHECK_OUT")
	if (
			DisplayServer.get_name() == "headless"
			or not out.is_absolute_path()
			or not OS.get_user_data_dir().begins_with(out.path_join("home") + "/")
	):
		push_error("Use a rendered CHECK_OUT with a private HOME")
		quit(2)
		return
	u = Util.new(self)
	_draw = true
	await u.enter_main(false)
	game = u.game_root()
	for tick: int in 1500:
		if not game.boot_loading():
			break
		await process_frame
	var tier: StringName = _arg("tier", "low")
	u.check(not game.boot_loading() and game.graphics.tier == tier, "boot on requested tier")
	game.settings.camera_strength = 0.0
	game.settings.changed.emit(&"camera_strength")
	var canvas: int = root.canvas_cull_mask
	for chapter: int in [1, 2]:
		if not await _enter_field(chapter):
			break
		if chapter == 1:
			await _surface("relay", mission.relay, RELAY_STAND)
		else:
			await _surface("upper", mission.valves.high, Vector3(27.0, 5.0, 11.6))
			await _surface("lower", mission.valves.low, Vector3(4.5, 0.0, 3.4))
		_lens.environment = null
		root.canvas_cull_mask = canvas
		game.open_main_menu()
		await u.frames(6)
	u.data["tier"] = tier
	u.data["scale"] = root.scaling_3d_scale
	u.data["size"] = [root.size.x, root.size.y]
	u.data["renderer"] = RenderingServer.get_current_rendering_method()
	for id: String in ["relay", "upper", "lower"]:
		u.check(u.data.has(id) and u.data[id].instrument.is_empty(), id + " no floating residue")
		u.check(u.data.has(id) and u.data[id].floor == 3, id + " nearby floor retains three marks")
	u.finish("TERMINAL_RESIDUE_RESULT")


func _surface(label: String, machine: StaticBody3D, stand: Vector3) -> void:
	var reader: MeshInstance3D = Meter.acquire(machine, u)
	await _teleport(stand, reader.global_position if label == "relay" else machine.aim_point())
	await u.frames(16)
	var gore: Node = game.get_node("EffectsDirector/Gore")
	var decals: MultiMeshInstance3D = gore.get_node("Decals")
	var surface: Vector3 = machine.global_position + Vector3(0.38, 1.99, 0.0)
	var spray: Vector3 = Vector3(0.16, 0.04, -1.0).normalized()
	var from: Vector3 = surface - spray * 1.45
	var above: Vector3 = machine.global_position + Vector3.UP * 3.1
	var ground: Vector3 = stand + Vector3.UP * 0.8
	var space: PhysicsDirectSpaceState3D = machine.get_world_3d().direct_space_state
	for origin: Vector3 in [from, above, ground]:
		var dir: Vector3 = spray if origin == from else Vector3.DOWN
		var ray := PhysicsRayQueryParameters3D.create(origin, origin + dir * 1.7, gore.splat_mask)
		var hit: Dictionary = space.intersect_ray(ray)
		u.check(not hit.is_empty(), label + " physical hit")
		if hit.is_empty():
			return
		if origin == ground:
			u.check(hit.collider is StaticBody3D and hit.collider != machine, label + " open floor")
		else:
			u.check(hit.collider == machine, label + " instrument body")
	decals.clear()
	await u.screenshot(label + "_clean")
	gore._splat_ray(from, spray, 1.7, 1.15, 0.0, 5)
	gore._schedule_pool(above, 0.75, 0.02)
	await _fragment(gore, from, spray * 7.0 + Vector3.DOWN * 6.0, machine, label)
	await u.frames(20)
	await u.screenshot(label + "_contact")
	var placed: int = decals.multimesh.visible_instance_count
	var slots: Array[Dictionary] = []
	for slot: int in placed:
		var point: Vector3 = decals.multimesh.get_instance_transform(slot).origin
		var cell: float = decals.multimesh.get_instance_custom_data(slot).r
		slots.append({ "cell": cell, "origin": _xyz(point) })
	gore._splat_ray(ground, Vector3.DOWN, 1.7, 0.48, 0.0, 5)
	gore._schedule_pool(ground, 0.45, 0.02)
	await _fragment(gore, ground, Vector3(9.0, -5.0, 0.0), null, label + " floor")
	await u.frames(20)
	var extra: int = decals.multimesh.visible_instance_count - placed
	u.data[label] = { "instrument": slots, "floor": extra }
	decals.clear()


func _fragment(
		gore: Node,
		at: Vector3,
		speed: Vector3,
		expected: Node,
		label: String
) -> void:
	var gib: RigidBody3D = gore._take_gib()
	var contact: Array[Node] = []
	var record: Callable = func(body: Node) -> void: contact.append(body)
	gib.body_entered.connect(record, CONNECT_ONE_SHOT)
	gib.launch(
			gore.gib_set.chunk_meshes[0],
			gore.gib_set.chunk_shapes[0],
			gore._gib_material_for_now(),
			Transform3D(Basis.IDENTITY, at),
			speed,
			Vector3.ZERO,
			1,
			0.32,
			true
	)
	await u.frames(14)
	if gib.body_entered.is_connected(record):
		gib.body_entered.disconnect(record)
	u.check(contact.size() == 1 and contact.front() is StaticBody3D, label + " physical fragment")
	if expected != null:
		u.check(not contact.is_empty() and contact.front() == expected, label + " first contact")
	gib.recycle()
