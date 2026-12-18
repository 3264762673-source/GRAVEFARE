extends "res://tests/seven/line_fittings.gd"
## Isolate the lift fittings and moving luggage on the real chapter. The
## gate and lamp states are staged for fixed views. yard_route.gd exercises
## the complete trip. Use a fresh HOME, CHECK_OUT and tier=medium or tier=low.

const CAR_VIEWS: Dictionary = {
	"escort": [Vector3(0, 1.46, 6.68), Vector3(0, 1.72, 1.21)],
	"tail": [Vector3(-1.67, 1.46, 4.74), Vector3(-0.46, 1.53, 2.74)],
	"flank": [Vector3(4.03, 1.46, 2.4), Vector3(1.11, 1.31, 1.16)],
	"rack": [Vector3(-2.19, 2.32, 4.18), Vector3(-0.76, 1.71, 2.61)],
}
const MAIL_VIEWS: Dictionary = {
	"approach": [Vector3(-2.16, 1.68, -35.47), Vector3(0, 2.18, -44.37)],
	"stamp": [Vector3(-4.74, 1.68, -40.83), Vector3(-4.151, 1.66, -44)],
	"west": [Vector3(-2.26629, 1.657851, -44.38446), Vector3(-3.253254, 1.656672, -44.22352)],
	"east": [Vector3(1.79, 1.67, -44.185), Vector3(2.8, 1.64, -44.538)],
	"return": [Vector3(-2.683, 1.705, -48.684), Vector3(-3.177, 1.69, -45)],
	"cage": [Vector3(-1.729, 1.68, -46.495), Vector3(-0.48, 2.12, -58.8)],
	"sorter": [Vector3(-2.9, 1.68, -51), Vector3(-6.287, 1.69, -51.46)],
	"tabs": [Vector3(4.67, 1.68, -53.48), Vector3(6.401, 1.938, -53.55)],
	"strip": [Vector3(0.041, 1.681, -53.937), Vector3(0, 3.267, -58.68)],
}


func _run() -> void:
	u = Util.new(self)
	if DisplayServer.get_name() == "headless" or u.out_dir.is_empty():
		push_error("A rendered viewport with CHECK_OUT is required")
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	_record = OS.get_cmdline_user_args().has("images")
	_grade = StringName(_arg("tier", "medium"))
	await u.enter_main(false)
	game = u.game_root()
	for frame in 1500:
		if not game.boot_loading():
			break
		await process_frame
	u.check(not game.boot_loading(), "boot complete")
	if not game.boot_loading():
		game.settings.can_save = false
		game.graphics.apply(_grade)
		game.touch.force_visible = true
		game.touch.safe_insets_override = Vector4(68, 0, 68, 24)
		await load("res://tests/seven/night_ticket.gd").open(game)
		u.data["tier"] = _grade
		u.data["viewport"] = str(root.size)
		await game.start_induction(3)
		level = game.level
		var live: bool = is_instance_valid(level) and game.field_chapter() == 3
		u.check(live, "mail yard loaded")
		if live:
			await _inspect_yard()
		game.open_main_menu()
		await u.frames(6)
	u.finish("MAIL_FITTINGS_RESULT")


func _inspect_yard() -> void:
	var orders: Node = level.get_node("Orders")
	for frame in 600:
		await process_frame
		if orders.active and not orders.preparing:
			orders.skip()
			if not orders.active:
				break
	var stager: Node = level.get_node("LoadStager")
	for frame in 420:
		if stager.is_done():
			break
		await process_frame
	await u.frames(12)
	mission = level.get_node("Mission")
	var camera: Camera3D = game.player.camera
	var released: bool = camera.is_current() and not orders.active and not paused
	u.check(released and game.graphics.tier == _grade, "yard handover")
	u.check(stager.is_done(), "yard staging complete")
	var iron: Node3D = level.get_node_or_null("NightStation/MailTerminal")
	var carriage: Node3D = level.get_node("Track/Cart")
	var rack: Node3D = carriage.get_node_or_null("LetterBox/MailLuggage")
	u.check(is_instance_valid(iron) and iron.is_visible_in_tree(), "terminal castings present")
	u.check(is_instance_valid(rack) and rack.is_visible_in_tree(), "luggage present")
	if not released or not is_instance_valid(iron) or not is_instance_valid(rack):
		return
	u.check(iron.get_child_count() == 3 and iron.get_script() == null, "three static batches")
	var triangles: int = _luggage(rack)
	for part: Node in iron.get_children():
		triangles += _check_batch(part)
	u.check(triangles > 0 and triangles <= 12000, "mail yard triangle budget")
	u.data["MailTerminal"] = { "batches": iron.get_child_count() + 1, "triangles": triangles }
	_anchors(iron)
	var original: Transform3D = camera.global_transform
	var fov: float = camera.fov
	paused = true
	for label: String in CAR_VIEWS:
		var view: Array = CAR_VIEWS[label]
		camera.look_at_from_position(carriage.to_global(view[0]), carriage.to_global(view[1]))
		await _pair(rack, camera, label)
	for label: String in MAIL_VIEWS:
		var view: Array = MAIL_VIEWS[label]
		if label == "west":
			# The close west return uses the exact pose and FOV observed
			# during the escort. The real leaves have fallen by this point.
			mission._set_door(true)
			mission._set_lift_lamps(true)
			level.get_node("Register").set_points(true, true, true)
			u.check(level.get_node("YardDoor/GapGuard").collision_layer == 0, "open passage")
			camera.fov = 63.868492
		else:
			camera.fov = fov
		camera.look_at_from_position(view[0], view[1])
		await _pair(iron, camera, label)
	mission._set_door(false)
	mission._set_lift_lamps(false)
	level.get_node("Register").set_points(false, false, true)
	camera.global_transform = original
	camera.fov = fov
	camera.reset_physics_interpolation()
	_last = null
	paused = false
	u.check(camera.is_current() and iron.is_visible_in_tree(), "yard camera restored")
	u.check(level.get_node("YardDoor/GapGuard").collision_layer == 1, "door restored")
	var start: Transform3D = rack.global_transform
	for tick in 240:
		if rack.global_position.distance_to(start.origin) > 0.45:
			break
		await physics_frame
	u.check(rack.global_position.distance_to(start.origin) > 0.45, "luggage travels on real cart")
	var local: Vector3 = carriage.to_local(rack.global_position)
	u.check(local.is_equal_approx(Vector3(0, 1.64, 1.1)), "luggage stays on deck")


