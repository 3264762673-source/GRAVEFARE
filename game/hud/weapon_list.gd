extends VBoxContainer
## Line-art weapon list (design.md HUD v2): three fixed rows (pistol / rifle / shotgun), owned
## firearms bright with magazine, chamber "+1" and reserve; unowned rows dim. The held row gets
## the dark gradient plate. While overclock runs the held row's magazine reads "∞".
## Presentation only: reads WeaponSystem.

const UiKit = preload("res://ui/ui_kit.gd")
const UiBox = preload("res://ui/ui_box.gd")

@export var number_color: Color = Color("#f0f9fb")
@export var chamber_color: Color = Color("#45e6fa")
@export var reserve_color: Color = Color("#b9cbd6")

var _rows: Array[Dictionary] = []
var _player: FpsPlayer
var _compact: bool = false
var _fire_pulse: Array[float] = [0.0, 0.0, 0.0]
var _switch_pulse: Array[float] = [0.0, 0.0, 0.0]


func _ready() -> void:
	set_process(true)
	_rows.clear()
	for i in 3:
		var row := get_node_or_null("Row%d" % (i + 1)) as Control
		if row == null:
			continue
		_rows.append({
			"root": row,
			"plate": row.get_node_or_null("Plate") as Control,
			"marker": row.get_node_or_null("Marker") as ColorRect,
			"icon": row.get_node_or_null("Icon") as TextureRect,
			"mag": row.get_node_or_null("Magazine") as Label,
			"chamber": row.get_node_or_null("Chamber") as Label,
			"reserve": row.get_node_or_null("Reserve") as Label,
		})
	_style_plates()


## Short ammo digit punch on each shot. Repeated fire adds a little, then caps.
func pulse_fire() -> void:
	var index := _current_row_index()
	if index < 0:
		return
	_fire_pulse[index] = minf(1.0, _fire_pulse[index] + 0.55)


## Fade/pop the newly held row after a weapon switch.
func play_switch() -> void:
	var index := _current_row_index()
	if index < 0:
		return
	_switch_pulse[index] = 1.0


func fire_pulse_strength() -> float:
	var strongest := 0.0
	for value in _fire_pulse:
		strongest = maxf(strongest, value)
	return strongest


func switch_pulse_strength() -> float:
	var strongest := 0.0
	for value in _switch_pulse:
		strongest = maxf(strongest, value)
	return strongest


func _current_row_index() -> int:
	if _player == null or _player.weapons.current == null:
		return -1
	var row_slots := [2, 4, 3]
	return row_slots.find(_player.weapons.current.slot)


func _process(delta: float) -> void:
	var active := false
	for i in _rows.size():
		if _fire_pulse[i] > 0.0:
			_fire_pulse[i] = maxf(0.0, _fire_pulse[i] - delta * 7.0)
			active = true
		if _switch_pulse[i] > 0.0:
			_switch_pulse[i] = maxf(0.0, _switch_pulse[i] - delta * 5.0)
			active = true
		_apply_row_motion(i)
	if active:
		queue_redraw()


func _apply_row_motion(index: int) -> void:
	if index < 0 or index >= _rows.size():
		return
	var row: Dictionary = _rows[index]
	var mag := row.mag as Label
	var chamber := row.chamber as Label
	var reserve := row.reserve as Label
	var icon := row.icon as TextureRect
	if mag == null:
		return
	var fire := _fire_pulse[index]
	var swap := _switch_pulse[index]
	mag.pivot_offset = mag.size * 0.5
	var pop := 1.0 + 0.13 * fire
	var enter := 0.86 + 0.14 * (1.0 - swap)
	mag.scale = Vector2.ONE * pop * enter
	var alpha := 1.0 - 0.72 * swap
	mag.modulate = Color(1.0, 0.86 + 0.14 * (1.0 - fire), 0.76 + 0.24 * (1.0 - fire), alpha)
	if chamber != null:
		chamber.modulate.a = alpha
	if reserve != null:
		reserve.modulate.a = alpha
	if icon != null:
		icon.modulate.a = alpha


func bind(new_player: FpsPlayer) -> void:
	_player = new_player
	refresh()


