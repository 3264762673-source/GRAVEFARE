class_name V2ArmorTier
extends Resource
## One power-armour stage ("Mk.N", docs/design_v2.md §18.2). Numbers are overrides of the player's
## base values (the V2 tuning table); a negative number means "no override", so Mk.I overrides
## nothing. Rows are cumulative: each later stage repeats the earlier stages' overrides.

## Display name, for example "招架回甲" (i18n key + Chinese default).
@export var name_key: String = ""
@export var name_default: String = ""
## One-line effect summary on the upgrade card.
@export var summary_key: String = ""
@export var summary_default: String = ""
## Related keys on the upgrade card, for example "Q 招架".
@export var keys_key: String = ""
@export var keys_default: String = ""
@export_group("Overrides (negative = base value)")
@export var max_armor: float = -1.0
@export var melee_kill_armor: float = -1.0
@export var parry_armor: float = -1.0
@export var block_damage_multiplier: float = -1.0
@export var dodge_distance: float = -1.0
@export var dodge_cooldown: float = -1.0
@export var perfect_dodge_melee_mult: float = -1.0
@export var zeal_enabled: bool = false
@export_group("Teaching")
## Enemy cue (CombatEvents.enemy_cue) that triggers this stage's one-time hint the first time the
## stage is played; &"" disables the cue hint.
@export var teach_cue: StringName = &""
@export var hint_key: String = ""
@export var hint_default: String = ""


func display_name() -> String:
	return GameText.text(name_key, name_default, {}) if not name_key.is_empty() else name_default


func summary() -> String:
	return (
			GameText.text(summary_key, summary_default, {}) if not summary_key.is_empty()
			else summary_default
	)


func keys_text() -> String:
	return GameText.text(keys_key, keys_default, {}) if not keys_key.is_empty() else keys_default


func hint_text() -> String:
	return GameText.text(hint_key, hint_default, {}) if not hint_key.is_empty() else hint_default
