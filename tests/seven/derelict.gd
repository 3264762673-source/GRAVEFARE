extends "res://tests/induction/field_phone.gd"
## Fixed player-height survey of damage, approach lanes and intact wayfinding.
## Run rendered with a private CHECK_OUT. Optional -- chapters=23 input=touch tier=medium

# Feet (in metres), yaw and pitch (in radians). Keep the live camera, weapon and HUD.
const VIEWS := {
	1: {
		"passage": [Vector3(22.5, 0, 40.6), 1.55, -0.08],
		"west": [Vector3(14, 0, 40.5), 1.34, -0.08],
		"span": [Vector3(30, 0, 34), 0.0, 0.08],
		"aisle": [Vector3(29, 0, 38), 0.84, -0.1],
	},
	2: {
		"south": [Vector3(20, 0, 37.2), 0.12, 0.02],
		"east": [Vector3(23, 0, 37.2), -1.12, 0.14],
		"under": [Vector3(14.5, 0, 35.6), 1.9, 0.03],
		"gallery": [Vector3(34, 5, 38), 0.49, -0.17],
		"return": [Vector3(18, 0, 30), 3.1, 0.12],
		"pump": [Vector3(-3.7, 0, 39.6), 0.0, 0.025],
		"line": [Vector3(-3.84, 0, 17.6), -0.9, -0.145],
		"join": [Vector3(-3.79, 0, 29.15), 0.91, 0.287],
		"intake": [Vector3(-3.81, 0, 9.8), -0.086, 0.025],
		"vent": [Vector3(5.26, 0, 45.69), 1.96, 0.106],
		"exhaust": [Vector3(27.7, 0, 39.8), -1.04, 0.105],
		"grate": [Vector3(18, 0, 38.3), 1.03, -0.39],
		"wheel": [Vector3(5.2, 0, 9.5), 0.1, 0.02],
		"core": [Vector3(17.5, 0, 24.8), -0.08, 0.19],
	},
	3: {
		"siding": [Vector3(3, 0, 73), -0.28, 0.0],
		"door": [Vector3(-8.4, 0, 64), 0.21, 0.02],
		"corner": [Vector3(-3.7, 0, 60.7), 0.71, -0.22],
		"store": [Vector3(-10.4, 0, 54.3), 0.17, -0.03],
		"platform": [Vector3(-5.84, 0, 63.4), -0.18, -0.33],
		"bend": [Vector3(-2.9, 0, 46.7), -0.31, 0.035],
		"switch": [Vector3(9.8, 0, 20.1), -0.03, 0.04],
		"exit": [Vector3(2.8, 0, -31.8), 0.21, 0.01],
	},
	4: {
		"desk": [Vector3(-3.6, 0, 20.1), -2.49, 0.14],
		"ramp": [Vector3(2.9, 0, 24.8), 0.11, 0],
		"index": [Vector3(1.8, 0, 19), 1.7, 0.07],
		"shaft": [Vector3(5.2, 5, 11), 0.45, -0.32],
	},
	5: {
		"yard": [Vector3(3, 0, 9.4), 0.08, 0.05],
		"wall": [Vector3(-2.1, 0, 9), 1.62, 0.22],
		"platform": [Vector3(-2, 4, 26), 0.75, -0.11],
		"east": [Vector3(9, 0, 7), -0.88, 0.1],
		"gate": [Vector3(7, 0, -9), 0.39, 0.12],
	},
}


func _views_to_capture() -> Dictionary:
	return VIEWS


func _result_marker() -> String:
	return "DERELICT_RESULT"


