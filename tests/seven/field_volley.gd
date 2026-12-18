extends "res://tests/induction/field_phone.gd"
## Hold the actual touch control while tracking each opponent's torso.
## Default starts during attacks. Use stance=live for ordinary pursuit.
## Use record with a renderer to preserve the frames around each fall.
## The director is stopped, but no health, ammo, hit or kill is injected.

const RIG := ^"Model/Model/Armature/Skeleton3D"
const VALVE := ^"Model/PressureMask/Valve"
const KINDS: Array[StringName] = [&"xeno", &"spitter", &"bloater", &"elite"]

var _subject: Node3D
var _contacts: Array[Dictionary] = []
var _transitions: Array[String] = []
var _swings: Array[String] = []
var _tick_id: int
var _death_count: int
var _death_pose: Transform3D
var _fallen: Node3D
var _incoming: Dictionary
var _blasts: Array[int] = []
var _record_death: bool
var _rendered: bool
var _staged: bool


func _run() -> void:
	await _enter_phone()
	_rendered = DisplayServer.get_name() != "headless"
	_record_death = "record" in OS.get_cmdline_user_args() and _rendered
	_staged = _arg("stance", "tell") == "tell"
	game.settings.can_save = false
	game.settings.set_value(&"vibration", false)
	game.settings.set_value(&"impact_detail", true)
	var quality: StringName = game.graphics.setting
	game.graphics.apply(StringName(_arg("tier", "low")))
	mission.set_physics_process(false)
	mission.set_process(false)
	for mob: Node in get_nodes_in_group(&"enemy"):
		mob.queue_free()
	await u.frames(7)
	var events: Node = root.get_node("CombatEvents")
	events.enemy_state_changed.connect(_track_state)
	events.enemy_attack.connect(_track_attack)
	events.hit_landed.connect(_track_hit)
	events.enemy_killed.connect(_track_kill)
	events.explosion.connect(_track_blast)
	events.weapon_fired.connect(func(_a: StringName, _b: Transform3D) -> void: _shots += 1)
	events.execution_started.connect(func(_a: Node3D) -> void: _executions += 1)
	u.data["rendered"] = _rendered
	u.data["staged"] = _staged
	for kind: StringName in KINDS:
		await _pressure(kind)
	u.check(_shots > 0 and _executions == 0, "unassisted fire without a finisher")
	game.open_main_menu()
	game.graphics.apply(quality)
	await u.frames(4)
	u.finish("FIELD_VOLLEY_RESULT")


func _track_hit(info: RefCounted) -> void:
	if info.attacker != player or info.target != _subject:
		return
	_contacts.append(
			{
				"frame": _tick_id,
				"tier": info.tier,
				"power": info.damage,
				"health": _subject.health,
				"state": _subject.state,
				"weak": info.is_weakpoint,
				"region": info.region,
				"killed": info.killed,
				"peak": 0.0,
				"frozen": 0,
				"reaction": "",
				"motion": "",
				"end": 0.0,
			}
	)


func _track_state(actor: Node3D, value: StringName) -> void:
	if actor == _subject:
		_transitions.append("%d:%s" % [_tick_id, value])


func _track_attack(actor: Node3D, value: StringName) -> void:
	if actor == _subject:
		_swings.append("%d:%s" % [_tick_id, value])


func _track_kill(actor: Node3D, _info: RefCounted) -> void:
	if actor == _subject:
		# process_frame precedes animation. The outgoing mask can move
		# one more time before the fatal contact, especially at 24 Hz.
		_death_pose = _pose(actor)
		_death_count += 1


func _track_blast(at: Vector3, radius: float) -> void:
	if not is_instance_valid(_subject) or _subject.get_meta(&"kind", &"") != &"bloater":
		return
	if radius > 0.0 and at.distance_to(_subject.global_position) < 1.0:
		_blasts.append(_tick_id)


func _launched(fallen: Node3D) -> void:
	# At 15 Hz the body can turn through several physics steps before the
	# next draw. Separate its actual incoming pose from that later motion.
	_fallen = fallen
	_incoming = _incoming_pose(_death_pose, fallen)


func _sample_display() -> void:
	if _rendered:
		await RenderingServer.frame_post_draw
	else:
		await process_frame