func apply_colors(new_number: Color, new_chamber: Color, new_reserve: Color) -> void:
	number_color = new_number
	chamber_color = new_chamber
	reserve_color = new_reserve
	_style_plates()
	refresh()


## Mobile: one row (the held firearm, or the last held gun while melee is out), aligned to the
## bottom edge so the compact list stays out of the button cluster.
func set_compact(value: bool) -> void:
	_compact = value
	alignment = BoxContainer.ALIGNMENT_END if _compact else BoxContainer.ALIGNMENT_BEGIN
	refresh()


func apply_typography(number_size: int, chamber_size: int, reserve_size: int) -> void:
	for row in _rows:
		(row.mag as Label).add_theme_font_size_override("font_size", number_size)
		(row.chamber as Label).add_theme_font_size_override("font_size", chamber_size)
		(row.reserve as Label).add_theme_font_size_override("font_size", reserve_size)


func refresh() -> void:
	if _player == null:
		return
	var weapons := _player.weapons
	var firearms := weapons.owned_firearms()
	var current_id: StringName = weapons.current.id if weapons.current != null else &""
	var display_id: StringName = current_id
	if _compact and (weapons.current == null or weapons.current.kind != WeaponData.Kind.FIREARM):
		var last := weapons.last_firearm()
		display_id = last.id if last != null else &""
	var infinite := bool(weapons.display_rounds().get("infinite", false))
	var by_slot := {}
	for data in firearms:
		# The three classic rows show the original guns; the arsenal chips cover the others.
		if data.id in [&"glock17", &"mp133", &"ak74n"]:
			by_slot[data.slot] = data
	# Rows are pistol / rifle / shotgun (design.md HUD v2); slots are Glock 2, MP-133 3, AK 4.
	var row_slots := [2, 4, 3]
	if _compact and display_id != &"" and not (display_id in [&"glock17", &"mp133", &"ak74n"]):
		# Compact mode: the held arsenal weapon uses the row of its slot family.
		var held_data := weapons.current if weapons.current != null and weapons.current.id == display_id else weapons.last_firearm()
		if held_data != null:
			by_slot[held_data.slot] = held_data
			row_slots = [held_data.slot, 4, 3] if held_data.slot not in [3, 4] else row_slots
	for i in _rows.size():
		var row: Dictionary = _rows[i]
		var data: WeaponData = by_slot.get(row_slots[i], null)
		var root := row.root as Control
		var plate := row.plate as Control
		var marker := row.marker as ColorRect
		var icon := row.icon as TextureRect
		var mag := row.mag as Label
		var chamber := row.chamber as Label
		var reserve := row.reserve as Label
		if _compact:
			root.visible = data != null and data.id == display_id
			if not root.visible:
				continue
		else:
			root.visible = true
		if plate != null:
			plate.visible = data != null and data.id == current_id
		if marker != null:
			marker.visible = data != null and data.id == current_id
			marker.color = chamber_color
		if data == null:
			root.modulate = Color(1, 1, 1, 0.34)
			mag.text = "—"
			chamber.text = ""
			reserve.text = ""
			mag.add_theme_color_override("font_color", number_color)
			chamber.add_theme_color_override("font_color", chamber_color)
			reserve.add_theme_color_override("font_color", reserve_color)
			if icon != null:
				icon.texture = UiKit.icon(_icon_for_slot(row_slots[i]), 56, Color("#f5f3f4"))
			continue
		var held := data.id == current_id
		root.modulate = Color.WHITE if held else Color(1, 1, 1, 0.45 if not _compact else 0.72)
		if icon != null:
			icon.texture = UiKit.icon(_icon_for_id(data.id), 56, Color("#f5f3f4"))
		var total: int = int(weapons.magazine.get(data.id, 0))
		var loaded: int = mini(total, data.magazine_size)
		var has_chamber: bool = data.chamber and total > data.magazine_size
		if infinite and data.id == current_id:
			mag.text = "∞"
			chamber.text = ""
		else:
			mag.text = str(loaded)
			chamber.text = "+1" if has_chamber else ""
		reserve.text = str(weapons.reserve_for(data.caliber)) if data.id == current_id else ""
		mag.add_theme_color_override("font_color", UiKit.token("danger") if loaded <= 3 and not infinite else number_color)
		chamber.add_theme_color_override("font_color", chamber_color)
		reserve.add_theme_color_override("font_color", reserve_color)


