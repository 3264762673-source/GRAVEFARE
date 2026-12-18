extends "res://tests/induction/field_phone.gd"
## Drive the live offer and the real close-up. Sample the *last* pose of
## the falling guard, the recovery and the short continuation at floor level.

var _keel: Node3D
var _killed: int = 0
var _finished: int = 0
var _capture: bool
var _samples: Array[Dictionary] = []
var _origin: Vector3
var _shoulder_point: Vector3
var _impacts: int = 0


func _run() -> void:
	await _enter_phone()
	_capture = "record" in OS.get_cmdline_user_args() and DisplayServer.get_name() != "headless"
	game.settings.can_save = false
	game.settings.set_value(&"vibration", false)
	game.settings.set_value(&"impact_detail", true)
	var quality: StringName = game.graphics.setting
	game.graphics.apply(StringName(_arg("tier", "medium")))
	mission.set_physics_process(false)
	mission.set_process(false)
	for mob: Node in get_nodes_in_group(&"enemy"):
		mob.queue_free()
	_keel = level.get_node("FieldShards/Keel")
	var events: Node = root.get_node("CombatEvents")
	events.enemy_killed.connect(func(_a: Node3D, _b: RefCounted) -> void: _killed += 1)
	events.execution_finished.connect(func(_a: Node3D) -> void: _finished += 1)
	events.execution_started.connect(func(_a: Node3D) -> void: _executions += 1)
	var fx: Node = get_first_node_in_group(&"effects_director")
	fx.get_node("Gore").gore_played.connect(_burst)
	events.weapon_fired.connect(func(_a: StringName, _b: Transform3D) -> void: _shots += 1)
	await u.frames(7)
	u.check(not _keel.visible and not _keel.is_processing(), "no frame cost at rest")
	u.check(_keel._settings == game.settings, "live field preferences")
	u.check(_keel.find_children("*", "CollisionObject3D").is_empty(), "no physics")
	u.check(_keel.find_children("*", "Light3D").is_empty(), "no extra lights")
	u.check(_keel.find_children("*", "Skeleton3D").is_empty(), "one actor rig")
	await _match("first", 1.0)
	if not "single" in OS.get_cmdline_user_args():
		await _match("half", 0.5)
		await _match("quiet", 0.0)
		await _match("disabled", 1.0)
		if "all" in OS.get_cmdline_user_args():
			for i in 3:
				await _match("last%d" % i, 1.0)
			var clips: Dictionary = {}
			for key: String in ["first", "half", "quiet", "disabled", "last0", "last1", "last2"]:
				clips[u.data[key]["clip"]] = true
			u.check(clips.size() == 7, "all seven action variants tested")
	u.check(
			_shots == 0 and _executions == _killed and _finished == _killed,
			"one action per victim"
	)
	u.data["samples"] = _samples
	u.data["takes"] = _keel.takes
	u.data["deaths"] = _killed
	game.open_main_menu()
	game.graphics.apply(quality)
	await u.frames(6)
	u.check(is_equal_approx(Engine.time_scale, 1.0), "menu on normal clock")
	u.finish("IMPACT_FALL_RESULT")


func _burst(tier: int, at: Vector3) -> void:
	if tier >= 4:
		_impacts += 1
		_origin = at


func _draw() -> void:
	if DisplayServer.get_name() == "headless":
		await process_frame
	else:
		await RenderingServer.frame_post_draw


