extends "res://tests/seven/rolling_contact.gd"
## Compare the two live turnouts and the pilot with their inherited D54 skins.
## A pair shares the same viewport, time, transforms, lamp and shadow settings.

const YARD_FITTINGS: String = "res://assets/client/greyline/fittings/"
const YARD_PAINT = preload("res://assets/client/greyline/fittings/Livery.tres")

var _ironwork: Array[MeshInstance3D] = []
var _cast_parts: Array[Mesh] = []
var _old_parts: Array[Mesh] = []
var _cast_paint: Array[Material] = []
var _old_paint: Array[Material] = []
var _rail_views: Dictionary = {}
var _engine: AnimatableBody3D
var _inherited: Node3D


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Yard fittings must be inspected in a rendered viewport.")
		quit(2)
		return
	await _enter_phone()
	game.settings.can_save = false
	await load("res://tests/seven/night_ticket.gd").open(game)
	_save_pairs = OS.get_cmdline_user_args().has("images")
	u.data["tier"] = game.graphics.tier
	if await _arrive(3):
		await _railway()
	u.data["views"] = _rail_views
	game.open_main_menu()
	await u.frames(4)
	u.finish(_yard_marker())


func _yard_marker() -> String:
	return "YARD_POINTS_RESULT"


func _railway() -> void:
	var stage: Node = level.get_node("LoadStager")
	for frame in 300:
		if stage.is_done():
			break
		await process_frame
	u.check(stage.is_done(), "yard revealed")
	_inherited = load("res://game/d54/m3_railyard/D54Railyard.tscn").instantiate()
	_engine = level.get_node("Track/Cart")
	_engine.halt()
	_engine.snap_to(58.5)
	var rig: Node3D = load("res://tests/induction/field_visual.tscn").instantiate()
	level.add_child(rig)
	_lens = rig.get_node("Camera")
	_lens.make_current()
	game._set_gameplay_hud_visible(false)
	await u.frames(4)
	paused = true
	await _rail_views_at_rest()
	paused = false
	player.camera.make_current()
	game._set_gameplay_hud_visible(true)
	rig.queue_free()
	_inherited.free()
	await u.frames(2)


func _piece(path: String, key: String, limit: int) -> MeshInstance3D:
	var part: MeshInstance3D = level.get_node(path)
	var prior: MeshInstance3D = _inherited.get_node(path)
	u.check(part.is_visible_in_tree() and part.is_in_group(&"field_foreground"), path + " visible")
	var group: StringName = (
			&"scene_surface" if prior.is_in_group(&"scene_surface")
			else &"scene_surface_exempt"
	)
	u.check(prior.is_in_group(group) and part.is_in_group(group), path + " original group")
	u.check(prior.cast_shadow == part.cast_shadow, path + " caster")
	u.check(prior.transform.is_equal_approx(part.transform), path + " transform")
	u.check(
			prior.get_aabb().is_equal_approx(part.get_aabb()),
			"%s bounds %s → %s" % [path, prior.get_aabb(), part.get_aabb()]
	)
	u.check(part.mesh.resource_path == YARD_FITTINGS + key + ".tres", path + " shared mesh")
	u.check(part.mesh.get_surface_count() == 1, path + " one surface")
	u.check(part.mesh.get_faces().size() <= limit * 3, path + " face budget")
	_ironwork.append(part)
	_cast_parts.append(part.mesh)
	_cast_paint.append(part.material_override)
	_old_parts.append(prior.mesh)
	# The two skins must show the same red or green aspect. The inherited
	# sphere has no vertex colours and receives the unattenuated live tint.
	_old_paint.append(
			part.material_override if part.name == &"Lamp" else prior.get_active_material(0)
	)
	return part


func _rail_views_at_rest() -> void:
	var signals: Array[Node3D] = []
	for side in [1, 2]:
		var path: String = "Track/PointsS%d/Signal" % side
		signals.append(level.get_node(path))
		_piece(path + "/Post", "PointsPost", 800)
		_piece(path + "/Head", "PointsHood", 1120)
		_piece(path + "/Lamp", "PointsLens", 1060)
	_piece("Track/Cart/Plow", "CartApron", 1850)
	for part in _ironwork:
		if part.name != &"Lamp":
			u.check(part.get_active_material(0) == YARD_PAINT, part.name + " shared enamel")
	u.check(_ironwork[0].mesh == _ironwork[3].mesh, "shared post")
	u.check(_ironwork[1].mesh == _ironwork[4].mesh, "shared hood")
	u.check(_ironwork[2].mesh == _ironwork[5].mesh, "shared glass")
	var west: Node3D = signals[0]
	var east: Node3D = signals[1]
	var first: MeshInstance3D = west.get_node("Lamp")
	var second: MeshInstance3D = east.get_node("Lamp")
	u.check(first.material_override != second.material_override, "isolated light states")
	await _aspect("west_red", west, false)
	await _yard_view("back", west, Vector3(0.62, 3.18, -1.18), Vector3(0, 3.3, 0), 43.0)
	await _yard_view("foot", west, Vector3(0.4, 0.38, 1.14), Vector3(0, 0.5, 0), 42.0)
	await _yard_view("mast", west, Vector3(0.8, 1.63, 5.9), Vector3(0, 1.95, 0), 42.0)
	_throw(1)
	await _aspect("west_green", west, true)
	await _aspect("east_red", east, false)
	_throw(2)
	await _aspect("east_green", east, true)
	await _aspect("west_far", west, true, true)
	await _yard_view("bow", _engine, Vector3(-0.3, 1.25, -6.25), Vector3(0, 0.77, -3.48), 38.0)
	await _yard_view("edge", _engine, Vector3(2.07, 1.75, -5.64), Vector3(0, 0.82, -3.48), 39.0)
	await _yard_view("toe", _engine, Vector3(-2.17, 0.43, -4.24), Vector3(0, 0.65, -3.48), 42.0)
	u.check(mission.s1_thrown and mission.s2_thrown, "both routes accepted")


