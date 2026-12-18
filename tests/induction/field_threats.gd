extends "res://tests/induction/field_visual.gd"
## Rendered checks for the induction variants. AI owns movement, contacts and
## warning clocks. Only the starting marks and scripted attack choices are set.

const POSE_PATH := ^"Model/Model/Armature/Skeleton3D/FieldMotion"
const RESULT := "FIELD_THREATS_RESULT"
const TELLS: Array[StringName] = [&"coil", &"draw_spit", &"inflate", &"load_sweep"]
const SIGNALS: Array[StringName] = [&"parry", &"", &"unblockable", &"unblockable"]

var _start_frame: int
var _index: int
var _actor: CharacterBody3D
var _motion: SkeletonModifier3D
var _shoulder: Quaternion
var _samples: int
var _rows: Array[Dictionary] = []


func _run() -> void:
	u = Util.new(self)
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/oath/threats")
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	_start_frame = Engine.get_physics_frames()
	if DisplayServer.get_name() == "headless":
		u.check(false, "field_threats requires a rendered window")
		u.finish(RESULT)
		return
	await u.enter_main(false)
	game = u.game_root()
	for frame in 800:
		if not game.boot_loading() or _elapsed() > 1200:
			break
		await process_frame
	if game.boot_loading():
		u.check(false, "entry timed out")
		u.finish(RESULT)
		return
	game.start_induction()
	level = game.level
	mission = level.get_node("Mission")
	player = game.player
	await u.frames(22)
	level.get_node("Orders").skip()
	await u.frames(5)
	game._set_gameplay_hud_visible(false)
	game._set_gameplay_blocked(true)
	player.invulnerable = true
	player.global_position = Vector3(30.0, 0.0, 39.0)
	rig = (load("res://tests/induction/field_visual.tscn") as PackedScene).instantiate() as Node3D
	level.add_child(rig)
	lens = rig.get_node("Camera") as Camera3D
	lens.make_current()
	rig.get_node("PortraitLights").show()
	await u.frames(3)
	for i in KINDS.size():
		_index = i
		if await _place(3.15 if i == 1 else 7.5):
			await _attack_sequence()
		await _dismiss()
		# Fresh subjects let the committed bloater react to a hit before swelling.
		if await _place(6.5):
			await _contact_sequence()
		await _dismiss()
	_index = 3
	if await _place(8.0):
		await _charge_sequence()
	await _dismiss()
	u.check(not mission.gallery_entered, "fixture stayed outside the encounter trigger")
	game.open_main_menu()
	await u.frames(4)
	u.data["samples"] = _rows
	u.data["physics_frames"] = _elapsed()
	u.check(_elapsed() < 4500, "physics budget")
	u.finish(RESULT)


func _elapsed() -> int:
	return Engine.get_physics_frames() - _start_frame


func _place(distance: float) -> bool:
	var at: Vector3 = player.global_position + Vector3.FORWARD * distance
	at.y = 0.0
	_actor = mission._spawn_enemy(at, KINDS[_index], &"inspection", false)
	_actor.set_physics_process(false)
	_motion = _actor.get_node_or_null(POSE_PATH) as SkeletonModifier3D
	var valid: bool = _motion != null and _motion.active and _motion.has_method(&"rig_valid") \
			and _motion.rig_valid() and _motion.profile == _index
	u.check(valid, "%s active modifier and named joints" % KINDS[_index])
	if not valid:
		return false
	var skeleton: Skeleton3D = _motion.get_parent() as Skeleton3D
	_samples = 0
	# Read before the skeleton restores unmodified poses at the end of the frame.
	_motion.modification_processed.connect(_on_modified.bind(skeleton, skeleton.find_bone("LeftShoulder")))
	_frame_subject()
	await RenderingServer.frame_post_draw
	return true


func _on_modified(skeleton: Skeleton3D, joint: int) -> void:
	_shoulder = skeleton.get_bone_pose_rotation(joint)
	_samples += 1


func _dismiss() -> void:
	if is_instance_valid(_actor):
		_actor.queue_free()
	await u.frames(3)


func _frame_subject(include_marker: bool = false) -> void:
	rig.global_position = _actor.global_position
	var height: float = HEIGHTS[_index]
	var center: Vector3 = rig.global_position + Vector3.UP * height * (0.58 if include_marker else 0.54)
	var offset: Vector3 = Vector3(0.37, 0.12, 0.93)
	if _index == 3:
		offset = Vector3(0.58, 0.29, 0.77)
	lens.global_position = center + offset * height * (2.42 if include_marker else 2.05)
	lens.look_at(center)


func _observe(pose: StringName, phase: float = 0.0, impact: bool = false) -> bool:
	var until: int = mini(4200, _elapsed() + 185)
	while _elapsed() < until and is_instance_valid(_actor) and _actor.is_alive():
		_frame_subject(pose == &"spent")
		await RenderingServer.frame_post_draw
		if not is_instance_valid(_motion) or _motion.motion_state() != pose:
			continue
		if _motion.motion_phase() < phase or _samples == 0:
			continue
		if impact and _motion.impact_weight() < 0.10:
			continue
		var tag: String = "%s_%s" % [KINDS[_index], pose]
		var row: Dictionary = {
			"tag": tag, "frame": _elapsed(), "state": _actor.state,
			"phase": _motion.motion_phase(), "strength": _motion.pose_strength(),
			"impact": _motion.impact_weight(), "side": _motion.impact_side(),
			"telegraph": _actor.telegraph_kind(), "speed": _actor.velocity.length(),
			"distance": _actor.global_position.distance_to(player.global_position),
		}
		u.check(_shoulder.is_finite() and _shoulder.is_normalized(), tag + " valid shoulder")
		u.check(float(row.phase) <= 1.001 and is_finite(float(row.strength)), tag + " phase and strength")
		if pose not in [&"watch", &"execution", &"recover"]:
			u.check(float(row.strength) > 0.01, tag + " active pose")
		if pose in TELLS or pose in [&"brace", &"rush", &"spent"]:
			# Capture this exact sample. A further post-draw wait can miss the hit.
			var shot: Image = root.get_texture().get_image()
			var path: String = u.out_dir.path_join(tag + ".png")
			u.check(shot != null and not shot.is_empty() and shot.save_png(path) == OK, tag + " screenshot")
			row["image"] = path
		_rows.append(row)
		print("FIELD_THREAT ", JSON.stringify(row))
		return true
	u.check(false, "%s timed out waiting for %s" % [KINDS[_index], pose])
	return false


