extends Control
## Main menu (choose protagonist -> choose map -> start) and death results (killer, its rule, what
## to do next -> restart). Built with UiKit menus so keyboard and gamepad focus work. The game root
## connects to the signals; this script never touches gameplay state.

signal start_requested(protagonist: StringName, level_path: String)
signal restart_requested()
signal menu_requested()
signal next_requested()
signal tutorial_requested(protagonist: StringName)
signal ending_requested()
## V2 marine mission start (main menu "Start mission", V2 end-screen "Play again").
signal mission_requested()
signal field_selected(chapter: int)
signal station_activated()
signal induction_requested()
signal foundry_requested()
signal through_requested(chapter: int)

const PressSkin = preload("res://game/greyline/dials/press_skin.gd")
const StationPanel = preload("res://game/greyline/dials/StationPanel.tres")
const ScoreCell = preload("res://game/induction/epilogue/Stat.tscn")
const GreyLine = preload("res://game/greyline/through/grey_line.gd")
## D-38: main menu "Recruit training" (the short training room before the mission).
signal training_requested()
## D-38: main menu "Settings" (the game root opens the pause menu's settings page).
signal settings_requested()
## D-40: mission select page confirmed campaign mission `index` (0-based).
signal campaign_mission_requested(index: int)
## D-40: death / failure screen "从检查点继续".
signal checkpoint_requested()

const UiKit = preload("res://ui/ui_kit.gd")
const ChapterCardScene := preload("res://game/hud/ChapterCard.tscn")
const ResultsBreakdownScene := preload("res://game/hud/ResultsBreakdown.tscn")
const EndingLedgerScene := preload("res://game/hud/EndingLedger.tscn")
## Hero-squad entry (D-34); swaps the classic root for SquadRoot. Classic flow below is unchanged.
## D40-PACK: Hero Squad is excluded from the V2 builds (design_v2.md §19). Its entry script is
## loaded on demand (no preload: the menu must not pull the squad mode into the dependency graph).
const SQUAD_ENTRY_PATH := "res://game/squad/squad_entry.gd"
## D-38 V2 main menu (title, vertical list, footer) and its 3D hall backdrop (camera + idle marine).
const V2MainMenuScene := preload("res://game/v2/menu/V2MainMenu.tscn")
const StationBackdrop := preload("res://game/v2/menu/StationBackdrop.tscn")

## Fade to black after a V2 menu choice before the game signal fires (design_v2 §13.2).
@export var v2_fade_time: float = 0.4

## Maps offered in the menu. `theme`, `brief` and `par` are the player-facing mission briefing;
## `par` must match the level's own par_time (m4_ui24_content.gd asserts it) and is never read
## back into gameplay.
@export var maps: Array[Dictionary] = [
	{
		"id": "c1_m1",
		"title": "I · Filter Bubble",
		"path": "res://game/levels/C1M1.tscn",
		"enabled": true,
		"theme": "Neon Darknet",
		"brief": "Clear the feed corridor and reach the lift.",
		"par": 240.0,
	},
	{
		"id": "c2_m1",
		"title": "II · Terminal Graveyard",
		"path": "res://game/levels/C2M1.tscn",
		"enabled": true,
		"theme": "CRT terminals",
		"brief": "Unplug the mainframe and leave by the lower floor.",
		"par": 300.0,
	},
	{
		"id": "c3_m1",
		"title": "III · The Storybook Keep",
		"path": "res://game/levels/C3M1.tscn",
		"enabled": true,
		"theme": "Illustrated citadel",
		"brief": "Follow the stained glass to the end of the story.",
		"par": 360.0,
	},
	{
		"id": "c4_m1",
		"title": "IV · Wasteland",
		"path": "res://game/levels/C4M1.tscn",
		"enabled": true,
		"theme": "Rust and salvage",
		"brief": "Cross the freight containers to the signal tower.",
		"par": 360.0,
	},
]

var _main: Dictionary = {}
var _death: Dictionary = {}
var _results: Dictionary = {}
var _results_lines: Dictionary = {}
var _results_rating: Label
var _results_next: Button
var _results_final: bool = false
var _breakdown: Control
var _chosen: StringName = &"root"
var _protagonist_buttons: Dictionary = {}
var _protagonist_marks: Dictionary = {}
var _map_buttons: Dictionary = {}
var _map_cards: Dictionary = {}
var _map_start_hint: Label
var _tutorial_button: Button
var _squad_button: Button
var _death_title: Label
var _death_killer: Label
var _death_rule: Label
var _death_advice: Label
var _death_stats: Label
var _ending: Dictionary = {}
var _ending_title: Label
var _ending_subtitle: Label
var _ending_chapters: Label
var _ending_stats: Label
var _ending_note: Label
var _ending_ledger: Control
var _ending_menu: Button
var _ending_retry: Button
var _v2_menu: Dictionary = {}
var _v2_start: Button
var _v2_menu_node: Control
var _backdrop: Node3D
## The initial Android station has its own anchor, without an active mission.
var station_anchor: Node3D
var field_loading := false
var _v2_choosing: bool = false
var _v2_end: Dictionary = {}
var _v2_end_title: Label
var _v2_end_body: Label
var _v2_end_retry: Button
var _v2_end_rating: Label
var _v2_end_table: GridContainer
var _v2_end_next: Button
var _v2_end_checkpoint: Button
var _v2_end_menu: Button
var _field_end: Control
var _field_loss: bool
## Last payload of show_v2_result (checks and language refresh).
var _v2_end_data: Dictionary = {}
## D43-UI: results card content scrolls on 844x390 instead of growing past the viewport.
var _v2_end_scroll: ScrollContainer


func _notification(what: int) -> void:
	# Free the backdrop with the menus (attached: hand the camera back first).
	if what == NOTIFICATION_PREDELETE and is_instance_valid(_backdrop):
		if _backdrop.is_inside_tree():
			_backdrop.call(&"deactivate")
			_backdrop.queue_free()
		elif _backdrop.get_parent() == null:
			_backdrop.free()


func _ready() -> void:
	var t_build := Time.get_ticks_usec()
	theme = UiKit.theme()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_main()
	_build_death()
	_build_results()
	_build_ending()
	_build_v2_menu()
	_build_v2_end()
	_root_mark(&"menus_build", t_build)


func is_open() -> bool:
	return (
			(_main.root as Control).visible
			or (_death.root as Control).visible
			or (_results.root as Control).visible
			or (_ending.root as Control).visible
			or (_v2_menu.root as Control).visible
			or (_v2_end.root as Control).visible
	)


func main_menu_visible() -> bool:
	return (_main.root as Control).visible or (_v2_menu.root as Control).visible


func death_visible() -> bool:
	return (_death.root as Control).visible


func results_visible() -> bool:
	return (_results.root as Control).visible


func ending_visible() -> bool:
	return (_ending.root as Control).visible


# ---------- Main menu ----------