func _match(label: String, gain: float) -> void:
	game.settings.set_value(&"camera_strength", gain)
	game.settings.set_value(&"impact_detail", label != "disabled")
	game.settings.set_value(&"flash_strength", gain)
	var at: Vector3 = player.global_position + Vector3.FORWARD * 1.7
	var host: Node3D = mission._spawn_enemy(at, &"elite", &"inspection", false)
	host.stagger_for(5.0)
	host.open_finisher_window(5.0)
	var anchor: MeshInstance3D = host.get_node("Model/MantleAnchor/Mantle")
	_face(host.aim_point() - Vector3.UP * 0.25)
	await u.frames(6)
	u.check(player.weapons.fire_execution_target() == host and pad._execute, label + " offered")
	var taken: int = _keel.takes
	var fallen: int = _finished
	var last: Transform3D = anchor.global_transform
	var prior: Image
	var shift: float = 0.0
	var drawn: int = 0
	var offset: float = 0.0
	var negative: float = 0.0
	var positive: float = 0.0
	var settling: float = 0.0
	var impacts: int = _impacts
	var light_end: float = INF
	var clip: StringName
	var strike_at: float = 0.0
	var top: float = 0.0
	var image_idx: int = 0
	var times: Array[float] = [0.0, 0.035, 0.077, 0.100, 0.148, 0.201, 0.235, 0.285, 0.344]
	var initial_ammo: int = player.weapons.rounds()
	_press(&"fire")
	for i in 900:
		await _draw()
		if _finished == fallen:
			var shot: Node = player._execution_stage
			if is_instance_valid(shot) and shot.active:
				clip = shot._chosen_clip
				strike_at = shot.duration - shot._last_contact
				offset = maxf(offset, shot.displacement.length())
				negative = minf(negative, shot.displacement.x)
				positive = maxf(positive, shot.displacement.x)
				light_end = shot._key_light.light_energy
				if shot.duration - shot.elapsed < 0.10:
					settling = maxf(settling, shot.displacement.length())
			if _capture and label == "first" and player.locked:
				if is_instance_valid(shot) and shot.duration - shot.elapsed < 0.058:
					prior = root.get_texture().get_image()
			last = anchor.global_transform
			continue
		if drawn == 0:
			u.check(not player.locked and player.camera.current, label + " control restored")
			u.check(not host.visible and not host.is_alive(), label + " host stays dead")
			u.check(
					host.collision_layer == 0 and host.collision_mask == 0,
					label + " host collision off"
			)
			u.check(player.weapons.rounds() >= initial_ammo, label + " no round spent")
			u.check(_keel.visible == (label != "disabled"), label + " first pose on completion")
			if prior != null:
				u.check(
						prior.save_jpg(u.out_dir.path_join("before.jpg"), 0.94) == OK,
						"last falling frame"
				)
			if label == "disabled":
				break
			if not _keel.visible:
				break
			_shoulder_point = _keel._port.global_position
			shift = last.origin.distance_to(_shoulder_point)
			u.check(shift < 0.088, "continuous shoulder root " + label)
			u.check(
					_keel._coat.skin == host.get_node("Model/Model/Armature/Skeleton3D/char1").skin,
					"same rig binding"
			)
			u.check(
					_keel._port.global_transform.is_equal_approx(_keel._starboard.global_transform),
					"whole at contact"
			)
			u.check(_keel._port.material_override == anchor.material_override, "same surface")
			u.check(_keel.elapsed < 0.001, "do not charge the previous frame")
		drawn += 1
		var width: float = _keel._port.global_position.distance_to(_keel._starboard.global_position)
		top = maxf(top, width)
		var seconds: float = _keel.elapsed
		if label == "first":
			_samples.append(
					{
						"age": seconds,
						"scale": Engine.time_scale,
						"clock": Engine.get_process_frames(),
						"separation": width,
						"centre": str(_keel._port.global_position),
						"visible": _keel.visible,
					}
			)
			if (
					_capture
					and image_idx < times.size()
					and (seconds + 0.001 >= times[image_idx] or not _keel.visible)
			):
				var file: String = "sample_%02d.jpg" % image_idx
				var image: Image = root.get_texture().get_image()
				u.check(image.save_jpg(u.out_dir.path_join(file), 0.94) == OK, file)
				image_idx += 1
		if label == "half" and drawn == 2:
			game.settings.set_value(&"impact_detail", false)
			u.check(not _keel.visible and not _keel.is_processing(), "mid-gesture opt out")
			game.settings.set_value(&"impact_detail", true)
			u.check(not _keel.visible, "cannot revive shards with the setting")
		if label == "quiet" and drawn == 2:
			host.queue_free()
		if not _keel.visible:
			break
		if seconds > 0.48 or drawn > 100:
			break
	u.check(_finished - fallen == 1 and _killed == _finished, label + " confirmed exactly once")
	u.check(_impacts == impacts + 1, label + " one burst")
	if label != "disabled":
		u.check(
				_shoulder_point.distance_to(_origin) < 0.14,
				label + " physical pieces follow the shoulder"
		)
	if gain > 0.0:
		u.check(
				positive > 0.003 * gain and negative < -0.003 * gain,
				label + " two opposing impulses"
		)
	u.check(offset <= 0.051 * gain + 0.0001, label + " obey shake setting")
	u.check(settling < 0.003 and light_end < 2.1, label + " no recoil or light pop on return")
	u.check(_keel.takes == taken + int(label != "disabled"), label + " no duplicate layers")
	u.check(not _keel.visible and not _keel.is_processing(), label + " returned to pool")
	u.check(_keel._coat.skin == null and _keel._visor.mesh == null, label + " release bindings")
	if label == "first":
		u.check(top > 0.31, "fragments separate")
		u.check(
				_keel.elapsed >= _keel.duration and _keel.elapsed < _keel.duration + 0.085,
				"bounded hold"
		)
	if is_instance_valid(host) and not host.is_queued_for_deletion():
		host.queue_free()
	u.data[label] = {
		"draws": drawn,
		"shift": shift,
		"widest": top,
		"age": _keel.elapsed,
		"clip": clip,
		"recover": strike_at,
		"settling": settling,
		"peak": offset,
		"left": negative,
		"right": positive,
		"last_key": light_end,
		"shoulder": str(_shoulder_point),
		"burst": str(_origin),
	}
	await u.frames(14)
