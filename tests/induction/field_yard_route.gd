extends SceneTree
## Isolated map fixture. Teleports to inspected standing points and uses
## the real player's quick action. No menu, platform session or save writes.

const LEVEL: String = "res://game/induction/FieldBelfry.tscn"
const KIT: String = "res://game/induction/yard/ReactiveYard.tscn"
const DT: float = 1.0 / 60.0

var _out: String = "res://tmp/answer/yard/on_site/"
var _level: Node3D
var _yard: Node3D
var _mission: Node
var _actor: Node3D
var _cam: Camera3D
var _nav: RID
var _checks: int
var _failures: int
var _kinds: Dictionary[int, Mesh] = {}
var _draw: bool


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		print("FIELD_ROUTE_FAILURE ", label)
		_failures += 1


func _run() -> void:
	_draw = DisplayServer.get_name() != "headless"
	if _draw:
		var directory: String = OS.get_environment("CHECK_OUT")
		if not directory.is_empty():
			_out = directory.path_join("on_site") + "/"
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out))
	_level = load(LEVEL).instantiate()
	_yard = _level.get_node_or_null("ReactiveYard")
	if _yard == null:
		_yard = load(KIT).instantiate()
		_level.add_child(_yard)
		print("FIELD_ROUTE temporary attachment")
	else:
		print("FIELD_ROUTE scene attachment")
	root.add_child(_level)
	_mission = _level.get_node("Mission")
	_mission.set_physics_process(false)
	_yard.set_physics_process(false)
	_actor = load("res://game/player/Player.tscn").instantiate()
	_actor.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(_actor)
	_actor.view_model.hide()
	_mission.player = _actor
	_mission.level = _level
	_mission._set_bridge(false)
	_mission._set_phase(&"approach")
	_cam = _actor.camera
	_cam.current = true
	_nav = _level.get_world_3d().navigation_map
	for i in 6:
		await physics_frame
	var spawn: Vector3 = _level.spawn_transform().origin
	_actor.position = spawn
	_check(_yard.units.size() == 28, "28 independent placements")
	_check(_yard.find_children("*", "CollisionObject3D").is_empty(), "no solid or trigger bodies")
	_check(_yard.find_children("*", "Light3D").size() == 1, "one local spill")
	_check(not _mission.bridge_link.enabled, "gap closed at entry")
	_check(
			not _yard
			.get_node("RouteFlip")
			.material_override
			.get_shader_parameter(&"reverse_signal"),
			"outbound arrow"
	)
	await _shot("entry", spawn, spawn + Vector3(0, 1.65, -16))
	await _shot("gallery", Vector3(24, 0, 40.62), Vector3(11, 0.72, 40.62))
	await _shot("crank", Vector3(10.22, 0, 27.55), Vector3(16.6, 1.15, 25.5))
	await _shot("broken", Vector3(30, 0, 33.5), Vector3(30, 0, 22))
	for item: MeshInstance3D in _yard.units:
		if item.name == &"NorthTide":
			_mission._set_bridge(true)
			_mission._set_phase(&"relay")
			for i in 4:
				await physics_frame
			_check(
					_mission.bridge_link.enabled and _mission.bridge.is_open(),
					"physical bridge and path connected"
			)
			_check(
					_yard
					.get_node("RouteFlip")
					.material_override
					.get_shader_parameter(&"reverse_signal"),
					"return arrow"
			)
			await _shot("restored", Vector3(30, 0, 33.5), Vector3(30, 0, 22))
			_actor.position = Vector3(26.81, 0, 40.45)
			for i in 36:
				_yard._physics_process(DT)
			var sign: MeshInstance3D = _yard.get_node("RouteFlip")
			_check(sign.drive >= 0.99 and sign.entries > 1, "return re-triggers sign")
			await _shot("return", Vector3(27.61, 0, 41.22), sign.position + Vector3.UP * 1.5)
		await _inspect(item, spawn)
	_check(_kinds.size() == 13, "thirteen distinct response types")
	await _shot("relay", Vector3(30, 0, 17), Vector3(30, 1.4, 10))
	var replacement: Node3D = load(KIT).instantiate()
	_check(not replacement.get_node("StrandedTrunk").broken, "new level starts with intact cargo")
	replacement.free()
	_actor.queue_free()
	_level.queue_free()
	for i in 4:
		await process_frame
	print(
			"FIELD_YARD_ROUTE_RESULT checks=%d objects=%d failures=%d"
			% [_checks, _kinds.size(), _failures]
	)
	quit(0 if _failures == 0 else 1)