func _build_main() -> void:
	_main = UiKit.modal(self, Color(0.01, 0.02, 0.04, 0.88), 860.0)
	var body: VBoxContainer = _main.body
	body.add_theme_constant_override("separation", 10)
	var title_row := UiKit.hbox(body, 12)
	var title := UiKit.label(
			title_row,
			GameText.text("menu.title", "LAST TRAIN OUT", {}),
			"Display",
			HORIZONTAL_ALIGNMENT_CENTER
	)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# Hero-squad entry (D-34) sits in the title row so the classic layout keeps its height and the
	# whole panel still fits a 720-unit-high view (desktop and 844x390 phone landscape).
	_squad_button = UiKit.button(
			title_row,
			GameText.text("menu.squad", "Hero Squad", {}),
			"PrimaryButton",
			start_squad
	)
	_squad_button.name = "SquadButton"
	(
			_tutorial_button
	) = UiKit.button(
			title_row,
			GameText.text("menu.tutorial", "Tutorial", {}),
			"SmallButton",
			_start_tutorial
	)
	_tutorial_button.name = "TutorialButton"
	# The classic flow below is labelled on the same line as its first section title.
	var classic_row := UiKit.hbox(body, 12)
	classic_row.alignment = BoxContainer.ALIGNMENT_CENTER
	var classic_label := UiKit.label(
			classic_row,
			GameText.text("menu.classic", "Classic Mode", {}),
			"Caption",
			HORIZONTAL_ALIGNMENT_CENTER
	)
	classic_label.name = "ClassicLabel"
	classic_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	UiKit.label(
			classic_row,
			GameText.text("menu.choose_hero", "Choose your purge program", {}),
			"Title",
			HORIZONTAL_ALIGNMENT_CENTER
	)
	var heroes := UiKit.hbox(body, 24)
	heroes.alignment = BoxContainer.ALIGNMENT_CENTER
	for id: StringName in [&"root", &"sudo"]:
		var info: Dictionary = GameState.PROTAGONISTS[id]
		var column := UiKit.vbox(heroes, 6)
		# Classic-mode portraits are excluded from the V2 builds: load only when present.
		var face_path := String(info.portrait_dir) + "idle.png"
		var face := load(face_path) as Texture2D if ResourceLoader.exists(face_path) else null
		var button := UiKit.button(
				column,
				"",
				"SlotButton",
				_choose_hero.bind(id),
				Vector2(128, 128)
		)
		button.icon = face
		button.expand_icon = true
		button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		button.toggle_mode = true
		_protagonist_buttons[id] = button
		UiKit.label(column, String(info.name), "", HORIZONTAL_ALIGNMENT_CENTER)
		_protagonist_marks[id] = UiKit.label(column, "", "Accent", HORIZONTAL_ALIGNMENT_CENTER)
	var map_header := UiKit.hbox(body, 10)
	map_header.alignment = BoxContainer.ALIGNMENT_CENTER
	UiKit.label(
			map_header,
			GameText.text("menu.choose_map", "Choose a map", {}),
			"Title",
			HORIZONTAL_ALIGNMENT_CENTER
	)
	# One short, calm line makes "a chapter card starts the game" explicit; the cards themselves
	# also carry an enter glyph so the click target reads as a start action, not a tab.
	_map_start_hint = UiKit.label(
			map_header,
			GameText.text("menu.map_start_hint", "Tap a chapter card to start", {}),
			"Accent",
			HORIZONTAL_ALIGNMENT_CENTER
	)
	_map_start_hint.name = "MapStartHint"
	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(grid)
	var first_map: Button = null
	for m in maps:
		var b := ChapterCardScene.instantiate() as Button
		grid.add_child(b)
		b.call(&"setup", m)
		b.disabled = not bool(m.enabled)
		b.tooltip_text = GameText.text("menu.map_start_tip", "Click to start", {})
		b.pressed.connect(_start_map.bind(String(m.path)))
		_map_buttons[String(m.id)] = b
		_map_cards[String(m.id)] = b
		if first_map == null and bool(m.enabled):
			first_map = b
	(_main.root as Control).set(&"default_focus", _squad_button)
	_choose_hero(GameState.protagonist)


func open_main_menu() -> void:
	(_death.root as Control).hide()
	(_results.root as Control).hide()
	(_ending.root as Control).hide()
	(_v2_end.root as Control).hide()
	(_main.root as Control).hide()
	# D-37: the V2 marine mission is the game's front door; the classic chapters and Hero Squad
	# stay in the project but are not offered here.
	(_v2_menu.root as Control).show()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## Menu entry (and script/test entry) into hero-squad mode.
## The squad root loads in the background (about a second): the button shows a loading label and
## ignores further presses until SquadRoot replaces this menu.
func start_squad() -> void:
	if not ResourceLoader.exists(SQUAD_ENTRY_PATH):
		return
	if _squad_button != null:
		if _squad_button.disabled:
			return
		_squad_button.disabled = true
		_squad_button.text = GameText.text("menu.squad_loading", "Loading…", {})
	await (load(SQUAD_ENTRY_PATH) as Script).call(&"enter_async", self)


func squad_button() -> Button:
	return _squad_button


func _choose_hero(id: StringName) -> void:
	_chosen = id
	for key in _protagonist_buttons:
		var button := _protagonist_buttons[key] as Button
		var selected: bool = key == id
		button.set_pressed_no_signal(selected)
		button.self_modulate = Color.WHITE if selected else Color(0.55, 0.55, 0.6, 1)
		var style := UiKit.surface("surface", 4.0, 0.0)
		style.face_top = Color(0, 0, 0, 0)
		style.face_bottom = Color(0, 0, 0, 0)
		style.side_color = Color(0, 0, 0, 0)
		style.outline_color = UiKit.token("accent") if selected else Color(0.35, 0.4, 0.45, 0.9)
		style.outline_width = 3.0 if selected else 1.5
		style.shadow_color = Color(0, 0, 0, 0)
		style.highlight_color = Color(0, 0, 0, 0)
		button.add_theme_stylebox_override("normal", style)
		var mark := _protagonist_marks[key] as Label
		if mark != null:
			mark.text = GameText.text("menu.selected", "✓ Selected", {}) if selected else ""


## Test/menu helper: make one protagonist the visible selection.
func select_protagonist(id: StringName) -> void:
	_choose_hero(id)


func protagonist_selected(id: StringName) -> bool:
	return _chosen == id


func protagonist_mark(id: StringName) -> String:
	var mark := _protagonist_marks.get(id, null) as Label
	return mark.text if mark != null else ""


func protagonist_button(id: StringName) -> Button:
	return _protagonist_buttons.get(id, null) as Button


## Read-only map accessors for the layout check and future menu tests.
func main_panel() -> Control:
	return _main.get("panel", null) as Control


func map_button(id: String) -> Button:
	return _map_buttons.get(id, null) as Button


func map_start_hint_text() -> String:
	return _map_start_hint.text if _map_start_hint != null else ""


func map_start_mark(id: String) -> Control:
	var button := map_button(id)
	return button.get_node_or_null("StartMark") as Control if button != null else null


## The chapter card node (a Button that also carries the briefing labels).
func map_card(id: String) -> Button:
	return _map_cards.get(id, null) as Button


## Visible chapter title of a card; the Button itself keeps an empty `text`.
func map_card_title(id: String) -> String:
	var card := map_card(id)
	return String(card.call(&"title_text")) if card != null else ""


## Human title for a level id, used by the ending ledger. Falls back to the id itself.
func map_title(level_id: String) -> String:
	for m in maps:
		if String(m.get("id", "")) == level_id:
			return GameText.text("classic." + level_id + ".title", String(m.get("title", level_id)))
	return level_id


func tutorial_button() -> Button:
	return _tutorial_button


func map_buttons() -> Array[Button]:
	var buttons: Array[Button] = []
	for id: String in _map_buttons:
		buttons.append(_map_buttons[id] as Button)
	return buttons


func _start_map(path: String) -> void:
	if path.is_empty():
		return
	(_main.root as Control).hide()
	(_v2_menu.root as Control).hide()
	start_requested.emit(_chosen, path)


