extends "res://tests/seven/keeper.gd"
## Run rendered with an isolated profile. Compare three consecutive
## draws of the same plate with only the title's own opacity changed. Neither
## the label's control rect nor the height of the font measures visible ink.

const SCREENS: Array[Vector2i] = [Vector2i(640, 360), Vector2i(844, 390), Vector2i(1024, 768)]

var _prints: Dictionary = {}
var _pixels: Vector2


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Keeper typography requires a rendered viewport")
		quit(2)
		return
	await _enter_phone()
	game.settings.can_save = false
	await load("res://tests/seven/night_ticket.gd").open(game)
	# The mail cart adds two progress tracks. The final conductor has the
	# widest English title and the longest Chinese name in the five chapters.
	for index: int in [2, 5]:
		if not await _arrive(mini(index + 1, 5)):
			break
		for screen: Vector2i in SCREENS:
			root.size = screen
			await u.frames(8)
			u.check(root.size == screen, "output window " + str(screen))
			await _page(index, screen)
	u.data["language"] = GameText.language()
	u.data["prints"] = _prints
	u.check(_prints.size() == 2 * SCREENS.size() * 3, "all sizes, scenes and damage states")
	game.open_main_menu()
	await u.frames(4)
	u.finish("KEEPER_PRINT_RESULT")


func _page(index: int, screen: Vector2i) -> void:
	var tag: String = "%s_%d" % [TITLES[index], screen.x]
	var offset := Vector3.FORWARD * 4.7 if index == 2 else Vector3(-4.4, 0.0, -1.8)
	var point: Vector3 = player.global_position + offset
	var guard: Node3D = mission._spawn_enemy(point, &"elite", SEGMENTS[index], false)
	guard.set_physics_process(false)
	_face(guard.get_node("TorsoHitbox").global_position)
	await u.frames(4)
	_press(&"fire")
	for step in 45:
		await process_frame
		if _bar.is_visible_in_tree() and guard.health < guard.data.max_health:
			break
	var hit: bool = _bar.is_visible_in_tree() and guard.health < guard.data.max_health
	u.check(hit, tag + " first touch hit")
	if not hit:
		guard.queue_free()
		return
	var label: Label = _bar.get_node("Title")
	var title: String = (
			GameText.text("keeper.post", "Dead Letter Guard", {}) if index == 2
			else GameText.text("keeper.dawn", "East Tower Guard", {})
	)
	u.check(label.text == title and label.get_line_count() == 1, tag + " full title")
	await _read_plate(tag + "_hit", label, screen, guard.health / guard.data.max_health)
	# Resolve the follow-ups on the actor, never by writing the gauge.
	var info: Object = (load("res://game/core/hit_info.gd") as Script).new()
	info.attacker = player
	info.target = guard
	info.weapon_id = &"bolter"
	info.direction = player.global_position.direction_to(point)
	info.position = guard.aim_point()
	info.damage = (guard.health - guard.data.max_health * 0.5) / guard.damage_taken_multiplier()
	(load("res://game/core/combat_rules.gd") as Script).call(&"resolve", info)
	await create_timer(0.45, true, false, true).timeout
	await _read_plate(tag + "_half", label, screen, 0.5)
	_kill(guard)
	await _read_plate(tag + "_empty", label, screen, 0.0)
	await create_timer(_bar.empty_seconds + 0.1, true, false, true).timeout
	u.check(not _bar.visible, tag + " plate released before next size")
	if is_instance_valid(guard):
		guard.queue_free()


func _projection(node: Control) -> Rect2:
	# A viewport texture omits the letterbox around the 16:9 game canvas.
	var logical: Rect2 = node.get_global_rect()
	return Rect2(logical.position * _pixels, logical.size * _pixels)


