extends "res://tests/induction/field_phone.gd"
## Run rendered on a fresh chapter one. Compare the same active touch with
## and without the stick artwork. A simulated thumb is telemetry only.

const Thumb = preload("res://game/induction/touch/thumb_overlay.gd")

var _panel: Control
var _landing: Transform3D
var _scale: Vector2
var _finger: Vector2
var _live: Image
var _bare: Image
var _back: Image
var _samples: Dictionary = {}


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Stick visibility requires a rendered viewport")
		quit(2)
		return
	await _enter_phone()
	_panel = game.v2_hud
	root.size = Vector2i(640, 360)
	await u.frames(5)
	u.data["viewport"] = str(root.size)
	_landing = player.global_transform
	for side: String in ["left", "right"]:
		(
				pad.safe_insets_override
		) = Vector4(68, 0, 0, 24) if side == "left" else Vector4(0, 0, 68, 24)
		pad.refresh_layout()
		await u.frames(8)
		var mid: Vector2 = pad._resting_stick_center()
		var radius: float = pad.stick_radius
		var fire: Vector2 = _point(&"fire")
		var vital: Rect2 = _panel._vitals_zone.get_global_rect()
		var ammo: Rect2 = _panel._ammo_zone.get_global_rect()
		var hint: Rect2 = film.get_node("HudLayer/Guidance/Bar").get_global_rect()
		u.check(pad._grip.safe.encloses(vital) and pad._grip.safe.encloses(ammo), side + " safe")
		u.check(not hint.intersects(vital) and not hint.intersects(ammo), side + " hint clear")
		u.check(absf(vital.get_center().x - _panel.size.x * 0.5) <= 1.0
				and vital.get_center().y > ammo.end.y
				and pad._grip.safe.end.y - vital.end.y < 24.0, side + " bottom centre vitals")
		for action: StringName in [&"swap", &"throw"]:
			u.check(not vital.intersects(pad._grip.rect(action)), side + " clear of " + action)
		var dial: Control = _panel._dial
		for plate: bool in [true, false]:
			var start: Vector2 = dial.global_position + dial.outline(plate, 0.0)
			var end: Vector2 = dial.global_position + dial.outline(plate, 1.0)
			u.check(vital.has_point(start) and vital.has_point(end) and end.x > start.x
					and is_equal_approx(start.y, end.y), side + " horizontal track " + str(plate))
		var diagonal := Vector2(-0.55, 0.835).normalized()
		await _retreat(side + "_back", mid, Vector2.DOWN * radius, true)
		await _retreat(side + "_left", mid, diagonal * radius)
		await _retreat(side + "_long", mid, diagonal * radius * 1.43)
		await _retreat(side + "_low", mid + Vector2(-36, 30), Vector2.DOWN * radius, true)
		await _retreat(side + "_right", mid, diagonal.reflect(Vector2.DOWN) * radius)
		u.check(pad._resting_stick_center() == mid and fire == _point(&"fire"), side + " stable")
	u.data["samples"] = _samples
	game.open_main_menu()
	await u.frames(4)
	game.queue_free()
	await preload("res://tests/induction/film_audio.gd").release_mix(self)
	u.finish("STICK_SIGHT_RESULT")


func _retreat(tag: String, origin: Vector2, delta: Vector2, dual: bool = false) -> void:
	# Give every trial the same starting point and clear floor behind it.
	player.global_transform = _landing
	player.velocity = Vector3.ZERO
	await u.frames(4)
	var start: Vector3 = player.global_position
	var before: int = player.weapons.rounds()
	var fire: Vector2 = _point(&"fire")
	var at: Vector2 = origin + delta
	_tap(4, origin, true)
	if dual:
		_tap(9, fire, true)
	await u.frames(2)
	_drag(4, at, delta)
	await u.frames(8)
	await RenderingServer.frame_post_draw
	var motion: Vector2 = intent.move
	var actual: Vector3 = _landing.basis.inverse() * (player.global_position - start)
	var step := Vector2(actual.x, actual.z)
	var aimed: Vector2 = delta.normalized()
	u.check(
			pad._stick_index == 4
			and pad._contacts.has(4)
			and Vector2(motion.x, -motion.y).normalized().dot(aimed) > 0.98
			and step.length() > 0.1
			and step.normalized().dot(aimed) > 0.95,
			tag + " live retreat"
	)
	if dual:
		u.check(
				pad._contacts.has(9) and intent.fire and player.weapons.rounds() < before,
				tag + " firing while moving"
		)
	var held: Dictionary = pad._contacts.duplicate()
	var previous: Vector3 = player.global_position
	await _inspect(tag, origin, pad._contacts.get(4, at))
	u.check(
			not paused
			and pad._contacts == held
			and pad._stick_index == 4
			and pad._contacts.has(9) == dual
			and intent.fire == dual
			and Vector2(intent.move.x, -intent.move.y).normalized().dot(aimed) > 0.98
			and player.global_position.distance_to(previous) > 0.01,
			tag + " still held before release"
	)
	_tap(4, at, false)
	if dual:
		_tap(9, fire, false)
	await u.frames(8)
	u.check(
			intent.move.is_zero_approx()
			and not intent.fire
			and pad._stick_index < 0
			and pad._contacts.is_empty(),
			tag + " release"
	)


