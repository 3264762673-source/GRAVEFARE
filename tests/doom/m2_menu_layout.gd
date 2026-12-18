extends SceneTree
## INT-03: the four chapter entries form a regular 2x2 grid and the whole main menu
## (title, both protagonists, all four map buttons) fits the viewport at desktop and
## phone-landscape sizes. Each button keeps its map path and emits the start request.
##   engine-cli check run --project <game> --script <game>/tests/doom/m2_menu_layout.gd --label INT-03 --resolution 1280x720
##   engine-cli check run --project <game> --script <game>/tests/doom/m2_menu_layout.gd --label INT-03 --resolution 844x390
## D-37: the launch menu is the V2 marine mission (one Start mission entry); the classic grid is
## hidden but still built, and each classic button still requests its map (isolated instance).

const Util = preload("res://tests/doom/check_util.gd")

const EXPECTED_MAPS: Array[Array] = [
	["c1_m1", "res://game/levels/C1M1.tscn", "第一章 · 信息茧房"],
	["c2_m1", "res://game/levels/C2M1.tscn", "第二章 · 终端坟场"],
	["c3_m1", "res://game/levels/C3M1.tscn", "第三章 · 童话书堡"],
	["c4_m1", "res://game/levels/C4M1.tscn", "第四章 · 废土朋克"],
]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	await u.enter_main(false)
	var game: Node = u.game_root()
	var menus: Node = game.get_node("MenuLayer/Menus")
	var viewport := root.get_visible_rect()
	var window := DisplayServer.window_get_size()
	u.data["window"] = "%dx%d" % [window.x, window.y]
	u.data["viewport"] = str(viewport.size)
	u.check(bool(menus.call(&"main_menu_visible")), "main menu is open at launch")

	# D-37: the V2 marine mission is the front door; the classic chapter grid and Hero Squad are
	# hidden (code kept). The V2 menu must fit the viewport with a usable Start mission button.
	u.check(bool(menus.call(&"v2_menu_visible")), "the V2 mission menu is the launch menu")
	var classic_panel: Control = menus.call(&"main_panel") as Control
	u.check(classic_panel == null or not classic_panel.is_visible_in_tree(), "the classic chapter menu is hidden")
	var start_button: Button = menus.call(&"start_mission_button") as Button
	u.check(start_button != null and start_button.is_visible_in_tree(), "Start mission button is visible")
	if start_button != null:
		u.check(_inside(start_button.get_global_rect(), viewport), "Start mission button fits viewport")
		u.check(start_button.size.x >= 80.0 and start_button.size.y >= 44.0, "Start mission keeps a touch target")
		u.check(start_button.pressed.get_connections().size() > 0, "Start mission is wired")
		u.data["start_rect"] = str(start_button.get_global_rect())
		var panel_node: Node = start_button
		while panel_node != null and not (panel_node is PanelContainer):
			panel_node = panel_node.get_parent()
		if panel_node is Control:
			u.check(_inside((panel_node as Control).get_global_rect(), viewport), "V2 menu panel fits viewport")
			for node in panel_node.find_children("*", "Label", true, false):
				var label := node as Label
				if label != null and label.is_visible_in_tree() and not label.text.is_empty():
					u.check(_inside(label.get_global_rect(), viewport), "V2 menu text fits viewport: %s" % label.text.left(12))
	u.check(menus.call(&"squad_button") == null or not (menus.call(&"squad_button") as Control).is_visible_in_tree(), "Hero Squad is not offered")
	await u.frames(2)
	# D-38: on a device that has not done the training room the default focus is Recruit training.
	var expected_focus: Button = start_button
	if menus.has_method(&"training_recommended") and bool(menus.call(&"training_recommended")):
		expected_focus = menus.call(&"training_button") as Button
	u.check(root.gui_get_focus_owner() == expected_focus, "default focus is the recommended entry")

	# The classic chapter buttons are still built (hidden) and keep their paths for code entry.
	var buttons: Array[Button] = []
	for entry in EXPECTED_MAPS:
		var id: String = entry[0]
		var button: Button = menus.call(&"map_button", id) as Button
		u.check(button != null, "classic map button still exists: %s" % id)
		if button != null:
			buttons.append(button)
			u.check(String(menus.call(&"map_card_title", id)) == String(entry[2]), "classic card keeps its title: %s" % id)

	# Keep a rendered screenshot for both requested resolutions.
	u.data["shot"] = await u.screenshot("main_menu_%dx%d" % [window.x, window.y])

	# The real menu's start signal belongs to GameRoot; verify each button's path with a fresh
	# isolated instance so this layout check does not load four levels.
	var host := Control.new()
	host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(host)
	var menus_script: Script = load("res://game/hud/menus.gd") as Script
	var isolated: Control = menus_script.new() as Control
	host.add_child(isolated)
	await u.frames(2)
	var started: Array[String] = []
	isolated.connect(
			&"start_requested",
			func(_hero: StringName, path: String) -> void: started.append(path)
	)
	for entry in EXPECTED_MAPS:
		var id: String = entry[0]
		var path: String = entry[1]
		var button: Button = isolated.call(&"map_button", id) as Button
		u.check(button != null, "isolated map button exists: %s" % id)
		if button == null:
			continue
		started.clear()
		button.emit_signal("pressed")
		await process_frame
		u.check(started == [path], "pressing %s requests %s" % [id, path])
		u.check(not bool(isolated.call(&"main_menu_visible")), "pressing %s hides the menus" % id)
		isolated.call(&"open_main_menu")
		await process_frame
	host.queue_free()

	u.finish("M2_MENU_LAYOUT_RESULT")


func _find_label(labels: Array[Label], text: String) -> Label:
	for label in labels:
		if label.text == text:
			return label
	return null


func _inside(rect: Rect2, viewport: Rect2) -> bool:
	return (
			rect.position.x >= viewport.position.x - 0.5
			and rect.position.y >= viewport.position.y - 0.5
			and rect.end.x <= viewport.end.x + 0.5
			and rect.end.y <= viewport.end.y + 0.5
	)
