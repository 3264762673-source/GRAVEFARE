extends "res://tests/induction/field_phone.gd"
## Exercise the bottom-centred field readout with the real weapon inventory.
## Check actual canvas positions rather than the layout constants.

var panel: Control
var gun: Node
var metrics: Dictionary = {}


func _run() -> void:
	await _enter_phone()
	game.settings.can_save = false
	mission.set_physics_process(false)
	player.invulnerable = true
	for actor in get_nodes_in_group(&"enemy"):
		actor.queue_free()
	panel = game.v2_hud
	gun = player.weapons
	player.set_input_owner(&"script")
	await u.frames(8)
	_check_bottom()
	await _measure(gun.current)
	for weapon: Resource in gun.catalog:
		if weapon.id == &"bolter" or weapon.magazine_size == 0:
			continue
		if not gun.has_weapon(weapon.id):
			gun.give_weapon(weapon.id)
		if not gun.select_weapon_id(weapon.id):
			continue
		await u.frames(38)
		await _measure(weapon)
	player.set_input_owner(&"desktop")
	pad.force_visible = false
	pad.refresh_layout()
	await u.frames(6)
	if not pad._touch_enabled():
		u.check(not panel._field_touch, "desktop restores left visor")
		_check_arcs()
		if DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			var image := root.get_texture().get_image()
			var dial: Control = panel._dial
			for plate: bool in [true, false]:
				var point: Vector2 = dial.global_position + dial.outline(plate, 0.14)
				var pixel := image.get_pixelv(Vector2i(point * Vector2(image.get_size()) / panel.size))
				u.check(pixel.b > 0.7 and pixel.g > 0.6, "desktop fill inside arc " + str(plate))
		var magazine: Rect2 = panel.region_rect(&"ammo")
		u.check(absf(magazine.end.y - (panel.size.y - pad.safe_insets().w - 20.0)) <= 1.0,
				"desktop restores magazine height")
	u.data["readouts"] = metrics
	game.open_main_menu()
	await u.frames(8)
	game.queue_free()
	await preload("res://tests/induction/film_audio.gd").release_mix(self)
	u.finish("FLIGHT_RESULT")


func _check_bottom() -> void:
	var dial: Control = panel._dial
	var area := dial.get_global_rect()
	u.check(panel._field_touch and pad._grip.safe.encloses(area), "touch strip inside safe area")
	u.check(absf(area.get_center().x - panel.size.x * 0.5) <= 1.0, "centred touch strip")
	u.check(dial.outline(true, 0.5).y < dial.outline(false, 0.5).y, "shield above health")
	for plate: bool in [true, false]:
		var row: Rect2 = dial.readout(plate)
		var icon: Vector2 = dial.global_position + dial.crest(plate)
		var start: Vector2 = dial.global_position + dial.outline(plate, 0.0)
		var end: Vector2 = dial.global_position + dial.outline(plate, 1.0)
		u.check(end.x > start.x and is_equal_approx(start.y, end.y), "horizontal touch track")
		u.check(area.encloses(row) and area.has_point(icon), "digits and icon in strip")
		u.check((row.end.x < icon.x and icon.x < start.x) if plate else
				(end.x < icon.x and icon.x < row.position.x), "digits flank the track")


func _check_arcs() -> void:
	var dial: Control = panel._dial
	var height: float = panel.size.y
	var arc := deg_to_rad(40.0)
	var ratio := 0.5 * tan(arc * 0.25)
	for plate: bool in [true, false]:
		var bottom: Vector2 = dial.global_position + dial.outline(plate, 0.0)
		var top: Vector2 = dial.global_position + dial.outline(plate, 1.0)
		var middle: Vector2 = dial.global_position + dial._center - Vector2.RIGHT * (bottom - dial.global_position - dial._center).length()
		var bend := top.x - middle.x
		var span := bottom.y - top.y
		u.check(absf(top.x - bottom.x) < 0.1 and absf(top.y + bottom.y - height) < 0.1, "symmetric ends")
		u.check(middle.x < top.x and absf(middle.y - height * 0.5) < 0.1, "left midline")
		u.check(span > 0.0 and absf(bend - ratio * span) < 0.5, "arc follows input layout")
		var label: Label = panel._armor_label if plate else panel._health_label
		var row := label.get_global_rect()
		var center: Vector2 = dial.global_position + dial.outline(plate, 0.5)
		u.check(center.distance_to(row.get_center()) < 3.0, "rail number placement")
		u.check(dial.outline(plate, 0.499).distance_to(dial.outline(plate, 0.501)) < 2.0, "continuous rail")
		u.check(dial._mask(0.0) < dial._mask(28.0) and dial._mask(28.0) < dial._mask(60.0), "soft mask")
		var icon: Vector2 = dial.global_position + dial.crest(plate)
		u.check(absf(icon.x - bottom.x) <= 1.0 and icon.y > bottom.y + 13.0, "icon under its rail")
		u.check(icon.y + 13.0 < height - pad.safe_insets().w and dial.get_global_rect().has_point(icon), "safe icon")
		u.check(middle.x > pad.safe_insets().x and top.y > pad.safe_insets().y, "safe arc")


func _measure(weapon: Resource) -> void:
	var model: Node3D = gun.view_model.weapon_model
	var box: Rect2 = panel.region_rect(&"ammo")
	var bar: Control = film.get_node("HudLayer/Guidance/Bar")
	var center: float = panel.size.x * 0.5
	u.check(model != null and gun.current.id == weapon.id, "held " + weapon.id)
	u.check(model == null or not model.has_node("MagazineSight"), "no second ammo counter " + weapon.id)
	u.check(absf(box.get_center().x - center) <= 1.0 and absf(panel._ammo_label.get_global_rect().get_center().x - center) <= 1.0, "centered " + weapon.id)
	var safe: Rect2 = pad._grip.safe
	u.check(box.end.y < panel._dial.global_position.y and box.position.y > safe.end.y - safe.size.y * 0.24, "bottom edge " + weapon.id)
	u.check(not bar.is_visible_in_tree() or not box.grow(6).intersects(bar.get_global_rect()), "guide clearance " + weapon.id)
	u.check(panel._mag_rounds == gun.rounds() and panel._ammo_box.is_visible_in_tree(), "current count " + weapon.id)
	metrics[weapon.id] = { "box": str(box), "text": panel.ammo_text() }
	if OS.get_cmdline_user_args().has("eyes"):
		await u.screenshot(str(weapon.id))