func _read_plate(tag: String, label: Label, screen: Vector2i, health: float) -> void:
	if tag.ends_with("_hit"):
		# Let the opening call finish positioning the new band before the
		# three-frame text difference. The guard remains on its first hit.
		await u.frames(8)
	await RenderingServer.frame_post_draw
	var full: Image = root.get_texture().get_image()
	_pixels = Vector2(full.get_size()) / root.get_visible_rect().size
	var visor: bool = _bar.scene_file_path == "res://game/hud/visor/Keeper.tscn"
	var meter: Rect2 = _projection(_meter)
	var name_box: Rect2 = _projection(label)
	var frame: Rect2 = _projection(_bar)
	var live: bool = (
			label.is_visible_in_tree()
			and _meter.is_visible_in_tree()
			and is_equal_approx(_meter.ratio, health)
	)
	var render_scale: float = minf(screen.x / 1280.0, screen.y / 720.0)
	var canvas: Vector2 = Vector2(1280, 720) * render_scale
	u.check(live and root.size == screen and Vector2(full.get_size()).distance_to(canvas) < 1.5, tag + " rendered health and resolution")
	if not live or not Rect2(Vector2.ZERO, Vector2(full.get_size())).encloses(frame):
		u.check(false, tag + " complete plate inside viewport")
		return
	if tag.ends_with("_half"):
		u.check(full.save_png(u.out_dir.path_join(tag + ".png")) == OK, tag + " saved sample")
	var saved: Color = label.get_theme_color("font_color")
	# Keep the visor outline on both frames. A bright sky behind an open
	# letter must not be mistaken for the solid strokes of that letter.
	label.add_theme_color_override("font_color", Color.BLACK)
	await RenderingServer.frame_post_draw
	var bare: Image = root.get_texture().get_image()
	label.add_theme_color_override("font_color", saved)
	await RenderingServer.frame_post_draw
	var again: Image = root.get_texture().get_image()
	var bounds: Rect2i = _lettering(full, bare, again, name_box)
	if visor:
		_check_visor(tag, label, meter, name_box, bounds, full, health)
		return
	var top: int = _rim(full, meter, false)
	var bottom: int = _rim(full, meter, true)
	var rail: int = _top_rail(bare, meter, ceili(frame.position.y))
	var above: int = bounds.position.y - rail - 1
	var lining: Vector2 = _lining(bare, meter, bounds)
	var gap: int = top - bounds.end.y
	var centre: float = absf(bounds.position.x + bounds.size.x * 0.5 - meter.get_center().x)
	_prints[tag] = {
		"text": label.text,
		"pixels": str(bounds),
		"track": str(meter),
		"rim": [top, bottom],
		"rail": rail,
		"above": above,
		"lining": [lining.x, lining.y],
		"gap": gap,
		"centre": centre,
	}
	# Eight solid rows retain the phone type's stems. A one-pixel interval
	# separates bright glyphs from the metal line even at the smallest size.
	# Optical side bearings and subpixel sampling may differ by 1.5 pixels.
	u.check(bounds.size.y >= 8 and centre <= 1.5, tag + " readable centred ink")
	u.check(
			top >= 0
			and bottom > top
			and absf(top - meter.position.y) <= 1.5
			and absf(bottom + 1 - meter.end.y) <= 1.5,
			tag + " both metal edges at projected health track"
	)
	u.check(gap >= 1, tag + " one clear row above track, actual " + str(gap))
	u.check(rail >= 0 and above >= 1, tag + " one clear row below rail, actual " + str(above))
	u.check(lining.x >= 0.65 and lining.y <= 0.05, tag + " unbroken dark lacquer behind title")
	if label.text.ends_with("Conductor") and GameText.language() == "en":
		var counters: Array[int] = _counters(full, label, bounds)
		_prints[tag]["counters"] = counters
		u.check(counters.size() == 3, tag + " intact O, D and O in CONDUCTOR")


## The live visor has an open outline and a continuous red health line.
## Verify visible ink, clearance and the actual painted fraction at each size.
func _check_visor(tag: String, label: Label, meter: Rect2, box: Rect2, ink: Rect2i, frame: Image, health: float) -> void:
	var centre: float = absf(ink.position.x + ink.size.x * 0.5 - meter.get_center().x)
	var separation: float = meter.position.y - ink.end.y
	var red: int = 0
	var length: int = 0
	var y: int = floori(meter.get_center().y)
	for x: int in range(ceili(meter.position.x), floori(meter.end.x)):
		var color: Color = frame.get_pixel(x, y)
		red += int(color.r > 0.68 and color.r - color.g > 0.34 and color.g - color.b < 0.20)
		length += 1
	var fraction: float = float(red) / maxf(1.0, length)
	_prints[tag] = {"text": label.text, "pixels": str(ink), "track": str(meter),
			"gap": separation, "centre": centre, "red": fraction, "expected": health}
	u.check(ink.size.y >= 8 and centre <= 2.0, tag + " centred strokes at phone size")
	u.check(box.grow(1.0).encloses(Rect2(ink)), tag + " all lettering inside the label")
	u.check(separation >= 1.0 and meter.size.y >= 5.0, tag + " title clears health")
	u.check(absf(fraction - health) <= 0.025, tag + " visible health agrees with the enemy")


