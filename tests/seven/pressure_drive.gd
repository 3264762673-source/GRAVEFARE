extends "res://tests/induction/field_foundry_checkpoint.gd"
## Follow the actual low valve in either route. The checkpoint fixture
## exercises player input, the three-second lift, both deaths and the exit.

var _hall: Node3D
var _actuator: MeshInstance3D
var _plate: MeshInstance3D
var _structure: MeshInstance3D
var _bed: AnimatableBody3D
var _heads := PackedVector3Array()
var _corners := PackedVector3Array()
var _sleeves: Mesh
var _prior: Mesh
var _alloy: ShaderMaterial
var _rise_time: float
var _pictures: bool
var _camera: Camera3D
var _concurrent_cooling: bool = false
var _observed_cooling: bool = false


func _result_marker() -> String:
	return "PRESSURE_DRIVE_RESULT"


func _journey() -> void:
	root.size = Vector2i(_arg("width", "844").to_int(), _arg("height", "390").to_int())
	game.settings.can_save = false
	game.graphics.apply(StringName(_arg("tier", "medium")))
	_pictures = OS.get_cmdline_user_args().has("images") and DisplayServer.get_name() != "headless"
	_hall = level.get_node("PressureHall")
	_actuator = _hall.get_node("Drives")
	_structure = _hall.get_node("Platform")
	_bed = mission.deck
	_plate = _bed.get_node("Plate")
	u.data["tier"] = game.graphics.tier
	u.data["viewport"] = str(root.size)
	u.data["pairs"] = {}
	if _pictures:
		var rig: Node3D = load("res://tests/induction/field_visual.tscn").instantiate()
		level.add_child(rig)
		_camera = rig.get_node("Camera")
	_check_parts()
	await super._journey()


func _check_parts() -> void:
	u.check(is_equal_approx(mission.deck_seconds, 3.0), "original three-second rise")
	u.check(
			_actuator.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
			"no extra shadow"
	)
	u.check(_actuator.mesh.get_surface_count() == 1, "one actuator surface")
	_sleeves = _actuator.mesh
	_prior = load("res://game/greyline/hall/Drives.res")
	_alloy = _actuator.material_override
	u.check(_prior.get_faces().size() == 504 * 3, "original ram profile")
	u.check(_sleeves.get_faces().size() == 3176 * 3, "ram budget for both units")
	u.check(_sleeves.get_aabb().is_equal_approx(_prior.get_aabb()), "nominal drive bounds")
	u.check(is_equal_approx(_actuator.extra_cull_margin, 0.06), "tilting allowance")
	u.check(_alloy.resource_local_to_scene, "independent actuator")
	u.check(
			_alloy.shader.resource_path == "res://game/greyline/hall/pressure_ram.gdshader",
			"ram shader"
	)
	u.check(_structure.mesh.get_faces().size() == 2160 * 3, "original overlay")
	u.check(
			_actuator.get_child_count() == 0 and _actuator.get_script() == null,
			"ordinary static mesh"
	)
	var arrays: Array = _actuator.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var parts: Dictionary = {}
	for i in uv.size():
		var group: int = floori(uv[i].x / 16.0)
		parts[group] = true
		if group == 5 and vertices[i].y > 0.9999 and not _corners.has(vertices[i]):
			_corners.append(vertices[i])
	u.check(parts.size() == 5 and _corners.size() == 16, "five bands and two octagonal seats")
	for side: float in [-1.0, 1.0]:
		var rim := AABB()
		var found: int = 0
		for point: Vector3 in vertices:
			if point.y < 0.9999 or point.z * side <= 0.0:
				continue
			rim = AABB(point, Vector3.ZERO) if found == 0 else rim.expand(point)
			found += 1
		u.check(found >= 8 and is_equal_approx(rim.size.x, 0.204), "steel cap on both axes")
		_heads.append(rim.get_center())
	u.check(_heads[0].distance_to(_heads[1]) > 3.63, "separate heads")


func _below_valve() -> void:
	await super._below_valve()
	await _terrain("initial", false)