func _pose(actor: Node3D) -> Transform3D:
	var valve: MeshInstance3D = actor.get_node(VALVE)
	var mark: Vector3 = valve.to_global(valve.get_aabb().get_center())
	return Transform3D(valve.global_basis.orthonormalized(), mark)


func _measure(a: Transform3D, b: Transform3D) -> Dictionary:
	var lens: Camera3D = root.get_camera_3d()
	var p: Vector2 = lens.unproject_position(a.origin)
	var q: Vector2 = lens.unproject_position(b.origin)
	var spin: float = a.basis.get_rotation_quaternion().angle_to(b.basis.get_rotation_quaternion())
	return {
		"offset_m": snappedf(a.origin.distance_to(b.origin), 0.001),
		"pixels": snappedf(p.distance_to(q), 0.1),
		"angle": snappedf(rad_to_deg(spin), 0.1),
	}


func _incoming_pose(prior: Transform3D, fallen: Node3D) -> Dictionary:
	# A headless process_frame can arrive before a newly added attachment
	# has its first update. Reconstruct the incoming mask from the actual
	# stored joints, independently of the outgoing BoneAttachment3D.
	var rig: Skeleton3D = fallen.get_node(RIG)
	var release: Node = rig.get_node_or_null("ReleasePose")
	if release == null or release._from.size() != rig.get_bone_count():
		return {}
	var joint: int = rig.find_bone("Head")
	if joint < 0:
		return {}
	var bone := Transform3D.IDENTITY
	while joint >= 0:
		bone = release._from[joint] * bone
		joint = rig.get_bone_parent(joint)
	var valve: MeshInstance3D = fallen.get_node(VALVE)
	var pressed: Transform3D = rig.global_transform * bone * valve.transform
	var centre: Vector3 = pressed * valve.get_aabb().get_center()
	var stored := Transform3D(pressed.basis.orthonormalized(), centre)
	return _measure(prior, stored)


func _sample_hit(motion: Node) -> void:
	if _contacts.is_empty() or not _subject.is_alive():
		return
	var report: Dictionary = _contacts.back()
	if _subject._freeze_left > 0.0:
		report.frozen += 1
		return
	var weight: float = motion.impact_weight()
	report.end = snappedf(weight, 0.001)
	if motion._hit_age > 0.0 and motion._hit_age <= 0.1 and weight > report.peak:
		report.peak = snappedf(weight, 0.001)
		report.reaction = motion.reaction_state()
		report.motion = motion.motion_state()


func _check_hits(kind: StringName, shots: int, initial: StringName) -> void:
	var label := String(kind)
	u.check(_death_count == 1, label + " one kill")
	u.check(shots >= _contacts.size() and not _contacts.is_empty(), label + " real contacts")
	if _contacts.is_empty():
		return
	u.check(_contacts.back().killed and _contacts.back().tier >= 3, label + " final contact")
	var jolts: int = 0
	var dropped: int = 0
	var last_frame: int = -1
	for contact: Dictionary in _contacts:
		if contact.killed:
			continue
		if contact.frame > last_frame and contact.peak > 0.25 and not contact.reaction.is_empty():
			jolts += 1
		if contact.peak > contact.end + 0.02:
			dropped += 1
		last_frame = contact.frame
	u.check(jolts == _contacts.size() - 1, label + " flinch per surviving contact")
	if kind == &"elite":
		u.check(jolts >= 10 and dropped >= 5, "armour absorbs a sustained burst and relaxes")
		u.check(_subject.low_health_triggered, "guard interrupted at vulnerability")
		if _staged:
			u.check(initial == &"sweep" and _contacts.front().state == &"sweep", "sweep held")
	elif _staged:
		u.check(initial == &"windup" and jolts > 0, label + " hit during windup")
		if kind == &"bloater":
			u.check(_contacts.front().state == &"windup", "carrier keeps swelling")
		else:
			u.check(
					_contacts.front().state == &"stagger" and _swings.is_empty(),
					label + " interrupted"
			)


func _check_transfer(kind: StringName, incoming: Dictionary, shown: Dictionary) -> void:
	var label := String(kind)
	if kind == &"bloater":
		u.check(incoming.is_empty() and shown.is_empty(), "carrier bursts without a body")
		return
	u.check(not incoming.is_empty(), label + " incoming rig stores a pose")
	if not incoming.is_empty():
		u.check(incoming.offset_m < 0.14 and incoming.angle < 12.0, label + " preserves mask")
	if _rendered:
		u.check(not shown.is_empty(), label + " corpse on screen")
		if not shown.is_empty():
			u.check(shown.gap <= 1, label + " appears within one rendered frame")
			u.check(shown.pixels < 20.0 and shown.angle < 22.0, label + " no visible snap")


