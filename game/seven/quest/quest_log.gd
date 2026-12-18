extends Control
## A page inside the existing pause modal. Gameplay, the mission's waypoint
## selection, the input lock, and the resume command keep their original owners.

const PressSkin = preload("res://game/greyline/dials/press_skin.gd")
const GreyLine = preload("res://game/greyline/through/grey_line.gd")
const UiKit = preload("res://ui/ui_kit.gd")
const GOLD := Color("ffd491")
const Mark = preload("res://game/seven/insignia/spanwatch.gd")
const GUTTER: float = 24.0

var _tab: Button
var _hud: Control
var _panel: Control
var _settings: Control
var _regular_width: float
var _regular_sampling := OVERSAMPLING_WITH_SCALE_PARENT_NODE

@onready var _sheet: PanelContainer = $Sheet
@onready var _entry: Button = $OpenLog
@onready var _page: VBoxContainer = $Sheet/Page
@onready var _first: HBoxContainer = $Sheet/Page/Line/Stops/A
@onready var _second: HBoxContainer = $Sheet/Page/Line/Stops/B


func bind(hud: Control, tab: Button, panel: Control, settings: Control) -> void:
	_hud = hud
	_tab = tab
	_panel = panel
	_panel.resized.connect(_arrange, CONNECT_DEFERRED)
	_settings = settings
	_regular_width = panel.custom_minimum_size.x
	_regular_sampling = panel.oversampling_with_scale
	_tab.pressed.connect(_open_from_hud)
	PressSkin.fit(_entry, false, true)
	_entry.pressed.connect(_show_page)
	_settings.visibility_changed.connect(_sync_settings)
	get_parent().visibility_changed.connect(_sync_pause)
	# The touch layer updates device insets on the same resize notification.
	resized.connect(_arrange, CONNECT_DEFERRED)
	i18n.language_changed.connect(_refresh)
	$Sheet/Page/Header/Emblem.draw.connect(_emblem)
	$Sheet/Page/Rule.draw.connect(_rule)
	$Sheet/Page/Signature/Perforation.draw.connect(_perforation)
	_refresh()
	_sync_pause()


func _open_from_hud() -> void:
	if get_tree().paused or not _tab.is_visible_in_tree():
		return
	var entry: Node = get_tree().current_scene
	if (
			entry != null
			and entry.has_method(&"gameplay_input_blocked")
			and entry.call(&"gameplay_input_blocked")
	):
		return
	_hud.get_node("../..").pause()
	if is_visible_in_tree():
		_show_page()


func _sync_pause() -> void:
	# Entering another chapter or resuming never carries a previous page across.
	if _sheet.visible:
		_restore_menu()
	_sheet.hide()
	_entry.show()
	_sync_settings()


func _sync_settings() -> void:
	if _sheet.visible and _settings.visible:
		# Keep the modal's existing focus history, but no menu edge beside settings.
		_restore_menu()
	visible = not _tab.disabled and not _settings.visible
	if is_visible_in_tree():
		_refresh()
		_arrange()


func _restore_menu() -> void:
	_panel.scale = Vector2.ONE
	_panel.oversampling_with_scale = _regular_sampling
	_panel.pivot_offset = Vector2.ZERO
	_panel.custom_minimum_size.x = _regular_width
	UiKit.pin(_panel, PRESET_CENTER)


func _show_page() -> void:
	_entry.hide()
	_sheet.show()
	_refresh()
	_arrange()


