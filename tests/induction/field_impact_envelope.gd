extends "res://tests/d54/m1_check.gd"
## Measure this exact in-level canvas item against its own empty frame. The
## companion response check records the full composition and real touch events.

const LAYER: int = 1 << 18
var _layer: Node2D
var _probe: RefCounted
var _empty: Image
var _samples: Array[Dictionary] = []


func _run() -> void:
	u = Util.new(self)
	if u.out_dir.is_empty() or DisplayServer.get_name() == "headless":
		u.check(false, "needs CHECK_OUT and real rendering")
		u.finish("FIELD_IMPACT_ENVELOPE_RESULT")
		return
	await u.enter_main(false)
	game = u.game_root()
	while game.boot_loading():
		await process_frame
	var previous: StringName = game.graphics.setting
	game.graphics.apply(&"high")
	game.start_induction(2)
	level = game.level
	mission = level.get_node("Mission")
	mission.set_physics_process(false)
	player = game.player
	var film: Node = level.get_node("Orders")
	while film.active:
		await process_frame
		film.skip()
	mission.set_physics_process(false)
	await u.frames(6)
	_layer = level.get_node("FieldHit")
	_probe = load("res://game/core/hit_info.gd").new()
	_probe.attacker = player
	(
			_probe.target
	) = mission._spawn_enemy(
			player.global_position + Vector3.FORWARD * 3.6,
			&"xeno",
			&"inspection",
			false
	)
	_probe.target.set_physics_process(false)
	var original_layer: int = _layer.visibility_layer
	var original_mask: int = root.canvas_cull_mask
	var original_hide: bool = root.disable_3d
	_layer.visibility_layer = LAYER
	root.canvas_cull_mask = LAYER
	root.disable_3d = true
	await RenderingServer.frame_post_draw
	_empty = root.get_texture().get_image()
	_empty.save_png(u.out_dir.path_join("empty.png"))
	u.data["display"] = str(_empty.get_size())
	for tier: StringName in [&"high", &"medium", &"low"]:
		game.graphics.apply(tier)
		for kind: String in ["heavy", "brass", "precision", "shear", "release"]:
			await _measure(tier, kind)
	game.graphics.apply(&"high")
	await _recoil()
	_layer.visibility_layer = original_layer
	root.canvas_cull_mask = original_mask
	root.disable_3d = original_hide
	_cadence()
	game.graphics.apply(previous)
	_probe.target.queue_free()
	game.open_main_menu()
	u.data["samples"] = _samples
	u.finish("FIELD_IMPACT_ENVELOPE_RESULT")


func _present(kind: String, offset: float = 0.0) -> void:
	_probe.position = player.camera.to_global(Vector3(offset, 0, -2.0))
	_probe.killed = kind != "heavy"
	_probe.is_melee = kind in ["shear", "release"]
	_probe.is_weakpoint = kind == "precision"
	_probe.tier = 2 if kind == "heavy" else (4 if _probe.is_melee else 3)
	if kind == "release":
		_layer._on_execution_started(_probe.target)
	_layer._on_hit(_probe)
	if kind == "release":
		_layer._on_execution_finished(_probe.target)


func _measure(tier: StringName, kind: String) -> void:
	_layer.hide()
	_present(kind)
	var active: bool = tier != &"low"
	u.check(
			_layer.visible == active and _layer.is_processing() == active,
			"%s active %s" % [kind, tier]
	)
	_layer.set_process(false)
	var last: int = 0
	for phase: float in [0.0, 0.40, 0.84]:
		if not active and phase > 0.0:
			continue
		_layer._age = phase * _layer._lifetime()
		_layer.queue_redraw()
		await RenderingServer.frame_post_draw
		var frame: Image = root.get_texture().get_image()
		var label: String = "%s_%s_%02d" % [tier, kind, int(phase * 100)]
		frame.save_png(u.out_dir.path_join(label + ".png"))
		var counts: Dictionary = _coverage(frame)
		counts["id"] = label
		counts["vertices"] = _layer._points.size() if active else 0
		_samples.append(counts)
		u.check(counts.center == 0, "clear HUD and reticle " + label)
		u.check(
				counts.used < 0.005 * frame.get_width() * frame.get_height(),
				"limited fill " + label
		)
		u.check(counts.vertices <= (108 if tier == &"high" else 36), "triangle budget " + label)
		if not active:
			u.check(counts.used == 0, "no low overdraw")
		elif phase == 0.0:
			u.check(counts.used > 0, "immediate impulse " + label)
		else:
			u.check(counts.used < last, "cooling tail " + label)
		last = counts.used
	_layer.hide()


