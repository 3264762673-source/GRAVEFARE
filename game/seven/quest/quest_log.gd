extends Control
## A page inside the existing pause modal. Gameplay, the mission's waypoint
## selection, the input lock, and the resume command keep their original owners.

const AdaptiveFrame = preload("res://game/hud/adaptive_frame.gd")
const PressSkin = preload("res://game/greyline/dials/press_skin.gd")
const GreyLine = preload("res://game/greyline/through/grey_line.gd")
const UiKit = preload("res://ui/ui_kit.gd")
const GOLD := Color("ffd491")
const Mark = preload("res://game/seven/insignia/spanwatch.gd")
const GUTTER: float = 24.0
const Story = preload("res://game/induction/last_train_story.gd")
const CALLS_PER_PAGE := 3

var _tab: Button
var _hud: Control
var _panel: Control
var _settings: Control
var _last_safe := Vector4.ZERO
var _received: Array[Story.Caption] = []
var _reading := false
var _expanded := false
@onready var _map: Button = $Sheet/Page/Plan/Map
@onready var _chart: Control = $Sheet/Page/Plan/Map/Chart
var _older := 0
var _regular_width: float
var _regular_sampling := OVERSAMPLING_WITH_SCALE_PARENT_NODE

@onready var _sheet: PanelContainer = $Sheet
@onready var _entry: Button = $OpenLog
@onready var _page: VBoxContainer = $Sheet/Page
@onready var _calls: RichTextLabel = $Sheet/Page/Calls
@onready var _radio: Button = $Sheet/Page/Signature/Radio
@onready var _earlier: Button = $Sheet/Page/Signature/Earlier
@onready var _later: Button = $Sheet/Page/Signature/Later
@onready var _number: Label = $Sheet/Page/Signature/Number
@onready var _first: HBoxContainer = $Sheet/Page/Line/Stops/A
@onready var _second: HBoxContainer = $Sheet/Page/Line/Stops/B


func _unhandled_key_input(event: InputEvent) -> void:
	if not _sheet.is_visible_in_tree() or not event is InputEventKey:
		return
	if event.pressed and not event.echo and event.keycode == KEY_M and not event.is_command_or_control_pressed() and not event.alt_pressed:
		get_viewport().set_input_as_handled()
		_hud.get_node("../..").resume()


func bind(hud: Control, tab: Button, panel: Control, settings: Control) -> void:
	_hud = hud
	_tab = tab
	_panel = panel
	_panel.resized.connect(_arrange, CONNECT_DEFERRED)
	_sheet.minimum_size_changed.connect(_arrange, CONNECT_DEFERRED)
	_settings = settings
	_regular_width = panel.custom_minimum_size.x
	_regular_sampling = panel.oversampling_with_scale
	_tab.pressed.connect(_open_from_hud)
	PressSkin.fit(_entry, false, true)
	_entry.pressed.connect(_show_page)
	for button: Button in [_radio, _earlier, _later]:
		PressSkin.fit(button, false, true, 3.0)
	_radio.pressed.connect(_toggle_calls)
	_map.pressed.connect(_toggle_map)
	_earlier.pressed.connect(_turn_calls.bind(1))
	_later.pressed.connect(_turn_calls.bind(-1))
	_settings.visibility_changed.connect(_sync_settings)
	get_parent().visibility_changed.connect(_sync_pause)
	# The touch layer updates device insets on the same resize notification.
	resized.connect(_arrange, CONNECT_DEFERRED)
	var frame_source: Node = _hud.get_node_or_null("../TouchControls")
	if frame_source != null and frame_source.has_signal(&"safe_frame_changed"):
		frame_source.connect(&"safe_frame_changed", _arrange, CONNECT_DEFERRED)
	GameText.language_changed.connect(_refresh)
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


func _process(_delta: float) -> void:
	# An inset change need not resize the canvas (notches, system bars).
	if _sheet.is_visible_in_tree() and _hud.get_node("../TouchControls").safe_insets() != _last_safe:
		_arrange()


func _sync_pause() -> void:
	set_process(false)
	# Entering another chapter or resuming never carries a previous page across.
	if _sheet.visible:
		_restore_menu()
	_sheet.hide()
	_expanded = false
	_received.clear()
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
	_reading = false
	_expanded = false
	_older = 0
	set_process(true)
	_entry.hide()
	_sheet.show()
	_refresh()
	_arrange()


