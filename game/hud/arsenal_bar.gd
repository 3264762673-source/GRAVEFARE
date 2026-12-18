extends Control
## D-29 weapon chips + flow meter. One round chip per owned weapon (icon, magazine, reserve on
## the held one); the held chip is lifted and ringed in its archetype colour. Below, five pips
## show the current flow chain with a draining timer ring. Touch mode lets a tap pick a weapon.
## Presentation only: reads WeaponSystem and FlowSystem, selects through select_weapon_id().

const UiKit = preload("res://ui/ui_kit.gd")

const ARCH_COLOR: Dictionary = {
	&"blood": Color("#ff3b4e"), &"marksman": Color("#45e6fa"),
	&"barrage": Color("#ffb43a"), &"demolition": Color("#ff7a2a"),
}
const ICON_FOR: Dictionary = {
	&"axe": "wpn_axe", &"laser_axe": "wpn_axe", &"chainsaw": "wpn_chainsaw", &"glock17": "wpn_pistol",
	&"revolver": "wpn_revolver", &"mp133": "wpn_shotgun", &"dbs": "wpn_dbs", &"ak74n": "wpn_rifle",
	&"chaingun": "wpn_chaingun", &"plasma": "wpn_plasma", &"rail": "wpn_rail", &"rocket": "wpn_rocket",
	&"grenade": "wpn_grenade",
}

@export var chip_size: float = 44.0
@export var chip_gap: float = 6.0
@export var columns: int = 6
@export var base_color: Color = Color(0.02, 0.03, 0.05, 0.78)
@export var ring_color: Color = Color(1, 1, 1, 0.22)

var weapons: WeaponSystem
var flow: FlowSystem
var touch_mode: bool = false
var _chips: Array[Dictionary] = []
var _switch_pulse: float = 0.0
var _fire_pulse: float = 0.0
var _flow_pulse: float = 0.0
var _last_stacks: int = 0
var _tween_scale: float = 1.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	CombatEvents.weapon_fired.connect(func(_id: StringName, _m: Transform3D) -> void: _fire_pulse = 1.0)
	CombatEvents.weapon_switched.connect(func(_id: StringName) -> void: _switch_pulse = 1.0)


func bind(new_weapons: WeaponSystem, new_flow: FlowSystem) -> void:
	var first_bind: bool = weapons != new_weapons
	weapons = new_weapons
	flow = new_flow
	if first_bind:
		weapons.weapon_given.connect(func(_d: WeaponData, _n: bool) -> void: _rebuild())
		weapons.ammo_changed.connect(queue_redraw)
		weapons.weapon_changed.connect(func(_d: WeaponData) -> void: queue_redraw())
		flow.flow_changed.connect(_on_flow_changed)
	_rebuild()


func set_touch_mode(enabled: bool) -> void:
	touch_mode = enabled
	mouse_filter = Control.MOUSE_FILTER_STOP if enabled else Control.MOUSE_FILTER_IGNORE


func set_layout(size: float, gap: float, cols: int) -> void:
	chip_size = size
	chip_gap = gap
	columns = cols
	_rebuild()


func chip_count() -> int:
	return _chips.size()


func chip_id(index: int) -> StringName:
	return _chips[index].id if index >= 0 and index < _chips.size() else &""


func chip_rect(index: int) -> Rect2:
	return _chips[index].rect if index >= 0 and index < _chips.size() else Rect2()


func flow_stacks() -> int:
	return flow.stacks if flow != null else 0


func _on_flow_changed(_archetype: StringName, stacks: int) -> void:
	if stacks > _last_stacks:
		_flow_pulse = 1.0
	_last_stacks = stacks
	queue_redraw()


func _rebuild() -> void:
	_chips.clear()
	if weapons == null:
		return
	var index: int = 0
	for data in weapons.owned:
		var col: int = index % columns
		var row: int = index / columns
		var rect := Rect2(Vector2(col, row) * (chip_size + chip_gap), Vector2(chip_size, chip_size))
		_chips.append({"id": data.id, "data": data, "rect": rect})
		index += 1
	var rows: int = maxi(1, int(ceil(float(_chips.size()) / float(columns))))
	custom_minimum_size = Vector2(columns * (chip_size + chip_gap), rows * (chip_size + chip_gap) + 26.0)
	queue_redraw()


