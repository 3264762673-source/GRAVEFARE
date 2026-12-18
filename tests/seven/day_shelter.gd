extends "res://tests/seven/day_masks.gd"
## Keep body, shell and face pinned while comparing the aperture and
## indirect reflection, then release the live warning from that same pose.


func _run() -> void:
	var out: String = OS.get_environment("CHECK_OUT")
	if (
			DisplayServer.get_name() == "headless"
			or not out.is_absolute_path()
			or not OS.get_user_data_dir().begins_with(out.path_join("home") + "/")
			or Engine.physics_ticks_per_second != 60
	):
		push_error("Use the isolated field profile with 60 Hz physics.")
		quit(2)
		return
	u = Util.new(self)
	_draw = true
	await u.enter_main(false)
	game = u.game_root()
	for i in 1500:
		if not game.boot_loading():
			break
		await process_frame
	game.settings.camera_strength = 0.0
	game.settings.changed.emit(&"camera_strength")
	var tier: StringName = _arg("tier", "low")
	u.check(game.graphics.tier == tier, "requested tier")
	var layers: int = root.canvas_cull_mask
	for chapter: int in [1, 2]:
		if not await _enter_field(chapter):
			break
		if chapter == 1:
			await _sample_pose("beam", Vector3(28.5, 0, 33.86), chapter)
			await _sample_pose("pier", Vector3(28.5, 0, 32.20), chapter)
		else:
			await _sample_pose("strip", Vector3(23.18, 0, 28.38), chapter)
		_lens.environment = null
		root.canvas_cull_mask = layers
		game.open_main_menu()
		await u.frames(6)
	u.data["tier"] = tier
	u.data["scale"] = root.scaling_3d_scale
	u.data["poses"] = _pairs
	u.check(_pairs.size() == 3, "three warning samples")
	u.finish("DAY_SHELTER_RESULT")


func _sample_pose(label: String, at: Vector3, chapter: int) -> void:
	var stand: Vector3 = at + Vector3(0.0, 0.0, 2.57)
	await _teleport(stand, at + Vector3(0, 1.13, 0))
	var host: Node3D = mission._spawn_enemy(at, &"bloater", &"test", false)
	host.set_physics_process(false)
	host.look_at(stand)
	var body: Node = host.get_node("BodyLight")
	var room: Node = host.get_node("RoomLight")
	var surface: MeshInstance3D = body.get_node(body.recipients[0])
	var face: MeshInstance3D = host.get_node(MOUNT)
	var mask: ShaderMaterial = face.material_override
	var skin: ShaderMaterial = surface.material_override
	u.check(room.region == chapter and body.region == chapter, label + " both receivers")
	await u.frames(14)
	paused = true
	var lens: Transform3D = _lens.global_transform
	var origin: Transform3D = face.global_transform
	var bellows: Vector4 = mask.get_shader_parameter(&"bellows")
	var centre: Vector3 = face.to_global(face.mesh.get_aabb().get_center())
	u.check(_lens.is_position_in_frustum(centre), label + " inside view")
	await _picture(label + "_rest")
	# Each debug pass isolates just one mesh, even though the face and
	# the larger rib plates normally share one receiver.
	for part: String in ["skin", "face"]:
		var material: ShaderMaterial = skin if part == "skin" else mask
		material.set_shader_parameter(&"relay_window", false)
		material.set_shader_parameter(&"alloy_preview", 8)
		await _picture(label + "_" + part + "_black")
		material.set_shader_parameter(&"alloy_preview", 9)
		await _picture(label + "_" + part + "_white")
		material.set_shader_parameter(&"relay_window", true)
		material.set_shader_parameter(&"alloy_preview", 8)
		await _picture(label + "_" + part + "_lit")
		material.set_shader_parameter(&"alloy_preview", 0)
	body.set_window_enabled(false)
	room.set_window_enabled(false)
	await _picture(label + "_close")
	body.set_window_enabled(true)
	room.set_window_enabled(true)
	await _picture(label + "_return")
	u.check(_lens.global_transform.is_equal_approx(lens), label + " frozen lens")
	u.check(face.global_transform.is_equal_approx(origin), label + " frozen pin")
	u.check(mask.get_shader_parameter(&"bellows") == bellows, label + " frozen signal")
	paused = false
	host.setup_swarm(player, false, Vector3.INF)
	host.start_swell()
	host.set_physics_process(true)
	for i in 60:
		await process_frame
		if host._state_time >= 0.60 * host.swell_time:
			break
	paused = true
	u.check(host.swelling and not host.exploded, label + " actual windup")
	u.check(host.state == &"windup" and not host.is_executable(), label + " committed")
	var glow: Node3D = host.get_node("Model/SwellGlow")
	var key: OmniLight3D = host.get_node("Model/SwellLight")
	u.check(glow.is_visible_in_tree() and key.is_visible_in_tree(), label + " active tell")
	u.check(_lens.global_transform.is_equal_approx(lens), label + " same eye")
	await _picture(label + "_tell")
	_pairs[label] = {
		"eye": _xyz(lens.origin),
		"pin": _xyz(centre),
		"secs": host._state_time,
		"fraction": host._state_time / host.swell_time,
		"glow": key.light_energy,
	}
	paused = false
	host.queue_free()
	# Let the world-space warning ring from this pose expire before the next.
	await u.frames(90)
