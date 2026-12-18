extends SceneTree
## Headless: no chapter entry or render loop. Check the scaled clock, ring
## profile and animated contact selection against real Field fittings.

const Clock := preload("res://effects/grey_blast/cinder/clock.gd")
const Receiver := preload("res://effects/grey_blast/cinder/receivers.gd")
const AT := Vector3(0.0, 0.19, 0.0)
const CAMERA := Vector3(0.0, 1.6, 5.25)
const FOCUS := Vector3(0.0, 1.16, 0.0)

var _checks: int
var _errors: int


func _initialize() -> void:
	call_deferred(&"_run")


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		push_error(what)
		_errors += 1


func _run() -> void:
	_shaders()
	for hz: int in [24, 30, 60, 90, 120, 144]:
		_timing(hz)
	# Match field_motion_sample load order for the shared actor dependencies.
	var participant: Script = load("res://game/player/fps_player.gd")
	_check(participant != null, "actor dependencies after startup")
	var floor_scene: PackedScene = load("res://tests/seven/pulse_receivers.tscn")
	var rig_scene: PackedScene = load("res://tests/induction/field_visual.tscn")
	var stage: Node3D = floor_scene.instantiate()
	root.add_child(stage)
	var rig: Node3D = rig_scene.instantiate()
	stage.add_child(rig)
	var camera: Camera3D = rig.get_node("Camera")
	camera.make_current()
	camera.fov = 65.0
	camera.look_at_from_position(CAMERA, FOCUS, Vector3.UP)
	var near_actor: Node3D = _actor(stage, Vector3(0.71, 0.0, 0.68))
	var far_actor: Node3D = _actor(stage, Vector3(-1.77, 0.0, 1.32))
	await physics_frame
	await physics_frame
	var space: PhysicsDirectSpaceState3D = stage.get_world_3d().direct_space_state
	_profile(space)
	var batch: MultiMesh = stage.get_node("GreyBlast/First/Contact").multimesh
	batch.instance_count = 3
	_sight(space, camera, batch, near_actor)
	_mask(space, camera, batch, near_actor, far_actor)
	stage.free()
	await process_frame
	print("CINDER_CHECK_RESULT checks=%d failures=%d" % [_checks, _errors])
	quit(int(_errors > 0))


func _shaders() -> void:
	var book: Texture2D = load("res://effects/grey_blast/cinder/Boil.res")
	for name: String in ["thin", "deep"]:
		var sheet: ShaderMaterial = load("res://effects/grey_blast/cinder/%s.tres" % name)
		_check(sheet != null and sheet.resource_local_to_scene, "independent material " + name)
		_check(sheet.get_shader_parameter(&"book") == book, "same atlas " + name)
		var schema: Dictionary[StringName, int] = {}
		for uniform: Dictionary in sheet.shader.get_shader_uniform_list():
			schema[uniform.name] = uniform.type
		_check(schema.get(&"cuts") == TYPE_PACKED_VECTOR4_ARRAY, "polar cuts " + name)
		_check(schema.get(&"burst") == TYPE_VECTOR4, "sheet clock " + name)
		_check(schema.get(&"pulse") == TYPE_VECTOR3, "flash and density " + name)
		_check(schema.has(&"fade_width") == (name == "deep"), "depth on high and medium only")


func _actor(stage: Node3D, at: Vector3) -> Node3D:
	var scene: PackedScene = load("res://game/induction/creatures/FieldXeno.tscn")
	var actor: Node3D = scene.instantiate()
	actor.process_mode = Node.PROCESS_MODE_DISABLED
	actor.position = at
	actor.rotation.y = PI
	stage.add_child(actor)
	return actor


func _timing(hz: int) -> void:
	var clock := Clock.new()
	var interval: float = 1.0 / hz
	var age: float = 0.0
	clock.reset()
	for scales: Vector2 in [Vector2(1.0, 0.05), Vector2(0.05, 0.05), Vector2(0.05, 1.0)]:
		var dt: float = clock.step(interval * scales.x, scales.y, 1.0)
		_check(is_equal_approx(dt, interval), "rate crossing at " + str(hz))
		age += dt
	_check(age < 0.14, "hot turn preserved")
	_check(clock.step(interval, 0.05, 0.0) == 0.0, "hold retains clock")
	age += clock.step(interval * 0.05, 1.0, 1.0)
	_check(is_equal_approx(age, interval * 4.0), "no hold debt")
	var ticks: int = roundi(hz * 1.5)
	for i: int in range(4, ticks):
		age += clock.step(interval, 1.0, 1.0)
	_check(is_equal_approx(age, 1.5), "tail reaches 1.5 seconds")
	clock.yield_light(0.31)
	var first: float = clock.density(0.31)
	var second: float = clock.density(0.35)
	_check(first < 0.65 and second < first and second > 0.0, "old smoke yields")
	clock.yield_light(0.36)
	_check(clock.density(0.391) == 0.0, "no old smoke replay")
	clock.reset()
	_check(clock.density(0.0) == 1.0, "fresh slot")