## Menu entry that replays the chapter-1 teaching sequence even after it was completed.
func _start_tutorial() -> void:
	(_main.root as Control).hide()
	(_v2_menu.root as Control).hide()
	tutorial_requested.emit(_chosen)


## Script/test entry: same as clicking the tutorial button.
func start_tutorial(id: StringName = &"root") -> void:
	_choose_hero(id)
	_start_tutorial()


## Script/test entry: same as clicking a hero and the first enabled map.
func choose_and_start(id: StringName, map_id: String = "") -> void:
	_choose_hero(id)
	for m in maps:
		if bool(m.enabled) and (map_id.is_empty() or String(m.id) == map_id):
			_start_map(String(m.path))
			return


# ---------- Death results ----------


func _build_death() -> void:
	_death = UiKit.modal(self, Color(0.12, 0.0, 0.01, 0.72), 760.0)
	var body: VBoxContainer = _death.body
	(
			_death_title
	) = UiKit.label(
			body,
			GameText.text("death.title", "Connection lost: you were purged", {}),
			"Display",
			HORIZONTAL_ALIGNMENT_CENTER
	)
	_death_title.add_theme_color_override("font_color", UiKit.color("danger"))
	_death_killer = UiKit.label(body, "", "Title", HORIZONTAL_ALIGNMENT_LEFT)
	_death_rule = UiKit.label(body, "", "", HORIZONTAL_ALIGNMENT_LEFT)
	_death_rule.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_death_rule.custom_minimum_size.x = 700
	_death_advice = UiKit.label(body, "", "Accent", HORIZONTAL_ALIGNMENT_LEFT)
	_death_advice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_death_advice.custom_minimum_size.x = 700
	_death_stats = UiKit.label(body, "", "Caption", HORIZONTAL_ALIGNMENT_LEFT)
	var row := UiKit.hbox(body, 16)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	var retry := UiKit.button(
			row,
			GameText.text("death.retry", "Reconnect (restart map)", {}),
			"PrimaryButton",
			func() -> void: restart_requested.emit()
	)
	UiKit.button(
			row,
			GameText.text("death.menu", "Main menu", {}),
			"",
			func() -> void: menu_requested.emit()
	)
	(_death.root as Control).set(&"default_focus", retry)


## Show the death screen. `killer` is the EnemyData of the killer (may be null).
func show_death(killer: Resource, stats: Dictionary) -> void:
	var killer_name: String = (
			enemy_text(killer, "name", "display_name") if killer != null
			else GameText.text("death.unknown", "Unknown source", {})
	)
	_death_killer.text = GameText.text("death.killer", "Killed by: {name}", { "name": killer_name })
	(
			_death_rule.text
	) = GameText.text(
			"death.rule",
			"Its rule: {rule}",
			{ "rule": enemy_text(killer, "rule", "killer_rule") if killer != null else "—" }
	)
	(
			_death_advice.text
	) = GameText.text(
			"death.advice",
			"Next time: {advice}",
			{ "advice": enemy_text(killer, "advice", "killer_advice") if killer != null else "—" }
	)
	(
			_death_stats.text
	) = GameText.text(
			"death.stats",
			"Kills {kills}/{total} · time {time}",
			{
				"kills": stats.get("kills", 0),
				"total": stats.get("kills_total", 0),
				"time": _format_time(float(stats.get("time", 0.0))),
			}
	)
	(_main.root as Control).hide()
	(_results.root as Control).hide()
	(_ending.root as Control).hide()
	(_death.root as Control).show()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func hide_all() -> void:
	(_main.root as Control).hide()
	(_death.root as Control).hide()
	(_results.root as Control).hide()
	(_ending.root as Control).hide()
	(_v2_menu.root as Control).hide()
	(_v2_end.root as Control).hide()


# ---------- V2 marine mission ----------


## D-38: the V2 main menu is an editable scene (game/v2/menu/V2MainMenu.tscn). While it shows, the
## hall backdrop (MenuBackdrop.tscn) is placed at the loaded hall's IntroShot and owns the camera.
func _build_v2_menu() -> void:
	_v2_menu_node = V2MainMenuScene.instantiate() as Control
	_v2_menu_node.name = "V2Menu"
	_v2_menu_node.hide()
	add_child(_v2_menu_node)
	_v2_menu = {"root": _v2_menu_node}
	_v2_start = _v2_menu_node.get(&"start_button") as Button
	_v2_menu_node.connect(&"choice_made", _on_v2_choice)
	_v2_menu_node.connect(&"mission_chosen", func(index: int) -> void: _on_v2_choice(&"select", index))
	_v2_menu_node.visibility_changed.connect(_on_v2_menu_visibility)


## Immediate "Start mission" (script / test entry; the menu button fades first).
func start_mission() -> void:
	hide_all()
	mission_requested.emit()


## Immediate "Recruit training" (script / test entry; the menu button fades first).
func start_training() -> void:
	hide_all()
	training_requested.emit()


## D-40: immediate mission select entry (script / test entry; the page row fades first).
func choose_mission(index: int) -> void:
	hide_all()
	campaign_mission_requested.emit(index)


## D-40: campaign state for the main menu (see v2_main_menu.gd set_campaign).
func set_campaign(entries: Array[Dictionary], next_name: String) -> void:
	_v2_menu_node.call(&"set_campaign", entries, next_name)


func mission_select() -> Control:
	return _v2_menu_node.get(&"mission_select") as Control


func select_button() -> Button:
	return _v2_menu_node.get(&"select_button") as Button


## Main-menu "Settings": the game root opens the pause menu's settings page over this menu; its
## Back button returns focus to the Settings row.
func open_settings() -> void:
	settings_requested.emit()


## Called by the game root when the main menu opens: true while the device has not finished or
## skipped the training room (shows the "recommended" tag and focuses Recruit training).
func set_training_recommended(on: bool) -> void:
	_v2_menu_node.call(&"set_training_recommended", on)


func training_recommended() -> bool:
	return bool(_v2_menu_node.get(&"training_recommended"))


func start_mission_button() -> Button:
	return _v2_start


func training_button() -> Button:
	return _v2_menu_node.get(&"training_button") as Button


func settings_button() -> Button:
	return _v2_menu_node.get(&"settings_button") as Button


func v2_main_menu() -> Control:
	return _v2_menu_node


## The hall backdrop while it is attached (null otherwise).
func menu_backdrop() -> Node3D:
	return _backdrop if is_instance_valid(_backdrop) and _backdrop.is_inside_tree() else null


func v2_menu_visible() -> bool:
	return (_v2_menu.root as Control).visible


func can_showcase() -> bool:
	return v2_menu_visible() and not _v2_choosing and not field_loading and menu_backdrop() != null


func _on_v2_choice(choice: StringName, index: int = -1) -> void:
	if _v2_choosing or field_loading:
		return
	if choice == &"settings":
		open_settings()
		return
	_v2_choosing = true
	if choice in [&"induction", &"foundry"]:
		field_selected.emit(1 if choice == &"induction" else 2)
	var fade := _v2_menu_node.get_node(^"%Fade") as ColorRect
	fade.color.a = 0.0
	fade.show()
	var tween := _v2_menu_node.create_tween()
	tween.tween_property(fade, ^"color:a", 1.0, v2_fade_time)
	await tween.finished
	_v2_choosing = false
	fade.hide()
	if not v2_menu_visible():
		return
	if choice == &"induction":
		if station_anchor == null:
			hide_all()
		induction_requested.emit()
	elif choice == &"foundry":
		# A stored crossing can present its own resume / replay choice.
		foundry_requested.emit()
	elif choice in [&"yard", &"registry", &"dawn"]:
		# Keep the original screen and its focus alive on an access decline.
		through_requested.emit(3 + [&"yard", &"registry", &"dawn"].find(choice))
	elif choice == &"training":
		start_training()
	elif choice == &"select":
		choose_mission(index)
	else:
		start_mission()