func _run() -> void:
	u = Util.new(self)
	await u.enter_main(false)
	game = u.game_root()
	game.settings.can_save = false
	if DisplayServer.get_name() == "headless":
		game.open_main_menu()
	else:
		while game.boot_loading():
			await process_frame
	game.touch.force_visible = _arg("input", "desktop") == "touch"
	if game.touch.force_visible:
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
		root.size = Vector2i(844, 390)
	var requested := StringName(_arg("tier", "medium" if game.touch.force_visible else "high"))
	game.graphics.apply(requested)
	u.data["tier"] = game.graphics.tier
	u.data["viewport"] = str(root.size)
	await load("res://tests/seven/night_ticket.gd").open(game)
	var chapters := _arg("chapters", "12345")
	var views := _views_to_capture()
	for chapter: int in views:
		if not str(chapter) in chapters:
			continue
		await game.start_induction(chapter)
		level = game.level
		if chapter == 1:
			var opening: Node = level.get_node("Orders")
			for tick in 600:
				if not opening.preparing:
					break
				await process_frame
			await u.frames(70)
			opening.skip()
		player = game.player
		# Desktop mouse motion is normally applied as it arrives, even
		# with character physics stopped. Only the fixture writes the view.
		player.set_input_owner(&"script")
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		await u.frames(20)
		player.invulnerable = true
		player.set_physics_process(false)
		mission = level.get_node("Mission")
		mission.set_physics_process(false)
		# Loading advances by rendered frames. A fixed number of physics
		# ticks can leave part of the station hidden on the first approach.
		var stage := level.get_node("LoadStager")
		for draw in 240:
			if stage.call(&"is_done"):
				break
			await process_frame
		u.check(stage.call(&"is_done"), "fully staged chapter %d" % chapter)
		u.check(game.graphics.tier == requested, "capture tier %d" % chapter)
		var ruin := level.get_node("Ruin") as Node3D
		_check_scenery(ruin, chapter)
		if chapter == 2:
			_check_pump_sign(ruin)
		if chapter in [3, 5]:
			_check_rail(ruin, chapter)
		await _record("%d_entry" % chapter)
		for view: String in views[chapter]:
			var pose: Array = views[chapter][view]
			player.global_position = pose[0]
			player.rotation.y = pose[1]
			player.pitch = pose[2]
			player.head.rotation.x = pose[2]
			await _record("%d_%s" % [chapter, view])
		var saved: StringName = game.graphics.setting
		for tier: StringName in [&"low", &"medium", &"high"]:
			game.graphics.apply(tier)
			await u.frames(3)
			var scatter: Node3D = ruin.get_node("Scatter")
			u.check(scatter.is_visible_in_tree() == (tier != &"low"), "loose debris %d %s" % [chapter, tier])
			u.check(ruin.is_visible_in_tree(), "structural damage %d %s" % [chapter, tier])
		game.graphics.apply(saved)
		# A fixed-step survey can finish before Dummy consumes the radio
		# onset. Explicitly end the call while the source is still in the
		# tree and let the mixer retire it before the return to the menu.
		if DisplayServer.get_name() == "headless" and AudioServer.get_driver_name() == "Dummy":
			level.get_node("Orders/HudLayer/Transmission").call(&"clear_call")
			await preload("res://tests/induction/film_audio.gd").release_mix(self)
		game.open_main_menu()
		await u.frames(6)
	if AudioServer.get_driver_name() == "Dummy":
		game.queue_free()
	await preload("res://tests/induction/film_audio.gd").release_mix(self)
	u.finish(_result_marker())


func _check_scenery(ruin: Node3D, chapter: int) -> void:
	var valid := true
	var count := 0
	var scale_map := load("res://assets/client/greyline/breakage/Scale.res") as Texture2D
	for child: Node in ruin.find_children("*", "", true, false):
		# A strict whitelist guards against hidden collision, navigation,
		# scripts, emitters and new lights inside presentation scenes.
		if child.get_script() != null or not child.get_class() in ["Node3D", "MeshInstance3D"]:
			valid = false
			continue
		if not child is MeshInstance3D:
			continue
		var piece := child as MeshInstance3D
		count += 1
		valid = valid and piece.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		valid = valid and piece.global_transform.is_finite() and piece.mesh != null
		valid = valid and piece.get_aabb().is_finite() and piece.mesh.get_surface_count() == 1
		if piece.mesh is ArrayMesh:
			var mat := piece.get_active_material(0) as ShaderMaterial
			valid = valid and mat != null and mat.get_shader_parameter(&"scale_map") == scale_map
	u.check(valid and count > 0, "static single-surface dressing %d" % chapter)
	u.check(scale_map != null and scale_map.get_size() == Vector2(512, 512), "weathering texture %d" % chapter)
	if DisplayServer.get_name() != "headless":
		u.check(scale_map.get_image().has_mipmaps(), "filtered damage %d" % chapter)


