extends "res://tests/induction/field_phone.gd"
## Subtract the same rendered frame with the live controls hidden. Check both
## the legibility of each foreground and the open space inside its hit circle.
## No saved image is the oracle.

const Mark = preload("res://game/hud/visor/weapon_mark.gd")
const Paint = preload("res://game/greyline/dials/phone_dial.gd")
const KEYS: Array[StringName] = [&"fire", &"reload", &"swap", &"melee", &"dodge", &"throw"]
const FAINT: float = 0.35

var _samples: Dictionary = {}


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Dial legibility requires a rendered viewport")
		quit(2)
		return
	await _enter_phone()
	game.settings.can_save = false
	var saved: Dictionary = game.settings.touch_layout
	for atlas: Texture2D in [Paint.SHELLS, Paint.GLYPHS, Paint.EQUIPMENT]:
		var image: Image = atlas.get_image()
		u.check(
				atlas.resource_path.begins_with("res://assets/client/greyline/controls/")
				and image != null
				and image.has_mipmaps(),
				"painted atlas with mipmaps " + atlas.resource_path
		)
	for size: Vector2i in [Vector2i(844, 390), Vector2i(640, 360)]:
		root.size = size
		game.settings.touch_layout = {}
		pad.refresh_layout()
		await u.frames(6)
		await _release_shot()
		paused = true
		pad.set_physics_process(false)
		await _inspect(str(size.x), false)
		if size.x == 844:
			await _preview_sheet()
		var layout: Dictionary = pad._grip.normalized_layout()
		for action: StringName in KEYS:
			var entry: Vector4 = layout[String(action)]
			entry.w = FAINT
			layout[String(action)] = entry
		game.settings.touch_layout = layout
		pad.refresh_layout()
		await _inspect(str(size.x) + "_faint", true)
		pad.set_physics_process(true)
		paused = false
	game.settings.touch_layout = saved
	pad.refresh_layout()
	u.data["samples"] = _samples
	u.data["language"] = GameText.language()
	game.open_main_menu()
	await u.frames(4)
	u.finish("DIAL_LEGIBILITY_RESULT")


func _release_shot() -> void:
	var fire: Button = pad.button(&"fire")
	var at: Vector2 = _point(&"fire")
	var before: int = player.weapons.rounds()
	_tap(3, at, true)
	await u.frames(3)
	u.check(fire.visual_state() == &"pressed", "acquired the firing contact")
	_tap(3, at, false)
	await u.frames(18)
	u.check(
			fire.visual_state() == &"normal"
			and not intent.fire
			and player.weapons.rounds() < before
			and pad.button(&"reload").visible,
			"release restores the trigger with reload available"
	)


func _inspect(tag: String, faint: bool) -> void:
	var swap: Button = pad.button(&"swap")
	var art: Mark = swap._preview
	u.check(art != null and art.kind == &"wpn_rail" and not art.indices.is_empty(),
			tag + " sniper silhouette")
	var fire: Button = pad.button(&"fire")
	var melee: Button = pad.button(&"melee")
	var normal: String = melee.label_text
	var gun: String = fire.label_text
	var rect: Rect2 = melee.get_global_rect()
	await _measure(tag + "_released", KEYS, faint)
	pad._show_execution(true)
	u.check(
			melee.label_text == GameText.text("field.execute_button", "Finish", {})
			and melee._field_status == &"execute"
			and melee.get_global_rect() == rect
			and fire._field_status != &"execute" and fire.label_text == gun,
			tag + " melee gets the finish prompt, trigger still fires"
	)
	await _measure(tag + "_execute", [&"melee"], faint)
	pad._show_execution(false)
	u.check(melee.label_text == normal and melee.get_global_rect() == rect, tag + " restored")