func current_weapon_id() -> StringName:
	if _player == null or _player.weapons.current == null:
		return &""
	return _player.weapons.current.id


func row_count() -> int:
	return _rows.size()


func is_compact() -> bool:
	return _compact


func row_visible(index: int) -> bool:
	if index < 0 or index >= _rows.size():
		return false
	return (_rows[index].root as Control).visible


func row_text(index: int) -> String:
	if index < 0 or index >= _rows.size():
		return ""
	return (_rows[index].mag as Label).text


func row_chamber_text(index: int) -> String:
	if index < 0 or index >= _rows.size():
		return ""
	return (_rows[index].chamber as Label).text


func row_reserve_text(index: int) -> String:
	if index < 0 or index >= _rows.size():
		return ""
	return (_rows[index].reserve as Label).text


func row_highlighted(index: int) -> bool:
	if index < 0 or index >= _rows.size():
		return false
	var plate := _rows[index].plate as Control
	return plate != null and plate.visible


func row_marker_visible(index: int) -> bool:
	if index < 0 or index >= _rows.size():
		return false
	var marker := _rows[index].marker as ColorRect
	return marker != null and marker.visible


func row_plate_outline_color(index: int) -> Color:
	if index < 0 or index >= _rows.size():
		return Color(0, 0, 0, 0)
	var plate := _rows[index].plate as Panel
	if plate == null:
		return Color(0, 0, 0, 0)
	var style := plate.get_theme_stylebox("panel")
	if style is UiBox:
		return (style as UiBox).outline_color
	return Color(0, 0, 0, 0)


func row_icon_size(index: int) -> Vector2:
	if index < 0 or index >= _rows.size():
		return Vector2.ZERO
	var icon := _rows[index].icon as TextureRect
	return icon.size if icon != null else Vector2.ZERO


func row_marker_color(index: int) -> Color:
	if index < 0 or index >= _rows.size():
		return Color(0, 0, 0, 0)
	var marker := _rows[index].marker as ColorRect
	return marker.color if marker != null else Color(0, 0, 0, 0)


func row_owned(index: int) -> bool:
	if index < 0 or index >= _rows.size() or _player == null:
		return false
	var row_slot: int = [2, 4, 3][index]
	for data in _player.weapons.owned_firearms():
		if data.slot == row_slot:
			return true
	return false


func _style_plates() -> void:
	for row in _rows:
		var plate := row.plate as Panel
		if plate == null:
			continue
		var style := UiKit.surface("surface", 3.0, 0.0)
		style.face_top = UiKit.token("hud_list_plate_top")
		style.face_bottom = UiKit.token("hud_list_plate_bottom")
		style.side_color = Color(0, 0, 0, 0)
		style.outline_color = Color(chamber_color, 0.82)
		style.outline_width = 1.2
		style.highlight_color = Color(chamber_color, 0.10)
		style.shadow_color = Color(0, 0, 0, 0)
		style.content_margin_left = 0
		style.content_margin_right = 0
		style.content_margin_top = 0
		style.content_margin_bottom = 0
		plate.add_theme_stylebox_override("panel", style)


static func _icon_for_id(id: StringName) -> String:
	var arsenal: Dictionary = {
		&"revolver": "wpn_revolver", &"dbs": "wpn_dbs", &"chaingun": "wpn_chaingun", &"plasma": "wpn_plasma",
		&"rail": "wpn_rail", &"rocket": "wpn_rocket", &"grenade": "wpn_grenade",
	}
	if arsenal.has(id):
		return String(arsenal[id])
	match id:
		&"ak74n":
			return "wpn_rifle"
		&"mp133":
			return "wpn_shotgun"
	return "wpn_pistol"


static func _icon_for_slot(slot: int) -> String:
	match slot:
		4:
			return "wpn_rifle"
		3:
			return "wpn_shotgun"
	return "wpn_pistol"
