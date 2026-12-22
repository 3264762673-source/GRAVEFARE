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
	_check_arcs()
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
	u.data["readouts"] = metrics
	game.open_main_menu()
	await u.frames(8)
	u.finish("FLIGHT_RESULT")


func _check_arcs() -> void:
	var dial: Control = panel._dial
	var height: float = panel.size.y
	# The touch visor uses a shallower arc and moves the pair of labels
	# inboard together. Measure the sagittal depth against the actual span.
	var touch: bool = panel._field_touch
	var arc := deg_to_rad(10.0 if touch else 40.0)
	var ratio := 0.5 * tan(arc * 0.25)
	var safe_left: float = panel.global_position.x + pad.safe_insets().x
	var outer: float = dial.global_position.x + dial.outline(true, 0.5).x
	var offset := maxf(0.0, safe_left + 26.0 - outer) if touch else 0.0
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
		u.check((center + Vector2.RIGHT * offset).distance_to(row.get_center()) < 3.0, "rail number placement")
		if touch:
			u.check(row.position.x >= safe_left, "all digits clear the safe edge")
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
	u.check(box.end.y <= panel.size.y - pad.safe_insets().w and box.position.y > panel.size.y * 0.76, "bottom edge " + weapon.id)
	u.check(not bar.is_visible_in_tree() or not box.grow(6).intersects(bar.get_global_rect()), "guide clearance " + weapon.id)
	u.check(panel._mag_rounds == gun.rounds() and panel._ammo_box.is_visible_in_tree(), "current count " + weapon.id)
	metrics[weapon.id] = { "box": str(box), "text": panel.ammo_text() }
	if OS.get_cmdline_user_args().has("eyes"):
		await u.screenshot(str(weapon.id))
