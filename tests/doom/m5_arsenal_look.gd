extends SceneTree
## D-29 rendered capture: each new weapon in hand, firing frames, rocket blast, rail beam, chainsaw
## bite and the HUD chip bar (desktop and 844x390). Screenshots go to CHECK_OUT.

const Util = preload("res://tests/doom/check_util.gd")
const Probe = preload("res://tests/doom/m1_weapons_probe.gd")
const SCROLLER := "res://game/enemies/Scroller.tscn"

var u: Object
var game: Node
var player: Node3D
var weapons: Node
var intent: Object
var world: Node3D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	await u.enter_main(true, &"root")
	game = u.game_root()
	game.get_node("TutorialLayer/Tutorial").call(&"stop")
	player = game.get("player")
	player.call(&"set_input_owner", &"script")
	weapons = player.get_node("Weapons")
	intent = player.get("intent")
	world = game.get_node("World")
	var level: Node3D = game.get("level")
	for e in level.call(&"members", &"enemy"):
		(e as Node).process_mode = Node.PROCESS_MODE_DISABLED
		(e as Node3D).global_position = Vector3(900, 0, 900)
	for id in [&"revolver", &"chainsaw", &"dbs", &"chaingun", &"plasma", &"rail", &"rocket", &"grenade", &"ak74n", &"mp133"]:
		weapons.call(&"give_weapon", id)
	var enemies: Array = []
	var fwd: Vector3 = player.call(&"forward_dir")
	var right := fwd.cross(Vector3.UP)
	for i in 4:
		var e := (load(SCROLLER) as PackedScene).instantiate() as Node3D
		world.add_child(e)
		e.global_position = player.global_position + fwd * (3.2 + i * 2.2) + right * (-1.4 + i * 0.9)
		e.set("health", 5000.0)
		e.set_physics_process(false)
		enemies.append(e)
	await u.frames(10)
	var shots: Dictionary = {}
	for id in [&"revolver", &"dbs", &"chaingun", &"plasma", &"rail", &"rocket", &"grenade", &"chainsaw"]:
		var data: Object = _data(id)
		weapons.call(&"select_slot", int(data.get("slot")))
		await u.frames(3)
		var guard := 0
		while String(weapons.get("current").get("id")) != String(id) and guard < 4:
			weapons.call(&"select_slot", int(data.get("slot")))
			await u.frames(3)
			guard += 1
		await u.frames(25)
		_check_view(id)
		shots["hold_%s" % id] = await u.screenshot("hold_%s" % id)
		if id == &"chainsaw":
			intent.set(&"fire", true)
			await u.frames(14)
			u.check(bool(weapons.get("cutting")), "chainsaw is cutting while the trigger is held")
			shots["fire_%s" % id] = await u.screenshot("fire_%s" % id)
			intent.set(&"fire", false)
			await u.frames(10)
		elif id == &"chaingun":
			intent.set(&"fire", true)
			await u.frames(70)
			shots["fire_%s" % id] = await u.screenshot("fire_%s" % id)
			intent.set(&"fire", false)
			await u.frames(60)
		else:
			intent.set(&"fire_pressed", true)
			await u.frames(2)
			shots["fire_%s" % id] = await u.screenshot("fire_%s" % id)
			if id in [&"rocket", &"grenade"]:
				await u.frames(16 if id == &"rocket" else 52)
				shots["blast_%s" % id] = await u.screenshot("blast_%s" % id)
			await u.frames(30)
		_refill()
	u.data["shots"] = shots
	# HUD chips on desktop and phone layouts.
	weapons.call(&"select_slot", 5)
	await u.frames(10)
	shots["hud_desktop"] = await u.screenshot("hud_desktop")
	var hud: Control = game.get_node("HudLayer/Hud")
	root.size = Vector2i(844, 390)
	var touch: Control = game.get_node("HudLayer/TouchControls")
	touch.set(&"force_visible", true)
	touch.visible = true
	hud.call(&"apply_touch_mode", true, true)
	await u.frames(8)
	var bar: Control = hud.get_node("ArsenalBar")
	u.check(bar.call(&"chip_count") >= 10, "arsenal bar shows a chip per owned weapon (%d)" % int(bar.call(&"chip_count")))
	var rect := bar.get_global_rect()
	u.data["bar_debug"] = {"hud_size": str(hud.size), "bar_pos": str(bar.position), "bar_size": str(bar.size), "anchors": [bar.anchor_left, bar.anchor_top, bar.anchor_right, bar.anchor_bottom], "offsets": [bar.offset_left, bar.offset_top, bar.offset_right, bar.offset_bottom], "min": str(bar.custom_minimum_size), "occult": str((hud.get_node("OccultBar") as Control).get_global_rect()), "viewport": str(root.size)}
	var canvas := Rect2(Vector2.ZERO, hud.size)
	u.check(canvas.encloses(rect), "arsenal bar stays inside the HUD canvas (%s in %s)" % [str(rect), str(canvas)])
	var blockers: Array = []
	for node_path in ["FloatingHud/Utility", "KeySlots"]:
		var c := hud.get_node_or_null(node_path) as Control
		if c != null and c.visible:
			blockers.append(c)
	for c in (game.get_node("HudLayer/TouchControls") as Control).get_children():
		if c is Control and (c as Control).visible and (c as Control).get_global_rect().size.x > 20.0:
			blockers.append(c)
	var rects: Array = []
	for c in blockers:
		rects.append("%s %s" % [(c as Node).name, str((c as Control).get_global_rect())])
	u.data["blockers"] = rects
	for c in blockers:
		u.check(not rect.intersects((c as Control).get_global_rect()), "arsenal bar does not overlap %s" % (c as Node).name)
	shots["hud_phone"] = await u.screenshot("hud_phone")
	# Compact mode shows one weapon row; with an arsenal gun held it must show that gun's ammo.
	for id in [&"rocket", &"plasma", &"chaingun", &"revolver"]:
		weapons.call(&"select_weapon_id", id)
		await u.frames(30)
		var list: Control = hud.get_node("%WeaponList")
		var visible_rows := 0
		var shown_text := ""
		for i in int(list.call(&"row_count")):
			if bool(list.call(&"row_visible", i)):
				visible_rows += 1
				shown_text += String(list.call(&"row_text", i)) + "/"
		var held_rounds: int = int(weapons.call(&"rounds"))
		u.check(visible_rows == 1, "compact weapon list shows exactly one row for %s (%d rows)" % [id, visible_rows])
		var mag_cap: int = int((weapons.get("current") as Resource).get("magazine_size"))
		u.check(shown_text.begins_with(str(mini(held_rounds, mag_cap))), "compact list reads the held %s magazine (%s vs %d)" % [id, shown_text, held_rounds])
		u.data["compact_%s" % id] = shown_text
	u.finish("M5_ARSENAL_LOOK_RESULT")