func _process(delta: float) -> void:
	_switch_pulse = maxf(0.0, _switch_pulse - delta * 4.5)
	_fire_pulse = maxf(0.0, _fire_pulse - delta * 8.0)
	_flow_pulse = maxf(0.0, _flow_pulse - delta * 3.0)
	if _switch_pulse > 0.0 or _fire_pulse > 0.0 or _flow_pulse > 0.0 or (flow != null and flow.time_left > 0.0):
		queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if not touch_mode or weapons == null:
		return
	var pos := Vector2.ZERO
	if event is InputEventScreenTouch and event.pressed:
		pos = event.position
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		pos = event.position
	else:
		return
	for chip in _chips:
		if (chip.rect as Rect2).grow(chip_gap * 0.5).has_point(pos):
			weapons.select_weapon_id(chip.id)
			accept_event()
			return


func _draw() -> void:
	if weapons == null:
		return
	var held: StringName = weapons.current.id if weapons.current != null else &""
	for chip in _chips:
		var data: WeaponData = chip.data
		var rect: Rect2 = chip.rect
		var is_held: bool = data.id == held
		var color: Color = ARCH_COLOR.get(data.archetype, Color.WHITE)
		var center := rect.get_center()
		var radius := rect.size.x * 0.5
		if is_held:
			center.y -= 3.0 * (1.0 - _switch_pulse * 0.3)
			radius *= 1.0 + 0.1 * _fire_pulse + 0.14 * _switch_pulse
		draw_circle(center, radius, base_color)
		draw_arc(center, radius, 0.0, TAU, 40, Color(color, 1.0 if is_held else 0.45), 2.6 if is_held else 1.4, true)
		if is_held:
			draw_arc(center, radius + 3.0, 0.0, TAU, 40, Color(color, 0.25 + 0.4 * _fire_pulse), 1.2, true)
		var icon := UiKit.icon(String(ICON_FOR.get(data.id, "wpn_pistol")), int(radius * 1.15), Color.WHITE)
		var tint := Color(1, 1, 1, 1.0 if is_held else 0.62)
		var isize := Vector2(radius * 1.15, radius * 1.15)
		draw_texture_rect(icon, Rect2(center - isize * 0.5 - Vector2(0, radius * 0.14), isize), false, tint)
		if data.kind == WeaponData.Kind.FIREARM:
			var mag: int = int(weapons.magazine.get(data.id, 0))
			var text: String = "∞" if (weapons.overclock and is_held) else str(mag)
			var low: bool = mag <= maxi(1, int(data.magazine_size * 0.2)) and not weapons.overclock
			var font := ThemeDB.fallback_font
			var fs: int = int(radius * 0.62)
			var tcolor: Color = UiKit.token("danger") if low else Color(1, 1, 1, 1.0 if is_held else 0.7)
			var ts := font.get_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1, fs)
			draw_string(font, Vector2(center.x - ts.x * 0.5, center.y + radius * 0.88), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, tcolor)
			if is_held:
				var res: String = str(weapons.reserve_for(data.caliber))
				var rs := font.get_string_size(res, HORIZONTAL_ALIGNMENT_CENTER, -1, int(fs * 0.8))
				draw_string(font, Vector2(center.x - rs.x * 0.5, rect.end.y + 15.0), res, HORIZONTAL_ALIGNMENT_LEFT, -1, int(fs * 0.8), Color(0.72, 0.8, 0.84, 1))
	_draw_flow()


func _draw_flow() -> void:
	if flow == null:
		return
	var rows: int = maxi(1, int(ceil(float(_chips.size()) / float(columns))))
	var y: float = rows * (chip_size + chip_gap) + 16.0
	var color: Color = ARCH_COLOR.get(flow.archetype, Color(1, 1, 1, 0.3))
	var width: float = columns * (chip_size + chip_gap) - chip_gap
	for i in FlowSystem.MAX_STACKS:
		var cx: float = width * (float(i) + 0.5) / float(FlowSystem.MAX_STACKS)
		var lit: bool = i < flow.stacks
		var r: float = 6.0 + (2.0 * _flow_pulse if lit and i == flow.stacks - 1 else 0.0)
		draw_circle(Vector2(cx, y), r, Color(color, 0.95) if lit else Color(1, 1, 1, 0.12))
		if lit:
			draw_arc(Vector2(cx, y), r + 2.5, 0.0, TAU, 20, Color(color, 0.35 + 0.4 * _flow_pulse), 1.2, true)
	if flow.stacks > 0 and flow.window > 0.0:
		var ratio: float = clampf(flow.time_left / flow.window, 0.0, 1.0)
		draw_rect(Rect2(0, y + 11.0, width * ratio, 2.5), Color(color, 0.8))
