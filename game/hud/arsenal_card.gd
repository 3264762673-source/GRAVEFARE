extends Control
## D-29 weapon card: when a new weapon is drawn for the first time, a compact card slides in near
## the crosshair with its icon, name, slot number and archetype colour. Icon first, two short
## words at most. Presentation only: listens to WeaponSystem.weapon_given / weapon_changed.

const UiKit = preload("res://ui/ui_kit.gd")
const ArsenalBar = preload("res://game/hud/arsenal_bar.gd")
## D40-L10N: source-language (zh) defaults of archetype.<id> (catalog source language is zh).
const ARCHETYPE_NAMES := {&"barrage": "Barrage", &"blood": "Blood", &"demolition": "Demolition", &"marksman": "Marksman"}

@export var show_seconds: float = 2.2
@export var slide_seconds: float = 0.22

var weapons: WeaponSystem
var _shown_before: Dictionary = {}
var _data: WeaponData
var _t: float = -1.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	visible = false


func bind(new_weapons: WeaponSystem) -> void:
	weapons = new_weapons
	if not weapons.weapon_changed.is_connected(_on_weapon_changed):
		weapons.weapon_changed.connect(_on_weapon_changed)


func reset() -> void:
	_shown_before.clear()
	_t = -1.0
	visible = false


func is_showing() -> bool:
	return _t >= 0.0


func shown_id() -> StringName:
	return _data.id if _data != null else &""


func _on_weapon_changed(data: WeaponData) -> void:
	if data == null or _shown_before.has(data.id):
		return
	_shown_before[data.id] = true
	# The three starting guns need no introduction; only arsenal weapons get a card.
	if data.id in [&"axe", &"glock17", &"ak74n", &"mp133", &"laser_axe"]:
		return
	_data = data
	_t = 0.0
	visible = true
	queue_redraw()


func _process(delta: float) -> void:
	if _t < 0.0:
		return
	_t += delta
	if _t >= show_seconds + slide_seconds:
		_t = -1.0
		visible = false
		return
	queue_redraw()


func _draw() -> void:
	if _data == null or _t < 0.0:
		return
	var k_in: float = clampf(_t / slide_seconds, 0.0, 1.0)
	var k_out: float = clampf((show_seconds + slide_seconds - _t) / slide_seconds, 0.0, 1.0)
	var alpha: float = minf(k_in, k_out)
	var slide: float = (1.0 - (1.0 - k_in) * (1.0 - k_in)) * 1.0
	var color: Color = ArsenalBar.ARCH_COLOR.get(_data.archetype, Color.WHITE)
	var box := Rect2(Vector2(0, 0), size)
	var offset := Vector2(0.0, (1.0 - slide) * 18.0)
	draw_rect(Rect2(box.position + offset, box.size), Color(0.02, 0.03, 0.05, 0.82 * alpha))
	draw_rect(Rect2(box.position + offset, Vector2(4.0, box.size.y)), Color(color, alpha))
	draw_rect(Rect2(box.position + offset + Vector2(0, box.size.y - 2.0), Vector2(box.size.x * (1.0 - _t / (show_seconds + slide_seconds)), 2.0)), Color(color, 0.85 * alpha))
	var icon_name: String = String(ArsenalBar.ICON_FOR.get(_data.id, "wpn_pistol"))
	var icon := UiKit.icon(icon_name, 40, Color.WHITE)
	draw_texture_rect(icon, Rect2(box.position + offset + Vector2(14.0, (box.size.y - 40.0) * 0.5), Vector2(40, 40)), false, Color(1, 1, 1, alpha))
	var font: Font = get_theme_font("font", "Label")
	# One source default per weapon.<id>.name key (shared with the V2 HUD and pickup notice).
	var full_names: Dictionary = (load("res://game/v2/hud/v2_hud.gd") as Script).get_script_constant_map().get("FULL_NAMES", {})
	var name_text: String = GameText.text("weapon.%s.name" % _data.id, String(full_names.get(_data.id, _data.display_name)), {})
	draw_string(font, box.position + offset + Vector2(64.0, box.size.y * 0.5 - 2.0), name_text, HORIZONTAL_ALIGNMENT_LEFT, box.size.x - 110.0, 20, Color(1, 1, 1, alpha))
	var tag: String = "" if _data.archetype == &"" else GameText.text("archetype.%s" % _data.archetype, String(ARCHETYPE_NAMES.get(_data.archetype, _data.archetype)), {})
	draw_string(font, box.position + offset + Vector2(64.0, box.size.y * 0.5 + 18.0), tag, HORIZONTAL_ALIGNMENT_LEFT, box.size.x - 110.0, 15, Color(color, alpha))
	var slot_text := str(_data.slot)
	draw_circle(box.position + offset + Vector2(box.size.x - 24.0, box.size.y * 0.5), 14.0, Color(color, 0.25 * alpha))
	draw_arc(box.position + offset + Vector2(box.size.x - 24.0, box.size.y * 0.5), 14.0, 0.0, TAU, 24, Color(color, alpha), 1.6, true)
	draw_string(font, box.position + offset + Vector2(box.size.x - 24.0 - 5.0, box.size.y * 0.5 + 6.0), slot_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color(1, 1, 1, alpha))