func _anchors(iron: Node3D) -> void:
	var scene: Node = level.get_node("Generated/Navigation/Geometry")
	var sorter: MultiMeshInstance3D = iron.get_node("Sorting")
	u.check(sorter.multimesh.instance_count == 2, "two racks share one draw")
	var rack: Array = sorter.multimesh.mesh.surface_get_arrays(0)
	var points: PackedVector3Array = rack[Mesh.ARRAY_VERTEX]
	var faces: PackedInt32Array = rack[Mesh.ARRAY_INDEX]
	var nested: bool = true
	for index in range(0, faces.size(), 3):
		var x: float = points[faces[index]].x
		for offset in 3:
			var at: float = points[faces[index + offset]].x
			nested = nested and x * at > 0.0 and absf(at) > 0.37 and absf(at) < 2.61
	u.check(nested, "both slots clear the middle and outer lamp pillars")
	for i in 2:
		var sign_x: float = -1.0 if i == 0 else 1.0
		var suffix: String = "W" if i == 0 else "E"
		var wall: MeshInstance3D = scene.get_node("LiftRoom/Wall" + suffix)
		var pose: Transform3D = sorter.global_transform * sorter.multimesh.get_instance_transform(i)
		var face: float = wall.global_position.x - sign_x * wall.get_aabb().size.x * 0.5
		u.check(is_equal_approx(face, pose.origin.x), suffix + " rack anchored to wall")
		u.check(is_equal_approx(pose.origin.z, -52.16), suffix + " rack centred on the lamp")
		u.check(pose.basis.z.dot(Vector3.RIGHT) * sign_x < -0.99, suffix + " rack faces deck")
		var reveal: MeshInstance3D = scene.get_node("Walls/N_d" + suffix.to_lower())
		var entry: float = reveal.global_position.x - sign_x * reveal.get_aabb().size.x * 0.5
		var leaf: MeshInstance3D = level.get_node("YardDoor/Leaf" + suffix + "/Band_20")
		var tip: float = leaf.global_position.x + sign_x * leaf.get_aabb().size.x * 0.5
		u.check(is_equal_approx(absf(entry), 2.8), suffix + " existing door line")
		u.check(absf(entry - tip) > 0.026, suffix + " closed leaf clears raised seal")
	var lamp: MeshInstance3D = level.get_node("Lights/LiftLampStrip")
	u.check(lamp.is_visible_in_tree(), "existing lift strip retained")
	u.check(lamp.global_position.is_equal_approx(Vector3(0, 2.6, -58.6)), "lift strip location")


func _luggage(rack: Node3D) -> int:
	u.check(rack.get_child_count() == 1 and rack.get_script() == null, "one luggage batch")
	var bags: MeshInstance3D = rack.get_node("Holdalls")
	var paint: ShaderMaterial = bags.material_override as ShaderMaterial
	u.check(bags.get_child_count() == 0 and bags.get_script() == null, "static luggage")
	u.check(bags.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "no shadow")
	u.check(bags.gi_mode == GeometryInstance3D.GI_MODE_DISABLED, "no GI")
	u.check(
			paint.shader.resource_path == "res://game/greyline/yard/postmark.gdshader",
			"local scuffs"
	)
	u.check(bags.mesh.get_surface_count() == 1, "one luggage surface")
	var arrays: Array = bags.mesh.surface_get_arrays(0)
	var finishes: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var valid: bool = finishes.size() > 0
	for pair: Vector2 in finishes:
		valid = valid and pair.x >= 0.0 and pair.x < 7.5
	u.check(valid, "luggage never selects the moving signal's lenses")
	u.check(bags.mesh.resource_path == FITTINGS_ROOT + "MailCargo.tres", "authored luggage")
	return roundi(float(indices.size()) / 3.0)
