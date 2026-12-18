extends "res://tests/seven/keeper.gd"
## Render the original three gauges in a live encounter. After a real shot
## and shield hit, suspend only the two HUD readers for the exact fractions.
## Neither a matching texture nor a stored screenshot is required.

const PLATES: Array[String] = ["life", "armor", "keeper"]
const SIZES: Array[Vector2i] = [Vector2i(640, 360), Vector2i(844, 390), Vector2i(1280, 720)]
# Finish by draining the last sliver into the original empty reference.
const LEVELS: Array[float] = [0.17, 0.5, 0.91, 1.0, 0.01, 0.004, 0.0]

var _tracks: Array[Control] = []
var _measurements: Dictionary = {}


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Meter glass requires a rendered viewport")
		quit(2)
		return
	await _enter_phone()
	game.settings.can_save = false
	if not await _arrive(1):
		u.finish("METER_GLASS_RESULT")
		return
	var hud: Control = game.v2_hud
	_tracks = [hud._gauges[0], hud._gauges[1], _meter]
	var mark: Vector3 = player.global_position + Vector3.FORWARD * 4.7
	var guard: Node3D = mission._spawn_enemy(mark, &"elite", &"hold", false)
	guard.set_physics_process(false)
	_face(guard.get_node("TorsoHitbox").global_position)
	await u.frames(4)
	_press(&"fire")
	for tick in 45:
		await process_frame
		if _bar.is_visible_in_tree():
			break
	u.check(_bar.is_visible_in_tree() and _meter.ratio < 1.0, "live keeper contact")
	var armor: float = player.armor
	player.take_damage(18.0, guard.global_position, &"probe")
	await u.frames(3)
	u.check(
			player.armor < armor
			and is_equal_approx(_tracks[1].ratio, player.armor / player.max_armor),
			"live shield damage"
	)
	await create_timer(0.8, true, false, true).timeout
	for screen: Vector2i in SIZES:
		root.size = screen
		await u.frames(8)
		if "eyes" in OS.get_cmdline_user_args():
			await u.screenshot("contact_%d" % screen.x)
		hud.set_process(false)
		_bar.set_process(false)
		await _inspect_glass(screen)
		# Discard the synthetic full reading. The first live sample must not
		# register a second hit or leave amber glass on the next screenshot.
		for gauge: Control in _tracks:
			gauge.reset()
		_bar.set_process(true)
		hud.set_process(true)
		await u.frames(4)
		u.check(
				is_equal_approx(_tracks[0].ratio, player.health / player.balance.max_health)
				and is_equal_approx(_tracks[1].ratio, player.armor / player.max_armor)
				and is_equal_approx(_meter.ratio, guard.health / guard.data.max_health)
				and is_equal_approx(_tracks[1].tail, _tracks[1].ratio)
				and is_equal_approx(_meter.tail, _meter.ratio),
				"live gauge readers restored at " + str(screen)
		)
	_kill(guard)
	u.check(_bar.is_visible_in_tree() and _meter.ratio == 0.0, "live empty on defeat")
	await create_timer(_bar.empty_seconds + 0.2, true, false, true).timeout
	u.check(not _bar.visible, "live empty plate released")
	u.data["glass"] = _measurements
	game.open_main_menu()
	await u.frames(4)
	u.finish("METER_GLASS_RESULT")


func _expose(value: float) -> Image:
	for gauge: Control in _tracks:
		# A moving amber afterimage is intentionally different from glass.
		gauge.sample(value, true)
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()


func _inspect_glass(screen: Vector2i) -> void:
	var empty: Image = await _expose(0.0)
	var full: Image = await _expose(1.0)
	var active: bool = full.get_size() == screen and empty.get_size() == screen
	var wells: Array[Rect2] = []
	for gauge: Control in _tracks:
		var transform: Transform2D = gauge.get_viewport_transform() * gauge.get_global_transform()
		# The meter's existing two-unit metal lip never belongs to its fill.
		var box: Rect2 = transform * Rect2(Vector2.ZERO, gauge.size).grow(-2.0)
		wells.append(box)
		active = active and gauge.is_visible_in_tree() and box.size.y >= 5.0
		active = active and Rect2(Vector2.ZERO, Vector2(screen)).encloses(box.grow(2.0))
	u.check(active, "three attached gauges at " + str(screen))
	if not active:
		return
	var tags: Array[String] = []
	for index in _tracks.size():
		var tag: String = "%d_%s" % [screen.x, PLATES[index]]
		tags.append(tag)
		_measurements[tag] = _grain(tag, full, empty, wells[index], index == 1)
	for value: float in LEVELS:
		var frame: Image = await _expose(value)
		for index in _tracks.size():
			var stamp: String = tags[index] + " %.1f%%" % (value * 100.0)
			_measurements[tags[index]][str(value)] = _coverage(
					stamp,
					frame,
					full,
					empty,
					wells[index],
					value
			)


