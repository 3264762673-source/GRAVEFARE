extends "res://tests/induction/field_motion_sample.gd"
## Follow the visible pressure valve through the final bone pose. Use the
## weapon's ray mask against the actual areas, a world occluder and the dead
## body. Check both the deterministic pose sampler and ordinary animation.
## Pass claw-only to isolate the four full-rig death handoffs.

const EYE := Vector3(0.0, 1.55, 4.5)
# The crouched carrier needs a shorter visor to leave its chest clear.
const HEAD_DIMENSIONS: Array[Vector3] = [
	Vector3(0.5, 0.42, 0.45),
	Vector3(0.45, 0.40, 0.5),
	Vector3(0.4, 0.18, 0.4),
	Vector3(0.62, 0.55, 0.62),
]
const BODY_DIMENSIONS: Array[Vector3] = [
	Vector3(0.62, 1.3, 0.45),
	Vector3(0.6, 1.15, 0.5),
	Vector3(0.9, 0.95, 0.9),
	Vector3(1.05, 1.45, 0.85),
]

var _head_area: Area3D
var _body_area: Area3D
var _valve: MeshInstance3D
var _start_position: Vector3
var _travel: float
var _records: Dictionary = {}
var _mesh_paths: Array[String] = []
var _last_pose: Array[Transform3D] = []
var _handoffs: Dictionary = {}


func _run() -> void:
	_u = Util.new(self)
	if _u.out_dir.is_empty():
		_u.out_dir = ProjectSettings.globalize_path("res://tmp/seven/mask_tracking")
	DirAccess.make_dir_recursive_absolute(_u.out_dir)
	var stage: Node3D = (load("res://tests/seven/SiltFloor.tscn") as PackedScene).instantiate()
	root.add_child(stage)
	_lens = stage.get_node("Camera")
	_lens.make_current()
	_player = (load("res://game/player/Player.tscn") as PackedScene).instantiate()
	_player.process_mode = Node.PROCESS_MODE_DISABLED
	_player.hide()
	root.add_child(_player)
	root.size = Vector2i(844, 390)
	_dt = 1.0 / 60.0
	if "claw-only" not in OS.get_cmdline_user_args():
		await _track_cast(stage)
	for phase: StringName in [&"idle", &"windup", &"strike", &"recover"]:
		await _interrupt(phase)
	_u.data["claw"] = _handoffs
	_u.data["poses"] = _records
	_u.data["masks"] = _mesh_paths
	_player.queue_free()
	stage.queue_free()
	await process_frame
	await process_frame
	_u.finish("MASK_TRACKING_RESULT")


func _prepare_actor() -> void:
	await _place()
	_head_area = _actor.get_node("HeadHitbox")
	_body_area = _actor.get_node("TorsoHitbox")
	_valve = _actor.get_node("Model/PressureMask/Valve")


func _track_cast(stage: Node3D) -> void:
	for i in TYPES.size():
		_kind = i
		await _prepare_actor()
		var stamp: String = _valve.mesh.resource_path
		_check(not stamp.is_empty() and stamp not in _mesh_paths, "distinct mask")
		_mesh_paths.append(stamp)
		_start_position = _visor_centre()
		_travel = 0.0
		_check_shapes()
		await _poses()
		_check(_travel > 0.05, "visor moved during action")
		await _cover(stage)
		await _running_clock()
		_check_shapes()
		await _fall_clear()
		_actor.queue_free()
		await process_frame


func _check_shapes() -> void:
	var head: BoxShape3D = _head_area.get_node("Shape").shape
	var torso: BoxShape3D = _body_area.get_node("Shape").shape
	_check(head.size.is_equal_approx(HEAD_DIMENSIONS[_kind]), "authored visor dimensions")
	_check(torso.size.is_equal_approx(BODY_DIMENSIONS[_kind]), "torso shape unchanged")
	for area: Area3D in [_head_area, _body_area]:
		var shape: CollisionShape3D = area.get_node("Shape")
		_check(shape.global_basis.get_scale().is_equal_approx(Vector3.ONE), "unscaled hit shape")
		_check(area.collision_layer == 8, "damage layer")
	_check(_head_area.is_in_group(&"weakpoint"), "only the mask awards a precision hit")
	_check(not _body_area.is_in_group(&"weakpoint"), "body hit remains normal")


func _visor_centre() -> Vector3:
	return _valve.to_global(_valve.get_aabb().get_center())


func _ray(mark: Vector3, eye: Vector3 = EYE) -> Node:
	var end: Vector3 = mark + (mark - eye).normalized() * 5.0
	var query := PhysicsRayQueryParameters3D.create(
			eye,
			end,
			_player.weapons.hit_mask,
			[_player.get_rid()]
	)
	query.collide_with_areas = true
	var hit: Dictionary = _actor.get_world_3d().direct_space_state.intersect_ray(query)
	return hit.get("collider") as Node


