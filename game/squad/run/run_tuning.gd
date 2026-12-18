class_name SquadRunTuning
extends Resource
## Run-level numbers for the squad mode (docs/design.md §6). Live values sit in
## game/squad/data/run/run_tuning.tres; tools/sim_run.py reads the same file, so tune there
## and rerun the projection.

@export_group("Difficulty")
## Difficulty rate multipliers in coeff = (1 + slope × minutes × rate) × growth^(map − 1).
@export var casual_rate: float = 0.75
@export var standard_rate: float = 1.0
@export var hardcore_rate: float = 1.4
@export var coeff_slope_per_minute: float = 0.05
@export var map_growth: float = 1.2
## Threat tier lower bounds: normal < hard < nightmare < chaos.
@export var tier_hard: float = 2.0
@export var tier_nightmare: float = 3.0
@export var tier_chaos: float = 4.2

@export_group("Spawn director")
## Points earned per second at coeff 1.
@export var points_per_second: float = 1.4
## Point income multiplier while a teleporter charges.
@export var charge_multiplier: float = 2.0
## Point income multiplier in the final arena.
@export var arena_multiplier: float = 0.5
@export var alive_cap: int = 40
@export var alive_cap_low_quality: int = 25
@export var spawn_min_distance: float = 25.0
@export var spawn_max_distance: float = 45.0
## On the first map of a run only small enemies spawn during this many seconds.
@export var small_only_seconds: float = 60.0
@export var director_tick_seconds: float = 0.5
## Unspent points are capped at this many seconds of income.
@export var max_bank_seconds: float = 20.0
## Fixed small pack spawned near the squad on the first map of a run (tutorial first fight).
@export var intro_pack_count: int = 5
@export var intro_pack_distance: float = 15.0

@export_group("Economy")
## Coins per kill = ceil(spawn_cost × coin_factor × coeff).
@export var coin_factor: float = 0.5
## Chest price = round(chest_base_price × coeff^chest_price_exponent).
@export var chest_base_price: float = 25.0
@export var chest_price_exponent: float = 1.25
@export var large_chest_multiplier: float = 2.0
@export var chance_shrine_factor: float = 0.6
@export var chance_shrine_uses: int = 3
@export var chance_shrine_success: float = 0.5
## A combat shrine spawns a wave worth this many seconds of director income.
@export var combat_shrine_seconds: float = 30.0
## Supply stations heal every hero by this fraction of max health.
@export var supply_heal: float = 0.4
## Rarity weights (white, green, red) per source.
@export var chest_white: float = 79.0
@export var chest_green: float = 20.0
@export var chest_red: float = 1.0
@export var large_white: float = 0.0
@export var large_green: float = 80.0
@export var large_red: float = 20.0
@export var chance_white: float = 80.0
@export var chance_green: float = 20.0

@export_group("Teleporter")
@export var charge_seconds: float = 90.0
@export var charge_radius: float = 18.0
## Horizontal distance from the teleporter where the guardian lands.
@export var guardian_drop_distance: float = 10.0

@export_group("Flow")
## Downed or dead heroes return with this fraction of max health on the next map.
@export var revive_health: float = 0.5
## Falling below kill_y costs this fraction of max health.
@export var fall_damage: float = 0.1
@export var default_kill_y: float = -30.0
@export var landing_seconds: float = 3.0
@export var teleport_seconds: float = 2.0
@export var level_cap: int = 20
## XP per kill equals the enemy spawn cost. XP to go from level L to L + 1 =
## xp_base × xp_growth^(L − 1).
@export var xp_base: float = 40.0
@export var xp_growth: float = 1.25
## AI teammates hold this many random white upgrades per completed map (design §6 exception).
@export var bot_whites_per_map: int = 3


func difficulty_rate(difficulty: StringName) -> float:
	match difficulty:
		&"casual":
			return casual_rate
		&"hardcore":
			return hardcore_rate
	return standard_rate


## Difficulty coefficient for elapsed run seconds and a 1-based map index.
func coeff_for(elapsed_seconds: float, map_index: int, difficulty: StringName) -> float:
	var minutes: float = elapsed_seconds / 60.0
	var base: float = 1.0 + coeff_slope_per_minute * minutes * difficulty_rate(difficulty)
	return base * pow(map_growth, float(maxi(map_index, 1) - 1))


## 0 normal, 1 hard, 2 nightmare, 3 chaos.
func tier_for(coeff: float) -> int:
	if coeff >= tier_chaos:
		return 3
	if coeff >= tier_nightmare:
		return 2
	if coeff >= tier_hard:
		return 1
	return 0


func chest_price(coeff: float) -> int:
	return int(round(chest_base_price * pow(coeff, chest_price_exponent)))


func coins_for_kill(spawn_cost: int, coeff: float) -> int:
	return int(ceil(float(spawn_cost) * coin_factor * coeff))


## XP needed to advance from `level` to `level + 1`.
func xp_to_next(level: int) -> int:
	return int(round(xp_base * pow(xp_growth, float(level - 1))))


## Rarity weights [white, green, red] for a source: &"chest", &"large", &"chance".
func rarity_weights(source: StringName) -> PackedFloat32Array:
	match source:
		&"large":
			return PackedFloat32Array([large_white, large_green, large_red])
		&"chance":
			return PackedFloat32Array([chance_white, chance_green, 0.0])
	return PackedFloat32Array([chest_white, chest_green, chest_red])