func _terrain(tag: String, open: bool) -> void:
	await physics_frame
	var solid: CollisionShape3D = _bed.get_node("Shape")
	var shape: BoxShape3D = solid.shape
	u.check(
			not solid.disabled and solid.transform.is_equal_approx(_plate.transform),
			tag + " collision"
	)
	u.check(_plate.get_aabb().size.is_equal_approx(shape.size), tag + " full plate")
	u.check(_bed.is_open() == open and _actuator.visible == open, tag + " rams")
	u.check(level.get_node("NavLinks/DeckLink").enabled == open, tag + " route")
	u.check(_structure.transform.is_equal_approx(_bed.transform), tag + " rails")
	u.check(_seat_error() < 0.00025 if open else _actuator.scale.y <= 0.02001, tag + " seated")
	if open:
		u.check(absf(_actuator.scale.y - 4.09) < 0.0002, tag + " original end stop")
	var space: PhysicsDirectSpaceState3D = _bed.get_world_3d().direct_space_state
	var ground: int = 0
	var half := shape.size * 0.5
	var axis: Vector3 = solid.global_basis.y
	for i in 11:
		for lane: float in [-1.67, 0, 1.67]:
			var sample: Vector3 = solid.to_global(Vector3(i - 5.0, half.y, lane))
			var ray := PhysicsRayQueryParameters3D.create(
					sample + axis * 0.08,
					sample - axis * 0.05,
					_bed.collision_layer
			)
			var hit: Dictionary = space.intersect_ray(ray)
			if hit.get("collider") == _bed and sample.distance_to(hit["position"]) < 0.001:
				ground += 1
	u.check(ground == 33, "%s intact approach and deck %d/33" % [tag, ground])
	u.data[tag] = { "rays": ground, "height": _actuator.scale.y }


func _seat_error() -> float:
	var bottom: float = _plate.get_aabb().position.y
	var error: float = 0.0
	for head: Vector3 in _heads:
		var local: Vector3 = _plate.to_local(_actuator.to_global(head))
		error = maxf(error, absf(local.y - bottom - 0.014))
		if not _plate.get_aabb().has_point(local):
			return INF
	var tilt: Vector2 = _alloy.get_shader_parameter(&"tilt")
	var axis: Vector3 = _plate.global_basis.x
	if not tilt.is_equal_approx(Vector2(axis.x, axis.y)):
		return INF
	for vertex: Vector3 in _corners:
		var point := Vector3(tilt.x * vertex.x, _actuator.scale.y + tilt.y * vertex.x, vertex.z)
		if point.y <= 0.0:
			continue
		var local: Vector3 = _plate.to_local(_actuator.global_position + point)
		error = maxf(error, absf(local.y - bottom - 0.014))
		if not _plate.get_aabb().has_point(local):
			return INF
	return error


func _turn(id: StringName, pause_test: bool) -> void:
	await super._turn(id, pause_test)
	if id != &"low":
		return
	# With the low wheel second, the lift and coolant now run at the
	# same time. Start both observations at admission, never 3 s later.
	if mission.shut_order.size() == 2:
		_concurrent_cooling = true
		_observe_cooling()
	_rise_time = mission.stats.time
	var frames: int = 0
	var linked_early: bool = false
	var error: float = 0.0
	var worst_gap: float = 0.0
	var monotonic: bool = true
	var levelled: bool = true
	var previous: float = 0.0
	var highest: float = 0.0
	var phases := PackedFloat32Array([0.30, 0.50, 0.70])
	var taken: int = 0
	var link: NavigationLink3D = level.get_node("NavLinks/DeckLink")
	for tick in 720:
		# Sample after the resumed or paused mission clock and presentation.
		await create_timer(0.0, true, false, true).timeout
		var progress: float = _bed.progress()
		linked_early = linked_early or (link.enabled and progress < 1.0)
		levelled = levelled and _structure.transform.is_equal_approx(_bed.transform)
		if _actuator.visible:
			error = maxf(error, _seat_error())
			var top: Vector3 = _actuator.to_global(_heads[0])
			var old_height: float = maxf(0.02, _bed.position.y - 0.91)
			var old_local: Vector3 = _plate.to_local(Vector3(top.x, old_height, top.z))
			worst_gap = maxf(worst_gap, _plate.get_aabb().position.y - old_local.y)
			highest = maxf(highest, _actuator.scale.y)
			frames += 1
		else:
			# A hidden shoe must still be under the floor or embedded in it.
			var foot: Vector3 = _actuator.to_global(_heads[0] * Vector3(1, 0, 1))
			levelled = levelled and _plate.to_local(foot).y >= _plate.get_aabb().position.y - 0.007
		monotonic = monotonic and _actuator.scale.y >= previous - 0.0001
		previous = _actuator.scale.y
		if taken < phases.size() and progress >= phases[taken]:
			if _pictures:
				_drive_view(taken, progress)
			taken += 1
		if _bed.is_open():
			if _pictures:
				_drive_view(3, progress)
				_drive_view(4, progress)
			break
	u.check(_bed.is_open() and link.enabled and not linked_early, "only deployed deck can be used")
	u.check(levelled and monotonic and frames > 24 and taken == 3, "single continuous extension")
	u.check(error < 0.00025 and worst_gap > 0.4, "shoe seated throughout old air gap")
	u.check(absf(highest - 4.09) < 0.0002, "same final piston height")
	u.check(
			not orders.active and not paused and mission.stats.time > _rise_time,
			"live lift deployment"
	)
	(
			u.data["travel"]
	) = { "frames": frames, "gap_before_mm": worst_gap * 1000, "seat_error_mm": error * 1000 }