func _check_pump_sign(ruin: Node3D) -> void:
	# The arrow is part of the tunnel casting. Preserve its face where
	# the route turns right, including views from further down the lane.
	var occluders: Array[StringName] = []
	for piece: MeshInstance3D in ruin.find_children("*", "MeshInstance3D", true, false):
		if piece.name == &"Residue":
			continue
		var bounds := piece.global_transform * piece.get_aabb()
		if bounds.intersects(AABB(Vector3(-4.24, 1.21, 5.0), Vector3(1.46, 1.38, 6.0))):
			occluders.append(piece.name)
	u.check(occluders.is_empty(), "pump arrow clearance %s" % [occluders])


func _check_rail(ruin: Node3D, chapter: int) -> void:
	var train: D54TransportCart = level.get_node("Track/Cart")
	var path: Path3D = level.get_node("Track/Path")
	var length := path.curve.get_baked_length()
	var chassis: CollisionShape3D = train.get_node("BodyShape")
	var span := (chassis.shape as BoxShape3D).size
	# Keep a ten-centimetre margin even where the cab swings wide. Ignore
	# track paint below the running gear. Check in train space at both ends
	# and every 20 cm, without moving the live cart or its passengers.
	var half := span * 0.5 + Vector3(.1, 0, .1)
	var clearance := AABB(Vector3(-half.x, .10, -half.z), Vector3(2 * half.x, 2.7, 2 * half.z))
	var samples := ceili(length / .2)
	var blocked: Dictionary = {}
	var pieces := ruin.find_children("*", "MeshInstance3D", true, false)
	for i in range(samples + 1):
		var at := minf(length, i * .2)
		var front := path.curve.sample_baked(minf(at + train.bogie_half_spacing, length), true)
		var rear := path.curve.sample_baked(maxf(0, at - train.bogie_half_spacing), true)
		var axis := (front - rear) * Vector3(1, 0, 1)
		var pose := Transform3D(Basis.looking_at(axis), path.curve.sample_baked(at, true))
		var to_train := (path.global_transform * pose).affine_inverse()
		for piece: MeshInstance3D in pieces:
			if piece.name == &"Residue" or piece.mesh is QuadMesh:
				continue
			var bounds := (to_train * piece.global_transform) * piece.get_aabb()
			if clearance.intersects(bounds) and not blocked.has(piece.name):
				blocked[piece.name] = at
	u.check(samples > 0 and blocked.is_empty(), "clear rail %d, intrusions %s" % [chapter, blocked])
	u.data["rail_samples_%d" % chapter] = samples + 1


func _check_footing(tag: String) -> void:
	# A stationary camera may be inside a wall even if the image looks
	# plausible. Test the real player's capsule against the static map.
	# Allow 8 cm above a slope or stair tread for the frozen pose.
	var space := player.get_world_3d().direct_space_state
	var body: CollisionShape3D = player.get_node("Collision")
	var probe := PhysicsShapeQueryParameters3D.new()
	probe.shape = body.shape
	probe.transform = body.global_transform.translated(Vector3.UP * .08)
	probe.collision_mask = 1
	probe.exclude = [player.get_rid()]
	var feet: Vector3 = player.global_position
	var ray := PhysicsRayQueryParameters3D.create(
			feet + Vector3.UP * .4, feet + Vector3.DOWN * .16, 1, probe.exclude)
	var floor_hit := space.intersect_ray(ray)
	u.check(not floor_hit.is_empty() and absf(feet.y - floor_hit.position.y) < .085
			and space.intersect_shape(probe, 1).is_empty(), "standing room " + tag)


func _record(tag: String) -> void:
	var pose: Transform3D = player.global_transform
	var pitch: float = player.pitch
	await u.frames(8)
	u.check(root.get_camera_3d() == player.camera, "gameplay camera " + tag)
	u.check(pose.is_equal_approx(player.global_transform) and is_equal_approx(pitch, player.pitch),
			"stationary view " + tag)
	if not tag.ends_with("_entry"):
		_check_footing(tag)
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var calls := root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
	var tris := root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)
	print("FRAME ", tag, " draws=", calls, " primitives=", tris)
	u.data[tag] = {"draws": calls, "primitives": tris}
	await u.screenshot(tag)