func _arrange() -> void:
	if not is_visible_in_tree():
		return
	var safe: Vector4 = _hud.get_node("../TouchControls").safe_insets()
	var factor: float = 2.1 if size.y > size.x else 1.0
	_entry.pivot_offset = _entry.size * 0.5
	_entry.scale = Vector2.ONE * factor
	var top: float = safe.y + 8.0 + _entry.size.y * (factor - 1.0) * 0.5
	_entry.position.y = maxf(top, roundf((size.y - _panel.size.y) * 0.25 - _entry.size.y * 0.5))
	if not _sheet.visible:
		return
	var width: float = size.x - safe.x - safe.z - 54.0
	var centre := Vector2((safe.x - safe.z) * 0.5, (safe.y - safe.w) * 0.5)
	if size.y > size.x:
		_stack(centre, width, size.y - safe.y - safe.w)
		return
	_panel.scale = Vector2.ONE
	_sheet.scale = Vector2.ONE
	_panel.oversampling_with_scale = _regular_sampling
	_panel.pivot_offset = Vector2.ZERO
	_sheet.pivot_offset = Vector2.ZERO
	var menu: float = clampf(width - GUTTER - 712.0, 346.0, 424.0)
	var book: float = minf(768.0, width - GUTTER - menu)
	_panel.custom_minimum_size.x = menu
	_sheet.custom_minimum_size = Vector2(book, _panel.get_combined_minimum_size().y)
	UiKit.pin(_sheet, PRESET_CENTER, centre - Vector2((menu + GUTTER) * 0.5, 0))
	UiKit.pin(_panel, PRESET_CENTER, centre + Vector2((book + GUTTER) * 0.5, 0))


## Rotation while reading keeps the existing pause modal active. Stacking its
## controls preserves the size of the type and the hit area on a narrow screen.
func _stack(centre: Vector2, width: float, height: float) -> void:
	var book := Vector2(712, 580)
	var menu := Vector2(book.x, _panel.get_combined_minimum_size().y)
	var zoom: float = minf(width / book.x, (height - 48.0) / (book.y + GUTTER + menu.y))
	_sheet.custom_minimum_size = book
	_panel.custom_minimum_size.x = menu.x
	_sheet.pivot_offset = book * 0.5
	_panel.pivot_offset = menu * 0.5
	_sheet.scale = Vector2.ONE * zoom
	_panel.oversampling_with_scale = OVERSAMPLING_WITH_SCALE_ENABLED
	_panel.scale = _sheet.scale
	UiKit.pin(_sheet, PRESET_CENTER, centre - Vector2(0, (menu.y + GUTTER) * zoom * 0.5))
	UiKit.pin(_panel, PRESET_CENTER, centre + Vector2(0, (book.y + GUTTER) * zoom * 0.5))


func _refresh() -> void:
	_entry.text = i18n.text("quest.title", "Mission log", {})
	if not is_visible_in_tree():
		return
	# The text can flow in either direction. The sheet stays beside the menu.
	(
			_page.layout_direction
	) = LAYOUT_DIRECTION_RTL if i18n.language() == "ar" else LAYOUT_DIRECTION_LTR
	if not _sheet.visible:
		return
	var level: Node3D = _hud.objective.level
	if not is_instance_valid(level):
		return
	var mission: Node = level.get_node("Mission")
	_page.get_node("Header/Title").text = _entry.text
	_page.get_node("Signature/Author").text = i18n.text("quest.seven", "Seven's notes", {})
	# Re-evaluate the very same waypoint for a late language change during pause.
	var info: Dictionary = mission.objective_info()
	_page.get_node("Aim").text = info.text
	if level.level_id in [&"field_railyard", &"field_reliquary", &"field_dawn"]:
		_mail_run(GreyLine.IDS.find(level.level_id) + 1, mission)
	elif level.level_id == &"field_foundry":
		_page.get_node("Header/Chapter").text = i18n.text("train.second", "GREY LINE  02   /   FOUNDRY", {})
		_foundry(mission)
	else:
		_page.get_node("Header/Chapter").text = i18n.text("train.first", "GREY LINE  01   /   BELFRY", {})
		_belfry(mission)