func _measure(tag: String, keys: Array[StringName], faint: bool) -> void:
	await RenderingServer.frame_post_draw
	var full: Image = root.get_texture().get_image()
	for action: StringName in keys:
		var key: Button = pad.button(action)
		u.check(
				key.is_visible_in_tree() and key._field_face and not key.accessibility_name.is_empty()
				and key.get_theme_stylebox("normal") is StyleBoxEmpty
				and is_equal_approx(key.modulate.a, FAINT if faint else 1.0),
				tag + " line key " + action
		)
		key.self_modulate.a = 0
	await RenderingServer.frame_post_draw
	var bare: Image = root.get_texture().get_image()
	for action: StringName in keys:
		var key: Button = pad.button(action)
		key.self_modulate.a = 1
		var stamp: String = tag + "_" + action
		var ink: Dictionary = _ink(key, full, bare, faint)
		_samples[stamp] = ink
		u.check(ink.height >= 8 and ink.area >= 100, stamp + " visible height and area")
		u.check(ink.coverage < 0.48, stamp + " mostly open")
		if faint:
			# A single moving spark behind a transparent key can change a
			# pixel between readbacks. Check the top percentile of the ink,
			# retaining absolute peaks for diagnosis.
			u.check(ink.p99 >= 26 and ink.p99 <= 95 and ink.hot < ink.area * 0.01,
					stamp + " respects custom opacity")
		else:
			var minimum: int = 54 if action == &"throw" else 72
			u.check(ink.core >= minimum, stamp + " full contrast strokes")
	if not faint and keys.has(&"swap"):
		var swap: Button = pad.button(&"swap")
		var art: Mark = swap._preview
		swap._preview = null
		swap.queue_redraw()
		await RenderingServer.frame_post_draw
		var mark := _ink(swap, full, root.get_texture().get_image(), false, true)
		swap._preview = art
		swap.queue_redraw()
		_samples[tag + "_inlay"] = mark
		u.check(mark.height >= 5 and mark.core >= 25, tag + " next weapon clear without arrows")
	await RenderingServer.frame_post_draw


func _preview_sheet() -> void:
	# Inspect every weapon against the same world. Leave the arrows and rim
	# visible for both samples, so only the distinct silhouette can pass.
	var keys: Array[Button] = []
	var i := 0
	for id: StringName in Mark.SHAPES:
		var key: Button = pad.button(&"swap").duplicate(Node.DUPLICATE_SCRIPTS)
		pad.add_child(key)
		key.set_anchors_preset(Control.PRESET_TOP_LEFT)
		key.position = Vector2(100 + 120 * (i % 7), 230 + 138 * floori(i / 7.0))
		key._field_icon_name = &"swap"
		key.set_field_face(true, id)
		keys.append(key)
		i += 1
	await u.screenshot("previews")
	var full: Image = root.get_texture().get_image()
	for key in keys:
		key._preview = null
		key.queue_redraw()
	await RenderingServer.frame_post_draw
	var bare: Image = root.get_texture().get_image()
	for j in keys.size():
		var ink := _ink(keys[j], full, bare, false, true)
		var tag := "silhouette_" + String(Mark.SHAPES.keys()[j])
		_samples[tag] = ink
		u.check(ink.height >= 5 and ink.core >= 25, tag + " visible")
		keys[j].queue_free()
	await RenderingServer.frame_post_draw


func _ink(key: Button, full: Image, bare: Image, faint: bool, inlay: bool = false) -> Dictionary:
	var scale: Vector2 = Vector2(full.get_size()) / pad.size
	var origin := Vector2i((key.get_global_rect().get_center() * scale).round())
	var radius: int = ceili(key.circle_radius() * scale.y)
	var top: int = radius
	var bottom: int = -radius
	var area: int = 0
	var changed := 0
	var total := 0
	var peak: int = 0
	var hot := 0
	var location := Vector2i.ZERO
	var deviations := PackedInt32Array()
	var core: int = 0
	for y in range(-radius, radius + 1):
		for x in range(-radius, radius + 1):
			var d := Vector2i(x, y)
			if d.length() > radius or (inlay and absf(y) > radius * 0.24):
				continue
			var p: Vector2i = origin + d
			if not Rect2i(Vector2i.ZERO, bare.get_size()).has_point(p):
				continue
			total += 1
			var delta: float = (
					full.get_pixelv(p).get_luminance()
					- bare.get_pixelv(p).get_luminance()
			)
			var value: int = roundi(255.0 * delta)
			changed += int(absi(value) >= 8)
			if value < (8 if faint else 24):
				continue
			area += 1
			core += int(value >= 128)
			deviations.append(value)
			hot += int(value > 95)
			if value > peak:
				location = d
				peak = value
			top = mini(top, y)
			bottom = maxi(bottom, y)
	deviations.sort()
	var p99 := deviations[floori(0.99 * deviations.size())] if not deviations.is_empty() else 0
	return { "height": maxi(0, bottom - top + 1), "area": area, "core": core, "peak": peak,
			"hot": hot, "location": str(location), "p99": p99,
			"coverage": float(changed) / maxi(1, total) }
