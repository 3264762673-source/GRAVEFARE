class_name SquadRunState
extends Node
## Run state of one squad run (node "RunState" under SquadRoot, group `run_state`): wallet, shared
## level and xp, upgrade stacks, difficulty, map index and run time. Only judgement code writes it;
## presentation reads it or listens to SquadEvents. Not saved between runs (design.md §11).
## Economy and upgrade effects are computed by game/squad/run/ (SQ-RUN) on top of these fields.
## Class name is SquadRunState because the SDK already uses the identifier RunState.

## Difficulty slope multiplier per difficulty id (design.md §6).
const DIFFICULTY_SCALE: Dictionary = {&"casual": 0.75, &"standard": 1.0, &"hardcore": 1.4}
## Threat tier upper bounds on coeff(): normal < 2.0, hard < 3.0, nightmare < 4.2, else runaway.
const THREAT_BOUNDS: Array[float] = [2.0, 3.0, 4.2]

## coeff grows by this much per minute at standard difficulty.
@export var difficulty_slope: float = 0.06
## coeff multiplier per map after the first.
@export var map_growth: float = 1.2

var coins: int = 0
## Shared squad level 1..20.
var level: int = 1
var xp: float = 0.0
## Upgrade id -> stacks, player hero only (AI teammates keep their own stacks on the hero).
var upgrades: Dictionary = {}
var difficulty: StringName = &"standard"
## 1-based map index (1..4; the final arena follows map 4).
var map_index: int = 1
## Run time in seconds; advances while `running`.
var elapsed: float = 0.0
var running: bool = false
## Attempt identifier (D-36), set by RunFlow at every run start and retry; never reused within a
## session. Pickup ids and trace records are keyed by it. Empty before the first run.
var run_id: StringName = &""
## Seed for gameplay rolls of this attempt (spawns, drops, chest rolls). 0 = randomize.
## Systems that roll derive their own stream from run_seed + a fixed salt.
var run_seed: int = 0

var _last_tier: int = 0


func _enter_tree() -> void:
	add_to_group(&"run_state")


func _physics_process(delta: float) -> void:
	if not running:
		return
	elapsed += delta
	var tier: int = threat_tier()
	if tier != _last_tier:
		_last_tier = tier
		SquadEvents.threat_changed.emit(tier, coeff())


## coeff = (1 + slope x minutes x difficulty scale) x growth^(map - 1)  (design.md §6).
func coeff() -> float:
	var scale: float = float(DIFFICULTY_SCALE.get(difficulty, 1.0))
	var minutes: float = elapsed / 60.0
	return (1.0 + difficulty_slope * minutes * scale) * pow(map_growth, float(maxi(map_index, 1) - 1))


## 0 normal, 1 hard, 2 nightmare, 3 runaway.
func threat_tier() -> int:
	var c: float = coeff()
	for i in THREAT_BOUNDS.size():
		if c < THREAT_BOUNDS[i]:
			return i
	return THREAT_BOUNDS.size()


func add_coins(amount: int) -> void:
	if amount == 0:
		return
	coins = maxi(coins + amount, 0)
	SquadEvents.coins_changed.emit(coins, amount)


## Pays `amount` coins if the wallet holds enough. Returns false and changes nothing otherwise.
func spend(amount: int) -> bool:
	if amount < 0 or coins < amount:
		return false
	if amount == 0:
		return true
	coins -= amount
	SquadEvents.coins_changed.emit(coins, -amount)
	return true


func add_upgrade(id: StringName) -> void:
	var stacks: int = int(upgrades.get(id, 0)) + 1
	upgrades[id] = stacks
	SquadEvents.upgrade_gained.emit(id, stacks)


func upgrade_stacks(id: StringName) -> int:
	return int(upgrades.get(id, 0))