func _mail_run(chapter: int, mission: Node) -> void:
	_page.get_node("Header/Chapter").text = GreyLine.badge(chapter)
	var done: String = i18n.text("quest.done", "Done", {})
	var waiting: String = i18n.text("quest.needed", "Pending", {})
	var route: String
	var note: String
	match chapter:
		3:
			var west: bool = mission.s1_thrown
			var east: bool = mission.s2_thrown
			_first.describe(&"high", i18n.text("quest.west", "West switch", {}), done if west else waiting, west)
			_second.describe(&"low", i18n.text("quest.east", "East switch", {}), done if east else waiting, east)
			route = i18n.text("quest.yardpath", "Run ahead to set either switch, or stay near the cart to speed it up. Clear nearby enemies if it breaks down.", {})
			if west and east:
				route = i18n.text("quest.yardlast", "Stay with the mail cart. The lift needs both the cart and its escort aboard.", {})
			note = i18n.text("quest.yardnote", "No stamps. No street names. A blue roof drawn in crayon is all I have to go on.", {})
		4:
			var held: bool = mission.core_taken
			var out: bool = mission.stage in [&"lever", &"open", &"won"]
			var progress: String = "%d%%" % floori(100.0 * maxf(0, mission.extract_progress))
			_first.describe(&"bell", i18n.text("quest.cylinder", "Cylinder", {}), done if held else progress, held)
			_second.describe(&"bridge", i18n.text("quest.freight", "Freight lift", {}), done if out else waiting, out)
			route = i18n.text("quest.archivepath", "Follow the grate down. The brake on the lower floor cuts the rush, but the lift will take longer.", {})
			if mission.stage == &"lever":
				route = i18n.text("quest.archivetop", "Pull the lever beside the grate. Wait for it to rise, then go back through the entry hall.", {})
			elif out:
				route = i18n.text("quest.archiveout", "The grate is up. Take the cylinder through the hall to the departure platform.", {})
			elif held:
				route = i18n.text("quest.archivelast", "Keep the voices safe. Clear the lift entrance and ride all the way back up.", {})
			note = i18n.text("quest.archivenote", "Two short knocks, then a long one. Her mother had a way to say she was home.", {})
		5:
			var playing: bool = mission.core_loaded
			var lowered: bool = mission.bridge_down
			_first.describe(&"bell", i18n.text("quest.cradle", "Voice cradle", {}), done if playing else waiting, playing)
			_second.describe(&"bridge", i18n.text("quest.drawbridge", "Drawbridge", {}), done if lowered else waiting, lowered)
			route = i18n.text("quest.dawnpath", "The west gallery leads to a counterweight. Release it before loading the cylinder for a faster crossing.", {})
			if mission.departed:
				route = i18n.text("quest.dawnride", "Everyone is aboard. Stay on the deck through the last turn to see the sunrise.", {})
			elif mission.lever_pulled:
				route = i18n.text("quest.dawnlast", "Once the bridge drops, stay on the rear deck until the train leaves.", {})
			elif playing:
				route = i18n.text("quest.dawnguard", "Clear the east guards. Use the tower lever and return to the rear deck.", {})
			note = i18n.text("quest.dawnnote", "She asked about my window. I promised her a ladder and a whole day in spring.", {})
	_page.get_node("Route").text = route
	_page.get_node("Note").text = note


