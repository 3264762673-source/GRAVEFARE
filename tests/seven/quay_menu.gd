extends SceneTree
## Exercise the live station menu with a fresh profile and a rendered viewport.
## Run with --language=en, --language=zh or --language=zh-hant and a private CHECK_OUT.

const Util = preload("res://tests/doom/check_util.gd")

var u: Util
var menu: Control


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	await u.enter_main(false)
	var game: Node = u.game_root()
	for frame: int in 1200:
		if not game.boot_loading():
			break
		await process_frame
	u.check(not game.boot_loading(), "menu finished loading")
	menu = game.menus.v2_main_menu()
	menu.set_training_recommended(true)
	for screen: Vector2i in [
		Vector2i(1280, 720),
		Vector2i(844, 390),
		Vector2i(640, 360),
		Vector2i(1024, 768),
	]:
		root.size = screen
		await u.frames(18)
		await _layout_check("menu_%d" % screen.x)
	menu.set_training_recommended(false)
	menu.show_checkpoint(true)
	game.touch.safe_insets_override = Vector4(68, 0, 68, 24)
	root.size = Vector2i(844, 390)
	await u.frames(6)
	for row: Button in menu.buttons():
		row.grab_focus()
		await u.frames(10)
		u.check(menu.selected_button() == row, "selection follows " + row.name)
		if row == menu.foundry_button:
			await _layout_check("resume")
		if row == menu.registry_button:
			await _layout_check("locked")
	await _touch(menu.settings_button)
	u.check(game.pause_menu.settings_open(), "touch opens settings")
	if game.pause_menu.settings_open():
		await _touch(game.pause_menu._buttons[&"back"])
		u.check(not game.pause_menu.settings_open(), "touch returns to menu")
		u.check(
				game.menus.v2_menu_visible() and menu.is_ancestor_of(root.gui_get_focus_owner()),
				"menu regains focus"
		)
	u.finish("QUAY_MENU_RESULT")


func _touch(button: Button) -> void:
	for down: bool in [true, false]:
		var tap := InputEventScreenTouch.new()
		tap.index = 0
		tap.pressed = down
		tap.position = button.get_global_rect().get_center()
		root.push_input(tap, true)
		await u.frames(2)
	await u.frames(6)


func _layout_check(tag: String) -> void:
	var bounds: Rect2 = menu.get_global_rect()
	var title: Control = menu.get_node("TitleBlock")
	var nameplate: Label = title.get_node("Title")
	u.check(nameplate.text == root.title.to_upper(), tag + " window and menu agree")
	var fits: bool = nameplate.get_line_count() == 1 and nameplate.size.x <= menu.TITLE_WIDTH
	u.check(fits, tag + " title in column")
	var first: Rect2 = menu.induction_button.get_global_rect()
	var crest: Rect2 = menu.get_node("TitleBlock/Title/Crest").get_global_rect()
	u.check(bounds.encloses(crest), tag + " entire crest shown")
	var hint: Rect2 = menu.recommend_tag.get_global_rect()
	var footer: Control = menu.get_node("Footer")
	u.check(bounds.encloses(title.get_global_rect()), tag + " title in bounds")
	u.check(title.get_global_rect().end.y < first.position.y, tag + " title above list")
	if menu.recommend_tag.visible:
		u.check(first.encloses(hint), tag + " attached tag")
		u.check(
				hint.position.x > first.position.x + menu.induction_button.get_minimum_size().x,
				tag + " tag clear of text"
		)
	var details: Dictionary = { "title": str(title.get_global_rect()), "hint": str(hint) }
	var boxes: Array[Rect2] = []
	for row: Button in menu.buttons():
		var box: Rect2 = row.get_global_rect()
		details[row.name] = str(box)
		if row != menu.settings_button:
			u.check(
					is_equal_approx(box.size.x, first.size.x),
					tag + " uniform station width " + row.name
			)
			var active: StyleBoxTexture = row.get_theme_stylebox(&"normal")
			u.check(
					(active.region_rect.position.y > 750) == row.has_focus(),
					tag + " selected plate " + row.name
			)
		u.check(bounds.encloses(box) and row.is_visible_in_tree(), tag + " visible " + row.name)
		u.check(
				row.get_theme_stylebox(&"normal") is StyleBoxTexture,
				tag + " illustrated " + row.name
		)
		u.check(box.end.y < footer.global_position.y, tag + " footer clear " + row.name)
		for previous: Rect2 in boxes:
			u.check(not box.intersects(previous), tag + " separate hit targets")
		boxes.append(box)
	u.data[tag] = details
	await u.screenshot(tag)