## A solid bevel can have many colours vertically but no material detail
## along its length. Measure each horizontal row separately, disregarding
## the stationary engraved ticks and the isolated brightest/darkest flecks.
func _grain(tag: String, full: Image, empty: Image, box: Rect2, cool: bool) -> Dictionary:
	var palette: Dictionary[int, int] = {}
	var coloured: int = 0
	var residual: int = 0
	var textured: int = 0
	var peak: int = 0
	var area: Rect2i = _pixel_box(box)
	for y in range(area.position.y, area.end.y):
		var row: Array[int] = []
		for x in range(area.position.x, area.end.x):
			var ink: Color = full.get_pixel(x, y)
			var dark: Color = empty.get_pixel(x, y)
			var rgb: int = ink.to_rgba32()
			palette[rgb] = palette.get(rgb, 0) + 1
			# A permanently painted remnant could match the reference
			# at zero. Reject bright fill colour in the empty well too.
			if cool:
				residual += int(dark.b > 0.45 and dark.b - dark.r > 0.12)
			else:
				residual += int(dark.r > 0.45 and dark.r - dark.g > 0.20)
			if _delta(ink, dark) < 0.16:
				continue
			coloured += int(ink.b > ink.r + 0.04 if cool else ink.r > ink.g + 0.15)
			row.append(ink.b8 if cool else ink.r8)
		if row.size() < area.size.x * 0.6:
			continue
		row.sort()
		var margin: int = floori(row.size() * 0.10)
		var spread: int = row[row.size() - margin - 1] - row[margin]
		peak = maxi(peak, spread)
		textured += int(spread >= 2)
	var counts: Array = palette.values()
	counts.sort()
	var common: int = 0
	for i in mini(counts.size(), 4):
		common += counts[counts.size() - i - 1]
	var total: float = area.get_area()
	var coverage: float = coloured / total
	var dominant: float = common / total
	u.check(coverage >= 0.65 and residual == 0, tag + " visible colour and clean empty well")
	u.check(
			textured >= ceili(area.size.y * 0.2) and dominant < 0.85,
			tag + " visible horizontal modulation"
	)
	return {
		"well": str(box),
		"colours": palette.size(),
		"dominant": dominant,
		"coverage": coverage,
		"residual": residual,
		"spread": peak,
		"rows": textured,
	}


func _pixel_box(box: Rect2) -> Rect2i:
	# Raster samples lie at x+0.5, y+0.5. At half resolution a left
	# edge of 119.5 includes column 119. The opposite edge is exclusive.
	var centre := Vector2(0.5, 0.5)
	var corner := Vector2i((box.position - centre).ceil())
	return Rect2i(corner, Vector2i((box.end - centre).ceil()) - corner)


func _delta(a: Color, b: Color) -> float:
	return maxf(absf(a.r - b.r), maxf(absf(a.g - b.g), absf(a.b - b.b)))


## The colour ends at the measured fraction. Only the narrow leading
## glint may differ from the same coordinates at full strength. Empty
## pixels and the metal border retain their original colours.
func _coverage(
		tag: String,
		frame: Image,
		full: Image,
		empty: Image,
		box: Rect2,
		value: float
) -> Dictionary:
	var area: Rect2i = _pixel_box(box)
	var edge: float = box.position.x + value * box.size.x
	var end: int = area.position.x
	var fixed: int = 0
	var shifted: int = 0
	var bleed: int = 0
	var error: float = 0.0
	for x in range(area.position.x - 1, area.end.x + 1):
		var lit: int = 0
		for y in range(area.position.y - 1, area.end.y + 1):
			var ink: Color = frame.get_pixel(x, y)
			var change: float = _delta(ink, empty.get_pixel(x, y))
			var inside: bool = area.has_point(Vector2i(x, y))
			if value == 0.0 and inside:
				# At zero even a one-pixel glint on the first column is a
				# remnant. No edge tolerance applies to a drained gauge.
				bleed += int(change > 0.0)
				continue
			if not inside or x + 0.5 > edge + 0.5:
				bleed += int(change > 0.015)
				continue
			lit += int(change > 0.16)
			if value < 1.0 and x + 0.5 > edge - 4.0:
				continue
			var drift: float = _delta(ink, full.get_pixel(x, y))
			shifted += int(drift > 0.01)
			error += drift
			fixed += 1
		if lit >= area.size.y * 0.25:
			end = x + 1
	var mean: float = error * 255.0 / maxi(1, fixed)
	# The two final slivers may contain only the glint or no pixel centre
	# at all. Keep the endpoint and empty-reference checks at every width.
	var has_body: bool = value * box.size.x >= 5.0
	# Eight percent is a fixed point inside the fill from 17% to full.
	var sample := Vector2i((box.position + box.size * Vector2(0.08, 0.55)).floor())
	u.check(absf(end - edge) <= 1.0 and bleed == 0, tag + " exact fill and clean rim")
	u.check(
			(not has_body or fixed > 0) and mean <= 1.0 and shifted <= fixed * 0.01,
			tag + " stationary glass"
	)
	return {
		"edge": end - edge,
		"bleed": bleed,
		"compared": fixed,
		"drift": mean,
		"shifted": shifted,
		"sample": frame.get_pixelv(sample).to_html(false),
	}