## A clipped baseline can preserve cap height while opening both Os and
## the D. Isolate the last word using the actual font, then flood the dark
## pixels. Only fully enclosed counters taller than half a cap qualify.
func _counters(image: Image, label: Label, ink: Rect2i) -> Array[int]:
	var font: Font = label.get_theme_font("font")
	var size: int = label.get_theme_font_size("font_size")
	var word: String = label.text.to_upper().get_slice(" ", 2)
	var width: float = font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var scale: float = _projection(label).size.x / label.size.x
	var left: int = maxi(ink.position.x, ink.end.x - ceili(width * scale))
	var dark: Dictionary[Vector2i, bool] = {}
	var areas: Array[int] = []
	for x in range(left, ink.end.x):
		for y in range(ink.position.y, ink.end.y):
			if image.get_pixel(x, y).get_luminance() < 0.22:
				dark[Vector2i(x, y)] = true
	var inside := Rect2i(left, ink.position.y, ink.end.x - left, ink.size.y).grow(-1)
	for seed: Vector2i in dark.keys():
		if not dark.erase(seed):
			continue
		var stack: Array[Vector2i] = [seed]
		var extent := Rect2i(seed, Vector2i.ONE)
		var area: int = 0
		while not stack.is_empty():
			var point: Vector2i = stack.pop_back()
			area += 1
			extent = extent.merge(Rect2i(point, Vector2i.ONE))
			for step: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
				if dark.erase(point + step):
					stack.append(point + step)
		if inside.encloses(extent) and extent.size.y * 2 > ink.size.y:
			areas.append(area)
	return areas


func _lettering(full: Image, bare: Image, again: Image, box: Rect2) -> Rect2i:
	var bounds := Rect2i()
	for y in range(floori(box.position.y), ceili(box.end.y)):
		for x in range(floori(box.position.x), ceili(box.end.x)):
			var ink: Color = full.get_pixel(x, y)
			# The title rect extends into the open air above the rail.
			# Insist on the same bright strokes on both sides of the bare
			# pass so moving reflections on the cart do not count as ink.
			var light: float = ink.get_luminance()
			if ink.g < 0.43 or light - bare.get_pixel(x, y).get_luminance() < 0.35:
				continue
			if absf(light - again.get_pixel(x, y).get_luminance()) > 0.04:
				continue
			var dot := Rect2i(x, y, 1, 1)
			bounds = bounds.merge(dot) if bounds.has_area() else dot
	return bounds


## Check the full width of the recess in the bare pass, including the ends
## where a faulty atlas projection can expose the scenery. Most must retain
## the dark red lacquer. No text row may contain a conspicuous bright strip.
func _lining(image: Image, box: Rect2, bounds: Rect2i) -> Vector2:
	var left: int = ceili(box.position.x + 2.0)
	var right: int = floori(box.end.x - 2.0)
	var paint: int = 0
	var worst: int = 0
	for y in range(bounds.position.y, bounds.end.y):
		var bright: int = 0
		for x in range(left, right):
			var c: Color = image.get_pixel(x, y)
			paint += int(c.get_luminance() < 0.14 and c.r - maxf(c.g, c.b) > 0.02)
			bright += int(c.get_luminance() > 0.30)
		worst = maxi(worst, bright)
	var width: float = maxf(right - left, 1.0)
	return Vector2(paint / (width * maxi(1, bounds.size.y)), worst / width)


## Sample the actual atlas instead of assuming its UV warp or the chapter's
## emboss strength. Follow the dark well upwards and use the brightest row
## of the first continuous brass line, including when antialiasing splits it.
func _top_rail(image: Image, box: Rect2, first: int) -> int:
	var rail: int = -1
	var peak: float = 0.0
	for y in range(floori(box.position.y) - 2, first - 1, -1):
		var brass: int = 0
		var light: float = 0.0
		for x in range(ceili(box.position.x), floori(box.end.x)):
			var c: Color = image.get_pixel(x, y)
			brass += int(c.r > 0.26 and c.g > 0.19 and c.r - c.b > 0.10)
			light += c.get_luminance()
		if brass >= box.size.x * 0.8:
			if light > peak:
				peak = light
				rail = y
		elif rail >= 0:
			break
	return rail


## Brass spans the full track even after death. Reject the bright red
## reflection by hue. A pale loss segment covers at most half this track.
func _rim(image: Image, box: Rect2, lower: bool) -> int:
	var edge: int = roundi(box.end.y) - 1 if lower else roundi(box.position.y)
	var step: int = -1 if lower else 1
	for y in range(edge - step * 2, edge + step * 3, step):
		var lit: int = 0
		for x in range(ceili(box.position.x), floori(box.end.x)):
			var c: Color = image.get_pixel(x, y)
			lit += int(c.r > 0.48 and c.g > 0.34 and c.r - c.b > 0.14 and c.r - c.g < 0.45)
		if lit >= box.size.x * 0.80:
			return y
	return -1
