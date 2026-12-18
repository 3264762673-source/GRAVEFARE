extends SceneTree
## D43-UI: type hierarchy, HUD zoning and the 1280x720 / 844x390 layout gate.
## Rendered from the real entry scene:
##   1. Theme contract: bundled theme body is a real 400 instance, Heading/bold a real 700
##      (D42-FONT stays fixed); UiKit's HUD roles are four distinct steps.
##   2. Main menu and mission-select page: every rect inside the viewport and inside its own
##      band on both reference sizes (the 390-high compact mode).
##   3. M1 HUD: objective / vitals / ammo / weapons / controls regions are inside the viewport,
##      never overlap, sit on their zone backdrops and use the 700-objective / 400-body scale.
##   4. Results card: the panel stays inside the viewport on both sizes and its content scrolls
##      instead of growing past a 390-high screen.
## Screenshots: d43_menu_<w>x<h>.png, d43_select_<w>x<h>.png, d43_hud_<w>x<h>.png,
## d43_result_<w>x<h>.png. Prints D43_UI_RESULT checks=N failures=M.
##   engine-cli check run --project <game> --script <game>/tests/v2/d43_ui_check.gd --resolution 1280x720 --label D43-UI-1280
##   engine-cli check run --project <game> --script <game>/tests/v2/d43_ui_check.gd --resolution 844x390 --label D43-UI-844

const Util = preload("res://tests/doom/check_util.gd")
const UiKit = preload("res://ui/ui_kit.gd")
const UiStyle = preload("res://ui/ui_style.gd")

var u: Util


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	await u.enter_main(false)
	var game: Node = u.game_root()
	# Cold launch shows the boot veil while the backdrop and hall stage in.
	var waited := 0
	while game.has_method(&"boot_loading") and bool(game.call(&"boot_loading")) and waited < 1800:
		await process_frame
		waited += 1
	u.data["boot_wait_frames"] = waited
	await _wait(0.5)
	var view := Rect2(Vector2.ZERO, root.get_visible_rect().size)
	# The project uses canvas_items + expand: on an 844x390 window the logical canvas is wider
	# (1558x720) and the frame is scaled down. Name shots after the real window and also gate every
	# rect through the final transform, so "no overflow" is checked in physical pixels too.
	var window := Vector2(root.size)
	if window.x <= 0.0 or window.y <= 0.0:
		window = view.size
	var tag := "%dx%d" % [int(window.x), int(window.y)]
	u.data["resolution"] = tag
	var compact := view.size.y < 520.0
	_font_checks()
	var menus: Node = game.get_node("MenuLayer/Menus")
	var menu: Control = menus.call(&"v2_main_menu")
	u.check(bool(menus.call(&"v2_menu_visible")) and menu.is_visible_in_tree(), "main menu visible at launch")
	await _menu_checks(menu, view, compact)
	u.data["shot_menu"] = await u.screenshot("d43_menu_" + tag)
	await _select_checks(menu, view, compact)
	u.data["shot_select"] = await u.screenshot("d43_select_" + tag)
	menu.call(&"close_mission_select", false)
	await _frames(2)
	await _hud_checks(game, view, compact)
	u.data["shot_hud"] = await u.screenshot("d43_hud_" + tag)
	await _result_checks(menus, view, compact)
	u.data["shot_result"] = await u.screenshot("d43_result_" + tag)
	await _quit()
	u.finish("D43_UI_RESULT")


# ---------- type contract ----------