func _pressure(kind: StringName) -> void:
	var start_shots: int = _shots
	_contacts = []
	_transitions = []
	_swings = []
	_blasts = []
	_death_count = 0
	_death_pose = Transform3D.IDENTITY
	_fallen = null
	_incoming = {}
	_tick_id = 0
	var at: Vector3 = player.global_position + Vector3.FORWARD * 5.0
	_subject = mission._spawn_enemy(at, kind, &"inspection", true)
	var body: Node3D = _subject.get_node("TorsoHitbox")
	var gesture: Node = _subject.get_node(RIG).get_node("FieldMotion")
	# Sample the pose on the live modifier clock. A process_frame poll can
	# accidentally assign one shot's peak to the next at low frame rates.
	gesture.modification_processed.connect(_sample_hit.bind(gesture))
	_subject.corpse_launched.connect(_launched)
	_face(body.global_position)
	if _staged:
		if kind == &"bloater":
			_subject.start_swell()
		else:
			_subject._set_state(&"sweep" if kind == &"elite" else &"windup")
	for i in 3:
		await _sample_display()
	var before: StringName = _subject.state
	var prior: Transform3D = _pose(_subject)
	var alive: Image
	var shown: Dictionary = {}
	var dead_frame: int = -1
	var pad_pos: Vector2 = _point(&"fire")
	_tap(1, pad_pos, true)
	for frame in 1100:
		_tick_id = frame
		await _sample_display()
		if not is_instance_valid(_subject):
			break
		if _subject.is_alive():
			prior = _pose(_subject)
			_face(body.global_position)
			if _record_death and _subject.health <= 50.0:
				alive = root.get_texture().get_image()
			continue
		if dead_frame == -1:
			dead_frame = frame
			_tap(1, pad_pos, false)
			if alive != null:
				alive.save_jpg(u.out_dir.path_join("%s_live.jpg" % kind), 0.94)
		if _rendered and shown.is_empty() and is_instance_valid(_fallen):
			shown = _measure(prior, _pose(_fallen))
			shown["gap"] = frame - dead_frame
		if _record_death and frame - dead_frame in [0, 1, 3, 8]:
			var shot: String = "%s_fall_%d.jpg" % [kind, frame - dead_frame]
			root.get_texture().get_image().save_jpg(u.out_dir.path_join(shot), 0.94)
		# The carrier emits a delayed blast. Ten display frames are less
		# than the fuse time on high refresh displays.
		if kind == &"bloater":
			if not _blasts.is_empty() and frame == _blasts[0] + 2 and _record_death:
				var photo: Image = root.get_texture().get_image()
				photo.save_jpg(u.out_dir.path_join("carrier_blast.jpg"), 0.94)
			var waiting: bool = _blasts.is_empty() or frame < _blasts[0] + 5
			if waiting and frame - dead_frame < 90:
				continue
		if frame - dead_frame >= 10:
			break
	if dead_frame < 0:
		_tap(1, pad_pos, false)
	var shots: int = _shots - start_shots
	var row: Dictionary = {
		"kind": kind,
		"stance": before,
		"shots": shots,
		"hits": _contacts,
		"states": _transitions,
		"attacks": _swings,
		"kills": _death_count,
		"blasts": _blasts,
		"death_frame": dead_frame,
		"incoming": _incoming,
		"shown": shown,
		"body": is_instance_valid(_fallen),
	}
	u.data[kind] = row
	print("FIELD_VOLLEY ", kind, " shots=", shots, " incoming=", _incoming, " shown=", shown)
	_check_hits(kind, shots, before)
	if kind == &"bloater":
		u.check(_blasts.size() == 1 and _blasts[0] > dead_frame, "one delayed carrier blast")
	u.check(row.body == (kind != &"bloater"), String(kind) + " fall or burst")
	_check_transfer(kind, _incoming, shown)
	if is_instance_valid(_subject):
		_subject.queue_free()
	if is_instance_valid(_fallen):
		_fallen.queue_free()
	await u.frames(4)
