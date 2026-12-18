extends "res://tests/seven/yard_points.gd"
## Follow the real lever, wind-up, three-metre lift, transit indication and
## checkpoint. The only swap between paired images is the four moving skins.

const BRIDGE_PARTS: Dictionary[String, String] = {
	"Deck": "BelfryTread",
	"CurbL": "BelfryCurb",
	"CurbR": "BelfryCurb",
}

var _span: AnimatableBody3D
var _staples: MeshInstance3D
var _clutch: MeshInstance3D
var _beads: ShaderMaterial
var _hoist_surface: ShaderMaterial


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("The moving bridge requires a rendered viewport.")
		quit(2)
		return
	await _enter_phone()
	game.settings.can_save = false
	_save_pairs = OS.get_cmdline_user_args().has("images")
	u.data["tier"] = game.graphics.tier
	player.invulnerable = true
	var stager: Node = level.get_node("LoadStager")
	for frame in 300:
		if stager.is_done():
			break
		await process_frame
	u.check(stager.is_done() and game.field_chapter() == 1, "bell house ready")
	_span = mission.bridge
	_staples = level.get_node("Sanctum/Rails")
	_clutch = level.get_node("Sanctum/Hoist")
	_beads = _staples.material_override
	_hoist_surface = _clutch.material_override
	_load_span()
	_caps()
	var rig: Node3D = load("res://tests/induction/field_visual.tscn").instantiate()
	level.add_child(rig)
	_lens = rig.get_node("Camera")
	await _span_views(false)
	await _raise_span()
	await _span_views(true)
	rig.queue_free()
	_inherited.free()
	u.data["views"] = _rail_views
	game.open_main_menu()
	await u.frames(4)
	u.finish("BELFRY_SPAN_RESULT")


func _load_span() -> void:
	_inherited = load("res://game/d54/m1_belfry/D54Belfry.tscn").instantiate()
	var stock: Node3D = _inherited.get_node("Belfry/Bridge")
	u.check(_span.collision_mask == stock.collision_mask, "original mask")
	u.check(_span.collision_layer == stock.collision_layer, "original layer")
	u.check(_span.get_child_count() == stock.get_child_count(), "same number of bridge parts")
	u.check(_span.get_script() == stock.get_script(), "original mover")
	for path: String in BRIDGE_PARTS:
		var part: MeshInstance3D = _span.get_node(path)
		var prior: MeshInstance3D = stock.get_node(path)
		var shape: CollisionShape3D = _span.get_node(path + "Shape")
		var box: BoxShape3D = shape.shape
		var size: Vector3 = prior.get_aabb().size
		var ground: bool = path == "Deck"
		var budget: int = 1800 if ground else 2320
		u.check(
				part.is_visible_in_tree() and part.cast_shadow == prior.cast_shadow,
				path + " shadow"
		)
		u.check(part.is_in_group(&"field_foreground") != ground, path + " camera group")
		u.check(part.transform.is_equal_approx(prior.transform), path + " original transform")
		u.check(part.get_aabb().is_equal_approx(prior.get_aabb()), path + " original extents")
		u.check(shape.transform.is_equal_approx(part.transform), path + " on collider")
		u.check(not shape.disabled and box.size.is_equal_approx(size), path + " collider")
		u.check(
				part.mesh.resource_path == YARD_FITTINGS + BRIDGE_PARTS[path] + ".tres",
				path + " skin"
		)
		u.check(part.get_active_material(0) == YARD_PAINT, path + " shared enamel")
		u.check(
				part.mesh.get_surface_count() == 1 and part.get_child_count() == 0,
				path + " one batch"
		)
		u.check(part.mesh.get_faces().size() <= 3 * budget, path + " budget")
		_ironwork.append(part)
		_cast_parts.append(part.mesh)
		_cast_paint.append(part.material_override)
		_old_parts.append(prior.mesh)
		_old_paint.append(prior.material_override)
	u.check(_cast_parts[1] == _cast_parts[2], "both hands share one curb")
	u.check(_beads.get_shader_parameter(&"charge") == 0.0, "dark handrail")
	u.check(not mission.bridge_link.enabled and not mission.bridge_down, "closed passage")


func _caps() -> void:
	var prior: Mesh = load("res://assets/models/FieldSanctum/span.obj")
	var bound: AABB = prior.get_aabb()
	var live: AABB = _staples.get_aabb()
	u.check(
			live.position.distance_to(bound.position) < 0.0001
			and live.end.distance_to(bound.end) < 0.0001,
			"coping envelope"
	)
	u.check(
			_staples.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
			"old shadow setting"
	)
	u.check(
			_staples.mesh.resource_path == YARD_FITTINGS + "BelfryCoping.tres",
			"formed brass straps"
	)
	u.check(
			_staples.mesh.get_surface_count() == 1 and _staples.mesh.get_faces().size() <= 2740 * 3,
			"coping budget"
	)
	var stock: PackedVector3Array = _light_corners(prior)
	var tips: PackedVector3Array = _light_corners(_staples.mesh)
	u.check(tips.size() == 32 and tips.size() == stock.size(), "four separate active strips")
	# Wavefront imports quantise these vertices across a six-metre span.
	var drift: float = 0.0
	for corner: Vector3 in stock:
		var error: float = INF
		for active: Vector3 in tips:
			error = minf(error, corner.distance_to(active))
		drift = maxf(drift, error)
	u.data["light_strip_mm"] = drift * 1000.0
	u.check(drift < 0.00013, "unchanged UV-driven lights")
	_ironwork.append(_staples)
	_cast_parts.append(_staples.mesh)
	_cast_paint.append(_beads)
	_old_parts.append(prior)
	_old_paint.append(_beads)