func _observe_cooling() -> void:
	await super._check_cooling()
	_observed_cooling = true


func _check_cooling() -> void:
	if not _concurrent_cooling:
		await super._check_cooling()
		return
	for frame in 670:
		if _observed_cooling:
			break
		await physics_frame
	u.check(_observed_cooling, "observed coolant while sampling the lift")


func _check_first_call(branch: int) -> void:
	if branch != 22:
		await super._check_first_call(branch)
		return
	seen.append(branch)
	u.check(not orders.active and orders.index == branch and not paused, "live lift call")
	await u.frames(4)
	await _terrain("deployed", true)


func _die_at_station(id: StringName) -> void:
	await super._die_at_station(id)
	await u.frames(3)
	await _terrain("resumed_" + id, mission.shut_order.has(&"low"))


func _calls() -> int:
	return root.get_render_info(
			Viewport.RENDER_INFO_TYPE_VISIBLE,
			Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME
	)


func _drive_view(index: int, progress: float) -> void:
	var height: float = _actuator.scale.y
	var head: Vector3 = _actuator.to_global(_heads[index % 2])
	var face: float = -1.0 if index % 2 == 0 else 1.0
	var lens: Camera3D = root.get_camera_3d()
	var layer: CanvasLayer = orders.get_node("HudLayer")
	var shown: bool = layer.visible
	layer.hide()
	_camera.make_current()
	var eye := Vector3(29.63, maxf(0.2, height - 0.66), head.z + 2.55 * face)
	var target: Vector3 = head - Vector3.UP * 0.22
	if index == 3:
		eye = head + Vector3(-0.42, -0.57, 0.98)
	elif index == 4:
		eye = Vector3(30.32, 0.39, head.z - 1.73)
		target = Vector3(30.92, 0.54, head.z)
	_camera.look_at_from_position(eye, target)
	_camera.fov = 37.0
	_camera.reset_physics_interpolation()
	_camera.force_update_transform()
	_hall._refresh_view()
	var old: Image = _ram_skin(height, true)
	var cost: int = _calls()
	var current: Image = _ram_skin(height)
	var delta: int = _calls() - cost
	var pixels: int = 0
	for y in range(0, old.get_height(), 2):
		for x in range(0, old.get_width(), 2):
			var d: Color = old.get_pixel(x, y) - current.get_pixel(x, y)
			if absf(d.r) + absf(d.g) + absf(d.b) > 0.07:
				pixels += 1
	var tag: String = ["lift_30", "lift_50", "lift_70", "shoe", "socket"][index]
	u.check(delta <= 0 and pixels > 20, "%s changed %d at %d draws" % [tag, pixels, delta])
	u.check(old.save_jpg(u.out_dir.path_join(tag + "_before.jpg"), 0.96) == OK, tag + " before")
	u.check(current.save_jpg(u.out_dir.path_join(tag + "_seat.jpg"), 0.96) == OK, tag + " after")
	u.data["pairs"][tag] = { "time": progress * 3, "draws": delta, "pixels": pixels }
	lens.make_current()
	layer.visible = shown
	_hall._refresh_view()


func _ram_skin(height: float, original: bool = false) -> Image:
	# Both draws use the corrected physical length. Only exchange the
	# moving finish and mesh. Keep the same clock, terrain and camera.
	_actuator.mesh = _prior if original else _sleeves
	_actuator.material_override = _structure.material_override if original else _alloy
	_actuator.scale.y = height
	_actuator.force_update_transform()
	_actuator.reset_physics_interpolation()
	RenderingServer.force_draw(false)
	RenderingServer.force_draw(false)
	return root.get_texture().get_image()
