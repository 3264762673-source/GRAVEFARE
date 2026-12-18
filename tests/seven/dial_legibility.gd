extends "res://tests/induction/field_phone.gd"
## Render on a fresh profile in English and Chinese. Each sample subtracts
## the very same key with its label hidden. No saved image is the oracle.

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
	u.data["language"] = i18n.language()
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
	var art := swap._preview as AtlasTexture
	u.check(
			art != null
			and art.atlas == Paint.EQUIPMENT
			and art.filter_clip
			and art.region == Paint.SLOTS["wpn_rail"]
			and art == Paint.offer("wpn_rail"),
			tag + " fixed sniper inlay"
	)
	var fire: Button = pad.button(&"fire")
	var normal: String = fire.label_text
	var rect: Rect2 = fire.get_global_rect()
	await _measure(tag + "_released", KEYS, faint)
	# Exercise only the artwork here. field_compass checks actual executions.
	pad._show_execution(true)
	u.check(
			fire.label_text == i18n.text("field.execute_button", "Execute", {})
			and fire._field_status == &"execute"
			and fire.get_global_rect() == rect,
			tag + " execution replaces the trigger in place"
	)
	await _measure(tag + "_execute", [&"fire"], faint)
	pad._show_execution(false)
	u.check(fire.label_text == normal and fire.get_global_rect() == rect, tag + " restored")


func _measure(tag: String, keys: Array[StringName], faint: bool) -> void:
	await RenderingServer.frame_post_draw
	var full: Image = root.get_texture().get_image()
	var words: Dictionary[StringName, String] = {}
	for action: StringName in keys:
		var key: Button = pad.button(action)
		u.check(
				key.is_visible_in_tree()
				and key._field_face
				and key.texture_filter == CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
				and is_equal_approx(key.modulate.a, FAINT if faint else 1.0),
				tag + " painted key " + action
		)
		words[action] = key.label_text
		key.label_text = ""
		key.queue_redraw()
	await RenderingServer.frame_post_draw
	var bare: Image = root.get_texture().get_image()
	if not faint and keys.has(&"swap"):
		await _inlay(tag, bare)
	for action: StringName in keys:
		var key: Button = pad.button(action)
		key.label_text = words[action]
		key.queue_redraw()
		var stamp: String = tag + "_" + action
		var ink: Dictionary = _ink(key, full, bare, faint)
		_samples[stamp] = ink
		u.check(ink.height >= 8 and ink.area >= 100, stamp + " visible letter height and area")
		if faint:
			# One pass at 35% opacity cannot contribute over 90 levels of
			# brightness. Allow several levels for sampling and rounding.
			u.check(ink.peak >= 26 and ink.peak <= 95, stamp + " respects custom opacity")
		else:
			var minimum: int = 54 if action == &"throw" else 72
			u.check(ink.core >= minimum, stamp + " full contrast strokes")
	await RenderingServer.frame_post_draw


## Reveal the identical ceramic face below the next weapon. Exclude the
## separate chevron on the right so it cannot pass for a visible preview.
func _inlay(tag: String, full: Image) -> void:
	var key: Button = pad.button(&"swap")
	var name: StringName = key._field_icon_name
	var icon: Texture2D = key.icon_texture
	var art: Texture2D = key._preview
	key._field_icon_name = &"hand"
	key.icon_texture = null
	key._preview = null
	key.queue_redraw()
	await RenderingServer.frame_post_draw
	var ink: Dictionary = _ink(key, full, root.get_texture().get_image(), false, true)
	key._field_icon_name = name
	key.icon_texture = icon
	key._preview = art
	_samples[tag + "_inlay"] = ink
	u.check(ink.height >= 5 and ink.core >= 25, tag + " next weapon clear without arrows")


func _ink(key: Button, full: Image, bare: Image, faint: bool, inlay: bool = false) -> Dictionary:
	var scale: Vector2 = Vector2(full.get_size()) / pad.size
	var origin := Vector2i((key.get_global_rect().get_center() * scale).round())
	var radius: int = ceili(key.circle_radius() * scale.y)
	var top: int = radius
	var bottom: int = -radius
	var area: int = 0
	var peak: int = 0
	var core: int = 0
	for y in range(-radius, radius + 1):
		for x in range(-radius, radius + 1):
			var d := Vector2i(x, y)
			if d.length() > radius * 0.92 or (inlay and x > radius * 0.30):
				continue
			# The name fits a 1.34-radius chord below centre. Leave the
			# moving highlights outside that chord out of the opacity test.
			if not inlay and (absi(x) > 0.68 * radius or y < 0 or y > 0.68 * radius):
				continue
			var p: Vector2i = origin + d
			var delta: float = (
					full.get_pixelv(p).get_luminance()
					- bare.get_pixelv(p).get_luminance()
			)
			var value: int = roundi(255.0 * delta)
			if value < (8 if faint else 24):
				continue
			area += 1
			core += int(value >= 128)
			peak = maxi(peak, value)
			top = mini(top, y)
			bottom = maxi(bottom, y)
	return { "height": maxi(0, bottom - top + 1), "area": area, "core": core, "peak": peak }