func _on_v2_menu_visibility() -> void:
	if _v2_menu_node.visible:
		_v2_choosing = false
		(_v2_menu_node.get_node(^"%Fade") as CanvasItem).hide()
		_attach_backdrop.call_deferred()
	else:
		_detach_backdrop()


# The editable menu keeps its equipped Marine. A streamed build must not
# resolve that tree (or its weapons) until the showcase packs are mounted.
func _backdrop_scene() -> PackedScene:
	if get_tree().get_first_node_in_group(&"field_delivery") != null:
		return StationBackdrop
	return load("res://game/v2/menu/MenuBackdrop.tscn") as PackedScene


## A chapter with a separate cinematic camera can supply a quay marker.
## Classic levels without a marker or intro retain their dark scrim.
func _attach_backdrop() -> void:
	if not v2_menu_visible():
		return
	var mission := get_tree().get_first_node_in_group(&"v2_mission")
	var level: Node = mission.get_parent() if mission != null else null
	var anchor := level.get_node_or_null(^"IntroShot") as Node3D if level != null else null
	if anchor == null and level != null:
		anchor = level.get_node_or_null(^"QuayAnchor") as Node3D
	if level == null and is_instance_valid(station_anchor):
		anchor = station_anchor
		level = anchor.get_parent()
	var scrim := _v2_menu_node.get_node(^"%Scrim") as CanvasItem
	scrim.visible = anchor == null
	if anchor == null:
		return
	if not is_instance_valid(_backdrop):
		var t_inst := Time.get_ticks_usec()
		_backdrop = _backdrop_scene().instantiate() as Node3D
		_root_mark(&"backdrop_instantiate", t_inst)
	var t_add := Time.get_ticks_usec()
	if _backdrop.get_parent() != level:
		if _backdrop.get_parent() != null:
			_backdrop.get_parent().remove_child(_backdrop)
		level.add_child(_backdrop)
	_backdrop.global_transform = anchor.global_transform
	_backdrop.call(&"activate")
	station_activated.emit()
	_root_mark(&"backdrop_attach", t_add)


## D40-MENUFIX staged boot: create the backdrop ahead of the menu (instantiation only, no tree) so
## the game root can flag it before _attach_backdrop() activates it.
func prepare_backdrop() -> Node3D:
	if not is_instance_valid(_backdrop):
		var t_inst := Time.get_ticks_usec()
		_backdrop = _backdrop_scene().instantiate() as Node3D
		_root_mark(&"backdrop_instantiate", t_inst)
	return _backdrop


## D40-MENUFIX boot timing forwarded to the game root (see game_root.gd boot_steps).
func _root_mark(step: StringName, since_usec: int) -> void:
	var root_node := get_parent().get_parent() if get_parent() != null else null
	if root_node != null and root_node.has_method(&"_boot_mark"):
		root_node.call(&"_boot_mark", step, since_usec)


func _detach_backdrop() -> void:
	if not is_instance_valid(_backdrop) or _backdrop.get_parent() == null:
		return
	_backdrop.call(&"deactivate")
	_backdrop.get_parent().remove_child(_backdrop)


func _build_v2_end() -> void:
	_v2_end = UiKit.modal(self, Color(0.05, 0.0, 0.0, 0.78), 680.0)
	_v2_end.root.name = "V2End"
	var body: VBoxContainer = _v2_end.body
	body.add_theme_constant_override("separation", 10)
	_v2_end_title = UiKit.label(body, "", "Display", HORIZONTAL_ALIGNMENT_CENTER)
	_v2_end_body = UiKit.label(body, "", "", HORIZONTAL_ALIGNMENT_LEFT)
	_v2_end_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_v2_end_body.custom_minimum_size.x = 600.0
	# D-40: campaign-complete table (mission, time, kills) and the rating.
	_v2_end_table = GridContainer.new()  # ui-kit: allow three-column stats table (no kit grid)
	_v2_end_table.name = "V2CampaignTable"
	_v2_end_table.columns = 3
	_v2_end_table.add_theme_constant_override("h_separation", 36)
	_v2_end_table.add_theme_constant_override("v_separation", 4)
	_v2_end_table.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_v2_end_table.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	body.add_child(_v2_end_table)
	_v2_end_rating = UiKit.label(body, "", "Hero", HORIZONTAL_ALIGNMENT_CENTER)
	_v2_end_rating.name = "V2Rating"
	var row := UiKit.hbox(body, 16)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	_v2_end_next = UiKit.button(row, "", "PrimaryButton", func() -> void: next_requested.emit())
	_v2_end_next.name = "V2Next"
	_v2_end_checkpoint = UiKit.button(row, "", "PrimaryButton", func() -> void: checkpoint_requested.emit())
	_v2_end_checkpoint.name = "V2Checkpoint"
	_v2_end_retry = UiKit.button(
			row,
			GameText.text("v2.end.retry", "Try again (same seed)", {}),
			"",
			func() -> void: restart_requested.emit()
	)
	_v2_end_retry.name = "V2Retry"
	_v2_end_menu = UiKit.button(
			row,
			GameText.text("v2.end.menu", "Main menu", {}),
			"",
			func() -> void: menu_requested.emit()
	)
	_v2_end_menu.name = "V2Menu"
	(_v2_end.root as Control).set(&"default_focus", _v2_end_retry)
	# D43-UI: the card can be taller than a 390 px phone-landscape screen. Keep the panel pinned
	# and centred, put the fixed content in a scroll area, and cap that area by viewport height.
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 10)
	_v2_end.panel.remove_child(body)
	_v2_end.panel.add_child(outer)
	_v2_end_scroll = UiKit.scroll(outer, 440.0)
	_v2_end_scroll.add_child(body)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# Action buttons stay visible under the scroll area so 844x390 players never have to
	# scroll to find Continue / Retry / Menu.
	body.remove_child(row)
	outer.add_child(row)
	body.minimum_size_changed.connect(_fit_failure, CONNECT_DEFERRED)
	get_viewport().size_changed.connect(_apply_v2_end_layout)
	var frame_source: Node = get_node_or_null("../../HudLayer/TouchControls")
	if frame_source != null and frame_source.has_signal(&"safe_frame_changed"):
		frame_source.connect(&"safe_frame_changed", _apply_v2_end_layout, CONNECT_DEFERRED)
	_apply_v2_end_layout()
	GameText.language_changed.connect(func() -> void:
		if (_v2_end.root as Control).visible:
			if _field_end != null and _field_end.visible:
				_refresh_field_end(_v2_end_data.stats)
				_apply_v2_end_layout()
			elif _field_loss:
				_field_failure(_v2_end_data)
			else:
				show_v2_result(_v2_end_data)
	)


func _refresh_field_end(stats: Dictionary) -> void:
	_field_end.present(stats, _format_time(float(stats.get("time", 0.0))), _v2_result_extras(stats))


