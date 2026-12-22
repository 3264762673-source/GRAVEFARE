class_name HeroData
extends Resource
## Numbers of one squad hero (docs/design.md §4). One .tres per hero in game/squad/data/heroes/.
## Design-table percentages are stored as multipliers of the hero's current damage
## (base_damage x level growth): 120% -> 1.2. Class-specific extras live as @export on the kit.

@export var hero_id: StringName = &""
## Default (Chinese) display name; name_key is its localization key.
@export var display_name: String = ""
@export var name_key: String = ""
@export var color: Color = Color.WHITE

@export_group("Base")
@export var max_health: float = 100.0
@export var armor: float = 0.0
## Ground speed in m/s (design.md §4 "移速").
@export var move_speed: float = 6.5
## Damage of a 100% hit at level 1.
@export var base_damage: float = 12.0
## Multiplier on every burst gain (tuning knob; 1 = design rate).
@export var burst_gain: float = 1.0

@export_group("Skill ids")
@export var primary_id: StringName = &""
@export var secondary_id: StringName = &""
@export var mobility_id: StringName = &""
@export var utility_id: StringName = &""
@export var burst_id: StringName = &""

@export_group("Cooldowns")
@export var secondary_cooldown: float = 3.0
@export var mobility_cooldown: float = 6.0
@export var utility_cooldown: float = 10.0

@export_group("Primary")
## Shots or swings per second.
@export var primary_rate: float = 1.0
## Damage multiplier per shot, or per combo step for melee.
@export var primary_mults: PackedFloat32Array
@export var primary_range: float = 3.0
## 0 = no ammo (melee and spell classes).
@export var magazine: int = 0
@export var reload_time: float = 0.0

@export_group("Secondary")
@export var secondary_mult: float = 1.0
@export var secondary_count: int = 1
@export var secondary_range: float = 14.0
@export var secondary_spread_deg: float = 0.0

@export_group("Mobility")
@export var mobility_mult: float = 0.0
@export var mobility_distance: float = 8.0
@export var mobility_duration: float = 0.35

@export_group("Utility")
@export var utility_duration: float = 4.0
@export var utility_radius: float = 10.0

@export_group("Burst")
@export var burst_mult: float = 1.0
@export var burst_radius: float = 9.0
@export var burst_duration: float = 3.0
@export var burst_count: int = 1


## Player-visible hero name in the current language.
func display_text() -> String:
	return GameText.text(name_key, display_name) if name_key != "" else display_name


func skill_id(slot: StringName) -> StringName:
	match slot:
		&"primary":
			return primary_id
		&"secondary":
			return secondary_id
		&"mobility":
			return mobility_id
		&"utility":
			return utility_id
		&"burst":
			return burst_id
	return &""


func cooldown(slot: StringName) -> float:
	match slot:
		&"secondary":
			return secondary_cooldown
		&"mobility":
			return mobility_cooldown
		&"utility":
			return utility_cooldown
	return 0.0


func primary_mult(step: int) -> float:
	if primary_mults.is_empty():
		return 1.0
	return primary_mults[clampi(step, 0, primary_mults.size() - 1)]
