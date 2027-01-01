extends "res://ui/ui_menu.gd"
## D-40 mission select page (docs/design_v2.md §15.2): same look as the V2 main menu (title
## top-left, vertical list with the oxblood banner behind the focused row). One row per campaign
## mission with its best time; locked missions are greyed with "完成上一关解锁", missions whose
## scene is not in this build show "制作中". Lives inside V2MainMenu.tscn so the hall backdrop stays;
## the main menu swaps its own list for this page. Esc or the Back row emits `back_requested`.

signal mission_chosen(index: int)
signal back_requested()

@export var banner_slide_time: float = 0.12
@export var banner_left: float = 32.0
@export var banner_width: float = 500.0
@export var banner_height: float = 58.0

## Last entries from set_entries (see there); kept so a language change can refresh in place.
var _entries: Array[Dictionary] = []
var _banner_tween: Tween
var _banner_target: Control
## D43-UI: last applied layout mode (false = authored 720p values).
var _compact: bool = false

@onready var _title_block: Control = $TitleBlock
@onready var _area: Control = $SelectArea
@onready var back_button: Button = %BackButton
@onready var banner: Control = %SelectBanner
@onready var menu_area: Control = %SelectArea
@onready var _title: Label = %SelectTitle
@onready var _subtitle: Label = %SelectSubtitle
@onready var _rows: Array[Button] = [%Mission1, %Mission2, %Mission3, %Mission4, %Mission5]
@onready var _infos: Array[Label] = [%Info1, %Info2, %Info3, %Info4, %Info5]


static func format_time(seconds: float) -> String:
	return "%d:%02d" % [int(seconds) / 60, int(seconds) % 60]


func _ready() -> void:
	super._ready()
	close_on_cancel = false
	cancelled.connect(func() -> void: back_requested.emit())
	for i in _rows.size():
		var row: Button = _rows[i]
		row.pressed.connect(_on_row_pressed.bind(i))
	for button: Button in all_buttons():
		button.focus_entered.connect(_on_row_focused.bind(button))
		button.mouse_entered.connect(_on_row_hovered.bind(button))
	back_button.pressed.connect(func() -> void: back_requested.emit())
	menu_area.resized.connect(_snap_banner)
	(back_button.get_parent().get_parent() as Container).sort_children.connect(_snap_banner)
	visibility_changed.connect(_snap_banner)
	GameText.language_changed.connect(refresh_text)
	refresh_text()
	get_viewport().size_changed.connect(_apply_responsive_layout)
	_apply_responsive_layout()


## D43-UI: same compact band as the main menu, for the 844x390 phone-landscape page. Six 50 px
## rows under a 131 px title overflowed there; compact uses 46 px rows under a 40 px title.
func _apply_responsive_layout() -> void:
	if _title_block == null or _area == null:
		return
	var compact := get_viewport_rect().size.y < 520.0
	if compact == _compact:
		return
	_compact = compact
	_title_block.offset_left = 28.0 if compact else 64.0
	_title_block.offset_right = 28.0 if compact else 64.0
	_title_block.offset_top = 14.0 if compact else 80.0
	_title_block.offset_bottom = _title_block.offset_top
	if compact:
		_title.add_theme_font_size_override("font_size", 40)
		_subtitle.add_theme_font_size_override("font_size", 14)
		for row: Button in all_buttons():
			row.custom_minimum_size.y = 46.0
		banner_height = 46.0
		banner_left = 30.0
		banner_width = 460.0
		_area.set_anchors_preset(Control.PRESET_TOP_LEFT)
		_area.offset_left = 0.0
		_area.offset_right = 600.0
		_area.offset_top = 86.0
		_area.offset_bottom = 372.0
	else:
		_title.remove_theme_font_size_override("font_size")
		_subtitle.remove_theme_font_size_override("font_size")
		for row: Button in all_buttons():
			row.custom_minimum_size.y = 50.0
		banner_height = 58.0
		banner_left = 32.0
		banner_width = 500.0
		_area.set_anchors_preset(Control.PRESET_CENTER_LEFT)
		_area.offset_left = 0.0
		_area.offset_right = 600.0
		_area.offset_top = -132.0
		_area.offset_bottom = 180.0
	_area.grow_vertical = Control.GROW_DIRECTION_BOTH
	_snap_banner.call_deferred()