func _v2_result_extras(stats: Dictionary) -> PackedStringArray:
	var extras: PackedStringArray = []
	if stats.has("secrets_total"):
		extras.append(GameText.text("v2.campaign.secrets", "Secrets {found}/{total}", {"found": int(stats.get("secrets_found", 0)), "total": int(stats.get("secrets_total", 0))}))
	if stats.has("finishers"):
		extras.append(GameText.text("v2.campaign.finishers", "Executions {n}", {"n": int(stats.get("finishers", 0))}))
	return extras


## V2 end screen (pre-D-40 entry). `won`: evac reached; otherwise killed by `killer_id`.
func show_v2_end(won: bool, stats: Dictionary, killer_id: StringName) -> void:
	show_v2_result({"kind": &"won" if won else &"dead", "stats": stats, "killer": killer_id, "campaign_index": -1})


## D40-L10N: localized enemy data text (enemy.<id>.name / .rule / .advice); the EnemyData field
## (`display_name`, `killer_rule`, `killer_advice`) is the source default.
static func enemy_text(data: Resource, part: String, field: String) -> String:
	if data == null:
		return ""
	var id := String(data.get("id"))
	return GameText.text("enemy.%s.%s" % [id, part], String(data.get(field)), {})


## Localized name of the enemy whose attack killed the marine (V2 end screen); the raw id when no
## enemy data exists for it.
func _enemy_name_for(killer_id: StringName) -> String:
	var path := "res://game/data/enemies/%s.tres" % String(killer_id)
	if not ResourceLoader.exists(path):
		return String(killer_id)
	return enemy_text(load(path), "name", "display_name")


## Reuse the same modal, buttons and callbacks as the legacy report. Keep the
## score payload intact for checkpoint restoration and late locale changes.
func _field_failure(data: Dictionary) -> void:
	var stats: Dictionary = data.stats
	var chapter: int = GreyLine.IDS.find(stats.mission_id) + 1
	var checkpoint: bool = bool(data.get("has_checkpoint", false))
	var lines: PackedStringArray = [GreyLine.badge(chapter)]
	var advice: PackedStringArray = _v2_result_extras(stats)
	if data.kind == &"failed":
		var reason: String = String(data.get("reason", ""))
		if reason.is_empty():
			reason = GameText.text("v2.campaign.fail_default", "Objective destroyed", {})
		_v2_end_title.text = GameText.text("v2.campaign.failed", "Mission failed: {reason}", {"reason": reason})
	else:
		_v2_end_title.text = GameText.text("station.loss", "Armour breached", {})
		var id: StringName = StringName(String(data.get("killer", &"")))
		if id == &"d54_steam":
			lines.append(GameText.text("station.steam", "Scalding steam", {}))
		elif id in [&"xeno", &"xeno_brute", &"xeno_brute_boss", &"xeno_spitter", &"xeno_bloater"]:
			lines.append(GameText.text("v2.end.killer", "Killed by: {name}", {"name": _enemy_name_for(id)}))
		advice.append(_field_retry_hint(id))
	_v2_end_body.text = "  ·  ".join(lines)
	_v2_end_rating.text = "\n".join(advice)
	_v2_end_rating.visible = not advice.is_empty()
	_v2_end_next.hide()
	_v2_end_checkpoint.text = GameText.text("station.retry", "Retry checkpoint", {})
	_v2_end_checkpoint.visible = checkpoint
	_v2_end_retry.text = GameText.text("station.restart", "Restart chapter", {})
	_v2_end_menu.text = GameText.text("v2.end.menu", "Main menu", {})
	PressSkin.fit(_v2_end_retry, not checkpoint, true, 8.0)
	var report: Script = load("res://game/induction/epilogue/field_epilogue.gd")
	report.fill_scores(_v2_end_table, stats, _format_time(float(stats.get("time", 0.0))))
	_fit_failure()


## Each cue describes a visible tell in the field version of that encounter.
## The classic enemy advice includes block and parry, absent on this route.
func _field_retry_hint(id: StringName) -> String:
	match id:
		&"d54_steam":
			return GameText.text("rail.steam", "Avoid the steam. Take the west tunnel.", {})
		&"xeno_bloater":
			return GameText.text("station.retry.bloater", "Dash away when the sacs swell.", {})
		&"xeno_spitter":
			return GameText.text("station.retry.spitter", "Sidestep when its gills open. Avoid the acid pools.", {})
		&"xeno_brute", &"xeno_brute_boss":
			return GameText.text("station.retry.brute", "Dash sideways when the charge line appears.", {})
	if _field_touch_hint():
		return GameText.text("field.retry", "Tap Melee at close range. Melee kills restore armour.", {})
	return GameText.text("station.retry.keyboard", "Press F at close range. Melee kills restore armour.", {})


func _present_loss(field: bool) -> void:
	if _field_loss == field:
		return
	_field_loss = field
	var panel: PanelContainer = _v2_end.panel
	var body: VBoxContainer = _v2_end.body
	panel.texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS if field else TEXTURE_FILTER_PARENT_NODE
	panel.oversampling_with_scale = OVERSAMPLING_WITH_SCALE_ENABLED if field else OVERSAMPLING_WITH_SCALE_PARENT_NODE
	_v2_end_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER if field else HORIZONTAL_ALIGNMENT_LEFT
	_v2_end_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if field else TextServer.AUTOWRAP_OFF
	_v2_end_rating.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if field else TextServer.AUTOWRAP_OFF
	body.add_theme_constant_override(&"separation", 15 if field else 10)
	_v2_end_table.add_theme_constant_override(&"h_separation", 60 if field else 36)
	for button: Button in [_v2_end_checkpoint, _v2_end_retry, _v2_end_menu]:
		if field:
			PressSkin.fit(button, button == _v2_end_checkpoint, true, 8.0)
			button.add_theme_font_size_override(&"font_size", 26)
			button.size_flags_horizontal = SIZE_EXPAND_FILL
		else:
			PressSkin.reset(button)
			button.remove_theme_font_size_override(&"font_size")
			button.custom_minimum_size.y = float(UiKit.token("touch_min"))
			button.size_flags_horizontal = SIZE_FILL
	if field:
		panel.add_theme_stylebox_override(&"panel", StationPanel)
		_v2_end_title.add_theme_font_size_override(&"font_size", 45)
		_v2_end_body.add_theme_font_size_override(&"font_size", 23)
		_v2_end_rating.add_theme_font_size_override(&"font_size", 25)
		_v2_end_title.add_theme_font_override(&"font", UiKit.font("bold"))
		_v2_end_title.add_theme_color_override(&"font_color", Color("ffc081"))
		_v2_end_body.add_theme_color_override(&"font_color", Color("b5dce1"))
		_v2_end_rating.add_theme_font_override(&"font", UiKit.font("body"))
		_v2_end_rating.add_theme_color_override(&"font_color", PressSkin.INK)
		_fill_campaign_table({})
		for key: String in ["Time", "Kills", "Melee", "Damage", "Armor", "Peak"]:
			var cell: Control = ScoreCell.instantiate()
			cell.name = key
			cell.get_node("Caption").horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			cell.get_node("Value").horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			cell.get_node("Value").add_theme_font_size_override(&"font_size", 36)
			_v2_end_table.add_child(cell)
		_v2_end_table.show()
	else:
		panel.remove_theme_stylebox_override(&"panel")
		panel.scale = Vector2.ONE
		panel.pivot_offset = Vector2.ZERO
		_v2_end_table.columns = 3
		_v2_end_table.add_theme_constant_override(&"v_separation", 4)
		panel.custom_minimum_size.x = 680.0
		UiKit.pin(panel, PRESET_CENTER)
		_v2_end_title.remove_theme_font_override(&"font")
		_v2_end_body.remove_theme_color_override(&"font_color")
		_v2_end_rating.remove_theme_font_override(&"font")
		_v2_end_rating.remove_theme_color_override(&"font_color")
	_v2_end_scroll.scroll_vertical = 0


