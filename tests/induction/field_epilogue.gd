extends SceneTree
## Drive the local mission's ordinary completion signal with a known score.
## Check the actual result controls, including menu handoff and a second run.

const Util := preload("res://tests/doom/check_util.gd")
const SCORE: Dictionary = {
	"mission_id": &"field_belfry", "time": 67.9, "kills": 44, "melee_kills": 10,
	"damage_taken": 111.7, "armor_gained": 42.1, "peak_alive": 5, "seed": 54,
}
const INSETS := Vector4(68.0, 0.0, 68.0, 24.0)
const VIEWPORTS: Array[Vector2i] = [
	Vector2i(1280, 720), Vector2i(844, 390), Vector2i(390, 844),
	Vector2i(1024, 768), Vector2i(568, 320), Vector2i(640, 360),
]

var u: RefCounted
var game: Node
var menus: Control
var locale: String


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	locale = GameText.language()
	var catalog: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://localization/messages.json"))
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/dusk/epilogue").path_join(locale)
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	await u.enter_main(false)
	game = u.game_root()
	menus = game.menus
	if DisplayServer.get_name() == "headless":
		game.open_main_menu()
	else:
		for i in 900:
			if not game.boot_loading():
				break
			await process_frame
	game.touch.force_visible = true
	game.touch.safe_insets_override = INSETS
	await u.frames(25)
	_tap(menus.v2_main_menu().induction_button)
	for i in 180:
		if game.level_path == game.induction_path:
			break
		await process_frame
	u.check(game.level_path == game.induction_path, "entry by menu touch")
	if game.level_path != game.induction_path:
		u.finish("FIELD_EPILOGUE_RESULT")
		return
	await _complete(SCORE)
	var report: Control = menus.v2_end_panel()
	u.check(report.name == &"FieldEpilogue", "field win has its own epilogue")
	if report.name != &"FieldEpilogue":
		u.finish("FIELD_EPILOGUE_RESULT")
		return
	u.check(report.get_node("%Title").text == catalog.messages["through.win.1"].translations[locale], "translated outcome")
	u.check(report.get_node("%LastCall").text.contains(catalog.messages["train.line.correction"].translations[locale]), "Ellie counts Seven before he boards")
	u.check(report.get_node("%Progress").text == "1 / 5", "five stops on the line")
	var report_text: String = menus.v2_end_text()
	u.check(not report_text.contains("54") and not report_text.contains("Seed"), "no run seed on field report")
	var values: Array[String] = ["1:07", "44", "10", "112", "42", "5"]
	var index: int = 0
	for stat: Control in report.get_node("%Stats").get_children():
		u.check(stat.get_node("Value").text == values[index], "score " + str(stat.name))
		index += 1
	u.check(index == values.size(), "six statistics")
	u.check(not report.get_node("%Extras").visible, "no empty extras line")
	u.check(menus.v2_end_data().stats == SCORE, "raw payload preserved")
	var stamp: ShaderMaterial = report.get_node("%Ticket").material as ShaderMaterial
	u.check(stamp.get_shader_parameter(&"seven_aboard") == false, "Belfry counts the 47 aboard")
	u.check(is_zero_approx(float(stamp.get_shader_parameter(&"impression"))), "first fare intact")
	var retry: Button = menus.v2_end_button(&"retry")
	u.check(menus.v2_end_button(&"next").has_focus(), "keyboard advances to the foundry")
	for viewport: Vector2i in VIEWPORTS:
		await _layout(report, viewport)
	var first_level: int = game.level.get_instance_id()
	_tap(retry)
	# Wait for the newly mounted chapter before asking for Orders.
	for frame in 600:
		await process_frame
		if is_instance_valid(game.level) and game.level.get_instance_id() != first_level and game.v2_intro_playing() and not game.has_node("FieldCover"):
			break
	u.check(not menus.v2_end_visible() and game.level.get_instance_id() != first_level, "retry starts a fresh scene")
	u.check(game.level_path == game.induction_path and game.v2_intro_playing(), "retry returns to orders")
	var extra_score: Dictionary = SCORE.duplicate()
	extra_score.merge({"secrets_total": 3, "secrets_found": 2, "finishers": 7})
	await _complete(extra_score)
	u.check(report == menus.v2_end_panel(), "one reused presentation")
	var extras: Label = report.get_node("%Extras")
	u.check(extras.visible and extras.text.contains("2/3") and extras.text.contains("7"), "optional stats")
	await _layout(report, Vector2i(844, 390), "extras")
	var menu: Button = menus.v2_end_button(&"menu")
	menu.grab_focus()
	GameText.language_changed.emit()
	await u.frames(2)
	u.check(menu.has_focus() and menus.v2_end_data().stats == extra_score, "refresh preserves focus and stats")
	_tap(menu)
	await u.frames(6)
	u.check(menus.main_menu_visible() and not menus.v2_end_visible(), "menu handoff")
	menus.show_v2_end(false, SCORE, &"xeno")
	await u.frames(3)
	var old_panel: Control = menus.v2_end_panel()
	u.check(old_panel != report and old_panel.is_visible_in_tree(), "death keeps original panel")
	u.check(old_panel.get_theme_stylebox(&"panel") is StyleBoxTexture, "station frame on defeat")
	u.check(not menus.v2_end_text().contains("54"), "no seed on the rescue card")
	u.check(menus.v2_end_data().stats == SCORE, "defeat keeps source score")
	menus.show_v2_result({"kind": &"won", "campaign_index": 0, "has_next": true, "stats": SCORE})
	await u.frames(3)
	var next: Button = menus.v2_end_button(&"next")
	u.check(menus.v2_end_panel() == old_panel and next.is_visible_in_tree(), "campaign keeps Next")
	u.check(not (old_panel.get_theme_stylebox(&"panel") is StyleBoxTexture), "classic frame restored")
	u.check(menus.v2_end_text().contains("54"), "classic keeps the run seed")
	var finished: Dictionary = SCORE.duplicate()
	var stops: Array[StringName] = [&"field_foundry", &"field_railyard", &"field_reliquary"]
	for stop_index: int in stops.size():
		finished["mission_id"] = stops[stop_index]
		menus.show_v2_end(true, finished, &"")
		for frame: int in 120:
			if report.get_node("Passenger").modulate.a >= 0.99:
				break
			await process_frame
		u.check(report.get_node("Passenger").modulate.a >= 0.99, "arrival fully lit")
		var chapter: int = stop_index + 2
		var last: Label = report.get_node("%LastCall")
		u.check(last.visible and last.text.count("\n") == (1 if chapter == 3 else 0), "one complete radio exchange %d" % chapter)
		u.check(report.get_node("%Progress").text == "%d / 5" % chapter, "current stop")
		u.check(menus.v2_end_button(&"next").is_visible_in_tree(), "forward action before the terminus")
		u.check(stamp.get_shader_parameter(&"seven_aboard") == false, "unpunched intermediate ticket")
		await _layout(report, Vector2i(640, 360), "_station_%d" % chapter)
		await _layout(report, Vector2i(390, 844), "_station_%d" % chapter)
	finished["mission_id"] = &"field_dawn"
	menus.show_v2_end(true, finished, &"")
	u.check(report.get_node("%Progress").text == "5 / 5", "last stop")
	u.check(not report.get_node("%LastCall").visible and report.get_node("%LastCall").text.is_empty(), "last seat stands alone")
	u.check(not menus.v2_end_button(&"next").visible, "no sixth stop")
	u.check(stamp.get_shader_parameter(&"seven_aboard") == true, "First Light counts Seven before the punch")
	u.check(is_zero_approx(float(stamp.get_shader_parameter(&"impression"))), "fresh final ticket")
	var winding: Tween = report.get("_wind")
	for frame: int in 120:
		if not winding.is_running():
			break
		await process_frame
	u.check(is_equal_approx(float(stamp.get_shader_parameter(&"impression")), 1.0), "final ticket punched")
	GameText.language_changed.emit()
	await u.frames(2)
	u.check(report.get("_wind") == winding and is_equal_approx(float(stamp.get_shader_parameter(&"impression")), 1.0), "refresh keeps the punched ticket")
	for viewport: Vector2i in VIEWPORTS:
		await _layout(report, viewport, "punched")
	menus.show_v2_end(true, SCORE, &"")
	await u.frames(3)
	u.check(is_zero_approx(float(stamp.get_shader_parameter(&"impression"))), "replay resets ticket")
	u.check(stamp.get_shader_parameter(&"seven_aboard") == false, "Belfry replay restores 47")
	u.check(menus.v2_end_panel() == report and not extras.visible, "return to a plain field score")
	u.check(not next.visible and not menus.v2_end_button(&"checkpoint").visible, "no stale actions")
	menus.show_v2_end(true, {"mission_id": &"belfry"}, &"")
	await u.frames(3)
	u.check(menus.v2_end_panel() == old_panel and menus.v2_end_button(&"retry") != retry, "other standalone missions")
	game.open_main_menu()
	await u.frames(3)
	u.finish("FIELD_EPILOGUE_RESULT")