func _arrange() -> void:
	if not is_visible_in_tree():
		return
	var pad: Control = _hud.get_node("../TouchControls")
	var safe: Vector4 = pad.safe_insets()
	var portrait: bool = pad.is_portrait()
	_last_safe = safe
	var frame := AdaptiveFrame.safe_rect(size, safe)
	var room := frame.size
	var factor: float = minf(2.0, room.y * 0.24 / 78.0) if portrait else minf(pad.interface_scale(), 1.14)
	_entry.pivot_offset = _entry.size * 0.5
	_entry.scale = Vector2.ONE * AdaptiveFrame.fit(room - Vector2(32, 16), _entry.size, factor)
	_entry.position = Vector2(frame.get_center().x - _entry.size.x * 0.5,
			safe.y + 8.0 + _entry.size.y * (_entry.scale.y - 1.0) * 0.5)
	if not _sheet.visible:
		return
	var available := room - Vector2(44, 24)
	var centre := frame.get_center() - size * 0.5
	var stacked := portrait or available.y > available.x * 1.02
	var preferred: float = pad.interface_scale()
	var minimum := maxf(342.0, _panel.get_minimum_size().x)
	var menu := clampf(available.x * 0.295, minimum, maxf(minimum, 416.0))
	var book := clampf(available.x - GUTTER - menu, 740.0, 1400.0)
	if stacked:
		book = clampf(available.x / 1.45, 760.0, 960.0)
		menu = book
	elif available.y > 800.0:
		# Leave some width to enlarge text and buttons on tablets.
		book = maxf(740.0, book / minf(preferred, 1.10))
	var height := clampf(available.y, 608.0, 760.0)
	if stacked:
		height = clampf(available.y * 0.46, 710.0, 940.0)
	var plan := Vector2(roundf(clampf(book * 0.45, 304.0, 650.0)), 172.0)
	if _expanded:
		plan = Vector2(0, 312)
	_map.custom_minimum_size = plan
	_panel.custom_minimum_size.x = roundf(menu)
	_sheet.custom_minimum_size = Vector2(roundf(book), roundf(height))
	# Measure after changes in language, map mode or pause button size. Pin
	# both controls from these same measurements so hit testing follows them.
	var page := _sheet.get_combined_minimum_size()
	var controls := _panel.get_combined_minimum_size()
	var total := Vector2(page.x + GUTTER + controls.x, maxf(page.y, controls.y))
	var axis := Vector2.RIGHT
	_panel.oversampling_with_scale = _regular_sampling
	if stacked:
		total = Vector2(maxf(page.x, controls.x), page.y + GUTTER + controls.y)
		axis = Vector2.DOWN
		preferred = 2.0
		_panel.oversampling_with_scale = OVERSAMPLING_WITH_SCALE_ENABLED
	var zoom := AdaptiveFrame.fit(available, total, preferred)
	_sheet.pivot_offset = page * 0.5
	_panel.pivot_offset = controls * 0.5
	_sheet.scale = Vector2.ONE * zoom
	_panel.scale = _sheet.scale
	UiKit.pin(_sheet, PRESET_CENTER, centre - axis * ((controls.dot(axis) + GUTTER) * zoom * 0.5))
	UiKit.pin(_panel, PRESET_CENTER, centre + axis * ((page.dot(axis) + GUTTER) * zoom * 0.5))


func _refresh() -> void:
	_entry.text = GameText.text("quest.title", "Mission map", {})
	if not is_visible_in_tree():
		return
	# The text can flow in either direction. The sheet stays beside the menu.
	(
			_page.layout_direction
	) = LAYOUT_DIRECTION_RTL if GameText.language() == "ar" else LAYOUT_DIRECTION_LTR
	if not _sheet.visible:
		return
	var level: Node3D = _hud.objective.level
	if not is_instance_valid(level):
		return
	var mission: Node = level.get_node("Mission")
	_received = mission.orders.transmission.received_captions()
	var chapter := GreyLine.IDS.find(level.level_id) + 1
	_page.get_node("Header/Chapter").text = "%02d   /   %s" % [chapter, GreyLine.chapter_name(chapter).to_upper()]
	_page.get_node("Signature/Author").text = GameText.text("quest.seven", "Seven's notes", {})
	# Re-evaluate the very same waypoint for a late language change during pause.
	var info: Dictionary = mission.objective_info()
	_page.get_node("Aim").text = info.text
	$Sheet/Page/Plan/Map/Chart.locate(level, info)
	if level.level_id in [&"field_railyard", &"field_reliquary", &"field_dawn"]:
		_mail_run(chapter, mission)
	elif level.level_id == &"field_foundry":
		_foundry(mission)
	else:
		_belfry(mission)
	_render_calls()


func _toggle_map() -> void:
	if _reading or not _sheet.is_visible_in_tree():
		return
	_expanded = not _expanded
	_render_calls()


func _toggle_calls() -> void:
	_expanded = false
	_reading = not _reading
	_older = 0
	_render_calls()


func _turn_calls(direction: int) -> void:
	_older += direction
	_render_calls()


