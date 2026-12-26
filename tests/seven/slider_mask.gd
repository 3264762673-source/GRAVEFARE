extends SceneTree
## Render the real settings controls at rest and in motion. Compare the
## visible brass to full and the remaining track to empty, away from the stud.
const Util = preload("res://tests/doom/check_util.gd")
const Menu = preload("res://game/hud/pause_menu.gd")
var u: Util
var page: Menu


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	if DisplayServer.get_name() == "headless" or u.out_dir.is_empty():
		push_error("Use a rendered viewport and an isolated CHECK_OUT")
		quit(2)
		return
	i18n.set_language("zh")
	var settings := GameSettings.new()
	settings.can_save = false
	page = Menu.new()
	root.add_child(page)
	page.bind(settings)
	page.open_settings()
	await u.frames(8)
	var lens: HSlider = page._controls[&"fov"]
	var flash: HSlider = page._controls[&"flash_strength"]
	u.check(lens.size.x > flash.size.x, "long and short tracks")
	var empty := await _sample(lens, flash, 0)
	var full := await _sample(lens, flash, 100)
	for target: int in [25, 50, 85]:
		var current := await _sample(lens, flash, target)
		for slider: HSlider in [lens, flash]:
			var bounds := slider.get_global_rect()
			var scale: Vector2 = Vector2(current.get_size()) / root.get_visible_rect().size
			var radius: float = slider.get_theme_icon(&"grabber").get_width() * 0.5
			var edge := bounds.position.x + (bounds.size.x - 2.0 * radius) * slider.ratio
			var y := roundi(bounds.get_center().y * scale.y)
			var left := ceili(bounds.position.x * scale.x) + 2
			var right := floori(bounds.end.x * scale.x) - 2
			var gold_end := floori(edge * scale.x) - 2
			var dark_start := ceili((edge + radius * 2.0) * scale.x) + 2
			var gold := Rect2i(left, y - 2, gold_end - left, 4)
			var dark := Rect2i(dark_start, y - 2, right - dark_start, 4)
			var tag := "%d_%d" % [roundi(slider.size.x), target]
			u.check(gold.has_area() and dark.has_area(), tag + " sample bands")
			var lit := _distance(current, full, gold)
			var unlit := _distance(current, empty, dark)
			u.data[tag] = [lit, unlit]
			u.check(lit <= 1.0, tag + " fixed brass")
			u.check(unlit <= 1.0, tag + " unlit track")
			u.check(_distance(empty, full, gold) > 18.0, tag + " visible fill")
	page.close()
	page.queue_free()
	settings.free()
	await u.frames(3)
	u.finish("SLIDER_MASK_RESULT")


func _sample(lens: HSlider, flash: HSlider, percent: int) -> Image:
	# Use the unmodified step size of each real control, including whole-degree FOV.
	var ratio := percent / 100.0
	var held := percent == 50
	var frame: Rect2 = flash.get_global_rect()
	var radius: float = flash.get_theme_icon(&"grabber").get_width() * 0.5
	var point := frame.get_center()
	point.x = lerpf(frame.position.x + radius, frame.end.x - radius, ratio)
	lens.ratio = ratio
	if held:
		lens.grab_focus()
	else:
		page._tabs[&"display"].grab_focus()
	var tap := InputEventScreenTouch.new()
	tap.index = 2
	tap.position = point
	tap.pressed = true
	root.push_input(tap, true)
	if held:
		var drag := InputEventScreenDrag.new()
		drag.index = tap.index
		drag.position = point + Vector2.RIGHT * 32
		drag.relative = Vector2.RIGHT * 32
		root.push_input(drag, true)
		drag.position = point
		drag.relative = Vector2.LEFT * 32
		root.push_input(drag, true)
	else:
		tap.pressed = false
		root.push_input(tap, true)
	await u.frames(3)
	u.check(absf(flash.ratio - ratio) < 0.01, "touch value %d" % percent)
	u.check(absf(lens.ratio - ratio) < 0.025, "FOV value %d" % percent)
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	u.check(image.save_png(u.out_dir.path_join("fill_%03d.png" % percent)) == OK, "save %d" % percent)
	if held:
		tap.pressed = false
		root.push_input(tap, true)
	return image


func _distance(a: Image, b: Image, region: Rect2i) -> float:
	if not region.has_area():
		return INF
	var error := 0
	for y in range(region.position.y, region.end.y):
		for x in range(region.position.x, region.end.x):
			var p := a.get_pixel(x, y)
			var q := b.get_pixel(x, y)
			error += absi(p.r8 - q.r8) + absi(p.g8 - q.g8) + absi(p.b8 - q.b8)
	return float(error) / (region.get_area() * 3)