func _fit_failure() -> void:
	if not _field_loss:
		return
	var touch: Control = get_node_or_null("../../HudLayer/TouchControls")
	var safe: Vector4 = touch.safe_insets() if touch != null else Vector4.ZERO
	var room: Vector2 = size - Vector2(safe.x + safe.z, safe.y + safe.w)
	var centre := Vector2(safe.x - safe.z, safe.y - safe.w) * 0.5
	var panel: PanelContainer = _v2_end.panel
	var portrait: bool = room.y > room.x
	var zoom: float = clampf((room.x - 32.0) / 970.0, 0.7, 1.42) if portrait else 1.0
	# A rotated phone has room for a two-column ledger at reading size.
	# Only reflow on a mode change, since changing type resizes the body.
	var columns: int = 2 if portrait else 3
	if _v2_end_table.columns != columns:
		_v2_end_table.columns = columns
		_v2_end_table.add_theme_constant_override(&"v_separation", 18 if portrait else 4)
		_v2_end_title.add_theme_font_size_override(&"font_size", 64 if portrait else 45)
		_v2_end_body.add_theme_font_size_override(&"font_size", 34 if portrait else 23)
		_v2_end_rating.add_theme_font_size_override(&"font_size", 36 if portrait else 25)
		for cell: Control in _v2_end_table.get_children():
			cell.get_node("Caption").add_theme_font_size_override(&"font_size", 36 if portrait else 24)
			cell.get_node("Value").add_theme_font_size_override(&"font_size", 58 if portrait else 36)
	var action_height: float = 136.0 if portrait else 100.0
	for button: Button in [_v2_end_checkpoint, _v2_end_retry, _v2_end_menu]:
		button.custom_minimum_size.y = action_height
	panel.custom_minimum_size.x = minf(970.0, room.x / zoom - 28.0)
	var cap: float = maxf(120.0, room.y / zoom - action_height - 116.0)
	var height: float = _v2_end.body.get_combined_minimum_size().y
	_v2_end_scroll.custom_minimum_size.y = clampf(height, 180.0, cap)
	panel.pivot_offset = panel.get_combined_minimum_size() * 0.5
	panel.scale = Vector2.ONE * zoom
	UiKit.pin(panel, PRESET_CENTER, centre)


## D-40 V2 end screen. `data` (from game_root._v2_end_data): kind won / dead / failed / campaign,
## stats, killer, campaign_index (-1 outside the campaign), mission_number, mission_name, rating,
## reason (failed), has_next, has_checkpoint, new_best, best, campaign {rows, time, kills}.
func show_v2_result(data: Dictionary) -> void:
	hide_all()
	_v2_end_data = data.duplicate(true)
	var kind: StringName = StringName(String(data.get("kind", &"won")))
	var stats: Dictionary = data.get("stats", {})
	var in_campaign: bool = int(data.get("campaign_index", -1)) >= 0
	var field: bool = not in_campaign and stats.get("mission_id") in GreyLine.IDS
	_present_loss(field and kind in [&"dead", &"failed"])
	if kind == &"won" and field and _field_end == null:
		var scene := load("res://game/induction/epilogue/FieldEpilogue.tscn") as PackedScene
		if scene != null and scene.can_instantiate():
			_field_end = scene.instantiate() as Control
		if _field_end != null:
			_field_end.score = get_node_or_null("../../CampaignScore") as AudioStreamPlayer
			_v2_end.root.add_child(_field_end)
			_field_end.retry.pressed.connect(func() -> void: restart_requested.emit())
			_field_end.forward.pressed.connect(func() -> void: next_requested.emit())
			_field_end.menu.pressed.connect(func() -> void: menu_requested.emit())
		else:
			push_warning("Field report unavailable. Showing the standard scorecard.")
			_v2_end.panel.show()
	if kind == &"won" and field and _field_end != null:
		_v2_end.panel.hide()
		_v2_end_next.hide()
		_v2_end_checkpoint.hide()
		_field_end.show()
		_refresh_field_end(stats)
		_open_v2_end(_field_end.forward if _field_end.forward.visible else _field_end.retry)
		return
	if _field_end != null:
		_field_end.hide()
		_v2_end.panel.show()
	if _field_loss:
		_field_failure(_v2_end_data)
		_open_v2_end(_v2_end_checkpoint if _v2_end_checkpoint.visible else _v2_end_retry)
		return
	var won: bool = kind == &"won" or kind == &"campaign"
	var mission_name: String = String(data.get("mission_name", ""))
	match kind:
		&"campaign":
			_v2_end_title.text = GameText.text("v2.campaign.complete", "Campaign complete", {})
		&"won":
			if in_campaign:
				_v2_end_title.text = GameText.text("v2.campaign.won", "Mission complete: {name}", {"name": mission_name})
			else:
				_v2_end_title.text = GameText.text("v2.end.win", "Mission complete: evacuated", {})
		&"failed":
			var reason: String = String(data.get("reason", ""))
			if reason.is_empty():
				reason = GameText.text("v2.campaign.fail_default", "Objective destroyed", {})
			_v2_end_title.text = GameText.text("v2.campaign.failed", "Mission failed: {reason}", {"reason": reason})
		_:
			_v2_end_title.text = GameText.text("v2.end.dead", "Killed: power armour failed", {})
	_v2_end_title.add_theme_color_override("font_color", Color(0.75, 0.95, 1.0) if won else UiKit.color("danger"))
	var lines: PackedStringArray = []
	if won and in_campaign:
		lines.append(GameText.text("v2.campaign.evacuated", "Mission {n} · {name} · evacuated", {"n": int(data.get("mission_number", 1)), "name": mission_name}))
	if won and int(data.get("unlocked_tier", 0)) > 1:
		lines.append(GameText.text("v2.armor.unlocked", "Unlocked: Armour Tier {mark} {name}", {"mark": V2ArmorTiers.mark(int(data.get("unlocked_tier", 0))), "name": String(data.get("unlocked_tier_name", ""))}))
	if kind == &"dead":
		var killer_id: StringName = StringName(String(data.get("killer", &"")))
		var killer_name := GameText.text("v2.end.xeno", "Xeno", {}) if killer_id == &"xeno" or killer_id == &"" else _enemy_name_for(killer_id)
		lines.append(GameText.text("v2.end.killer", "Killed by: {name}", {"name": killer_name}))
		lines.append(GameText.text("v2.end.advice", "Tip: don't get surrounded — when they're close, press F to sweep the front rank with the Rift-Toothed Chainblade; melee kills restore armour.", {}))
	var time_line := GameText.text("v2.end.time", "Time {time}", {"time": _format_time(float(stats.get("time", 0.0)))})
	if won and bool(data.get("new_best", false)):
		time_line += GameText.text("v2.campaign.new_best", " (new record)", {})
	elif won and float(data.get("best", -1.0)) > 0.0:
		time_line += GameText.text("v2.campaign.best_suffix", " (best {time})", {"time": _format_time(float(data.get("best", 0.0)))})
	lines.append(time_line)
	lines.append(GameText.text("v2.end.kills", "Kills {kills} (melee {melee})", {"kills": int(stats.get("kills", 0)), "melee": int(stats.get("melee_kills", 0))}))
	lines.append(GameText.text("v2.end.damage", "Damage taken {damage} · armour restored {armor}", {"damage": roundi(float(stats.get("damage_taken", 0.0))), "armor": roundi(float(stats.get("armor_gained", 0.0)))}))
	var extras: PackedStringArray = _v2_result_extras(stats)
	if not extras.is_empty():
		lines.append(" · ".join(extras))
	lines.append(GameText.text("v2.end.peak", "Most enemies at once {peak} · seed {seed}", {"peak": int(stats.get("peak_alive", 0)), "seed": int(stats.get("seed", 0))}))
	_v2_end_body.text = "\n".join(lines)
	_fill_campaign_table(data.get("campaign", {}) if kind == &"campaign" else {})
	var rating: String = String(data.get("rating", ""))
	_v2_end_rating.visible = won and not rating.is_empty()
	_v2_end_rating.text = GameText.text("v2.campaign.rating", "Rating {grade}", {"grade": rating})
	# Buttons: won -> 下一关 (primary) / 重玩本关 / 主菜单; campaign -> 主菜单 / 重玩本关;
	# dead / failed -> 从检查点继续 (when the mission has one) / 重新开始本关 / 主菜单.
	_v2_end_next.text = GameText.text("v2.campaign.next", "Next mission", {})
	_v2_end_next.visible = kind == &"won" and (in_campaign or field) and bool(data.get("has_next", false))
	_v2_end_checkpoint.text = GameText.text("v2.campaign.checkpoint", "Continue from checkpoint", {})
	_v2_end_checkpoint.visible = not won and bool(data.get("has_checkpoint", false))
	if not in_campaign:
		_v2_end_retry.text = GameText.text("v2.end.retry", "Try again (same seed)", {})
	elif won:
		_v2_end_retry.text = GameText.text("v2.campaign.replay", "Replay mission", {})
	else:
		_v2_end_retry.text = GameText.text("v2.campaign.restart", "Restart mission", {})
	_v2_end_menu.text = GameText.text("v2.end.menu", "Main menu", {})
	var focus: Button = _v2_end_retry
	if _v2_end_next.visible:
		focus = _v2_end_next
	elif _v2_end_checkpoint.visible:
		focus = _v2_end_checkpoint
	elif kind == &"campaign":
		focus = _v2_end_menu
	_open_v2_end(focus)