## Mission rows followed by the Back row.
func all_buttons() -> Array[Button]:
	var result: Array[Button] = _rows.duplicate()
	result.append(back_button)
	return result


func mission_button(index: int) -> Button:
	return _rows[index] if index >= 0 and index < _rows.size() else null


func info_text(index: int) -> String:
	return _infos[index].text if index >= 0 and index < _infos.size() else ""


## Entries, in campaign order: {number: int, name: String, available: bool, unlocked: bool,
## best: float (seconds, < 0 = none)}. A row is playable only when available and unlocked.
func set_entries(entries: Array[Dictionary]) -> void:
	_entries = entries.duplicate(true)
	refresh_text()


func refresh_text() -> void:
	_title.text = GameText.text("v2.campaign.select_title", "Mission select", {})
	_subtitle.text = GameText.text("v2.campaign.select_subtitle", "MISSION SELECT", {})
	back_button.text = GameText.text("v2.campaign.back", "Back", {})
	var playable: Array[Button] = []
	for i in _rows.size():
		var row: Button = _rows[i]
		var info: Label = _infos[i]
		var has_entry := i < _entries.size()
		row.get_parent().visible = has_entry
		if not has_entry:
			continue
		var entry: Dictionary = _entries[i]
		var ok := bool(entry.get("available", false)) and bool(entry.get("unlocked", false))
		row.text = GameText.text(
				"v2.campaign.select_row",
				"{n} · {name}",
				{ "n": int(entry.get("number", i + 1)), "name": String(entry.get("name", "")) }
		)
		row.disabled = not ok
		row.focus_mode = Control.FOCUS_ALL if ok else Control.FOCUS_NONE
		if not bool(entry.get("available", false)):
			info.text = GameText.text("v2.campaign.in_production", "In production", {})
		elif not bool(entry.get("unlocked", false)):
			info.text = GameText.text("v2.campaign.locked", "Clear the previous mission to unlock", {})
		elif float(entry.get("best", -1.0)) > 0.0:
			(
					info.text
			) = GameText.text(
					"v2.campaign.best",
					"Best {time}",
					{ "time": format_time(float(entry.get("best", 0.0))) }
			)
		else:
			info.text = GameText.text("v2.campaign.not_cleared", "Not cleared", {})
		if ok:
			playable.append(row)
	playable.append(back_button)
	# Wrap ↑↓ through the playable rows only (locked rows take no focus).
	for i in playable.size():
		var b: Button = playable[i]
		b.focus_neighbor_top = b.get_path_to(playable[(i - 1 + playable.size()) % playable.size()])
		b.focus_neighbor_bottom = b.get_path_to(playable[(i + 1) % playable.size()])
	default_focus = playable[playable.size() - 2] if playable.size() > 1 else back_button
	_snap_banner()


func selected_button() -> Button:
	return _banner_target as Button


func _on_row_pressed(index: int) -> void:
	if index < _entries.size() and not _rows[index].disabled:
		mission_chosen.emit(index)


func _on_row_hovered(button: Button) -> void:
	if is_visible_in_tree() and is_top() and not button.disabled and not button.has_focus():
		button.grab_focus(true)


func _on_row_focused(button: Button) -> void:
	_banner_target = button
	var target := _banner_rect_for(button)
	if _banner_tween != null:
		_banner_tween.kill()
	if not is_visible_in_tree() or banner_slide_time <= 0.0:
		banner.set(&"banner_rect", target)
		return
	_banner_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_banner_tween.tween_property(banner, ^"banner_rect", target, banner_slide_time)


func _snap_banner() -> void:
	if banner == null or not is_inside_tree():
		return
	var owner_now := get_viewport().gui_get_focus_owner()
	var target: Control = default_focus
	if owner_now is Button and all_buttons().has(owner_now):
		target = owner_now
	if target == null:
		target = back_button
	_banner_target = target
	banner.set(&"banner_rect", _banner_rect_for(target))


func _banner_rect_for(button: Control) -> Rect2:
	var row_rect := Rect2(button.global_position - menu_area.global_position, button.size)
	var y := row_rect.get_center().y - banner_height * 0.5
	return Rect2(banner_left, y, banner_width, banner_height)