func _inspect(tag: String, origin: Vector2, contact: Vector2) -> void:
	# Compare the stick on/off against the same world frame. With a transparent
	# visor, a moving wall between captures otherwise looks like occlusion.
	await process_frame
	RenderingServer.force_draw(false)
	_live = root.get_texture().get_image()
	_scale = Vector2(_live.get_size()) / pad.size
	_finger = contact * _scale
	var stick: Control = pad._stick_base
	var face: Control = _panel._dial
	var labels: Array[Control] = [_panel._armor_label, _panel._health_label, face]
	var saved: Array[Color] = []
	var opacity: Color = stick.modulate
	stick.modulate.a = 0.0
	RenderingServer.force_draw(false)
	_bare = root.get_texture().get_image()
	for item: Control in labels:
		saved.append(item.modulate)
		item.modulate.a = 0.0
	RenderingServer.force_draw(false)
	_back = root.get_texture().get_image()
	for i in labels.size():
		labels[i].modulate = saved[i]
	stick.modulate = opacity
	_measure(tag, origin, labels)
	RenderingServer.force_draw(false)
	_live = root.get_texture().get_image()
	_measure(tag + "_restored", origin, labels)
	await u.frames(3)


func _measure(tag: String, origin: Vector2, labels: Array[Control]) -> void:
	# Verify the upper half of the live dial so a missing stick cannot pass.
	var reach: float = pad.stick_radius
	var face := Rect2(origin - Vector2.ONE * reach, Vector2(2, 1) * reach)
	var dial: Dictionary = _coverage(face, false)
	var stick: Control = pad._stick_base
	u.check(
			stick.is_visible_in_tree() and stick.modulate.a >= 0.35 and dial.changed >= 100,
			tag + " visible stick"
	)
	# Measure the actual rails separately. vital_track() now returns the
	# numeric rows, including gaps where the moving scene is visible.
	var areas: Dictionary[String, Rect2] = {}
	var observed: Dictionary = {}
	for i in 2:
		var name: String = "armor" if i == 0 else "health"
		var icon: Vector2 = labels[2].global_position + labels[2].crest(i == 0)
		areas[name + "_crest"] = Rect2(icon, Vector2.ZERO).grow(12.0)
		areas[name] = labels[i].get_global_rect()
		var changed := 0
		for step in 100:
			var pt: Vector2 = labels[2].global_position + labels[2].outline(i == 0, (step + 0.5) / 100.0)
			var p := Vector2i(pt * _scale)
			changed += int(absf(_live.get_pixelv(p).get_luminance() - _bare.get_pixelv(p).get_luminance()) >= 0.10)
		observed[name + "_rail"] = changed
		u.check(changed <= 2, tag + " unobscured rail " + name)
	for name: String in areas:
		var ink: Dictionary = _coverage(areas[name], true)
		observed[name] = ink
		# The 16 by 16 cross has 135 filled units, or 34 pixels at half scale.
		var required := ceili(80.0 * _scale.x * _scale.y) if name.ends_with("_crest") else 64
		u.check(ink.pixels >= required and ink.changed <= 2, tag + " unobscured " + name)
	_samples[tag] = observed


func _coverage(area: Rect2, strokes: bool) -> Dictionary:
	var top := Vector2i((area.position * _scale).floor())
	var end := Vector2i((area.end * _scale).ceil())
	var total: int = 0
	var changed: int = 0
	var thumb: int = 0
	for y in range(top.y, end.y):
		for x in range(top.x, end.x):
			var p := Vector2i(x, y)
			var b: float = _bare.get_pixelv(p).get_luminance()
			if strokes and b - _back.get_pixelv(p).get_luminance() < 0.14:
				continue
			total += 1
			changed += int(absf(_live.get_pixelv(p).get_luminance() - b) >= 0.10)
			var center: Vector2 = Vector2(p) + Vector2(0.5, 0.5)
			thumb += int(center.distance_to(_finger) <= Thumb.OCCLUSION * _scale.y)
	return { "pixels": total, "changed": changed, "thumb": thumb }