func _poses() -> void:
	await _probe("idle", 24)
	_actor._set_state(&"chase")
	await _probe("approach", 35)
	_actor._set_state(&"stagger")
	await _probe("hurt", 23)
	if _kind == 2:
		_actor.start_swell()
	else:
		_actor._set_state(&"sweep" if _kind == 3 else &"windup")
	var length: float = _actor.windup_time
	if length <= 0.0:
		length = _actor.data.attack_windup
	await _probe("tell", maxi(8, int(56 * length)))
	if _kind == 3:
		_actor._set_state(&"slam")
		await _probe("slam", int(60 * (_actor.windup_time + 0.16)))
		_actor._set_state(&"combo")
		await _probe("combo", 95)


func _probe(tag: String, count: int, running: bool = false) -> void:
	var precision: int = 0
	var ordinary: int = 0
	var flanks: int = 0
	var close: int = 0
	var peak: float = 0.0
	var first_error: String = ""
	for frame in count:
		if running:
			if _kind == 2 and frame == 5:
				_actor.start_swell()
			await process_frame
		else:
			if _kind == 0 and tag == "tell":
				_actor.strike_phase = &"windup"
				_actor.strike_progress = float(frame + 1) / float(count)
			await _tick(float(frame + 1) * _dt)
		var mark: Vector3 = _visor_centre()
		_travel = maxf(_travel, mark.distance_to(_start_position))
		peak = maxf(peak, mark.distance_to(_head_area.global_position))
		var head: Node = _ray(mark)
		var torso: Node = _ray(_body_area.global_position)
		if _kind == 2:
			# From above a crouched carrier the visible valve can cover
			# the box centre. Aim at the exposed front of its chest.
			var face: Vector3 = Vector3.FORWARD * BODY_DIMENSIONS[_kind].z * 0.5
			var chest: Vector3 = _body_area.to_global(face)
			for gap: float in [2.0, 2.8, 3.6]:
				if _ray(chest, Vector3(0.0, EYE.y, gap)) == _body_area:
					close += 1
		for side: float in [-1.0, 1.0]:
			var offset: Vector3 = Vector3(0.30 * side, -0.21, 0.0) * BODY_DIMENSIONS[_kind]
			if _ray(_body_area.to_global(offset)) == _body_area:
				flanks += 1
		if head == _head_area:
			precision += 1
		if torso == _body_area:
			ordinary += 1
		if first_error.is_empty() and (head != _head_area or torso != _body_area):
			first_error = "%d: visor=%s torso=%s" % [frame, head, torso]
	var row: Dictionary = {
		"samples": count,
		"weak": precision,
		"body": ordinary,
		"flanks": flanks,
		"close": close,
		"offset": snappedf(peak, 0.0001),
		"error": first_error,
	}
	var id: String = TYPES[_kind] + "_" + tag
	_records[id] = row
	print("MASK_TRACKING ", id, " ", JSON.stringify(row))
	_check(precision == count, tag + " visor ray")
	_check(ordinary == count, tag + " body ray")
	_check(flanks == count * 2, tag + " left and right lower ribs")
	if _kind == 2:
		_check(close == count * 3, tag + " exposed chest at close range")
	_check(peak < 0.001, tag + " <1 mm alignment error")


func _cover(stage: Node3D) -> void:
	var wall := stage.get_node("Floor").duplicate() as StaticBody3D
	wall.rotation.x = PI * 0.5
	wall.position = EYE * 0.5
	stage.add_child(wall)
	await physics_frame
	await process_frame
	_check(_ray(_visor_centre()) == wall, "wall covers mask")
	_check(_ray(_body_area.global_position) == wall, "wall covers chest")
	wall.queue_free()
	await process_frame
	await physics_frame
	_check(_ray(_visor_centre()) == _head_area, "mask clear after wall leaves")


func _running_clock() -> void:
	# Leave the parent test's manual sampling loop. Read the final valve
	# placement on consecutive display frames while the enemy clock advances.
	if _kind == 2:
		# A full 12 frames at 15 Hz exceed the carrier's remaining fuse.
		# Use a fresh actor to cover five ordinary and seven swelling frames
		# without rewinding the live clock or changing the fuse duration.
		_actor.queue_free()
		await process_frame
		await _prepare_actor()
	_actor.stagger_for(1.0)
	_motion.modification_processed.disconnect(_measure)
	_clip.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE
	_skin.modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_IDLE
	_actor.set_physics_process(true)
	await process_frame
	var initial: Vector3 = _visor_centre()
	await _probe("live", 12, true)
	if _kind == 2:
		_check(_actor.swelling and not _actor.exploded, "sampled before natural burst")
	_check(_actor._state_time > 0.0, "enemy clock advances")
	_check(initial.distance_to(_visor_centre()) > 0.001, "live animation advances")