func _open_v2_end(focus: Button) -> void:
	(_v2_end.root as Control).set(&"default_focus", focus)
	_apply_v2_end_layout()
	_apply_v2_end_layout.call_deferred()
	(_v2_end.root as Control).show()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## D43-UI: one type scale for the results card at both reference sizes.
func _apply_v2_end_layout() -> void:
	if _field_end != null and _field_end.visible:
		var touch: Control = get_node_or_null("../../HudLayer/TouchControls")
		_field_end.apply_layout(touch.safe_insets() if touch != null else Vector4.ZERO)
		return
	if _field_loss:
		_fit_failure()
		return
	var compact := get_viewport_rect().size.y < 520.0
	if _v2_end_scroll == null:
		return
	var cap := clampf(get_viewport_rect().size.y - 150.0, 220.0, 520.0)
	var body_h := (_v2_end.body as Control).get_combined_minimum_size().y
	_v2_end_scroll.custom_minimum_size.y = clampf(body_h, 120.0, cap)
	_v2_end_title.add_theme_font_size_override("font_size", 28 if compact else 38)
	_v2_end_body.add_theme_font_size_override("font_size", 18 if compact else 22)
	_v2_end_rating.add_theme_font_size_override("font_size", 34 if compact else 50)
	for child in _v2_end_table.get_children():
		var label := child as Label
		if label != null:
			label.add_theme_font_size_override("font_size", 18 if compact else 28)


## Campaign-complete rows: "任务 n · 名字 | 用时 | 击杀", then the total. Empty `summary` hides it.
func _fill_campaign_table(summary: Dictionary) -> void:
	for child in _v2_end_table.get_children():
		_v2_end_table.remove_child(child)
		child.queue_free()
	var rows: Array = summary.get("rows", [])
	_v2_end_table.visible = not rows.is_empty()
	if rows.is_empty():
		return
	for row: Dictionary in rows:
		UiKit.label(_v2_end_table, GameText.text("v2.campaign.table_row", "Mission {n} · {name}", {"n": int(row.get("number", 0)), "name": String(row.get("name", ""))}), "Title")
		var played: bool = bool(row.get("played", false))
		UiKit.label(_v2_end_table, _format_time(float(row.get("time", 0.0))) if played else "—", "", HORIZONTAL_ALIGNMENT_RIGHT)
		UiKit.label(_v2_end_table, GameText.text("v2.campaign.table_kills", "Kills {n}", {"n": int(row.get("kills", 0))}) if played else "—", "", HORIZONTAL_ALIGNMENT_RIGHT)
	UiKit.label(_v2_end_table, GameText.text("v2.campaign.total", "Total", {}), "Accent")
	UiKit.label(_v2_end_table, _format_time(float(summary.get("time", 0.0))), "Accent", HORIZONTAL_ALIGNMENT_RIGHT)
	UiKit.label(_v2_end_table, GameText.text("v2.campaign.table_kills", "Kills {n}", {"n": int(summary.get("kills", 0))}), "Accent", HORIZONTAL_ALIGNMENT_RIGHT)


## Buttons of the V2 end screen by role: next, checkpoint, retry, menu (checks).
func v2_end_button(role: StringName) -> Button:
	if _field_end != null and _field_end.visible:
		if role == &"retry":
			return _field_end.retry
		if role == &"menu":
			return _field_end.menu
		if role == &"next":
			return _field_end.forward
	match role:
		&"next":
			return _v2_end_next
		&"checkpoint":
			return _v2_end_checkpoint
		&"retry":
			return _v2_end_retry
		&"menu":
			return _v2_end_menu
	return null


func v2_end_data() -> Dictionary:
	return _v2_end_data.duplicate(true)


func v2_end_panel() -> Control:
	if _field_end != null and _field_end.visible:
		return _field_end
	return _v2_end.panel as Control


func _field_touch_hint() -> bool:
	# A browser can deliver real touches without reporting a touchscreen.
	# The pad is hidden under the report, but its input mode is still known.
	var pad: Control = get_node_or_null("../../HudLayer/TouchControls")
	return bool(pad.call(&"_touch_enabled")) if pad != null else DisplayServer.is_touchscreen_available()


func v2_end_visible() -> bool:
	return (_v2_end.root as Control).visible


func v2_end_text() -> String:
	if _field_end != null and _field_end.visible:
		return _field_end.report_text()
	var parts: PackedStringArray = [_v2_end_title.text, _v2_end_body.text]
	if _v2_end_rating.visible:
		parts.append(_v2_end_rating.text)
	for child: Control in _v2_end_table.get_children():
		if _field_loss:
			parts.append("%s %s" % [child.get_node("Caption").text, child.get_node("Value").text])
		else:
			parts.append((child as Label).text)
	return "\n".join(parts)


func death_text() -> String:
	return "\n".join([_death_killer.text, _death_rule.text, _death_advice.text])


static func _format_time(seconds: float) -> String:
	return "%d:%02d" % [int(seconds) / 60, int(seconds) % 60]


# ---------- Level results ----------