func _complete(stats: Dictionary) -> void:
	# Preparation stages consume rendered frames. Physics ticks can elapse
	# faster than these stages during a cold opening or a low-rate replay.
	var orders: Node = game.level.get_node("Orders")
	for frame: int in 360:
		if orders.active and not orders.preparing and orders.elapsed >= 0.25:
			break
		await process_frame
	u.check(orders.active and not orders.preparing, "opening accepts skip")
	orders.skip()
	await u.frames(5)
	u.check(not paused and game.player.alive, "entered gameplay")
	var mission: Node = game.level.get_node("Mission")
	u.check(mission.stats.mission_id == stats.mission_id, "field mission identity")
	mission.completed.emit(stats)
	await u.frames(8)
	u.check(paused and menus.v2_end_visible() and not game.touch.visible, "victory suspends play")


func _layout(report: Control, viewport: Vector2i, suffix: String = "") -> void:
	root.size = viewport
	await u.frames(4)
	var area: Rect2 = report.get_global_rect()
	var safe: Rect2 = area.grow_individual(-INSETS.x, -INSETS.y, -INSETS.z, -INSETS.w)
	var sheet: Control = report.get_node("Safe/Report")
	var heading: Label = report.get_node("%Title")
	var seal: Control = report.get_node("Seal")
	var retry: Button = menus.v2_end_button(&"retry")
	var menu: Button = menus.v2_end_button(&"menu")
	var tag: String = "%dx%d%s" % [viewport.x, viewport.y, suffix]
	u.check(safe.encloses(sheet.get_global_rect()), tag + " sheet inside safe area")
	u.check(heading.get_combined_minimum_size().x <= sheet.size.x, tag + " full title")
	var call_label: Label = report.get_node("%LastCall")
	if call_label.visible:
		u.check(sheet.get_global_rect().grow(1.0).encloses(call_label.get_global_rect()), tag + " reply fits")
		u.check(call_label.get_visible_line_count() == call_label.get_line_count(), tag + " all replies readable")
	var ticket: ColorRect = report.get_node("%Ticket")
	var gap: float = (ticket.get_global_rect().position.x - heading.get_global_rect().end.x) / sheet.get_global_transform().get_scale().x
	u.check(ticket.is_visible_in_tree() and gap >= 11.9, tag + " ticket clears title")
	u.check(heading.get_line_count() <= 2 and heading.get_line_count() == heading.get_visible_line_count(), tag + " full outcome")
	u.check(sheet.get_global_rect().encloses(ticket.get_global_rect()), tag + " stamp within report")
	u.check(ticket.mouse_filter == Control.MOUSE_FILTER_IGNORE, tag + " ticket cannot capture a tap")
	var pixels: float = root.size.y / area.size.y
	var target: float = minf(retry.get_global_rect().size.y, menu.get_global_rect().size.y) * pixels
	u.check(target >= 44.0, tag + " large targets")
	for action: Button in [menus.v2_end_button(&"next"), retry, menu]:
		if action.is_visible_in_tree():
			u.check(action.get_theme_stylebox(&"normal") is StyleBoxTexture, tag + " illustrated action")
			u.check(action.get_minimum_size().x <= action.size.x, tag + " action fits")
	u.check(retry.get_global_rect().end.x + 16 <= menu.get_global_rect().position.x, tag + " separate buttons")
	var radius: float = minf(seal.size.x * 0.142, seal.size.y * seal.radius_ratio)
	var left: float = seal.global_position.x + seal.size.x * seal.title_x - 1.5 * radius
	var bottom: float = seal.global_position.y + seal.size.y * 0.477 + 1.5 * radius
	var clear: bool = left > sheet.get_global_rect().end.x or bottom < sheet.get_global_rect().position.y
	u.check(seal.is_visible_in_tree() and clear, tag + " unobstructed seal")
	var captions_fit: bool = true
	for cell: Control in report.get_node("%Stats").get_children():
		captions_fit = captions_fit and cell.get_combined_minimum_size().x <= cell.size.x
	u.check(captions_fit, tag + " scores fit")
	u.data[tag] = {"area": str(area), "report": str(sheet.get_global_rect()), "target_px": target}
	if DisplayServer.get_name() != "headless" and viewport in [Vector2i(844, 390), Vector2i(640, 360)]:
		await u.screenshot(tag)


func _tap(button: Button) -> void:
	for down: bool in [true, false]:
		var click := InputEventScreenTouch.new()
		click.index = 0
		click.pressed = down
		click.position = button.get_global_rect().get_center()
		root.push_input(click, true)