func _coverage(frame: Image) -> Dictionary:
	var size: Vector2i = frame.get_size()
	var center: Vector2 = Vector2(size) * 0.5
	var ratio: Vector2 = Vector2(size) / root.get_visible_rect().size
	var core: int = 0
	var pixels: int = 0
	var bright: int = 0
	for y in size.y:
		for x in size.x:
			var delta: Color = frame.get_pixel(x, y) - _empty.get_pixel(x, y)
			var amount: float = maxf(absf(delta.r), maxf(absf(delta.g), absf(delta.b)))
			if amount < 0.035:
				continue
			pixels += 1
			if amount >= 0.42:
				bright += 1
			var point: Vector2 = (Vector2(x + 0.5, y + 0.5) - center) / ratio
			if point.length() < 56.0:
				core += 1
	return { "used": pixels, "center": core, "bright": bright }


func _recoil() -> void:
	# Reproject through the actual camera and verify all edges, including
	# the fully transparent parts of the glow that pixel thresholds omit.
	var center: Vector2 = root.get_visible_rect().get_center()
	var worst: float = INF
	for kind: String in ["heavy", "brass", "precision", "shear", "release"]:
		_layer.hide()
		_present(kind)
		_layer.set_process(false)
		for offset: Vector2 in [
			Vector2(0, 12),
			Vector2(-20, 14),
			Vector2(51, -45),
			Vector2(120, 0),
		]:
			_layer._contact = player.camera.project_position(center + offset, 2.0)
			for phase: float in [0.0, 0.35, 0.8, 0.96]:
				_layer._age = _layer._lifetime() * phase
				_layer.queue_redraw()
				await RenderingServer.frame_post_draw
				var impact: Vector2 = _layer._project_contact(_layer._contact)
				var rim: float = minf(_closest_edge(center), _closest_edge(impact))
				worst = minf(rim, worst)
				u.check(
						is_finite(rim) and rim >= 56.0,
						"%s clear at %s, %.2f" % [kind, offset, phase]
				)
	_layer.hide()
	u.data["minimum_clearance"] = worst


func _closest_edge(origin: Vector2) -> float:
	var points: PackedVector2Array = _layer._points
	var nearest: float = INF
	for i in range(0, points.size(), 3):
		if Geometry2D.point_is_inside_triangle(origin, points[i], points[i + 1], points[i + 2]):
			return 0.0
		for j in 3:
			var edge: Vector2 = Geometry2D.get_closest_point_to_segment(
					origin,
					points[i + j],
					points[i + (j + 1) % 3]
			)
			nearest = minf(nearest, origin.distance_to(edge))
	return nearest


func _cadence() -> void:
	_probe.attacker = _probe.target
	_present("heavy")
	u.check(not _layer.visible, "foreign hit ignored")
	_probe.attacker = player
	var strength: float = _layer._feel.camera_strength
	_layer._feel.camera_strength = 0.0
	_present("release")
	u.check(not _layer.visible, "no extra motion when disabled")
	_layer._feel.camera_strength = strength
	_present("heavy")
	u.check(_layer._strength == 1, "heavy first")
	_present("shear")
	u.check(
			_layer._strength == 3 and _layer._pattern == 2,
			"sweep wins and overkill is not a finisher"
	)
	_present("release")
	u.check(_layer._pattern == 3, "matching execution takes priority")
	var locked: Vector3 = _layer._contact
	_present("shear", -0.12)
	u.check(_layer._contact == locked, "single contact in one sweep")
	_layer._age = 0.12
	_present("precision", 0.08)
	u.check(_layer._age == 0.0 and _layer._pattern == 1, "new hit interrupts tail")
	_layer._age = 0.05
	_present("precision", -0.08)
	u.check(_layer._age == 0.0 and _layer._contact == _probe.position, "equal hit re-arms in 50 ms")
	_layer._age = 0.02
	_present("precision", 0.08)
	u.check(
			_layer._age == 0.02 and _layer._contact != _probe.position,
			"absorbs extra subframe contacts"
	)
	_layer._age = _layer._lifetime()
	_layer._process(0.01)
	u.check(not _layer.visible and not _layer.is_processing(), "idle clock retired")