# Keep the chapter and the current action visible in both views. Opening
# a map always shows the route first. Reading never replays combat audio.
func _render_calls() -> void:
	var pages := ceili(float(_received.size()) / CALLS_PER_PAGE)
	var title := GameText.text("quest.radio", "Radio log", {})
	_reading = _reading and pages > 0
	_radio.visible = pages > 0
	_radio.text = _entry.text if _reading else title
	_page.get_node("Header/Title").text = title if _reading else _entry.text
	_calls.visible = _reading
	_page.get_node("Aim").size_flags_vertical = SIZE_FILL
	$Sheet/Page/Plan.visible = not _reading
	$Sheet/Page/Signature.visible = not _expanded
	_map.size_flags_horizontal = SIZE_EXPAND_FILL if _expanded else SIZE_FILL
	_chart.expanded = _expanded
	_chart.queue_redraw()
	for part: Control in [$Sheet/Page/Line, $Sheet/Page/Plan/Route, $Sheet/Page/Signature/Author, $Sheet/Page/Note]:
		part.visible = not _reading and not _expanded
	for part: Control in [_earlier, _number, _later]:
		part.visible = _reading and pages > 1
	_arrange.call_deferred()
	if not _reading:
		return
	_older = clampi(_older, 0, pages - 1)
	_earlier.disabled = _older >= pages - 1
	_later.disabled = _older == 0
	_earlier.text = GameText.text("seven.earlier", "Previous", {})
	_later.text = GameText.text("seven.later", "Next", {})
	_number.text = "%d / %d" % [pages - _older, pages]
	# Group from the end so the most recent answer has its question above it.
	var end := _received.size() - CALLS_PER_PAGE * _older
	var start := maxi(0, end - CALLS_PER_PAGE)
	_calls.clear()
	for i in range(start, end):
		var entry := _received[i]
		if i > start:
			_calls.newline()
			_calls.newline()
		_calls.push_color(GOLD)
		_calls.add_text(entry.speaker + "   ")
		_calls.pop()
		_calls.add_text(entry.body)


func _mail_run(chapter: int, mission: Node) -> void:
	var done: String = GameText.text("quest.done", "Done", {})
	var waiting: String = GameText.text("quest.needed", "Pending", {})
	var route: String
	var note: String
	match chapter:
		3:
			var west: bool = mission.s1_thrown
			var east: bool = mission.s2_thrown
			_first.describe(&"high", GameText.text("quest.west", "West switch", {}), done if west else waiting, west)
			_second.describe(&"low", GameText.text("quest.east", "East switch", {}), done if east else waiting, east)
			route = GameText.text("quest.yardpath", "Set either switch first, or stay near the mail cart to speed it up. If it breaks down, clear nearby enemies so it can repair itself.", {})
			if west and east:
				route = GameText.text("quest.yardlast", "Stay with the mail cart. The lift needs both the cart and its escort aboard.", {})
			note = GameText.text("quest.yardnote", "Ellie's saving me the window seat. Better not keep her waiting.", {})
		4:
			var held: bool = mission.core_taken
			var out: bool = mission.stage in [&"lever", &"open", &"won"]
			var progress: String = "%d%%" % floori(100.0 * maxf(0, mission.extract_progress))
			_first.describe(&"bell", GameText.text("quest.cylinder", "Clearance cylinder", {}), done if held else progress, held)
			_second.describe(&"bridge", GameText.text("quest.freight", "Freight lift", {}), done if out else waiting, out)
			route = GameText.text("quest.archivepath", "Follow the grate down. The brake on the lower floor cuts the rush, but the lift will take longer.", {})
			if mission.stage == &"lever":
				route = GameText.text("quest.archivetop", "Pull the lever beside the grate. Wait for it to rise, then go back through the entry hall.", {})
			elif out:
				route = GameText.text("quest.archiveout", "The grate is up. Take the cylinder through the hall to the departure platform.", {})
			elif held:
				route = GameText.text("quest.archivelast", "Carry the clearance cylinder. Clear the lift and ride up.", {})
			note = GameText.text("quest.dispatch", "Lowbank pickup and garrison recovery canceled. An hour later, they told us to hold ten more minutes.", {}) if held else GameText.text("quest.archivenote", "The freight line is live. Eastgate still needs manual clearance.", {})
		5:
			var playing: bool = mission.core_loaded
			var lowered: bool = mission.bridge_down
			_first.describe(&"bell", GameText.text("quest.cradle", "Clearance reader", {}), done if playing else waiting, playing)
			_second.describe(&"bridge", GameText.text("quest.drawbridge", "Drawbridge", {}), done if lowered else waiting, lowered)
			route = GameText.text("quest.dawnpath", "Cross the yard to the reader. Drop the west counterweight to block the side door and lower the bridge 3 seconds faster.", {})
			if mission.departed:
				route = GameText.text("quest.dawnride", "Stay aboard. We're almost across.", {})
			elif mission.lever_pulled:
				route = GameText.text("quest.dawnlast", "Once the bridge drops, stay on the rear deck until the train leaves.", {})
			elif playing:
				route = GameText.text("quest.dawnguard", "Clear the east guards. Use the tower lever and return to the rear deck.", {})
			note = GameText.text("quest.dawnnote", "Nat parked the rear coach by the tower. I can see that broken window.", {})
	_page.get_node("Plan/Route").text = route
	_page.get_node("Note").text = note


