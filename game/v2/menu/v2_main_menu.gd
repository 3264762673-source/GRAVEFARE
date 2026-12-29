extends "res://ui/ui_menu.gd"
## Direct access to the five Grey Line stops. The campaign rows are kept for
## legacy scenes and never share this set of progression state or ticket UI.

signal choice_made(choice: StringName)
## D-40: a playable row of the mission select page was confirmed (campaign index, 0-based).
signal mission_chosen(index: int)

const Line = preload("res://game/greyline/through/grey_line.gd")

const ROW_WIDTH: float = 454.0
const TITLE_WIDTH: float = 530.0
const SETTING_WIDTH: float = 238.0

## Banner slide time between rows, seconds.
@export var banner_slide_time: float = 0.12
## Banner height and horizontal span inside MenuArea (UI units; D40-MENUSKIN target: chevron from
## x 36, plate x 52..456, 60 high).
@export var banner_left: float = 36.0
@export var banner_width: float = 420.0
@export var banner_height: float = 60.0

@onready var induction_button: Button = %InductionButton
@onready var foundry_button: Button = %FoundryButton
@onready var yard_button: Button = %YardButton
@onready var registry_button: Button = %RegistryButton
@onready var dawn_button: Button = %DawnButton
@onready var start_button: Button = %StartButton
@onready var select_button: Button = %SelectButton
@onready var training_button: Button = %TrainingButton
@onready var settings_button: Button = %SettingsButton
@onready var recommend_tag: Control = %RecommendTag
@onready var banner: Control = %Banner
@onready var menu_area: Control = %MenuArea
@onready var mission_select: Control = %MissionSelect
@onready var _title_block: Control = $TitleBlock
@onready var _title: Label = %Title
@onready var _subtitle: Label = %Subtitle
@onready var _tag_label: Label = %TagLabel
@onready var _keys_confirm: Label = %KeysConfirm
@onready var _keys_select: Label = %KeysSelect
@onready var _version: Label = %Version

var training_recommended: bool = false
var _furnace_bookmark: bool
## D-40: name of the campaign mission "Start mission" continues; empty = no progress yet.
var continue_name: String = ""
var _banner_target: Control


func _ready() -> void:
	preload("res://ui/ui_kit.gd").ensure_confirm_buttons()
	super._ready()
	close_on_cancel = false
	%Keys.visible = not (OS.has_feature("mobile") or DisplayServer.is_touchscreen_available())
	var rows: Array[Button] = buttons()
	for index in rows.size():
		var button: Button = rows[index]
		button.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		button.focus_neighbor_top = button.get_path_to(rows[posmod(index - 1, rows.size())])
		button.focus_neighbor_bottom = button.get_path_to(rows[(index + 1) % rows.size()])
		button.focus_next = button.focus_neighbor_bottom
		button.focus_previous = button.focus_neighbor_top
		if button != settings_button:
			button.focus_neighbor_right = button.get_path_to(settings_button)
		else:
			button.focus_neighbor_left = button.get_path_to(induction_button)
		button.focus_entered.connect(_on_row_focused.bind(button))
		button.mouse_entered.connect(_on_row_hovered.bind(button))
	induction_button.pressed.connect(func() -> void: choice_made.emit(&"induction"))
	foundry_button.pressed.connect(func() -> void: choice_made.emit(&"foundry"))
	yard_button.pressed.connect(func() -> void: choice_made.emit(&"yard"))
	registry_button.pressed.connect(func() -> void: choice_made.emit(&"registry"))
	dawn_button.pressed.connect(func() -> void: choice_made.emit(&"dawn"))
	settings_button.pressed.connect(func() -> void: choice_made.emit(&"settings"))
	mission_select.connect(&"back_requested", close_mission_select)
	mission_select.connect(&"mission_chosen", func(index: int) -> void: mission_chosen.emit(index))
	mission_select.hide()
	%LogButton.pressed.connect(_open_log)
	%LogButton.focus_neighbor_right = %LogButton.get_path_to(settings_button)
	settings_button.focus_neighbor_left = settings_button.get_path_to(%LogButton)
	%LogButton.focus_neighbor_left = %LogButton.get_path_to(induction_button)
	# The page never outlives the menu: hiding the menu returns it to the list.
	visibility_changed.connect(func() -> void:
		if not visible:
			close_mission_select(false)
			$RouteLog.hide()
	)
	menu_area.resized.connect(_snap_banner)
	recommend_tag.minimum_size_changed.connect(_fit_recommendation)
	# Rows move when the list re-sorts (tag shown, language or window change): follow them.
	(start_button.get_parent().get_parent() as Container).sort_children.connect(_snap_banner)
	visibility_changed.connect(_snap_banner)
	visibility_changed.connect(_apply_responsive_layout, CONNECT_DEFERRED)
	GameText.language_changed.connect(refresh_text)
	refresh_text()
	set_training_recommended(training_recommended)
	get_viewport().size_changed.connect(_apply_responsive_layout)
	var frame_source: Node = get_node_or_null("../../../HudLayer/TouchControls")
	if frame_source != null and frame_source.has_signal(&"safe_frame_changed"):
		frame_source.connect(&"safe_frame_changed", _apply_responsive_layout, CONNECT_DEFERRED)
	_apply_responsive_layout()


