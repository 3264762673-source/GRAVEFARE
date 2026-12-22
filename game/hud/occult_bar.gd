extends HBoxContainer

## D40-L10N: source-language (zh) defaults of occult.<id>.name (the catalog's source language is zh;
## OccultSystem.display_name stays the English gameplay label).
const OCCULT_NAMES := {
	&"garlic_aura": "Garlic Aura",
	&"holy_water": "Holy Water Protocol",
	&"orbital_tome": "Orbital Tome",
	&"holy_bolt": "Hunting Sigil",
}
## Compact four-slot readout for the automatic occult loadout; presentation only.

var system: OccultSystem
var _slots: Dictionary = {}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_slots = {
		&"garlic_aura": get_node("Garlic"),
		&"holy_water": get_node("Water"),
		&"orbital_tome": get_node("Tome"),
		&"holy_bolt": get_node("Bolt"),
	}
	_refresh_inventory()


func bind(value: OccultSystem) -> void:
	system = value
	if system != null:
		system.inventory_changed.connect(_refresh_inventory)
	_refresh_inventory()


func _process(_delta: float) -> void:
	if system == null:
		return
	for id in _slots:
		var slot := _slots[id] as Control
		var icon := slot.get_node("Icon") as Control
		icon.call(&"set_cooldown", system.cooldown_of(id), system.cooldown_duration(id))


func _refresh_inventory() -> void:
	for id in _slots:
		var slot := _slots[id] as Control
		var level := system.level_of(id) if system != null else 0
		slot.modulate = Color.WHITE if level > 0 else Color(0.65, 0.75, 0.78, 0.24)
		var label := slot.get_node("Level") as Label
		label.text = str(level) if level > 0 else ""
		(
				label.tooltip_text
		) = GameText.text(StringName("occult.%s.name" % id), String(OCCULT_NAMES.get(id, OccultSystem.display_name(id))), {})
