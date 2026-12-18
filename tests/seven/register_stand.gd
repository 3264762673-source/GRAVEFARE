extends "res://tests/seven/yard_points.gd"
## Compare the two Registry housings from the same camera at each handle pose.
## The live actors, glass, light, sound and collision stay in place for both skins.

const CABINETS: Dictionary[String, String] = {
	"Plinth": "RegistryPlinth",
	"Housing": "RegistryCase",
	"Slot": "RegistrySlide",
}
const BUDGET: Dictionary[String, int] = { "Plinth": 1100, "Housing": 1400, "Slot": 200 }
const MECHANISMS: Dictionary[String, String] = {
	"Hub": "ThrowHub",
	"Arm/Rod": "ThrowRod",
	"Arm/Grip": "ThrowGrip",
	"Lamp": "ThrowGlass",
}


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("The Registry needs a rendered viewport.")
		quit(2)
		return
	await _enter_phone()
	game.settings.can_save = false
	await load("res://tests/seven/night_ticket.gd").open(game)
	_save_pairs = OS.get_cmdline_user_args().has("images")
	u.data["tier"] = game.graphics.tier
	if await _arrive(4):
		await _gallery()
	u.data["views"] = _rail_views
	game.open_main_menu()
	await u.frames(4)
	u.finish("REGISTER_STAND_RESULT")


func _gallery() -> void:
	var stager: Node = level.get_node("LoadStager")
	for frame in 300:
		if stager.is_done():
			break
		await process_frame
	u.check(stager.is_done(), "registry revealed")
	_inherited = load("res://game/d54/common/LeverSwitch.tscn").instantiate()
	var brake: Node3D = mission.brake
	var gate: Node3D = mission.lever
	_stand(brake)
	_stand(gate)
	for i in CABINETS.size():
		u.check(_cast_parts[i] == _cast_parts[i + CABINETS.size()], "shared stand %d" % i)
	u.check(
			brake.get_node("Lamp").material_override != gate.get_node("Lamp").material_override,
			"independent aspects"
	)
	var rig: Node3D = load("res://tests/induction/field_visual.tscn").instantiate()
	level.add_child(rig)
	_lens = rig.get_node("Camera")
	_lens.make_current()
	game._set_gameplay_hud_visible(false)
	await u.frames(4)
	var start: Transform3D = player.global_transform
	paused = true
	await _operate("brake", brake, gate)
	u.check(mission.lift_down_seconds == mission.isolated_seconds, "brake slows the lift")
	await _operate("gate", gate, brake)
	u.check(mission.grate.is_moving(), "gate starts the grate")
	player.global_transform = start
	player.reset_physics_interpolation()
	paused = false
	player.camera.make_current()
	game._set_gameplay_hud_visible(true)
	rig.queue_free()
	_inherited.free()
	await u.frames(2)


func _stand(lever: Node3D) -> void:
	var label := String(lever.name)
	u.check(
			lever.is_in_group(&"proximity_interactable") and lever.is_in_group(&"interactable"),
			label + " interaction"
	)
	u.check(lever.is_in_group(&"residue_exempt"), label + " cover")
	var shape: CollisionShape3D = lever.get_node("Shape")
	u.check(
			shape.shape == _inherited.get_node("Shape").shape and not shape.disabled,
			label + " collision"
	)
	var clunk: AudioStreamPlayer3D = lever.get_node("Clunk")
	u.check(
			clunk.stream == _inherited.get_node("Clunk").stream and clunk.bus == &"SFX",
			label + " sound"
	)
	for path: String in ["Arm", "Lamp", "Clunk", "Shape", "LampLight"]:
		var pivot: Node3D = lever.get_node(path)
		u.check(
				pivot.position.is_equal_approx(_inherited.get_node(path).position),
				label + " " + path
		)
	for path: String in MECHANISMS:
		var gear: MeshInstance3D = lever.get_node(path)
		u.check(
				gear.mesh.resource_path == YARD_FITTINGS + MECHANISMS[path] + ".tres",
				label + " intact " + path
		)
	for path: String in CABINETS:
		var nameplate: String = label + " " + path
		var part: MeshInstance3D = lever.get_node(path)
		var old: MeshInstance3D = _inherited.get_node(path)
		u.check(
				part.is_visible_in_tree() and part.cast_shadow == old.cast_shadow,
				nameplate + " caster"
		)
		u.check(part.transform.is_equal_approx(old.transform), nameplate + " pose")
		u.check(part.get_aabb().is_equal_approx(old.get_aabb()), nameplate + " size")
		u.check(
				part.mesh.resource_path == YARD_FITTINGS + CABINETS[path] + ".tres",
				nameplate + " fixture"
		)
		u.check(part.get_active_material(0) == YARD_PAINT, nameplate + " enamel")
		u.check(
				part.mesh.get_surface_count() == 1 and part.get_child_count() == 0,
				nameplate + " one surface"
		)
		u.check(part.mesh.get_faces().size() <= BUDGET[path] * 3, nameplate + " budget")
		_ironwork.append(part)
		_cast_parts.append(part.mesh)
		_cast_paint.append(part.material_override)
		_old_parts.append(old.mesh)
		_old_paint.append(old.get_active_material(0))