func _belfry(mission: Node) -> void:
	var bridge: String = GameText.text("quest.lever", "Lever needed", {})
	if mission.phase == &"bridge":
		bridge = GameText.text("quest.rising", "Rising", {})
	elif mission.bridge_down:
		bridge = GameText.text("quest.linked", "Connected", {})
	var relay: String = GameText.text("quest.idle", "Offline", {})
	if mission.bell_rung:
		relay = GameText.text("quest.rung", "Bell rung", {})
	elif mission.phase == &"hold":
		relay = "%d%%" % floori(100.0 * mission.relay_progress)
	_first.describe(&"bridge", GameText.text("quest.bridge", "Bridge", {}), bridge, mission.bridge_down)
	_second.describe(&"bell", GameText.text("quest.bell", "Belfry relay", {}), relay, mission.bell_rung)
	var route: String = GameText.text("quest.gallery", "The lever at the end of the gallery raises the bridge to the belfry.", {})
	match mission.phase:
		&"bridge":
			route = GameText.text("quest.wait", "The winch is running. Go back to the bridge and wait for it to level out.", {})
		&"relay":
			route = GameText.text("quest.cross", "The bridge is up. Clear the far bank to activate the relay.", {})
		&"hold":
			route = GameText.text("quest.hold", "Stay by the relay to keep it charging. Clear the last attackers to ring the bell.", {})
		&"bell", &"clear":
			route = GameText.text("quest.rear", "The bell rang and the train got out. Hold the south bank and clear the way back.", {})
		&"exit":
			route = GameText.text("quest.exit", "The south bank is clear. Take the belfry back door to the next station.", {})
	_page.get_node("Plan/Route").text = route
	var note: String = GameText.text("quest.oath", "Water covers the platform. I must ring the bell and get all 47 people out.", {})
	if mission.bell_rung:
		note = GameText.text("quest.cover", "Forty-seven through. My turn to move.", {})
	elif mission.step >= mission.Step.RELAY:
		note = GameText.text("quest.window", "Seven of us held this line. Now it’s just me, and 47 people waiting for the bell.", {})
	_page.get_node("Note").text = note


func _foundry(mission: Node) -> void:
	for id: StringName in [&"high", &"low"]:
		var shut: bool = id in mission.shut_order
		var value: String = (
				GameText.text("quest.closed", "Shut", {}) if shut
				else GameText.text("quest.open", "Open", {})
		)
		if id == mission.active_valve:
			value = "%d%%" % floori(100.0 * mission.valves[id].progress)
		# Match the two paths seen from the foundry entrance.
		if id == &"low":
			_first.describe(id, GameText.text("quest.low", "Low valve", {}), value, shut)
		else:
			_second.describe(id, GameText.text("quest.high", "High valve", {}), value, shut)
	# The route changes only when a moving deck or door is passable.
	var route: String = GameText.text("quest.choice", "Either valve first. Low raises the deck. High clears the steam.", {})
	if mission.core_state == &"open":
		route = GameText.text("quest.home", "Through the center door. Nat is at the platform.", {})
	elif mission.core_state == &"cooling":
		(
				route
		) = (
				GameText.text(
						"quest.door",
						"The core has cooled. Wait for the central door to finish opening.",
						{}
				) if mission.core_door.is_moving()
				else GameText.text("quest.cool", "Both lines are flowing. The central door will open when the core cools.", {})
		)
	elif &"high" in mission.shut_order:
		route = GameText.text("quest.steam", "The high valve stopped the steam. Cross the lower floor to the pump room side door.", {})
	elif &"low" in mission.shut_order:
		(
				route
		) = (
				GameText.text("quest.deck", "The low valve raised the deck. Climb it to the gantry and shut the high valve.", {}) if mission.deck.is_open()
				else GameText.text("quest.lift", "The low valve is shut. Wait for the deck to reach the gallery.", {})
		)
	_page.get_node("Plan/Route").text = route
	_page.get_node("Note").text = GameText.text("quest.seat", "I counted 47. That kid counted me, too. Passenger 48 has a train to catch.", {})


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
