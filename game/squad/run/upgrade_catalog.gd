class_name UpgradeCatalog
extends RefCounted
## The 12 stackable squad upgrades (docs/design.md §6): ids, rarity, display text and the stat
## modifiers SquadHero.stat() reads through modifier(). Trigger effects (repair, chain lightning,
## burst pack, mirror clone) run in SquadUpgradeEffects. Numbers: game/squad/data/run/upgrade_table.tres.

const TABLE_PATH := "res://game/squad/data/run/upgrade_table.tres"

const WHITE := 0
const GREEN := 1
const RED := 2

const OVERCLOCK_CHIP := &"overclock_chip"
const SHARPEN := &"sharpen_algo"
const SPRINT_PATCH := &"sprint_patch"
const REPAIR_SCRIPT := &"repair_script"
const FIREWALL_SHARD := &"firewall_shard"
const BOUNCE_PROTOCOL := &"bounce_protocol"
const CHAIN_LIGHTNING := &"chain_lightning"
const LEECH := &"leech_process"
const COOLDOWN_CACHE := &"cooldown_cache"
const BURST_PACK := &"burst_pack"
const INFINITE_LOOP := &"infinite_loop"
const MIRROR_CLONE := &"mirror_clone"

const IDS: Array[StringName] = [
	OVERCLOCK_CHIP, SHARPEN, SPRINT_PATCH, REPAIR_SCRIPT, FIREWALL_SHARD, BOUNCE_PROTOCOL,
	CHAIN_LIGHTNING, LEECH, COOLDOWN_CACHE, BURST_PACK,
	INFINITE_LOOP, MIRROR_CLONE,
]
const RARITY: Dictionary = {
	OVERCLOCK_CHIP: WHITE, SHARPEN: WHITE, SPRINT_PATCH: WHITE, REPAIR_SCRIPT: WHITE,
	FIREWALL_SHARD: WHITE, BOUNCE_PROTOCOL: WHITE,
	CHAIN_LIGHTNING: GREEN, LEECH: GREEN, COOLDOWN_CACHE: GREEN, BURST_PACK: GREEN,
	INFINITE_LOOP: RED, MIRROR_CLONE: RED,
}
## Default (Chinese) names and one-line effects; keys upgrade.<id>.name / upgrade.<id>.desc.
const NAMES: Dictionary = {
	OVERCLOCK_CHIP: "Overclock Chip", SHARPEN: "Sharpening Algorithm", SPRINT_PATCH: "Sprint Patch",
	REPAIR_SCRIPT: "Repair Script", FIREWALL_SHARD: "Firewall Shard", BOUNCE_PROTOCOL: "Bounce Protocol",
	CHAIN_LIGHTNING: "Chain Lightning", LEECH: "Leech Process", COOLDOWN_CACHE: "Cooldown Cache",
	BURST_PACK: "Burst Pack", INFINITE_LOOP: "Infinite Loop", MIRROR_CLONE: "Mirror Clone",
}
const DESCS: Dictionary = {
	OVERCLOCK_CHIP: "Attack speed +12%", SHARPEN: "Crit chance +10% (crits deal ×2 damage)", SPRINT_PATCH: "Move speed +12%",
	REPAIR_SCRIPT: "Kills restore 3% of max HP", FIREWALL_SHARD: "Shield worth 8% of max HP. Refills after 4 s without damage.",
	BOUNCE_PROTOCOL: "+1 extra jump", CHAIN_LIGHTNING: "15% chance to hit 3 more targets for 40% damage each",
	LEECH: "Heal for 2% of damage dealt", COOLDOWN_CACHE: "Skill cooldowns −10%",
	BURST_PACK: "Kills trigger a 2.5 m blast for 150% damage", INFINITE_LOOP: "Burst charge rate +40%",
	MIRROR_CLONE: "Every 10 s, a clone copies your primary attack for 6 s",
}

static var _table: SquadUpgradeTable


