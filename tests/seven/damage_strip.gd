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


func _well(gauge: Control) -> Rect2:
	var transform: Transform2D = gauge.get_viewport_transform() * gauge.get_global_transform()
	return transform * Rect2(Vector2.ZERO, gauge.size).grow(-2.0)


func _light(image: Image, box: Rect2, at: float) -> float:
	var point := Vector2i(box.position + box.size * Vector2(at, 0.5))
	return image.get_pixelv(point).get_luminance()


func _profile(image: Image, box: Rect2) -> Vector2:
	var seams: int = 0
	var dark: bool = false
	var edge: float = 0.0
	for x in range(ceili(box.position.x) + 1, floori(box.end.x) - 1):
		var light: float = image.get_pixel(x, int(box.get_center().y)).get_luminance()
		if light < 0.20 and not dark:
			seams += 1
		dark = light < 0.20
		if light > 0.64:
			edge = (x + 1.0 - box.position.x) / box.size.x
	return Vector2(seams, edge)


func _read_glass(
		tag: String,
		full: Image,
		hit: Image,
		back: Image,
		broken: Image,
		healed: Image
) -> void:
	var plate: Rect2 = _well(_shield)
	var life: Rect2 = _well(_heart)
	var whole: Vector2 = _profile(full, plate)
	var cut: Vector2 = _profile(hit, plate)
	var repair: Vector2 = _profile(back, plate)
	var active: float = _light(hit, plate, 0.14)
	var spent: float = _light(hit, plate, 0.86)
	var empty: float = _light(back, plate, 0.86)
	u.check(whole.x == 3 and cut.x == 3, tag + " four cells before and during hit")
	u.check(active > spent + 0.25 and spent > empty + 0.10, tag + " three distinct values")
	var error: float = maxf(absf(cut.y - 0.65), absf(repair.y - 0.71)) * plate.size.x
	u.check(error <= 1.5, tag + " live edge within one antialiased pixel")
	for at: float in [0.125, 0.375, 0.625, 0.875]:
		u.check(_light(broken, plate, at) < 0.30, tag + " empty cell " + str(at))
	var change: float = _light(broken, life, 0.86) - _light(healed, life, 0.86)
	u.check(change > 0.35, tag + " health loss retires after a pickup")
	_optics[tag] = {
		"edges": [cut.y, repair.y],
		"seams": [whole.x, cut.x],
		"light": [active, spent, empty],
		"error_px": error,
		"life_change": change,
	}