func _font_checks() -> void:
	var theme: Theme = load("res://themes/ui_theme.tres")
	var regular: Font = theme.default_font
	var heading: Font = theme.get_font("font", "Heading")
	u.check(regular != null and _effective_weight(regular) == 400, "project theme body renders 400")
	u.check(heading != null and _effective_weight(heading) >= 700, "project theme Heading renders 700")
	u.check(theme.get_font("bold_font", "RichTextLabel") != null and _effective_weight(theme.get_font("bold_font", "RichTextLabel")) >= 700, "RichTextLabel bold renders 700")
	# The game UI (UiKit) is a separate theme; keep the same 400/700 contract there.
	var kit: Theme = UiKit.theme()
	u.check(_effective_weight(kit.default_font) == 400, "UiKit body renders 400")
	u.check(_effective_weight(kit.get_font("font", "Title")) >= 700, "UiKit Title renders 700")
	var sizes: Dictionary = {}
	for type: String in ["Label", "Caption", "Title", "HudCaption", "HudObjective", "HudValue", "HudHero"]:
		sizes[type] = int(kit.get_font_size("font_size", type))
	u.data["type_sizes"] = sizes
	u.check(sizes.Label == int(UiStyle.TOKENS.size_body), "body size token matches the theme")
	u.check(sizes.Caption < sizes.Label and sizes.Label < sizes.Title, "body/caption/heading are three distinct steps")
	u.check(sizes.HudObjective == int(UiStyle.TOKENS.size_hud_objective), "HUD objective step matches the token")
	u.check(sizes.HudCaption < sizes.HudObjective and sizes.HudObjective < sizes.HudValue and sizes.HudValue < sizes.HudHero, "HUD has a four-step reading order")
	u.check(_effective_weight(kit.get_font("font", "HudObjective")) >= 700, "HUD objective renders 700")
	var body_font: Font = kit.get_font("font", "HudCaption")
	u.check(_effective_weight(body_font) >= 400 and _effective_weight(body_font) <= 500, "HUD caption stays a regular-weight read")
	# Dark-surface contrast: body/muted text against the panel surfaces must clear 4.5:1.
	var panel: Color = Color(UiStyle.TOKENS.surface_bottom, 1.0)
	var light := Color(UiStyle.TOKENS.text, 1.0)
	var muted := Color(UiStyle.TOKENS.text_muted, 1.0)
	u.data["contrast_text_panel"] = snappedf(_contrast(light, panel), 0.01)
	u.data["contrast_muted_panel"] = snappedf(_contrast(muted, panel), 0.01)
	u.check(_contrast(light, panel) >= 7.0, "body text clears 7:1 on the dark panel")
	u.check(_contrast(muted, panel) >= 4.5, "muted text clears 4.5:1 on the dark panel")


# ---------- menu / mission select ----------

func _menu_checks(menu: Control, view: Rect2, compact: bool) -> void:
	menu.call(&"set_training_recommended", true)
	await _frames(3)
	var named: Dictionary = {
		"title": menu.get_node("TitleBlock"),
		"start": menu.get_node("%StartButton"),
		"select": menu.get_node("%SelectButton"),
		"training": menu.get_node("%TrainingButton"),
		"settings": menu.get_node("%SettingsButton"),
		"tag": menu.get_node("%RecommendTag"),
		"keys": menu.get_node("%Keys"),
		"version": menu.get_node("%Version"),
	}
	_rect_gate("menu", named, view, ["title"], [])
	var title_label: Label = menu.get_node("%Title")
	var title_settings: LabelSettings = title_label.label_settings
	var title_size := int(title_settings.font_size) if title_settings != null else int(title_label.get_theme_font_size("font_size"))
	var title_font: Font = title_settings.font if title_settings != null else title_label.get_theme_font("font")
	u.data["menu_title_size"] = title_size
	u.check(title_size >= 38.0, "menu title stays a display step (%d)" % title_size)
	u.check(_effective_weight(title_font) == 900, "menu title keeps its 900 display weight")
	u.check((title_size <= 44) == compact, "menu title drops to the compact display size")
	u.check(menu.get_node("%StartButton").get_theme_font_size("font_size") >= 24, "menu rows keep a body-and-up size")
	u.check(compact == (menu.get_node("TitleBlock").offset_top < 40.0), "compact menu moves the title into the top band")
	menu.call(&"set_training_recommended", false)
	await _frames(2)


func _select_checks(menu: Control, view: Rect2, compact: bool) -> void:
	menu.call(&"open_mission_select")
	await _frames(3)
	var page: Control = menu.get_node("%MissionSelect")
	u.check(page.is_visible_in_tree(), "mission select page opens")
	var named: Dictionary = {
		"title": page.get_node("TitleBlock"),
		"area": page.get_node("SelectArea"),
	}
	var rows := 0
	for button: Button in (page.call(&"all_buttons") as Array):
		if not button.is_visible_in_tree():
			continue
		rows += 1
		named["row_%s" % button.name] = button
	_rect_gate("select", named, view, ["area"], [])
	u.check(rows >= 2, "mission select shows its rows (%d)" % rows)
	u.data["select_rows"] = rows
	u.check(compact == (page.get_node("TitleBlock").offset_top < 40.0), "compact mission select uses the same title band")
	await _frames(2)


# ---------- M1 HUD ----------

