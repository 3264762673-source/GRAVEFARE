extends "res://tests/seven/yard_points.gd"
## Match the immediately preceding hoist, including its unchanged light pool.
## Pull the real lever through the camera cut and verify both physical stops.

const OLD_HOIST: String = "res://assets/models/BelfryHoist/"
const OLD_CASE: String = "res://game/induction/gallery/"

var _control: Node3D
var _bulb: MeshInstance3D
var _arm_rod: MeshInstance3D
var _arm_grip: MeshInstance3D
var _prior_glass: StandardMaterial3D
var _live_glass: StandardMaterial3D
var _throws: int


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Use a rendered phone viewport for the hoist.")
		quit(2)
		return
	await _enter_phone()
	game.settings.can_save = false
	_save_pairs = OS.get_cmdline_user_args().has("images")
	u.data["tier"] = game.graphics.tier
	player.invulnerable = true
	var stage: Node = level.get_node("LoadStager")
	for frame in 300:
		if stage.is_done():
			break
		await process_frame
	u.check(stage.is_done() and game.field_chapter() == 1, "belfry controls loaded")
	_control = mission.lever
	_bind_control()
	var rig: Node3D = load("res://tests/induction/field_visual.tscn").instantiate()
	level.add_child(rig)
	_lens = rig.get_node("Camera")
	if u.failures.is_empty():
		await _control_views(false)
		await _actual_pull()
		await _control_views(true)
	rig.queue_free()
	u.data["views"] = _rail_views
	game.open_main_menu()
	await u.frames(4)
	u.finish("HOIST_HAND_RESULT")


func _bind_control() -> void:
	_bulb = _control.get_node("Lamp")
	_arm_rod = _control.get_node("Arm/Rod")
	_arm_grip = _control.get_node("Arm/Grip")
	_live_glass = _bulb.material_override
	_prior_glass = _live_glass.duplicate()
	_prior_glass.vertex_color_use_as_albedo = false
	var old := SphereMesh.new()
	old.radius = 0.08
	old.height = 0.16
	old.radial_segments = 20
	old.rings = 9
	_hoist_part(_bulb, "HoistLens", old, _prior_glass, 400)
	_hoist_part(
			_arm_rod,
			"HoistShank",
			load(OLD_HOIST + "Shaft.obj"),
			load(OLD_CASE + "PressedIron.tres"),
			336
	)
	_hoist_part(
			_arm_grip,
			"HoistGrip",
			load(OLD_HOIST + "Grip.obj"),
			load(OLD_CASE + "PressedEnamel.tres"),
			768
	)
	u.check(_cast_paint[1] == _cast_paint[2], "common alloy on both moving parts")
	u.check(_live_glass.resource_local_to_scene and _live_glass.emission_enabled, "local bulb")
	u.check(is_equal_approx(_live_glass.emission_energy_multiplier, 0.26), "same output")
	var light: OmniLight3D = _control.get_node("LampLight")
	u.check(is_equal_approx(light.omni_range, 1.38), "unchanged lamp reach")
	u.check(is_equal_approx(light.omni_attenuation, 0.58), "unchanged lamp attenuation")
	var collider: CollisionShape3D = _control.get_node("Shape")
	var stop: BoxShape3D = collider.shape
	u.check(not collider.disabled and stop.size == Vector3(0.9, 1.5, 0.7), "original collision")
	u.check(_control.aim_point().is_equal_approx(Vector3(16.58, 1.55, 25.5)), "same aim point")
	u.check(is_equal_approx(_control.pull_seconds, 0.45), "original 450 ms pull")
	u.check(_control.up_angle == -50.0 and _control.down_angle == 50.0, "original limits")
	_control.pulled.connect(func() -> void: _throws += 1)
	_hoist_state("locked", _control.locked_color, 0.15)
	u.check(not _control.interact(player) and _throws == 0, "locked lever cannot fire")


func _hoist_part(
		part: MeshInstance3D,
		key: String,
		old: Mesh,
		previous: Material,
		budget: int
) -> void:
	var skin: StandardMaterial3D = part.get_active_material(0)
	var bound: AABB = old.get_aabb()
	var active: AABB = part.get_aabb()
	u.check(part.mesh.resource_path == YARD_FITTINGS + key + ".tres", key + " mounted")
	u.check(part.is_visible_in_tree() and part.mesh.get_surface_count() == 1, key + " surface")
	u.check(active.position.distance_to(bound.position) < 0.0001, key + " base")
	u.check(active.end.distance_to(bound.end) < 0.0001, key + " extent")
	u.check(part.mesh.get_faces().size() == 3 * budget, key + " exact face count")
	u.check(skin.vertex_color_use_as_albedo, key + " coloured metal or glass")
	if part != _bulb:
		var texture: StandardMaterial3D = previous
		u.check(skin.uv1_triplanar and not skin.emission_enabled, key + " non-emissive")
		u.check(skin.albedo_texture == texture.albedo_texture, key + " same colour map")
		u.check(skin.normal_texture == texture.normal_texture, key + " same normal map")
		u.check(skin.roughness_texture == texture.roughness_texture, key + " same polish map")
	_ironwork.append(part)
	_old_parts.append(old)
	_old_paint.append(previous)
	_cast_parts.append(part.mesh)
	_cast_paint.append(skin)