func _profile(space: PhysicsDirectSpaceState3D) -> void:
	var room := Receiver.new()
	room.measure(space, AT, 5.5)
	_check(room.cuts.size() == 6, "six packed vectors for 24 directions")
	_check(absf(room.distance - 0.75) < 0.005 and room.normal.z > 0.99, "pier foot")
	_check(room.foot.distance_to(Vector3(0.0, 0.31, -0.75)) < 0.005, "contact position")
	var blocked: int = 0
	for i: int in Receiver.SPOKES:
		var limit: float = room.cuts[i >> 2][i % 4]
		var bearing: Vector2 = Vector2.from_angle(TAU * i / Receiver.SPOKES)
		if bearing.y < -0.001 and absf(bearing.x / bearing.y) < 2.0:
			blocked += 1
			_check(absf(limit + 0.045 + 0.75 / bearing.y) < 0.005, "face ends before pier")
		else:
			_check(limit == Receiver.OPEN, "open dust sector")
	print("CINDER_PROFILE blocked=", blocked, " cuts=", room.cuts)
	room.measure(space, Vector3(0.0, 0.19, 5.31), 3.5)
	_check(room.distance == Receiver.OPEN, "no stale face")
	for lane: Vector4 in room.cuts:
		_check(lane == Vector4.ONE * Receiver.OPEN, "no stale sector")


## After a scan, cross the right edge of the pier with either the eye or
## the mask. The release and the mask both stay on the near side of the wall.
func _sight(space: PhysicsDirectSpaceState3D, camera: Camera3D, batch: MultiMesh, actor: Node3D) -> void:
	var room: Receiver = Receiver.new()
	room.measure(space, AT, 5.5)
	var plate: MeshInstance3D = actor.get_node(Receiver.MASK)
	var home: Vector3 = actor.position
	var edge: Vector3 = Vector3(3.25, 1.6, -5.3)
	var focus: Vector3 = plate.to_global(plate.get_aabb().get_center())
	for move_eye: bool in [true, false]:
		var subject: String = "camera" if move_eye else "mask"
		camera.look_at_from_position(edge, focus, Vector3.UP)
		room.select(camera, [actor])
		_check(room.glint(camera, batch, 2, 0.75), subject + " initially clear")
		if move_eye:
			camera.position.x -= 0.4
		else:
			actor.position.x -= 0.12
		var centre: Vector3 = plate.to_global(plate.get_aabb().get_center())
		var sight: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
				camera.global_position, centre, 1
		)
		var light: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(AT, centre, 1)
		_check(camera.is_position_in_frustum(centre), subject + " still in view")
		_check(not space.intersect_ray(sight).is_empty(), subject + " sight blocked")
		_check(space.intersect_ray(light).is_empty(), subject + " light path clear")
		_check(not room.glint(camera, batch, 2, 0.75), subject + " occlusion ends glint")
		actor.position = home
		camera.look_at_from_position(edge, focus, Vector3.UP)
		_check(not room.glint(camera, batch, 2, 0.75), subject + " no replay on return")
	camera.look_at_from_position(CAMERA, FOCUS, Vector3.UP)


func _mask(
		space: PhysicsDirectSpaceState3D,
		camera: Camera3D,
		batch: MultiMesh,
		near_actor: Node3D,
		far_actor: Node3D
) -> void:
	var room := Receiver.new()
	room.measure(space, AT, 5.5)
	var shortlist: Array[Node3D] = [far_actor, near_actor]
	room.select(camera, shortlist)
	_check(room.actor == near_actor, "nearest fitting, independent of input order")
	var plate: MeshInstance3D = near_actor.get_node(Receiver.MASK)
	print("CINDER_MASK ", plate.global_transform * plate.get_aabb())
	var paint: Material = plate.material_override
	var overlay: Material = plate.material_overlay
	_check(room.glint(camera, batch, 2, 0.75), "one local glint")
	near_actor.position.x += 0.17
	_check(room.glint(camera, batch, 2, 0.75), "glint survives visible motion")
	near_actor.position.z = -1.55
	_check(not room.glint(camera, batch, 2, 0.75), "moving behind pier releases the glint")
	near_actor.position.z = 0.68
	_check(not room.glint(camera, batch, 2, 0.75), "no airborne replay")
	_check(
			paint == plate.material_override and overlay == plate.material_overlay,
			"original finish"
	)
	near_actor.hide()
	room.select(camera, shortlist)
	_check(room.actor == far_actor, "hidden actor ignored")
	near_actor.show()
	camera.look_at_from_position(Vector3(0.0, 1.6, -5.3), FOCUS, Vector3.UP)
	room.select(camera, shortlist)
	_check(room.actor == null, "camera behind pier")
	camera.look_at_from_position(CAMERA, FOCUS, Vector3.UP)
	room.select(camera, shortlist)
	near_actor.free()
	_check(not room.glint(camera, batch, 2, 0.75), "despawn safe")
	room.clear()
	_check(room.actor == null and room.distance == Receiver.OPEN, "slot release")