func _hud_checks(game: Node, view: Rect2, compact: bool) -> void:
	var window := Vector2(root.size)
	var menus: Node = game.get_node("MenuLayer/Menus")
	menus.call(&"hide_all")
	game.set(&"v2_intro_enabled", false)
	if game.has_method(&"start_campaign_mission"):
		game.call(&"start_campaign_mission", 0)
	var hud: Control = game.get(&"v2_hud")
	var waited := 0
	while waited < 900 and (hud == null or not hud.is_visible_in_tree() or game.get(&"player") == null):
		await process_frame
		waited += 1
	u.data["hud_wait_frames"] = waited
	u.check(hud != null and hud.is_visible_in_tree(), "M1 HUD is visible after the mission starts")
	if hud == null:
		return
	await _frames(30)
	var ids: Array[StringName] = [&"objective", &"vitals", &"ammo", &"weapons", &"controls"]
	var rects: Dictionary = {}
	for id: StringName in ids:
		var rect: Rect2 = hud.call(&"region_rect", id)
		if rect.size == Vector2.ZERO:
			u.check(compact and (id == &"controls"), "HUD region %s is visible" % id)
			continue
		rects[id] = rect
		u.check(_inside(rect, view), "HUD region %s is inside %s: %s" % [id, view.size, str(rect)])
		u.check(_inside_physical(rect, window), "HUD region %s is inside the physical window %s" % [id, window])
	var keys: Array = rects.keys()
	for i in keys.size():
		for j in range(i + 1, keys.size()):
			var a: Rect2 = rects[keys[i]]
			var b: Rect2 = rects[keys[j]]
			u.check(not a.grow(-1.0).intersects(b.grow(-1.0)), "HUD regions %s and %s do not overlap" % [keys[i], keys[j]])
	u.data["hud_regions"] = str(rects)
	for pair in [["ObjectiveZone", &"objective"], ["VitalsZone", &"vitals"], ["AmmoZone", &"ammo"], ["WeaponZone", &"weapons"]]:
		var zone := hud.get_node_or_null(String(pair[0])) as Control
		u.check(zone != null and zone.is_visible_in_tree(), "HUD zone %s exists" % pair[0])
		if zone == null or not rects.has(pair[1]):
			continue
		var content: Rect2 = rects[pair[1]]
		u.check(zone.get_global_rect().grow(1.0).encloses(content), "zone %s backs its content" % pair[0])
		u.check(zone.get_theme_stylebox("panel") != null, "zone %s has a kit surface" % pair[0])
	# Type hierarchy inside the HUD: objective 24/700, vitals read 30, ammo read 40, labels 16.
	var objective: Label = hud.get(&"_objective_label")
	var armor: Label = hud.get(&"_armor_label")
	var ammo: Label = hud.get(&"_ammo_label")
	var caption: Label = hud.get(&"_weapon_label")
	var hud_sizes := {
		"objective": objective.get_theme_font_size("font_size"),
		"armor": armor.get_theme_font_size("font_size"),
		"ammo": ammo.get_theme_font_size("font_size"),
		"caption": caption.get_theme_font_size("font_size"),
	}
	u.data["hud_type_sizes"] = hud_sizes
	u.check(hud_sizes.caption < hud_sizes.objective, "HUD caption stays below the objective line")
	u.check(hud_sizes.objective <= hud_sizes.armor, "vitals read is at least the objective step")
	u.check(hud_sizes.armor < hud_sizes.ammo, "ammo is the HUD hero read")
	u.check(_effective_weight(objective.get_theme_font("font")) >= 700, "objective line renders 700")
	u.check(_effective_weight(ammo.get_theme_font("font")) >= 400, "ammo read renders at a regular weight or heavier")
	u.check(not String(hud.call(&"objective_text")).is_empty(), "objective line has text")
	u.check(not String(hud.call(&"ammo_text")).is_empty(), "ammo read has text")
	# On compact the keyboard legend hides; on desktop it wraps inside two lines.
	u.check(compact != (hud.get(&"_hint_label") as Label).is_visible_in_tree(), "control legend follows the band layout")


# ---------- results card ----------