func _build_results() -> void:
	_results = UiKit.modal(self, Color(0.0, 0.03, 0.05, 0.8), 720.0)
	var body: VBoxContainer = _results.body
	UiKit.label(
			body,
			GameText.text("results.title", "Floor cleared", {}),
			"Display",
			HORIZONTAL_ALIGNMENT_CENTER
	)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 40)
	grid.add_theme_constant_override("v_separation", 8)
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(grid)
	for row in [
		["kills", "Kill rate"],
		["secrets", "Secrets"],
		["treasure", "Treasure"],
		["time", "Time"],
		["score", "Score"],
	]:
		UiKit.label(grid, GameText.text("results.%s" % row[0], row[1], {}), "Title")
		_results_lines[row[0]] = UiKit.label(grid, "", "Number", HORIZONTAL_ALIGNMENT_RIGHT)
	_breakdown = ResultsBreakdownScene.instantiate() as VBoxContainer
	body.add_child(_breakdown)
	_results_rating = UiKit.label(body, "", "Hero", HORIZONTAL_ALIGNMENT_CENTER)
	var row := UiKit.hbox(body, 16)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	(
			_results_next
	) = UiKit.button(
			row,
			GameText.text("results.next", "Next map", {}),
			"PrimaryButton",
			_on_results_primary
	)
	UiKit.button(
			row,
			GameText.text("results.retry", "Replay map", {}),
			"",
			func() -> void: restart_requested.emit()
	)
	UiKit.button(
			row,
			GameText.text("results.menu", "Main menu", {}),
			"",
			func() -> void: menu_requested.emit()
	)
	(_results.root as Control).set(&"default_focus", _results_next)


## Show the results. `results` comes from LevelResults.compute, `stats` from GameState.snapshot.
func show_results(results: Dictionary, stats: Dictionary) -> void:
	(
			_results_lines.kills as Label
	).text = (
			"%d%%  (%d/%d)"
			% [
				roundi(float(results.kill_ratio) * 100.0),
				int(stats.get("kills", 0)),
				int(stats.get("kills_total", 0)),
			]
	)
	(
			_results_lines.secrets as Label
	).text = (
			"%d%%  (%d/%d)"
			% [
				roundi(float(results.secret_ratio) * 100.0),
				int(stats.get("secrets", 0)),
				int(stats.get("secrets_total", 0)),
			]
	)
	(
			_results_lines.treasure as Label
	).text = (
			"%d%%  (%d/%d)"
			% [
				roundi(float(results.treasure_ratio) * 100.0),
				int(stats.get("treasure", 0)),
				int(stats.get("treasure_total", 0)),
			]
	)
	(
			_results_lines.time as Label
	).text = "%s / %s" % [_format_time(float(results.time)), _format_time(float(results.par_time))]
	(_results_lines.score as Label).text = str(int(results.score))
	(
			_results_rating.text
	) = GameText.text("results.rating", "Rating {rating}", { "rating": String(results.rating) })
	_breakdown.call(&"present", results)
	var has_next := bool(results.get("has_next", false))
	_results_final = bool(results.get("is_final", false))
	(
			_results_next.text
	) = (
			GameText.text("results.ending", "View ending", {}) if _results_final
			else GameText.text("results.next", "Next map", {})
	)
	_results_next.visible = has_next or _results_final
	(
			_results.root as Control
	).set(&"default_focus", _results_next if _results_next.visible else null)
	(_main.root as Control).hide()
	(_death.root as Control).hide()
	(_ending.root as Control).hide()
	(_results.root as Control).show()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _on_results_primary() -> void:
	if _results_final:
		ending_requested.emit()
	else:
		next_requested.emit()


func results_text() -> String:
	var parts: PackedStringArray = []
	for key in _results_lines:
		parts.append("%s=%s" % [key, (_results_lines[key] as Label).text])
	parts.append(_results_rating.text)
	return " | ".join(parts)


func results_primary_button() -> Button:
	return _results_next


func results_breakdown() -> Control:
	return _breakdown


# ---------- Ending ----------


func _build_ending() -> void:
	_ending = UiKit.modal(self, Color(0.0, 0.02, 0.05, 0.88), 760.0)
	var body: VBoxContainer = _ending.body
	body.add_theme_constant_override("separation", 12)
	_ending_title = UiKit.label(body, "", "Display", HORIZONTAL_ALIGNMENT_CENTER)
	_ending_title.add_theme_color_override("font_color", UiKit.color("positive"))
	_ending_subtitle = UiKit.label(body, "", "Title", HORIZONTAL_ALIGNMENT_CENTER)
	_ending_chapters = UiKit.label(body, "", "Accent", HORIZONTAL_ALIGNMENT_CENTER)
	_ending_ledger = EndingLedgerScene.instantiate() as VBoxContainer
	body.add_child(_ending_ledger)
	_ending_stats = UiKit.label(body, "", "Number", HORIZONTAL_ALIGNMENT_CENTER)
	_ending_stats.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_ending_stats.custom_minimum_size.x = 680
	_ending_note = UiKit.label(body, "", "Caption", HORIZONTAL_ALIGNMENT_CENTER)
	_ending_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_ending_note.custom_minimum_size.x = 680
	var row := UiKit.hbox(body, 16)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	(
			_ending_menu
	) = UiKit.button(
			row,
			GameText.text("ending.menu", "Main menu", {}),
			"PrimaryButton",
			func() -> void: menu_requested.emit()
	)
	(
			_ending_retry
	) = UiKit.button(
			row,
			GameText.text("ending.retry", "Replay the finale", {}),
			"",
			func() -> void: restart_requested.emit()
	)
	(_ending.root as Control).set(&"default_focus", _ending_menu)


## Final ending after chapter 4. `data` is assembled by GameRoot from its session ledger.
func show_ending(data: Dictionary) -> void:
	var chapters: int = int(data.get("chapters", 0))
	var chapters_total: int = int(data.get("chapters_total", 4))
	var hero: String = String(data.get("protagonist", ""))
	_ending_title.text = GameText.text("ending.title", "Connection cut · cyberspace falls silent", {})
	_ending_subtitle.text = GameText.text("ending.subtitle", "The last brainless posters stopped refreshing. You logged out of the purge.", {})
	_ending_chapters.text = GameText.text(
			"ending.chapters",
			"Progress {chapters}/{total} · operator {hero}",
			{
				"chapters": chapters,
				"total": chapters_total,
				"hero": hero,
			}
	)
	_ending_stats.text = GameText.text(
			"ending.stats",
			"Kills {kills} · secrets {secrets} · treasure {treasure} · score {score} · time {time}",
			{
				"kills": int(data.get("kills", 0)),
				"secrets": int(data.get("secrets", 0)),
				"treasure": int(data.get("treasure", 0)),
				"score": int(data.get("score", 0)),
				"time": _format_time(float(data.get("time", 0.0))),
			}
	)
	_ending_note.text = GameText.text("ending.note", "This isn't a victory speech. Just, for once, the feed lost a few mouths with no brains behind them.", {})
	_ending_ledger.call(&"present", data.get("chapters_detail", []))
	(_main.root as Control).hide()
	(_death.root as Control).hide()
	(_results.root as Control).hide()
	(_ending.root as Control).show()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func ending_text() -> String:
	return "\n".join(
			[
				_ending_title.text,
				_ending_subtitle.text,
				_ending_chapters.text,
				_ending_stats.text,
				_ending_note.text,
			]
	)


func ending_menu_button() -> Button:
	return _ending_menu


func ending_retry_button() -> Button:
	return _ending_retry


func ending_panel() -> Control:
	return _ending.get("panel", null) as Control


func ending_ledger() -> Control:
	return _ending_ledger