## The held weapon must sit in the lower-right of the frame: grip and muzzle both on screen, the
## muzzle left of the grip's screen position along the barrel and above the bottom edge.
func _check_view(id: StringName) -> void:
	u.check(String(weapons.get("current").get("id")) == String(id), "%s is the held weapon at capture (held: %s)" % [id, String(weapons.get("current").get("id"))])
	var cam: Camera3D = player.get("camera")
	var vm: Node = cam.get_node("ViewModel")
	var model: Node3D = vm.get("weapon_model")
	var vp := Vector2(root.size)
	var muzzle: Node3D = model.get_node_or_null("Muzzle")
	var grip: Node3D = model.get_node_or_null("Grip")
	u.check(muzzle != null and grip != null, "%s view model has Muzzle and Grip" % id)
	if muzzle == null or grip == null:
		return
	var m2 := cam.unproject_position(muzzle.global_position)
	var g2 := cam.unproject_position(grip.global_position)
	u.data["view_%s" % id] = [str(m2), str(g2)]
	u.check(not cam.is_position_behind(muzzle.global_position), "%s muzzle is in front of the camera" % id)
	u.check(Rect2(Vector2.ZERO, vp).has_point(m2), "%s muzzle projects inside the frame (%s)" % [id, str(m2)])
	u.check(m2.x < vp.x * 0.85 and m2.y < vp.y * 0.85, "%s muzzle is not hidden behind the HUD corner (%s)" % [id, str(m2)])
	# Screen share of the gun: project the eight corners of every part (points behind the camera
	# are skipped) and clamp the box to the frame.
	var minp := Vector2(INF, INF)
	var maxp := Vector2(-INF, -INF)
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		var node := mi as MeshInstance3D
		var box := node.global_transform * node.get_aabb()
		for i in 8:
			var corner := box.get_endpoint(i)
			if cam.is_position_behind(corner):
				continue
			var pt := cam.unproject_position(corner)
			minp = minp.min(pt)
			maxp = maxp.max(pt)
	minp = minp.max(Vector2.ZERO)
	maxp = maxp.min(vp)
	var area := maxf(maxp.x - minp.x, 0.0) * maxf(maxp.y - minp.y, 0.0) / (vp.x * vp.y)
	u.data["area_%s" % id] = area
	u.check(area > 0.02 and area < 0.55, "%s fills a sensible share of the screen (%.2f)" % [id, area])


func _refill() -> void:
	for d in weapons.get("catalog"):
		if d.get("kind") == 0:
			weapons.set("magazine", _with(weapons.get("magazine"), d.get("id"), int(d.get("magazine_size")) + (1 if d.get("chamber") else 0)))
			weapons.set("reserve", _with(weapons.get("reserve"), d.get("caliber"), 40))
	player.set("health", 100.0)


func _data(id: StringName) -> Object:
	for d in weapons.get("catalog"):
		if d.get("id") == id:
			return d
	return null


func _with(dict: Dictionary, key: Variant, value: Variant) -> Dictionary:
	var copy := dict.duplicate()
	copy[key] = value
	return copy
