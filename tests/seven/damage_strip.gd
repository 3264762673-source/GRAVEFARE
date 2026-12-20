extends "res://tests/seven/keeper.gd"
## Replay the lift keeper's 100 -> 65 -> 71 sequence through the actual
## player events. A rendered run measures the finished, composited HUD.
## Pass eyes to retain the exact frame used for each sample.

var _strip: Control
var _shield: Control
var _heart: Control
var _optics: Dictionary = {}


func _run() -> void:
	await _enter_phone()
	game.settings.can_save = false
	await load("res://tests/seven/night_ticket.gd").open(game)
	if await _arrive(1):
		_strip = game.get_node("HudLayer/ImpactReadout")
		_shield = game.v2_hud._gauges[1]
		_heart = game.v2_hud._gauges[0]
		player.invulnerable = false
		game.settings.set_value(&"impact_detail", true)
		game.settings.set_value(&"flash_strength", 1.0)
		for screen: Vector2i in [Vector2i(640, 360), Vector2i(844, 390)]:
			root.size = screen
			await u.frames(6)
			await _sequence(str(screen.x))
		await _transfer_loss()
	game.open_main_menu()
	await u.frames(4)
	u.data["optics"] = _optics
	u.finish("DAMAGE_STRIP_RESULT")


func _sequence(tag: String) -> void:
	player.add_armor(100.0)
	player.heal(100.0, &"pickup")
	var full: Image = await _snapshot(tag + "_full")
	u.check(_strip.visible and _heart.ratio == 1.0 and _shield.ratio == 1.0, tag + " full")
	var source: Vector3 = player.global_position + player.global_basis.x * 3.0
	player.take_damage(35.0, source, &"impact")
	var hit: Image = await _snapshot(tag + "_loss")
	u.check(
			player.armor == 65.0
			and _strip._shield_loss == 35.0
			and _strip._plate > 0.0
			and is_equal_approx(_shield.ratio, 0.65)
			and _shield.tail > 0.95,
			tag + " lost armour held beside actual value"
	)
	player.add_armor(6.0)
	var back: Image = await _snapshot(tag + "_recovery")
	u.check(
			player.armor == 71.0
			and is_equal_approx(_shield.ratio, 0.71)
			and _shield.tail == _shield.ratio
			and _strip._plate == 0.0,
			tag + " restore cancels old subtraction immediately"
	)
	player.take_damage(player.armor + 76.0, source, &"impact")
	var broken: Image = await _snapshot(tag + "_break")
	u.check(
			player.shell_broken
			and _strip._crack > 0.0
			and _strip._low
			and _strip._shield_loss == 71.0
			and _strip._hp_loss == 76.0
			and _shield.ratio == 0.0
			and _shield.tail == 0.0
			and is_equal_approx(_heart.ratio, 0.24)
			and _heart.tail > 0.95,
			tag + " empty shell and live critical warning"
	)
	player.heal(28.0, &"pickup")
	var healed: Image = await _snapshot(tag + "_heal")
	u.check(
			not _strip._low
			and _strip._life == 0.0
			and _strip._plate > 0.0
			and is_equal_approx(_heart.ratio, 0.52)
			and _heart.tail == _heart.ratio,
			tag + " healing clears only the restored row"
	)
	if full != null:
		_read_glass(tag, full, hit, back, broken, healed)


func _transfer_loss() -> void:
	player.add_armor(100.0)
	await u.frames(3)
	u.check(_strip._crack == 0.0 and _strip._plate == 0.0, "repaired joints")
	game.settings.set_value(&"flash_strength", 0.0)
	var source: Vector3 = player.global_position + Vector3.LEFT
	player.take_damage(15.0, source, &"impact")
	player.take_damage(20.0, source, &"impact")
	await _snapshot("quiet")
	u.check(
			_strip._shield_loss == 35.0
			and _strip._plate > 0.0
			and _shield.tail == _shield.ratio
			and _shield._pulse == 0.0,
			"reduced flash keeps the sum without moving glass"
	)
	player.take_damage(player.armor + 30.0, source, &"impact")
	u.check(_strip._low and _strip._crack > 0.0, "both rows active before travel")
	if await _arrive(2):
		await _snapshot("arrival")
		u.check(
				not _strip._low
				and _strip._life == 0.0
				and _strip._plate == 0.0
				and _strip._crack == 0.0
				and _heart.ratio == 1.0
				and _shield.ratio == 1.0,
				"no carried loss, crack or warning"
		)