func _hoist_state(label: String, color: Color, energy: float) -> void:
	var pool: OmniLight3D = _control.get_node("LampLight")
	u.check(pool.light_color.is_equal_approx(color), label + " lamp colour")
	u.check(is_equal_approx(pool.light_energy, energy), label + " lamp strength")
	u.check(_live_glass.albedo_color.is_equal_approx(color), label + " reflectance")
	u.check(_live_glass.emission.is_equal_approx(color), label + " emission")


func _yard_skin(original: bool) -> Image:
	_prior_glass.albedo_color = _live_glass.albedo_color
	_prior_glass.emission = _live_glass.emission
	for i in _ironwork.size():
		var part: MeshInstance3D = _ironwork[i]
		part.mesh = _old_parts[i] if original else _cast_parts[i]
		var coat: Material = _old_paint[i] if original else _cast_paint[i]
		if part == _bulb:
			part.material_override = coat
		else:
			part.set_surface_override_material(0, coat)
	RenderingServer.force_draw(false)
	RenderingServer.force_draw(false)
	return root.get_texture().get_image()


func _control_views(used: bool) -> void:
	paused = true
	_lens.make_current()
	game._set_gameplay_hud_visible(false)
	if not used:
		await _yard_view("locked", _control, Vector3(0.9, 1.54, 1.46), Vector3(0, 1.34, 0.4), 50.0)
		_control.set_enabled(true)
		_hoist_state("ready", _control.ready_color, 0.9)
		await _yard_view("grip", _control, Vector3(-0.37, 1.52, 1.23), Vector3(0, 1.32, 0.56), 37.0)
		await _yard_view("west", _control, Vector3(0.22, 1.65, 2.34), Vector3(0, 1.13, 0.1), 55.0)
	else:
		(
				await _yard_view(
						"bearing",
						_control,
						Vector3(0.54, 0.93, 1.13),
						Vector3(0, 0.84, 0.34),
						45.0
				)
		)
		await _yard_view("down", _control, Vector3(-0.74, 1.62, 1.27), Vector3(0, 1.05, 0.36), 55.0)
	var tag: String = "open" if used else "ready"
	var view: Image = (
			await _yard_view(tag, _control, Vector3(0.15, 1.62, 0.92), Vector3(0, 1.58, 0.1), 30.0)
	)
	var colour: Color = _projected_colour(view, _bulb.global_position)
	_rail_views[tag]["centre"] = colour.to_html(false)
	u.check((colour.g - colour.r if used else colour.r - colour.g) > 0.15, tag + " clear colour")
	for photo: String in _rail_views:
		u.check(_rail_views[photo]["faces"] <= 0, photo + " unchanged triangle budget")
	player.camera.make_current()
	game._set_gameplay_hud_visible(true)
	paused = false


func _actual_pull() -> void:
	u.check(_control.interact(player) and mission.phase == &"bridge", "accepted once")
	u.check(not _control.interact(player) and _throws == 1, "no double event")
	_hoist_state("moving", _control.used_color, 0.9)
	var last: float = 0.0
	var samples: int = 0
	var continuous: bool = true
	var middle: bool = false
	var deviation: float = 0.0
	var gap: float = 1.0
	var arm: Node3D = _control.get_node("Arm")
	for tick in 900:
		await create_timer(0.0, true, false, true).timeout
		if film.active and film.elapsed > 0.32 and not film.preparing:
			film.skip()
		var progress: float = _control.arm_progress()
		var angle: float = deg_to_rad(lerpf(-50.0, 50.0, progress))
		var grip: Vector3 = _arm_grip.global_position
		var target: Vector3 = _control.to_global(
				arm.position + Vector3(0, -sin(angle), cos(angle)) * 0.46
		)
		var tip: Vector3 = _arm_rod.to_global(Vector3(0, 0.23, 0))
		deviation = maxf(deviation, maxf(target.distance_to(grip), tip.distance_to(grip)))
		gap = minf(gap, grip.distance_to(_bulb.global_position) - 0.149)
		middle = middle or (progress > 0.36 and progress < 0.64)
		continuous = continuous and progress >= last - 0.0001
		if progress > last:
			samples += 1
		last = progress
		if mission.bridge_down and not film.active and not paused and player.camera.is_current():
			break
	u.data["sweep"] = { "samples": samples, "runout_mm": deviation * 1000, "gap_mm": gap * 1000 }
	u.check(continuous and middle and samples >= 6, "smooth motion through centre")
	u.check(is_equal_approx(last, 1.0) and deviation < 0.0001, "centred shaft and grip")
	u.check(gap > 0.25, "does not cross the lantern")
	u.check(mission.phase == &"relay" and mission.bridge_link.enabled, "working route")
	u.check(_throws == 1 and mission.checkpoint_id == &"bridge", "recorded once")
	_hoist_state("used", _control.used_color, 0.9)