func _switch_aspect(lever: Node3D, paint: Color, energy: float) -> void:
	var lamp: MeshInstance3D = lever.get_node("Lamp")
	var glass: StandardMaterial3D = lamp.material_override
	var light: OmniLight3D = lever.get_node("LampLight")
	u.check(glass.resource_local_to_scene and glass.emission_enabled, "isolated lens")
	u.check(
			glass.emission.is_equal_approx(paint) and glass.albedo_color.is_equal_approx(paint),
			"aspect"
	)
	u.check(
			light.light_color.is_equal_approx(paint)
			and is_equal_approx(light.light_energy, energy),
			"cue"
	)


func _operate(tag: String, lever: Node3D, other: Node3D) -> void:
	var upper: bool = lever == mission.lever
	var neighbour: StandardMaterial3D = other.get_node("Lamp").material_override
	var original: Color = neighbour.emission
	mission.stage = &"lever" if upper else &"descend"
	player.global_position = lever.to_global(Vector3(0, 0, 1.78))
	player.reset_physics_interpolation()
	lever.reset_lever()
	lever.set_enabled(false)
	_switch_aspect(lever, lever.locked_color, 0.15)
	paused = false
	u.check(not lever.interact(player), tag + " locked")
	paused = true
	lever.set_enabled(true)
	_switch_aspect(lever, lever.ready_color, 0.9)
	u.check(not lever.interact(player), tag + " paused")
	var target := Vector3(0, 1.29, 0.2) if upper else Vector3(0, 1.14, 0.2)
	var eye := Vector3(-0.267, 1.647, 1.662)
	var frame: Image = await _yard_view(tag + "_ready", lever, eye, target, 49.0)
	var lamp: MeshInstance3D = lever.get_node("Lamp")
	var colour: Color = _projected_colour(frame, lamp.global_position)
	_rail_views[tag + "_ready"]["glass"] = colour.to_html(false)
	u.check(colour.v > 0.52, tag + " visible pilot")
	await _yard_view(tag + "_trim", lever, Vector3(0.64, 1.78, 1.31), Vector3(0, 1.29, 0.2), 38.0)
	if not upper:
		await _yard_view("brake_foot", lever, Vector3(0.56, 0.28, 1.2), Vector3(0, 0.24, 0.2), 46.0)
	paused = false
	u.check(not lever.interact_prompt().is_empty(), tag + " prompt")
	u.check(lever.interact(player) and lever.used, tag + " live throw")
	u.check(not lever.interact(player) and lever.interact_prompt().is_empty(), tag + " single use")
	paused = true
	_switch_aspect(lever, lever.used_color, 0.9)
	await _swing(tag, lever, upper)
	await _yard_view(tag + "_down", lever, eye, target, 49.0)
	lever.reset_lever()
	u.check(not lever.used and is_zero_approx(lever.arm_progress()), tag + " snap up")
	lever.mark_used()
	u.check(lever.used and is_equal_approx(lever.arm_progress(), 1.0), tag + " snap down")
	u.check(neighbour.emission.is_equal_approx(original), tag + " other lamp isolated")


func _swing(tag: String, lever: Node3D, upper: bool) -> void:
	# Step the production clock at 120 Hz. The scene remains frozen so the
	# rail, floor and gate cannot move between the two captures.
	var arm: Node3D = lever.get_node("Arm")
	var rod: MeshInstance3D = arm.get_node("Rod")
	var grip: MeshInstance3D = arm.get_node("Grip")
	# The rod's widest collar is halfway along the spindle. Its enclosing box
	# overstates the radius at the hub, so use the actual mesh vertices.
	var profile := PackedVector3Array()
	for part: MeshInstance3D in [grip, rod]:
		var arrays: Array = part.mesh.surface_get_arrays(0)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		profile.append_array(part.transform * vertices)
	var reach: float = 0.485 if upper else 0.54
	var bias: float = 0.0 if upper else -12.0
	var falling: bool = true
	var previous: float = INF
	var separation: float = INF
	var base: float = -74.0 if upper else -50.0
	var top: float = -45.0 if upper else 50.0
	u.check(is_equal_approx(lever.pull_seconds, 0.45), tag + " duration")
	for i in 55:
		if i > 0:
			lever._process(1.0 / 120.0)
		var t: float = smoothstep(0.0, 1.0, i / 54.0)
		var angle: float = deg_to_rad(lerpf(base, top, t) + bias)
		var axis := Vector3(0.0, -sin(angle), cos(angle))
		var expected: Vector3 = Vector3(0, 1, 0.32) + axis * reach
		var tip: Vector3 = lever.to_local(grip.global_position)
		falling = falling and tip.distance_to(expected) < 0.0001 and tip.y < previous
		falling = falling and absf(lever.arm_progress() - t) < 0.0001
		previous = tip.y
		for point: Vector3 in arm.transform * profile:
			separation = minf(separation, point.z - 0.28)
		if i == 27 or i == 54:
			arm.force_update_transform()
			rod.force_update_transform()
			grip.force_update_transform()
			arm.reset_physics_interpolation()
		if i == 27:
			var aim: Vector3 = lever.to_local(lever.aim_point())
			await _yard_view(tag + "_moving", lever, Vector3(0, 1.65, 1.78), aim, 58.0)
	u.check(falling, tag + " complete pull")
	u.check(separation > 0.007, "%s rod and grip clear by %.2f mm" % [tag, separation * 1000.0])