func _belfry(mission: Node) -> void:
	var bridge: String = i18n.text("quest.lever", "Lever needed", {})
	if mission.phase == &"bridge":
		bridge = i18n.text("quest.rising", "Rising", {})
	elif mission.bridge_down:
		bridge = i18n.text("quest.linked", "Connected", {})
	var relay: String = i18n.text("quest.idle", "Offline", {})
	if mission.bell_rung:
		relay = i18n.text("quest.rung", "Bell rung", {})
	elif mission.phase == &"hold":
		relay = "%d%%" % floori(100.0 * mission.relay_progress)
	_first.describe(&"bridge", i18n.text("quest.bridge", "Bridge", {}), bridge, mission.bridge_down)
	_second.describe(&"bell", i18n.text("quest.bell", "Belfry relay", {}), relay, mission.bell_rung)
	var route: String = i18n.text("quest.gallery", "The lever at the end of the gallery raises the bridge to the belfry.", {})
	match mission.phase:
		&"bridge":
			route = i18n.text("quest.wait", "The winch is running. Go back to the bridge and wait for it to level out.", {})
		&"relay":
			route = i18n.text("quest.cross", "The bridge is up. Clear the far bank to activate the relay.", {})
		&"hold":
			route = i18n.text("quest.hold", "Stay by the relay to keep it charging. Clear the last attackers to ring the bell.", {})
		&"bell", &"clear":
			route = i18n.text("quest.rear", "The bell rang and the train got out. Hold the south bank and clear the way back.", {})
		&"exit":
			route = i18n.text("quest.exit", "The south bank is clear. Take the belfry back door to the next station.", {})
	_page.get_node("Route").text = route
	var note: String = i18n.text("quest.oath", "Water covers the platform. I must ring the bell and get all 47 people out.", {})
	if mission.bell_rung:
		note = i18n.text("quest.cover", "All 47 got away. I told them to go without me, but that kid saved me a seat.", {})
	elif mission.step >= mission.Step.RELAY:
		note = i18n.text("quest.window", "All 47 are waiting for the bell. One kid saved me a window seat.", {})
	_page.get_node("Note").text = note


func _foundry(mission: Node) -> void:
	for id: StringName in [&"high", &"low"]:
		var shut: bool = id in mission.shut_order
		var value: String = (
				i18n.text("quest.closed", "Shut", {}) if shut
				else i18n.text("quest.open", "Open", {})
		)
		if id == mission.active_valve:
			value = "%d%%" % floori(100.0 * mission.valves[id].progress)
		if id == &"high":
			_first.describe(id, i18n.text("quest.high", "High valve", {}), value, shut)
		else:
			_second.describe(id, i18n.text("quest.low", "Low valve", {}), value, shut)
	# Skipping a take can return control before a real mover is passable.
	var route: String = i18n.text("quest.choice", "Shut both valves. High first clears the steam. Low first raises the deck.", {})
	if mission.core_state == &"open":
		route = i18n.text("quest.home", "Coolant restored. The central door is open and the station is just beyond it.", {})
	elif mission.core_state == &"cooling":
		(
				route
		) = (
				i18n.text(
						"quest.door",
						"The core has cooled. Wait for the central door to finish opening.",
						{}
				) if mission.core_door.is_moving()
				else i18n.text("quest.cool", "Both lines are flowing. The central door will open when the core cools.", {})
		)
	elif &"high" in mission.shut_order:
		route = i18n.text("quest.steam", "The high valve stopped the steam. Cross the lower floor to the pump room side door.", {})
	elif &"low" in mission.shut_order:
		(
				route
		) = (
				i18n.text("quest.deck", "The low valve raised the deck. Climb it to the gantry and shut the high valve.", {}) if mission.deck.is_open()
				else i18n.text("quest.lift", "The low valve is shut. Wait for the deck to reach the gallery.", {})
		)
	_page.get_node("Route").text = route
	_page.get_node("Note").text = i18n.text("quest.seat", "I counted 47. That kid counted me, too. Passenger 48 has a train to catch.", {})


func _emblem() -> void:
	var mark: Control = $Sheet/Page/Header/Emblem
	Mark.imprint(mark, mark.size * 0.5, minf(mark.size.x, mark.size.y * 2.2))


func _rule() -> void:
	var line: Control = $Sheet/Page/Rule
	line.draw_line(Vector2(0, 2), Vector2(line.size.x, 2), Color(GOLD, 0.72), 1.5)
	for n in 3:
		var x: float = line.size.x - 36 - n * 8
		line.draw_line(Vector2(x, 7), Vector2(x + 5, -3), GOLD, 3.0, true)


func _perforation() -> void:
	var line: Control = $Sheet/Page/Signature/Perforation
	var y: float = floorf(line.size.y * 0.5)
	line.draw_dashed_line(Vector2(0, y), Vector2(line.size.x, y), Color(GOLD, 0.6), 1.5, 6)
