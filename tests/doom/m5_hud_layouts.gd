extends SceneTree
## D-29: the arsenal chip bar and weapon card must not collide with other HUD pieces in every
## chapter layout (floating C1, status bar C2-C4) on desktop 1280x720 and phone 844x390.

const Util = preload("res://tests/doom/check_util.gd")

var u: Object
var game: Node


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	await u.enter_main(true, &"root")
	game = u.game_root()
	game.get_node("TutorialLayer/Tutorial").call(&"stop")
	var menus: Node = game.get_node("MenuLayer/Menus")
	for chapter in [1, 2, 3, 4]:
		menus.call(&"choose_and_start", &"root", "c%d_m1" % chapter)
		await u.frames(8)
		game.get_node("TutorialLayer/Tutorial").call(&"stop")
		var player: Node3D = game.get("player")
		var weapons: Node = player.get_node("Weapons")
		for id in [&"revolver", &"chainsaw", &"dbs", &"chaingun", &"plasma", &"rail", &"rocket", &"grenade"]:
			weapons.call(&"give_weapon", id)
		await u.frames(10)
		var hud: Control = game.get_node("HudLayer/Hud")
		for size in [Vector2i(1280, 720), Vector2i(844, 390)]:
			root.size = size
			var touch: Control = game.get_node("HudLayer/TouchControls")
			if size.x < 1000:
				touch.set(&"force_visible", true)
				touch.visible = true
				hud.call(&"apply_touch_mode", true, true)
			else:
				touch.set(&"force_visible", false)
				hud.call(&"apply_touch_mode", false, false)
			await u.frames(8)
			_check_layout(hud, chapter, size)
			await u.screenshot("hud_c%d_%dx%d" % [chapter, size.x, size.y])
	u.finish("M5_HUD_LAYOUTS_RESULT")


func _check_layout(hud: Control, chapter: int, size: Vector2i) -> void:
	var bar: Control = hud.get_node("ArsenalBar")
	var rect: Rect2 = bar.get_global_rect()
	var tag: String = "C%d %dx%d" % [chapter, size.x, size.y]
	u.check(bar.visible and int(bar.call(&"chip_count")) >= 10, "%s: bar shows every owned weapon" % tag)
	var canvas := Rect2(Vector2.ZERO, hud.size)
	u.check(canvas.encloses(rect), "%s: bar inside the HUD canvas (%s in %s)" % [tag, str(rect), str(canvas)])
	var others: Array = []
	for path in ["%StatusBar", "%ReadoutBar", "%BarBadge", "%Badge", "%WeaponList", "%BarWeaponList", "%Utility", "%OccultBar", "%KeySlots", "%ObjectiveLabel"]:
		var node := hud.get_node_or_null(path) as Control
		if node != null and node.is_visible_in_tree():
			others.append(node)
	for node in others:
		var other_rect: Rect2 = (node as Control).get_global_rect()
		if other_rect.size.x < 8.0 or other_rect.size.y < 8.0:
			continue
		u.check(not rect.intersects(other_rect), "%s: bar does not overlap %s (%s vs %s)" % [tag, (node as Node).name, str(rect), str(other_rect)])
	if size.x < 1000:
		for c in (game.get_node("HudLayer/TouchControls") as Control).get_children():
			if c is Control and (c as Control).visible and (c as Control).get_global_rect().size.x > 20.0:
				u.check(not rect.intersects((c as Control).get_global_rect()), "%s: bar does not overlap touch %s" % [tag, (c as Node).name])