func _snapshot(tag: String) -> Image:
	await process_frame
	if DisplayServer.get_name() == "headless":
		await process_frame
		return null
	await RenderingServer.frame_post_draw
	var image: Image = root.get_texture().get_image()
	if "eyes" in OS.get_cmdline_user_args():
		var file: String = u.out_dir.path_join(tag + ".png")
		u.check(image.save_png(file) == OK, "saved " + tag)
	return image


# Sample along the actual sweep in the rendered texture. A letterboxed
# window can be wider than this texture even in a native test.
func _pixel(image: Image, plate: bool, fraction: float) -> Color:
	var dial: Control = game.v2_hud._dial
	var local: Vector2 = dial.outline(plate, fraction)
	var point: Vector2 = (dial.get_global_transform() * local) * Vector2(image.get_size()) / game.v2_hud.size
	return image.get_pixelv(Vector2i(point))


func _length(image: Image) -> float:
	var dial: Control = game.v2_hud._dial
	return dial.live_length() * image.get_height() / game.v2_hud.size.y


func _profile(image: Image) -> Vector2:
	var seams := 0
	var dark := false
	var edge := 0.0
	var dial: Control = _shield.dial
	var samples := ceili(_length(image) * 2.0)
	for i in range(4, samples - 3):
		var t := float(i) / samples
		var pixel := _pixel(image, true, t)
		# Count only exposed joints. The values and the raised damage
		# caption have their own shadows. Keep sampling fill through both.
		var offset: Vector2 = dial.outline(true, t) - dial._center
		var exposed: bool = absf(offset.y) > dial.MASK_RADIUS + 12.0
		var gap := exposed and pixel.get_luminance() < 0.33
		if gap and not dark:
			seams += 1
		dark = gap
		# The repair flash is white over cyan. Both have a strong blue
		# channel, unlike the coral damage trail or the empty housing.
		if pixel.b > 0.70 and pixel.g > 0.62:
			edge = t
	return Vector2(seams, edge)


func _read_glass(tag: String, full: Image, hit: Image, back: Image, broken: Image, healed: Image) -> void:
	var whole := _profile(full)
	var cut := _profile(hit)
	var repair := _profile(back)
	var active := _pixel(hit, true, 0.14)
	var spent := _pixel(hit, true, 0.86)
	var empty := _pixel(back, true, 0.86)
	u.check(whole.x == 2 and cut.x == 2 and _shield.dial.CELLS == 4, tag + " four cells with two exposed seams")
	for joint: float in [0.25, 0.75]:
		u.check(_pixel(full, true, joint).get_luminance() < 0.33
				and _pixel(full, true, joint - 0.04).get_luminance() > 0.5
				and _pixel(full, true, joint + 0.04).get_luminance() > 0.5, tag + " joint at " + str(joint))
	u.check(active.b > active.r + 0.25 and spent.r > spent.b + 0.25
			and spent.get_luminance() > empty.get_luminance() + 0.30, tag + " live, lost and empty distinguishable")
	var error := maxf(absf(cut.y - 0.65), absf(repair.y - 0.71)) * _length(hit)
	u.check(error <= 1.5, tag + " live edge within one antialiased pixel")
	for at: float in [0.125, 0.375, 0.625, 0.875]:
		# At zero each empty cell has a narrow red slash at its centre.
		u.check(_pixel(broken, true, at - 0.04).get_luminance() < 0.30
				and _pixel(broken, true, at + 0.04).get_luminance() < 0.30, tag + " empty cell " + str(at))
	var change := _pixel(broken, false, 0.86).get_luminance() - _pixel(healed, false, 0.86).get_luminance()
	u.check(change > 0.35, tag + " health loss retires after a pickup")
	_optics[tag] = {
		"edges": [cut.y, repair.y], "seams": [whole.x, cut.x],
		"colour": [active.to_html(), spent.to_html(), empty.to_html()],
		"error_px": error, "life_change": change,
	}
