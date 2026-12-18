extends Control
## Slot skeleton shared by SquadHudMobile.tscn and SquadHudPc.tscn (SQ-VIS). The scene holds the nine
## layout zones (same names and alignment rules as UiKit.layout()) and one empty slot container per
## HUD block of the target image, named after the block id in docs/art/<target>.regions.json and sized
## from `ui_art.gd slots`. SQ-HUD fills the slots; it does not add new blocks or move zones.
##
## SQ-HUD (this card): each block container holds the real widgets, and the nodes the data binder
## writes into are tagged with `metadata/hud_field`. `_ready()` applies the matching squad Theme
## (ui/squad_style_mobile.gd or ui/squad_style_pc.gd) to the root, so the blocks look different from
## the classic chapters without touching the shared `ui/ui_style.gd`.

## Block id -> slot node, filled from the scene on ready.
var _slots: Dictionary = {}
## Field name -> widget node (Label / ProgressBar / TextureRect / Control) the binder updates.
var _fields: Dictionary = {}

const StyleMobile = preload("res://ui/squad_style_mobile.gd")
const StylePc = preload("res://ui/squad_style_pc.gd")


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
	theme = _squad_theme()
	for zone in get_children():
		if not zone is Control:
			continue
		for child in zone.get_children():
			_collect(child)
	_collect_fields(self)


## Theme of this HUD: mobile tokens when the scene is the mobile one (or `style_mode` is set).
func _squad_theme() -> Theme:
	var mode: String = String(get_meta(&"hud_style", "")) if has_meta(&"hud_style") else ""
	var mobile: bool = mode == "mobile" or (mode == "" and "Mobile" in name)
	if mobile:
		return StyleMobile.theme()
	return StylePc.theme()


## Widget tagged `hud_field="<name>"` (timer, hp_bar, portrait, ...), or null.
func field(name: StringName) -> Node:
	return _fields.get(name) as Node


func _collect_fields(node: Node) -> void:
	if node.has_meta(&"hud_field"):
		_fields[StringName(str(node.get_meta(&"hud_field")))] = node
	for child in node.get_children():
		_collect_fields(child)


## Slot container for a block id (for example &"timer"), or null.
func slot(id: StringName) -> Control:
	return _slots.get(id) as Control


func slot_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	for key in _slots.keys():
		ids.append(key as StringName)
	return ids


func _collect(node: Node) -> void:
	if node.has_meta(&"hud_block"):
		_slots[StringName(str(node.get_meta(&"hud_block")))] = node
	for child in node.get_children():
		_collect(child)