func _attack_sequence() -> void:
	if not await _observe(&"watch"):
		return
	var resting: Quaternion = _shoulder
	_actor.setup_swarm(player, false, Vector3.INF)
	if _index == 0:
		_actor.set_charger(true)
	elif _index == 3:
		_actor.force_attack(&"sweep")
	_actor.set_physics_process(true)
	var pursuit: StringName = &"withdraw" if _index == 1 else &"pursue"
	if not await _observe(pursuit, 0.25):
		return
	u.check(_actor.velocity.length() > 0.4, "%s real locomotion" % KINDS[_index])
	if not await _observe(TELLS[_index], 0.62):
		return
	u.check(resting.angle_to(_shoulder) > 0.005, "%s shoulder changed" % KINDS[_index])
	u.check(_motion.pose_strength() > 1.0, "%s visible preparation" % KINDS[_index])
	if _index != 1:
		_check_signal(SIGNALS[_index])
	match _index:
		0:
			if await _observe(&"strike"):
				await _observe(&"recover")
		1:
			var light: OmniLight3D = _actor.get_node("SpitGlow")
			u.check(light.is_visible_in_tree() and light.light_energy > 1.0, "spit glow charges")
			if await _observe(&"release", 0.02):
				u.check(_actor.shots_fired == 1 and not light.visible, "single release after warning")
		2:
			u.check(_actor.swelling and not _actor.is_executable(), "swell commits before burst")
			u.check(_actor.get_node("Model/SwellGlow").is_visible_in_tree(), "swell visible")
		3:
			_check_shape(&"fan")
			if await _observe(&"release"):
				u.check(not _actor.warning().visible, "sweep fan cleared")


func _check_signal(expected: StringName) -> void:
	var ring: Node3D = _actor.get_node_or_null("TelegraphGlow/Ring") as Node3D
	u.check(_actor.telegraph_kind() == expected and ring != null and ring.is_visible_in_tree(),
			"%s %s warning visible" % [KINDS[_index], expected])


func _check_shape(shape: StringName) -> void:
	var warning: Dictionary = _actor.warning().warning_state()
	u.check(warning.visible and warning.shape == shape and warning.progress > 0.0, "elite " + String(shape))


func _charge_sequence() -> void:
	_actor.setup_swarm(player, false, Vector3.INF)
	_actor.force_attack(&"charge")
	_actor.set_physics_process(true)
	if not await _observe(&"brace", 0.60):
		return
	_check_signal(&"unblockable")
	_check_shape(&"line")
	var line: Node3D = _actor.warning()
	var start: Vector3 = _actor.global_position
	if not await _observe(&"rush", 0.50):
		return
	u.check(line.visible and line.locked, "charge line locked to ground")
	u.check(_actor.velocity.length() > 1.0 and start.distance_to(_actor.global_position) > 0.25,
			"charge advances through lane")
	if await _observe(&"recover"):
		u.check(not line.visible and _actor.telegraph_kind() == &"", "charge warning cleared")


func _contact_sequence() -> void:
	var side: float = -1.0 if _index % 2 == 0 else 1.0
	var info: Object = (load("res://game/core/hit_info.gd") as Script).new()
	info.target = _actor
	info.attacker = player
	info.direction = _actor.global_basis.x.normalized() * side
	info.position = _actor.aim_point()
	info.normal = -info.direction
	info.region = &"torso"
	info.damage = _actor.health * 0.94
	_actor.set_physics_process(true)
	(load("res://game/core/combat_rules.gd") as Script).call(&"resolve", info)
	u.check(not info.killed and _actor.is_executable(), "%s nonlethal opening" % KINDS[_index])
	if not await _observe(&"spent", 0.0, true):
		return
	u.check(_motion.impact_side() * side > 0.90, "%s impulse side" % KINDS[_index])
	await u.frames(22)
	await RenderingServer.frame_post_draw
	u.check(_motion.impact_weight() < 0.05, "%s recoil decayed" % KINDS[_index])
	var marker: Node3D = _actor.get_node_or_null("TelegraphGlow/Marker") as Node3D
	u.check(marker != null and marker.is_visible_in_tree(), "%s finisher marker" % KINDS[_index])
	if marker != null:
		var margin: float = lens.unproject_position(marker.global_position).y
		u.check(margin > root.get_visible_rect().size.y * 0.09, "%s finisher headroom" % KINDS[_index])
	if _actor.is_executable():
		_actor.begin_execution(player)
		if await _observe(&"execution"):
			u.check(not _actor.is_hittable() and not _actor.is_executable(), "execution lock")
	else:
		u.check(false, "%s execution window closed early" % KINDS[_index])
