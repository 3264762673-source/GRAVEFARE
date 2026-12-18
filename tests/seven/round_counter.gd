extends "res://tests/induction/field_phone.gd"
## Fire through the live phone controls and sample the printed brass, not
## the renderer primitives. The shorter count sequences are fixed poses.
## Pass eyes to keep representative frames at both physical sizes.

var _panel: Control
var _ammo: Label
var _gun: Node
var _badge: Control
var _samples: Dictionary = {}


func _run() -> void:
	await _enter_phone()
	game.settings.can_save = false
	mission.set_physics_process(false)
	player.invulnerable = true
	_panel = game.v2_hud
	_ammo = _panel._ammo_label
	_badge = _panel.armor_tier_badge()
	_gun = player.weapons
	for screen: Vector2i in [Vector2i(640, 360), Vector2i(844, 390)]:
		root.size = screen
		pad.safe_insets_override = Vector4(68, 0, 68, 24) if screen.x == 640 else Vector4.ZERO
		pad.refresh_layout()
		await u.frames(8)
		await _rifle(str(screen.x))
		await _cycle(str(screen.x))
	await _other_sizes()
	await _enter(false)
	await u.frames(6)
	u.check(
			not pad.field_mode
			and _ammo.visible_characters == -1
			and _badge.get_node("Numeral").label_settings == null,
			"campaign restores the ordinary labels"
	)
	u.data["readout"] = _samples
	u.finish("ROUND_COUNTER_RESULT")


func _rifle(tag: String) -> void:
	u.check(_gun.current.id == &"bolter", tag + " starting rifle")
	_gun.reserve[_gun.current.caliber] = 216
	var areas: Array[int] = []
	for count: int in [24, 23, 22, 21, 3, 2, 1, 0]:
		if count == 23:
			_press(&"fire")
			for frame in 30:
				await process_frame
				if _gun.rounds() == count:
					break
		else:
			_gun.magazine[_gun.current.id] = count
			if count == 0:
				_gun.reserve[_gun.current.caliber] = 0
		var key: String = "%s_%d" % [tag, count]
		var frame_image: Image = await _snapshot(key if count in [24, 23, 2, 0] else "")
		var stock: int = 216 if count > 0 else 0
		u.check(_panel.ammo_text() == "%d / %d" % [count, stock], key + " exact count")
		u.check(
				_panel._mag_ticks == 8 and is_equal_approx(_panel._mag_live, count / 3.0),
				key + " live fill"
		)
		if frame_image != null:
			var area: int = _brass(frame_image)
			if not areas.is_empty():
				u.check(areas.back() - area >= 3, key + " visible step")
			areas.append(area)
			if count == 24:
				_stamp(frame_image, tag)
			if count == 2:
				_alert(frame_image, tag)
			if count == 0:
				u.check(area == 0, key + " no false loaded mark")
	_samples[tag + "_brass"] = areas
	# Repeat the final round with reserve present. No reload tap is sent.
	_gun.magazine[_gun.current.id] = 1
	_gun.reserve[_gun.current.caliber] = 31
	await u.frames(3)
	_press(&"fire")
	for frame in 100:
		await process_frame
		if _gun.reloading:
			break
	var reloading: Image = await _snapshot(tag + "_loading")
	u.check(
			_gun.reloading and _panel._mag_ticks == -1 and _panel.ammo_text() == "0 / 31",
			tag + " auto reload reads the empty magazine"
	)
	if reloading != null:
		u.check(_brass(reloading) == 0, tag + " no marks under the reload track")
	for frame in 300:
		await process_frame
		if not _gun.reloading:
			break
	await u.frames(2)
	u.check(
			_panel.ammo_text() == "24 / 7" and _panel._mag_fill == 8 and _panel._mag_ticks == 8,
			tag + " reload and shorter reserve"
	)


func _cycle(tag: String) -> void:
	for id: StringName in [&"rail", &"chainsword", &"bolter"]:
		_press(&"swap")
		for frame in 60:
			await process_frame
			if _gun.current.id == id:
				break
		var image: Image = await _snapshot(tag + "_" + id)
		u.check(_gun.current.id == id, tag + " next " + id)
		if id == &"chainsword":
			u.check(
					_panel._mag_ticks == 0
					and _ammo.visible_characters == -1
					and _panel.ammo_text() in ["Armour on kill", "击杀回甲"],
					tag + " melee caption returns"
			)
		else:
			var marks: int = 5 if id == &"rail" else 8
			u.check(_panel._mag_ticks == marks and _panel._mag_fill == marks, tag + " marks " + id)
			if image != null:
				u.check(_brass(image) > 120, tag + " printed marks " + id)
		await u.frames(18)