## Fit a single engraved column in the safe area. Canvas stretch usually gives us
## at least 720 logical units. Preserve its proportions in unscaled small windows too.
func _apply_responsive_layout() -> void:
	if _title_block == null or menu_area == null or not is_inside_tree():
		return
	var touch: Control = get_node_or_null("../../../HudLayer/TouchControls")
	var safe: Vector4 = touch.safe_insets() if touch != null else Vector4.ZERO
	var preferred: float = touch.interface_scale() if touch != null else 1.0
	var mobile: bool = touch != null and touch._touch_enabled()
	%Keys.visible = not mobile
	var screen := get_viewport_rect().size
	var room := (screen - Vector2(safe.x + safe.z, safe.y + safe.w)).max(Vector2.ONE)
	var tall := room.y > room.x * 1.04
	var mid := safe.x + room.x * 0.5
	var settings: Control = $SettingsRow
	var log_button: Button = %LogButton
	var gear_width := maxf(SETTING_WIDTH, settings_button.get_minimum_size().x + 42.0)
	settings_button.custom_minimum_size.x = gear_width
	settings.size.x = gear_width
	log_button.size.x = maxf(228.0, log_button.get_minimum_size().x)
	var row_width := gear_width + log_button.size.x + 14.0
	var head := minf(preferred * (1.6 if tall else 1.0), (room.x - 48.0) / row_width)
	var right := screen.x - safe.z - 28.0
	var bar_right := mid + row_width * head * 0.5 if tall else right
	settings.scale = Vector2.ONE * head
	log_button.scale = settings.scale
	settings.position = Vector2(bar_right - gear_width * head, safe.y + 16.0 * head)
	log_button.position = Vector2(bar_right - row_width * head, settings.position.y)
	# Keep the chapter targets as large as the short edge permits. The title and
	# toolbar have separate budgets so translations cannot shrink the whole page.
	var list_width := maxf(560.0, induction_button.custom_minimum_size.x + 106.0)
	var title_width := maxf(TITLE_WIDTH, _title_block.get_combined_minimum_size().x)
	var top_room := (head * 104.0) if tall else 0.0
	var bottom_room := 64.0 if not tall else 112.0
	var unit := minf(preferred * (1.70 if tall else 1.0), minf((room.x - 32.0) / list_width, (room.y - top_room - bottom_room) / 606.0))
	unit = maxf(unit, 0.25)
	var title_margin := 12.0 if tall else 38.0
	var title_room := room.x - 24.0 if tall else log_button.position.x - safe.x - title_margin - 16.0
	var title_unit := minf(0.87 * unit, title_room / title_width)
	title_unit = maxf(title_unit, 0.28)
	var cap_height := 218.0 * title_unit
	var stack := cap_height + 416.0 * unit
	var top := safe.y + top_room + (room.y - top_room - bottom_room - stack) * 0.5
	_title_block.scale = Vector2.ONE * title_unit
	_title_block.size = Vector2(title_width, 0.0)
	_title_block.position = Vector2(mid - title_width * title_unit * 0.5 if tall else safe.x + title_margin, top + 76.0 * title_unit)
	menu_area.scale = Vector2.ONE * unit
	menu_area.position = Vector2(mid - list_width * unit * 0.5 if tall else safe.x + 2.0, top + cap_height)
	var footer: Control = $Footer
	var foot := minf(head, 1.7 if tall else 1.08)
	footer.scale = Vector2.ONE * foot
	footer.position = Vector2(safe.x + 32.0, screen.y - safe.w - 44.0 * foot)
	footer.size = Vector2((right - footer.position.x) / foot, 33.0)
	$FooterLine.offset_left = footer.position.x
	$FooterLine.offset_right = right - screen.x
	$FooterLine.offset_bottom = -safe.w - 52.0 * foot
	$FooterLine.offset_top = $FooterLine.offset_bottom - 1.0
	if $RouteLog.visible:
		$RouteLog.fit_safe_frame(safe)
	_snap_banner.call_deferred()


func buttons() -> Array[Button]:
	return [induction_button, foundry_button, yard_button, registry_button, dawn_button, settings_button]


## D-40: show the mission select page in place of the title and list.
func open_mission_select() -> void:
	_title_block.hide()
	menu_area.hide()
	$SettingsRow.hide()
	mission_select.show()


## Back from the mission select page; `focus_row` puts the focus back on the Mission select row.
func close_mission_select(focus_row: bool = true) -> void:
	if mission_select == null or not mission_select.visible:
		return
	mission_select.hide()
	_title_block.show()
	menu_area.show()
	$SettingsRow.show()
	if focus_row and is_visible_in_tree() and is_top():
		select_button.grab_focus()
	_snap_banner()


func mission_select_open() -> bool:
	return mission_select != null and mission_select.is_visible_in_tree()


