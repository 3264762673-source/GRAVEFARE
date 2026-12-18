class_name V2ArmorTiers
extends Resource
## Power-armour stage table Mk.I–Mk.V (docs/design_v2.md §18.2, docs/plan.md D-40b). Winning
## campaign mission i unlocks stage i + 2 (M1 -> Mk.II ... M4 -> Mk.V). FpsPlayer.apply_armor_tier
## keeps this table and reads the overrides through value(), so one source decides every number:
## a stage override when the row sets one, else the player's base tuning value.
## Each override can be tuned live under the key "v2.armor.mk<N>.<field>" (for example
## v2.armor.mk2.parry_armor) once that key is declared in res://tuning/gameplay.json.

const V2Tuning = preload("res://game/v2/v2_tuning.gd")
const FIELDS: Array[StringName] = [
	&"max_armor",
	&"melee_kill_armor",
	&"parry_armor",
	&"block_damage_multiplier",
	&"dodge_distance",
	&"dodge_cooldown",
	&"perfect_dodge_melee_mult",
]

@export var tiers: Array[V2ArmorTier] = []


func count() -> int:
	return tiers.size()


## Stage 1..count(); null outside the table.
func tier(number: int) -> V2ArmorTier:
	return tiers[number - 1] if number >= 1 and number <= tiers.size() else null


func clamp_tier(number: int) -> int:
	return clampi(number, 1, maxi(1, tiers.size()))


## Stage unlocked by winning campaign mission `index` (0-based): M1 -> 2 ... capped at the top.
func tier_after_win(index: int) -> int:
	return clamp_tier(index + 2)


## "II" for 2 (callers add the localized tier prefix: "甲阶 II" / "Armour Tier II").
static func mark(number: int) -> String:
	return roman(number)


static func roman(number: int) -> String:
	var numerals: Array[String] = ["I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X"]
	return numerals[number - 1] if number >= 1 and number <= numerals.size() else str(number)


## Override of `field` at stage `number` (tuning key first, then the row); negative = none.
func value(from: Node, number: int, field: StringName) -> float:
	var row := tier(number)
	if row == null:
		return -1.0
	var base: float = float(row.get(field))
	return V2Tuning.number(from, StringName("v2.armor.mk%d.%s" % [number, field]), base)


func zeal_enabled(number: int) -> bool:
	var row := tier(number)
	return row != null and row.zeal_enabled