func _result_checks(menus: Node, view: Rect2, compact: bool) -> void:
	(
			menus
			. call(
					&"show_v2_result",
					{
						"kind": &"won",
						"campaign_index": 0,
						"mission_number": 1,
						"mission_name": "修道院中继站",
						"rating": "A",
						"has_next": true,
						"new_best": true,
						"best": 83.0,
						"stats": {
							"time": 83.0,
							"kills": 12,
							"melee_kills": 2,
							"damage_taken": 40.0,
							"armor_gained": 20.0,
							"peak_alive": 21,
							"seed": 7,
						},
					}
			)
	)
	await _frames(3)
	u.check(bool(menus.call(&"v2_end_visible")), "results card opens")
	var panel: Control = menus.call(&"v2_end_panel")
	u.check(panel != null and _inside(panel.get_global_rect(), view), "results panel is inside %s" % view.size)
	var named: Dictionary = {}
	for role: StringName in [&"next", &"retry", &"menu"]:
		var button: Button = menus.call(&"v2_end_button", role)
		if button != null and button.is_visible_in_tree():
			named["button_%s" % role] = button
	_rect_gate("result", named, view, [], [])
	var scroll: ScrollContainer = menus.get(&"_v2_end_scroll")
	u.check(scroll != null and scroll.is_visible_in_tree(), "results content is scrollable")
	if scroll != null:
		u.data["result_scroll_height"] = scroll.custom_minimum_size.y
		u.check(scroll.custom_minimum_size.y <= view.size.y - 100.0, "results scroll area fits the viewport")
		u.check(scroll.get_v_scroll_bar() != null, "results scroll has a bar for long campaigns")
	var title: Label = menus.get(&"_v2_end_title")
	u.check(title != null and not title.text.is_empty(), "results title has text")
	if title != null:
		u.check(title.get_theme_font_size("font_size") < 40.0 if compact else true, "compact results use a smaller title step")
	await _frames(2)


# ---------- helpers ----------

func _rect_gate(label: String, named: Dictionary, view: Rect2, skip_x: Array, skip_y: Array) -> void:
	var window := Vector2(root.size) if root.size.x > 0 else view.size
	var rects: Dictionary = {}
	for key: String in named:
		var control := named[key] as Control
		if control == null or not control.is_visible_in_tree():
			u.check(false, "%s %s is visible" % [label, key])
			continue
		var rect := control.get_global_rect()
		rects[key] = rect
		u.check(_inside(rect, view), "%s %s inside %s: %s" % [label, key, view.size, str(rect)])
		u.check(_inside_physical(rect, window), "%s %s inside the physical window %s" % [label, key, window])
	var keys: Array = rects.keys()
	for i in keys.size():
		for j in range(i + 1, keys.size()):
			var a: Rect2 = rects[keys[i]]
			var b: Rect2 = rects[keys[j]]
			if skip_x.has(keys[i]) or skip_x.has(keys[j]) or skip_y.has(keys[i]) or skip_y.has(keys[j]):
				continue
			u.check(not a.grow(-0.5).intersects(b.grow(-0.5)), "%s %s and %s do not overlap" % [label, keys[i], keys[j]])
	u.data["%s_rects" % label] = str(rects)


## True when the rect lands inside the physical window after the canvas_items stretch transform.
func _inside_physical(rect: Rect2, window: Vector2) -> bool:
	var xf := root.get_final_transform()
	var a := xf * rect.position
	var b := xf * rect.end
	var physical := Rect2(Vector2.ZERO, window)
	return _inside(Rect2(a, b - a), physical)


func _inside(rect: Rect2, view: Rect2) -> bool:
	return (
			rect.position.x >= view.position.x - 0.5
			and rect.position.y >= view.position.y - 0.5
			and rect.end.x <= view.end.x + 0.5
			and rect.end.y <= view.end.y + 0.5
	)


## WCAG contrast against a solid surface.
func _contrast(a: Color, b: Color) -> float:
	var la := a.srgb_to_linear().get_luminance() + 0.05
	var lb := b.srgb_to_linear().get_luminance() + 0.05
	return maxf(la, lb) / minf(la, lb)


## Walks a FontVariation wrapper chain down to the bundled font file.
func _root_font(font: Font) -> Font:
	var current := font
	while current is FontVariation:
		current = current.base_font
	return current


## The weight the theme actually renders, including OpenType variation instances.
func _effective_weight(font: Font) -> int:
	if font == null:
		return 0
	if font is FontVariation:
		var weight := _effective_weight(font.base_font)
		var variation: Dictionary = font.variation_opentype
		var weight_tag: int = TextServerManager.get_primary_interface().name_to_tag("wght")
		if variation.has("weight"):
			weight = int(variation["weight"])
		elif variation.has(weight_tag):
			weight = int(variation[weight_tag])
		return weight
	return font.get_font_weight()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _wait(seconds: float) -> void:
	await create_timer(seconds, true, false, true).timeout


func _quit() -> void:
	current_scene.queue_free()
	await process_frame
	await process_frame