## D-40: campaign state from the game root. `entries` go to the select page (see
## v2_mission_select.gd set_entries); `next_name` non-empty turns Start mission into
## "继续战役 · <next_name>".
func set_campaign(entries: Array[Dictionary], next_name: String) -> void:
	continue_name = next_name
	mission_select.call(&"set_entries", entries)
	refresh_text()


## The recommendation shares the first button's hit area, including on wide English text.
func _fit_recommendation() -> void:
	var width: float = induction_button.get_minimum_size().x
	if recommend_tag.visible:
		width += 18.0 + recommend_tag.get_combined_minimum_size().x
	# Keep all five plates aligned. Reserve the lock stamp on the last three.
	width = maxf(ROW_WIDTH, ceilf(width) + 56.0)
	width = maxf(width, foundry_button.get_minimum_size().x + 8.0)
	for row: Button in [yard_button, registry_button, dawn_button]:
		width = maxf(width, row.get_minimum_size().x + 48.0)
	for row: Button in [induction_button, foundry_button, yard_button, registry_button, dawn_button]:
		row.custom_minimum_size.x = ceilf(width)
	_apply_responsive_layout()
	_snap_banner.call_deferred()


func show_checkpoint(held: bool) -> void:
	if held == _furnace_bookmark:
		return
	_furnace_bookmark = held
	refresh_text()


func set_training_recommended(on: bool) -> void:
	training_recommended = on
	if recommend_tag == null:
		return
	recommend_tag.visible = on and ($RouteLog.profile == null or ($RouteLog.profile.route_stamps & 3) == 0)
	_fit_recommendation()
	default_focus = induction_button
	if is_visible_in_tree() and is_top():
		default_focus.grab_focus()
	_snap_banner()


func refresh_text() -> void:
	preload("res://client/ui_fonts.gd").refresh_menu(theme)
	_apply_responsive_layout.call_deferred()
	induction_button.text = GameText.text("train.menu.one", "01   Belfry", {})
	foundry_button.text = GameText.text("train.menu.two", "02   Foundry", {})
	if _furnace_bookmark:
		foundry_button.text = GameText.text("ticket.pickup", "02   Foundry  ·  Resume", {})
	for index in range(2, 5):
		buttons()[index].text = "%02d   %s" % [index + 1, Line.chapter_name(index + 1)]
	_title.text = GameText.text("rail.edition", "LAST TRAIN OUT", {})
	_subtitle.text = GameText.text("rail.oath", "GREY LINE", {})
	if continue_name.is_empty():
		start_button.text = GameText.text("train.menu.legacy", "Original campaign", {})
	else:
		start_button.text = GameText.text("v2.campaign.continue", "Continue campaign · {name}", {"name": continue_name})
	select_button.text = GameText.text("v2.campaign.select", "Mission select", {})
	training_button.text = GameText.text("v2.menu.training", "Recruit Training", {})
	%LogButton.text = GameText.text("log.open", "Route log", {})
	settings_button.text = GameText.text("v2.menu.settings", "Settings", {})
	_tag_label.text = GameText.text("rail.first", "Start here", {})
	_fit_recommendation.call_deferred()
	# Footer: [Enter] confirm · [↑][↓] select; the key caps keep the key names untranslated.
	_keys_confirm.text = GameText.text("v2.menu.keys_confirm", "Confirm", {})
	_keys_select.text = GameText.text("v2.menu.keys_select", "Select", {})
	_version.text = GameText.text(
			"v2.menu.version",
			"v{version}",
			{"version": str(ProjectSettings.get_setting("application/config/version", "0.0.0"))}
	)


## The row the banner currently marks (focused, else the default row).
func selected_button() -> Button:
	return _banner_target as Button


func _on_row_hovered(button: Button) -> void:
	if is_visible_in_tree() and is_top() and not button.has_focus():
		button.grab_focus(true)


func _on_row_focused(button: Button) -> void:
	for row: Button in buttons():
		row.illuminate(row == button)
	_banner_target = button
	var target := _banner_rect_for(button)
	banner.set(&"banner_rect", target)


func _snap_banner() -> void:
	if banner == null:
		return
	var owner_now := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	var target: Control = owner_now if owner_now in buttons() else default_focus
	if target == null:
		target = induction_button
	for row: Button in buttons():
		row.illuminate(row == target)
	_banner_target = target
	banner.set(&"banner_rect", _banner_rect_for(target))


## Banner rectangle (MenuArea coordinates) centred on a row's button; it grows to cover a long row
## such as "继续战役 · 钟楼断讯".
func _banner_rect_for(button: Control) -> Rect2:
	var relative: Vector2 = menu_area.get_global_transform().affine_inverse() * button.global_position
	var row_rect := Rect2(relative, button.size)
	var y := row_rect.get_center().y - banner_height * 0.5
	var width := maxf(banner_width, row_rect.end.x - banner_left + 40.0)
	return Rect2(banner_left, y, width, banner_height)


func bind_route(profile: GameSettings) -> void:
	$RouteLog.profile = profile
	if profile.route_stamps & 3:
		recommend_tag.hide()


func _open_log() -> void:
	var touch: Control = get_node_or_null("../../../HudLayer/TouchControls")
	$RouteLog.present(touch.safe_insets() if touch != null else Vector4.ZERO)