static func table() -> SquadUpgradeTable:
	if _table == null:
		_table = load(TABLE_PATH) as SquadUpgradeTable
		if _table == null:
			_table = SquadUpgradeTable.new()
	return _table


## Replace the live table (tests, tuning experiments). Pass null to reload from disk.
static func set_table(value: SquadUpgradeTable) -> void:
	_table = value


static func rarity(id: StringName) -> int:
	return int(RARITY.get(id, WHITE))


static func ids_of(rarity_value: int) -> Array[StringName]:
	var out: Array[StringName] = []
	for id in IDS:
		if rarity(id) == rarity_value:
			out.append(id)
	return out


static func display_name(id: StringName) -> String:
	return GameText.text("upgrade.%s.name" % id, String(NAMES.get(id, String(id))), {})


static func description(id: StringName) -> String:
	return GameText.text("upgrade.%s.desc" % id, String(DESCS.get(id, "")), {})


static func _n(stacks: Dictionary, id: StringName) -> int:
	return int(stacks.get(id, 0))


## Additive stat bonus from upgrade stacks, read by SquadHero.stat(). Unknown stats return 0.
## cooldown_scale returns the fractional cooldown reduction 1 − (1 − x)^n (SquadHero turns it
## into the multiplier). shield is a fraction of max health; jumps a count; repair a fraction of
## max health healed per kill.
static func modifier(stacks: Dictionary, stat_name: StringName) -> float:
	if stacks.is_empty():
		return 0.0
	var t: SquadUpgradeTable = table()
	match stat_name:
		&"attack_speed":
			return t.attack_speed_per_stack * _n(stacks, OVERCLOCK_CHIP)
		&"crit":
			return t.crit_per_stack * _n(stacks, SHARPEN)
		&"move_speed":
			return t.move_speed_per_stack * _n(stacks, SPRINT_PATCH)
		&"repair":
			return t.repair_per_stack * _n(stacks, REPAIR_SCRIPT)
		&"shield":
			return t.shield_per_stack * _n(stacks, FIREWALL_SHARD)
		&"jumps":
			return float(t.jumps_per_stack * _n(stacks, BOUNCE_PROTOCOL))
		&"lifesteal":
			return t.lifesteal_per_stack * _n(stacks, LEECH)
		&"cooldown_scale":
			return 1.0 - pow(1.0 - t.cooldown_per_stack, float(_n(stacks, COOLDOWN_CACHE)))
		&"burst_rate":
			return t.burst_rate_per_stack * _n(stacks, INFINITE_LOOP)
		&"chain_chance":
			return t.chain_chance if _n(stacks, CHAIN_LIGHTNING) > 0 else 0.0
		&"chain_bounces":
			var chain: int = _n(stacks, CHAIN_LIGHTNING)
			return float(t.chain_bounces + chain - 1) if chain > 0 else 0.0
		&"burst_radius":
			var burst: int = _n(stacks, BURST_PACK)
			return t.burst_radius + t.burst_radius_per_stack * float(burst - 1) if burst > 0 else 0.0
		&"clone_count":
			return float(_n(stacks, MIRROR_CLONE))
	return 0.0


## Rarity from weights [white, green, red] (any scale).
static func roll_rarity(rng: RandomNumberGenerator, weights: PackedFloat32Array) -> int:
	var total: float = 0.0
	for w in weights:
		total += maxf(w, 0.0)
	if total <= 0.0:
		return WHITE
	var pick: float = rng.randf() * total
	for i in weights.size():
		pick -= maxf(weights[i], 0.0)
		if pick < 0.0:
			return i
	return weights.size() - 1


## A uniformly chosen upgrade of a rarity rolled from `weights`.
static func roll(rng: RandomNumberGenerator, weights: PackedFloat32Array) -> StringName:
	var pool: Array[StringName] = ids_of(roll_rarity(rng, weights))
	return pool[rng.randi_range(0, pool.size() - 1)]