func _horizontal(v: Vector3) -> Vector2:
	return Vector2(v.x, v.z)


func _inspect(item: MeshInstance3D, spawn: Vector3) -> void:
	var label: String = item.name
	var p: Vector3 = item.global_position
	var basis: Basis = item.global_basis
	var step: bool = item.kind in [5, 6]
	var cargo: bool = item.kind == 1
	var offset: float = 0 if step else 1.6 if cargo else minf(item.radius * 0.66, 1.9)
	var view: Vector3 = p + basis.z * offset
	var floor_point: Vector3 = NavigationServer3D.map_get_closest_point(_nav, view)
	var path: PackedVector3Array = NavigationServer3D.map_get_path(
			_nav,
			NavigationServer3D.map_get_closest_point(_nav, spawn),
			floor_point,
			true
	)
	_check(
			path.size() > 1 and path[-1].distance_to(floor_point) < 0.25,
			label + " accessible from spawn"
	)
	var under: Dictionary = (
			_level
			.get_world_3d()
			.direct_space_state
			.intersect_ray(
					PhysicsRayQueryParameters3D.create(
							p + 0.18 * Vector3.UP,
							p - 0.22 * Vector3.UP,
							1
					)
			)
	)
	_check(not under.is_empty(), label + " grounded")
	var stand := Vector3(floor_point.x, 0.02, floor_point.z)
	_check(_horizontal(stand - view).length() < 0.85, label + " clear approach")
	var first: bool = not _kinds.has(item.kind)
	if first:
		_kinds[item.kind] = item.mesh
	_check(_kinds[item.kind] == item.mesh, label + " reuses source mesh")
	_check(
			not item.is_in_group(&"damageable") and not item.is_in_group(&"enemy"),
			label + " presentation only"
	)
	_actor.position = Vector3(28.5, 0, 49.0)
	for i in 42:
		_yard._physics_process(0.1)
	var entries: int = item.entries
	_actor.position = stand
	_actor.rotation.y = atan2(stand.x - p.x, stand.z - p.z)
	_yard._physics_process(DT)
	if cargo:
		_check(not item.broken, label + " no rupture on approach")
		var inventory: Node = _actor.weapons
		var blade: Resource = load("res://game/v2/weapons/chainsword.tres")
		inventory._melee_cooldown = 0
		if first:
			paused = true
			_yard._swing(blade.id)
			_check(not _yard._pending, label + " pause suppresses incoming swing")
			paused = false
		inventory.start_swing(blade)
		_yard._physics_process(DT)
		_check(not item.broken and _yard._pending, label + " event reaches adapter before contact")
		inventory._update_swing(blade.hit_time + DT)
		_yard._physics_process(DT)
		_check(item.broken and item.strikes == 1, label + " in-game contact")
		inventory._update_swing(blade.swing_time)
	else:
		_check(item.entries > entries, label + " responds on approach")
	print(
			"FIELD_ROUTE ",
			label,
			" type=",
			item.kind,
			" prop=",
			p,
			" pass=",
			stand,
			" path=",
			path.size()
	)
	for i in [6, 12, 16, 19, 26, 11, 22, 19, 34, 36, 35, 23, 25][item.kind]:
		_yard._physics_process(DT)
	if first and _draw:
		var eye: Vector3 = p + basis.z * 2.64 + basis.x * 0.59
		if label == "PierDial":
			eye = p + basis.z * 2.1
		if label == "MouthFuse":
			eye = Vector3(25.0, 0, 39.46)
		if label == "RouteFlip":
			eye = Vector3(27.61, 0, 41.22)
		var h: float = maxf(item.sight_height, 0.24)
		await _shot(label, eye, p + Vector3.UP * h)


func _shot(label: String, feet: Vector3, target: Vector3) -> void:
	if not _draw:
		return
	_actor.position = feet
	_cam.look_at(target)
	await process_frame
	await RenderingServer.frame_post_draw
	var image: Image = root.get_texture().get_image()
	_check(image.save_png(_out + label + ".png") == OK, label + " captured")
	_cam.rotation = Vector3.ZERO