func _other_sizes() -> void:
	for weapon: Resource in _gun.catalog:
		if weapon.magazine_size <= 0 or _gun.has_weapon(weapon.id):
			continue
		u.check(
				_gun.give_weapon(weapon.id) and _gun.select_weapon_id(weapon.id),
				"equip " + weapon.id
		)
		var capacity: int = weapon.magazine_size + int(weapon.chamber)
		_gun.magazine[weapon.id] = capacity
		_gun.reserve[weapon.caliber] = 300
		var image: Image = await _snapshot("wide" if capacity >= 100 else "")
		u.check(
				_panel.ammo_text() == "%d / 300" % capacity
				and _panel._mag_ticks == mini(8, capacity)
				and _panel._mag_fill == _panel._mag_ticks,
				"full readout " + weapon.id
		)
		if image != null:
			u.check(_brass(image) >= 20, "visible even at " + str(capacity))
		if weapon.chamber:
			await _extra_round(weapon, image)
	for tier in range(2, 6):
		player.armor_tier = tier
		var image: Image = await _snapshot("tier_%d" % tier)
		var numeral: Label = _badge.get_node("Numeral")
		u.check(
				_badge.tier == tier and numeral.get_minimum_size().x <= _badge.size.x,
				"seated numeral %d" % tier
		)
		if image != null:
			_stamp(image, "tier_%d" % tier)


func _extra_round(weapon: Resource, full: Image) -> void:
	# Once the draw animation has finished, a single tap should change
	# both the count and the slanted marks even from the extra round.
	await create_timer(0.30).timeout
	_press(&"fire")
	for frame in 30:
		await process_frame
		if _gun.rounds() == weapon.magazine_size:
			break
	var after: Image = await _snapshot("")
	u.check(
			_panel.ammo_text() == "%d / 300" % weapon.magazine_size
			and _panel._mag_live < _panel._mag_ticks,
			"first round " + weapon.id
	)
	if full != null:
		var difference: int = _brass(full) - _brass(after)
		u.check(difference >= 3, "extra round visible " + weapon.id)
		_samples[weapon.id] = difference


func _snapshot(tag: String) -> Image:
	await process_frame
	if DisplayServer.get_name() == "headless":
		await process_frame
		return null
	await RenderingServer.frame_post_draw
	var image: Image = root.get_texture().get_image()
	if not tag.is_empty() and "eyes" in OS.get_cmdline_user_args():
		u.check(image.save_png(u.out_dir.path_join(tag + ".png")) == OK, "save " + tag)
	return image


func _pixels(item: Control) -> Rect2:
	var transform: Transform2D = item.get_viewport_transform() * item.get_global_transform()
	return transform * Rect2(Vector2.ZERO, item.size)


func _brass(frame: Image) -> int:
	var band: Rect2 = _pixels(_ammo)
	var scale: float = band.size.x / _ammo.size.x
	var bright: int = 0
	var y: int = roundi(band.get_center().y)
	var reach: int = ceili(14.0 * scale)
	for row in range(y - reach, y + reach + 1):
		for x in range(ceili(band.position.x), floori(band.position.x + 104.0 * scale)):
			var color: Color = frame.get_pixel(x, row)
			if color.r > 0.65 and color.g > 0.28:
				bright += 1
	return bright


func _stamp(frame: Image, tag: String) -> void:
	var box: Rect2 = _pixels(_badge)
	var bright: int = 0
	var peak: float = 0.0
	for y in range(ceili(box.position.y), floori(box.end.y)):
		for x in range(ceili(box.position.x), floori(box.end.x)):
			var delta: Vector2 = (Vector2(x + 0.5, y + 0.5) - box.get_center()).abs()
			if delta.x + delta.y > box.size.x * 0.32:
				continue
			var color: Color = frame.get_pixel(x, y)
			if color.r > 0.45:
				bright += 1
			peak = maxf(peak, color.r)
	u.check(peak >= 0.58 and bright >= 3, tag + " bright ink inside diamond")
	_samples[tag + "_numeral"] = [peak, bright]


func _alert(frame: Image, tag: String) -> void:
	var band: Rect2 = _pixels(_ammo)
	var scale: float = band.size.x / _ammo.size.x
	var active: Array[int] = []
	var stock: Array[int] = []
	var red_reserve: int = 0
	for y in range(ceili(band.position.y + 8.0 * scale), floori(band.end.y)):
		for x in range(ceili(band.position.x + 110 * scale), floori(band.end.x)):
			var color: Color = frame.get_pixel(x, y)
			var warm: bool = color.r > 0.64 and color.g < color.r * 0.74
			if x > band.end.x - 57 * scale:
				if warm:
					red_reserve += 1
				if color.get_luminance() > 0.52 and not stock.has(y):
					stock.append(y)
			elif warm and not active.has(y):
				active.append(y)
	u.check(red_reserve == 0, tag + " no reserve alarm")
	u.check(
			stock.size() >= 8 and active.size() >= stock.size() + 2,
			tag + " bright current count larger than readable reserve"
	)
	_samples[tag + "_low"] = [active.size(), stock.size(), red_reserve]