func _fall_clear() -> void:
	var last_head: Vector3 = _visor_centre()
	var last_body: Vector3 = _body_area.global_position
	var hit: RefCounted = (load("res://game/core/hit_info.gd") as Script).new()
	hit.target = _actor
	hit.damage = _actor.health
	hit.position = last_body
	hit.direction = (last_body - EYE).normalized()
	_actor.receive_hit(hit)
	_check(hit.killed and not _actor.is_alive(), "lethal body hit")
	_check(_head_area.collision_layer == 0 and _body_area.collision_layer == 0, "areas disabled")
	await process_frame
	await physics_frame
	await process_frame
	for mark: Vector3 in [last_head, last_body]:
		var touch: Node = _ray(mark)
		_check(touch == null or touch == _lens.get_parent().get_node("Floor"), "no ghost hit")
	var remains: Node = root.get_node_or_null("Fallen" + TYPES[_kind])
	if remains != null:
		remains.queue_free()


func _interrupt(phase: StringName) -> void:
	_kind = 0
	await _prepare_actor()
	_last_pose.clear()
	_actor.corpse_launched.connect(_verify_handoff.bind(phase))
	_motion.modification_processed.connect(_remember_pose)
	await _tick(0.0, 8)
	if phase != &"idle":
		_actor._set_state(&"windup")
		_actor.strike_phase = &"windup"
		for frame in 19:
			_actor.strike_progress = float(frame + 1) / 20.0
			await _tick(float(frame + 1) * _dt)
	if phase in [&"strike", &"recover"]:
		_actor._set_state(&"attack")
		_actor.strike_phase = &"strike"
		for frame in 5:
			_actor.strike_progress = float(frame + 1) / 6.0
			await _tick(float(frame + 1) * _dt)
	if phase == &"recover":
		_actor.strike_phase = &"recover"
		_actor.strike_progress = 0.25
		await _tick(0.15, 3)
	var bend: Vector4 = _skin.get_node("StrikePose").pose_now()
	_check(bend.is_zero_approx() if phase == &"idle" else bend.length() > 10.0, "claw staged")
	await _fall_clear()
	_check(_handoffs.has(phase), String(phase) + " observed incoming body")
	_actor.queue_free()
	await process_frame


func _remember_pose() -> void:
	# The modifier signal sees both StrikePose and FieldMotion before
	# Skeleton3D restores the underlying animation.
	if not _actor.is_alive():
		return
	_last_pose.resize(_skin.get_bone_count())
	for i in _last_pose.size():
		_last_pose[i] = _skin.global_transform * _skin.get_bone_global_pose(i)


func _verify_handoff(body: Node3D, phase: StringName) -> void:
	var rig: Skeleton3D = body.get_node("Model/Model/Armature/Skeleton3D")
	var release: Node = rig.get_node("ReleasePose")
	var count: int = rig.get_bone_count()
	var same: bool = _last_pose.size() == count and release._from.size() == count
	_check(same and count > 0, String(phase) + " complete incoming pose")
	if not same:
		return
	var peak: float = 0.0
	var distance: float = 0.0
	var worst: StringName
	for i in count:
		var joint: int = i
		var next := Transform3D.IDENTITY
		while joint >= 0:
			next = release._from[joint] * next
			joint = rig.get_bone_parent(joint)
		next = rig.global_transform * next
		var old: Transform3D = _last_pose[i]
		var a: Quaternion = old.basis.orthonormalized().get_rotation_quaternion()
		var b: Quaternion = next.basis.orthonormalized().get_rotation_quaternion()
		var degrees: float = rad_to_deg(a.angle_to(b))
		var gap: float = old.origin.distance_to(next.origin)
		if degrees > peak:
			worst = rig.get_bone_name(i)
			peak = degrees
		distance = maxf(distance, gap)
		_check(_skin.get_bone_name(i) == rig.get_bone_name(i), "same joint order")
		_check(degrees < 3.0 and gap < 0.01, "%s preserves %s" % [phase, rig.get_bone_name(i)])
	var row: Dictionary = {
		"bones": count,
		"angle": snappedf(peak, 0.001),
		"bone": worst,
		"distance": snappedf(distance, 0.0001),
	}
	_handoffs[phase] = row
	print("CLAW_RELEASE ", phase, " ", JSON.stringify(row))