func _light_corners(mesh: Mesh) -> PackedVector3Array:
	var surface: Array = mesh.surface_get_arrays(0)
	var points: PackedVector3Array = surface[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = surface[Mesh.ARRAY_TEX_UV]
	var corners := PackedVector3Array()
	for i in uv.size():
		if floori(uv[i].x * 6.0) == 2 and not corners.has(points[i]):
			corners.append(points[i])
	return corners


func _raise_span() -> void:
	mission.lever.set_enabled(true)
	u.check(mission.lever.interact(player) and mission.phase == &"bridge", "lever starts the lift")
	u.check(not mission.lever.interact(player), "one pull")
	var previous: float = 0.0
	var samples: int = 0
	var held: bool = false
	var early: bool = false
	var coupled: bool = true
	for frame in 1200:
		await create_timer(0.0, true, false, true).timeout
		if mission.bridge_down:
			break
		var advance: float = _span.progress()
		(
				early
		) = early or mission.bridge_link.enabled or _hoist_surface.get_shader_parameter(&"latched")
		early = early or _beads.get_shader_parameter(&"charge") != 0.0
		if film.active and film.index == 5:
			held = paused and is_equal_approx(advance, previous)
			if film.elapsed > 0.38 and not film.preparing:
				film.skip()
		elif advance > previous:
			samples += 1
			var pose: Transform3D = _hoist_surface.get_shader_parameter(&"deck_pose")
			var actual: Transform3D = _clutch.global_transform * pose
			coupled = coupled and actual.is_equal_approx(_span.global_transform)
			coupled = coupled and _staples.global_transform.is_equal_approx(_span.global_transform)
		previous = advance
	u.check(held and not early, "motion paused in insert and no early crossing")
	u.check(coupled and samples > 20, "working hoist and handrails travel as a unit")
	u.data["samples"] = samples
	for frame in 360:
		await process_frame
		if film.active and film.elapsed > 0.3 and not film.preparing:
			film.skip()
		if not paused and not film.active and player.camera.is_current():
			break
	await u.frames(3)
	u.check(not paused and player.camera.is_current(), "camera restored")
	u.check(_span.is_open() and mission.phase == &"relay", "lifted to the relay")
	u.check(mission.bridge_link.enabled and mission.checkpoint_id == &"bridge", "crossing recorded")
	u.check(_hoist_surface.get_shader_parameter(&"latched"), "seal lit")
	u.check(_beads.get_shader_parameter(&"charge") == 1.0, "charged rail")
	var gap: float = 0.0
	for end: float in [-2.99, 2.99]:
		for side: float in [-1.38, 1.38]:
			var cap := Vector3(side, 0.9, end)
			gap = maxf(gap, _staples.to_global(cap).distance_to(_span.to_global(cap)))
	u.data["cap_gap_mm"] = gap * 1000.0
	u.check(gap < 0.002, "locked rail seats on tread")


func _span_views(open: bool) -> void:
	paused = true
	_lens.make_current()
	game._set_gameplay_hud_visible(false)
	if open:
		await _yard_view("boarding", _span, Vector3(0.17, 1.65, 4.42), Vector3(0, 0.3, -1.32), 58.0)
		(
				await _yard_view(
						"aisle",
						_span,
						Vector3(0.66, 1.39, -0.33),
						Vector3(-0.06, 0.75, 2.1),
						53.0
				)
		)
		await _yard_view("near", _span, Vector3(0.29, 1.18, 0.39), Vector3(1.38, 0.48, -0.56), 52.0)
		(
				await _yard_view(
						"staple",
						_span,
						Vector3(-0.71, 1.28, -0.91),
						Vector3(-1.31, 0.72, 0),
						46.0
				)
		)
		await _yard_view("return", _span, Vector3(-0.24, 1.62, -3.92), Vector3(0, 0.53, 1.84), 54.0)
		await _yard_view("sill", _span, Vector3(-0.35, 0.46, 3.69), Vector3(-1.25, 0.41, 2.7), 46.0)
		var mark: Image = (
				await _yard_view("seal", _span, Vector3(0, 2.65, 1.33), Vector3.ZERO, 66.0)
		)
		_clear_inlay(mark)
	else:
		await _yard_view("sunk", _span, Vector3(0.09, 1.45, -2.1), Vector3(0.08, 0.32, 1.49), 57.0)
		(
				await _yard_view(
						"recess",
						_span,
						Vector3(0.46, 1.01, -0.63),
						Vector3(-1.28, 0.41, 0.32),
						51.0
				)
		)
	player.camera.make_current()
	game._set_gameplay_hud_visible(true)
	paused = false


func _clear_inlay(mark: Image) -> void:
	# Measure the original illuminated seal in both skins without assuming
	# bloom, white balance or a particular viewport scale.
	var old: Image = _yard_skin(true)
	_clutch.hide()
	RenderingServer.force_draw(false)
	var blank: Image = root.get_texture().get_image()
	_clutch.show()
	_yard_skin(false)
	var expected: int = 0
	var visible: int = 0
	for y in range(mark.get_height() >> 2, (3 * mark.get_height()) >> 2, 2):
		for x in range((3 * mark.get_width()) >> 3, (5 * mark.get_width()) >> 3, 2):
			var lamp: Color = old.get_pixel(x, y)
			if lamp.v < 0.72 or lamp.v - blank.get_pixel(x, y).v < 0.38:
				continue
			expected += 1
			var change: Color = lamp - mark.get_pixel(x, y)
			if absf(change.r) + absf(change.g) + absf(change.b) < 0.028:
				visible += 1
	u.data["inlay"] = [visible, expected]
	u.check(expected > 40 and visible >= expected * 0.99, "unobstructed original inlay")