func _throw(side: int) -> void:
	# Isolate the real switch action from the guard spawner in this paused view.
	var lever: Node3D = level.get_node("Switches/LeverS%d" % side)
	lever.set_enabled(true)
	u.check(not lever.used and lever.interact(player), "real lever %d" % side)
	u.check(lever.used and not lever.interact(player), "single throw %d" % side)
	var blade: Node3D = level.get_node("Track/PointsS%d/Blades" % side)
	u.check(is_equal_approx(blade.rotation_degrees.y, -4.0), "blade rotation %d" % side)


func _aspect(tag: String, mast: Node3D, open: bool, distant: bool = false) -> void:
	var lamp: MeshInstance3D = mast.get_node("Lamp")
	var paint: StandardMaterial3D = lamp.material_override
	var expected := Color(0.3, 1.0, 0.45) if open else Color(1.0, 0.18, 0.1)
	u.check(paint.resource_local_to_scene and paint.vertex_color_use_as_albedo, tag + " flutes")
	u.check(paint.albedo_color.is_equal_approx(expected), tag + " glass colour")
	u.check(paint.emission.is_equal_approx(expected), tag + " emission")
	var eye := Vector3(0.43, 2.83, 1.32) if not distant else Vector3(0, 1.65, 10.5)
	var frame: Image = await _yard_view(tag, mast, eye, Vector3(0, 3.35, 0.1), 43.0)
	var centre: Color = _projected_colour(frame, lamp.global_position)
	_rail_views[tag]["centre"] = centre.to_html(false)
	u.check((centre.g - centre.r if open else centre.r - centre.g) > 0.12, tag + " clear lens")
	if not distant:
		var outer: Color = _projected_colour(frame, lamp.to_global(Vector3(0.132, 0.0, 0.052)))
		_rail_views[tag]["rim"] = outer.to_html(false)
		var contrast: float = centre.g - outer.g if open else centre.r - outer.r
		u.check(contrast > 0.09, tag + " hot centre and shaded rim")


func _projected_colour(frame: Image, world: Vector3) -> Color:
	var pixel: Vector2 = _lens.unproject_position(world) / root.get_visible_rect().size
	var centre := Vector2i((pixel * Vector2(frame.get_size())).round())
	if not Rect2i(Vector2i.ZERO, frame.get_size()).grow(-1).has_point(centre):
		return Color.BLACK
	var total := Color(0, 0, 0, 0)
	for dy in [-1, 0, 1]:
		for dx in [-1, 0, 1]:
			total += frame.get_pixel(centre.x + dx, centre.y + dy)
	return total / 9.0


func _yard_skin(original: bool) -> Image:
	for i in _ironwork.size():
		_ironwork[i].mesh = _old_parts[i] if original else _cast_parts[i]
		_ironwork[i].material_override = _old_paint[i] if original else _cast_paint[i]
	RenderingServer.force_draw(false)
	RenderingServer.force_draw(false)
	return root.get_texture().get_image()


func _yard_view(tag: String, anchor: Node3D, eye: Vector3, target: Vector3, angle: float) -> Image:
	_lens.look_at_from_position(anchor.to_global(eye), anchor.to_global(target))
	_lens.fov = angle
	_lens.reset_physics_interpolation()
	_lens.force_update_transform()
	await process_frame
	var pose: Transform3D = _lens.global_transform
	var before: Image = _yard_skin(true)
	var calls: int = _draw_calls()
	var profile: Vector2i = _draw_profile()
	var after: Image = _yard_skin(false)
	var extra: int = _draw_calls() - calls
	var delta: Vector2i = _draw_profile() - profile
	var changed: int = 0
	for y in range(0, after.get_height(), 2):
		for x in range(0, after.get_width(), 2):
			var d: Color = before.get_pixel(x, y) - after.get_pixel(x, y)
			if absf(d.r) + absf(d.g) + absf(d.b) > 0.07:
				changed += 1
	u.check(_lens.global_transform.is_equal_approx(pose), tag + " same eye")
	u.check(extra <= 0 and delta.y <= 0, tag + " draw budget %d" % extra)
	u.check(changed > 24, tag + " visible change %d" % changed)
	_rail_views[tag] = { "draws": extra, "shadow": delta.y, "faces": delta.x, "visible": changed }
	if _save_pairs:
		u.check(before.save_jpg(u.out_dir.path_join(tag + "_before.jpg"), 0.96) == OK, tag + " old")
		u.check(after.save_jpg(u.out_dir.path_join(tag + "_cast.jpg"), 0.96) == OK, tag + " new")
	return after
