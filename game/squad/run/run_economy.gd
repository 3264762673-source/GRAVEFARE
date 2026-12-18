class_name SquadRunEconomy
extends Node
## Economy and upgrade rules on top of SquadRunState (composition; docs/design.md §6): kill
## rewards (data coins flying to the player, shared xp and levels), chest / shrine prices,
## rarity rolls, granting upgrades to the player and the AI teammates' automatic whites.
## Only judgement code calls the mutating methods; presentation listens to SquadEvents.

@export var tuning: SquadRunTuning
@export var coin_scene: PackedScene
## Node that holds flying coins; defaults to this node.
@export var coin_parent_path: NodePath
## XP for killing a boss (guardian or final boss), which has no spawn cost.
@export var boss_xp: int = 300
## Kills only count while true (RunFlow switches it off between maps and after the run).
@export var active: bool = true

var rng: RandomNumberGenerator = RandomNumberGenerator.new()
var kills: int = 0
## Coins dropped but not collected yet (HUD may show them as pending).
var pending_coins: int = 0
var _run_state: SquadRunState
## Coin pop directions (D-36 replay): its own stream so the visual pop never shifts chest rolls.
var _pop_rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _enter_tree() -> void:
	add_to_group(&"run_economy")


func _ready() -> void:
	if tuning == null:
		tuning = SquadRunTuning.new()
	rng.randomize()
	_pop_rng.randomize()
	CombatEvents.enemy_killed.connect(_on_enemy_killed)
	SquadEvents.run_started.connect(func(_ids: Array[StringName], _difficulty: StringName) -> void: rng.seed = (run_state().run_seed ^ 0x45434F4E) if run_state() != null and run_state().run_seed != 0 else randi())
	SquadEvents.run_started.connect(_seed_pops)


func _seed_pops(_ids: Array[StringName], _difficulty: StringName) -> void:
	var rs: SquadRunState = run_state()
	if rs != null and rs.run_seed != 0:
		_pop_rng.seed = rs.run_seed ^ 0x504F_5053
	else:
		_pop_rng.randomize()


func run_state() -> SquadRunState:
	if _run_state == null or not is_instance_valid(_run_state):
		_run_state = get_tree().get_first_node_in_group(&"run_state") as SquadRunState if is_inside_tree() else null
	return _run_state


func coeff() -> float:
	var rs: SquadRunState = run_state()
	return rs.coeff() if rs != null else 1.0


# --- Prices -----------------------------------------------------------------------------------

## kind: &"normal", &"large", &"chance".
func price(kind: StringName) -> int:
	var base: int = tuning.chest_price(coeff())
	match kind:
		&"large":
			return int(round(float(base) * tuning.large_chest_multiplier))
		&"chance":
			return int(round(float(base) * tuning.chance_shrine_factor))
	return base


func can_afford(amount: int) -> bool:
	var rs: SquadRunState = run_state()
	return rs != null and rs.coins >= amount


# --- Upgrades ---------------------------------------------------------------------------------

## source: &"chest", &"large", &"chance".
func roll_upgrade(source: StringName) -> StringName:
	return UpgradeCatalog.roll(rng, tuning.rarity_weights(source))


func roll_of_rarity(rarity: int) -> StringName:
	var pool: Array[StringName] = UpgradeCatalog.ids_of(rarity)
	return pool[rng.randi_range(0, pool.size() - 1)]


## Player upgrade (RunState emits upgrade_gained).
func grant_upgrade(id: StringName) -> void:
	var rs: SquadRunState = run_state()
	if rs != null:
		rs.add_upgrade(id)


## AI teammates: `count` random white upgrades each, outside the player's wallet (design §6).
func grant_bot_whites(count: int) -> void:
	if count <= 0:
		return
	for node in get_tree().get_nodes_in_group(&"squad_hero"):
		var hero := node as SquadHero
		if hero == null or not hero.is_bot:
			continue
		for i in count:
			var id: StringName = roll_of_rarity(UpgradeCatalog.WHITE)
			hero.bot_upgrades[id] = int(hero.bot_upgrades.get(id, 0)) + 1


# --- Kills, coins and xp ----------------------------------------------------------------------

func coins_for(spawn_cost: int) -> int:
	return tuning.coins_for_kill(spawn_cost, coeff())


func add_xp(amount: float) -> void:
	var rs: SquadRunState = run_state()
	if rs == null or amount <= 0.0:
		return
	rs.xp += amount
	var leveled: bool = false
	while rs.level < tuning.level_cap and rs.xp >= float(tuning.xp_to_next(rs.level)):
		rs.xp -= float(tuning.xp_to_next(rs.level))
		rs.level += 1
		leveled = true
		SquadEvents.level_up.emit(rs.level)
	if rs.level >= tuning.level_cap:
		rs.xp = 0.0
	if leveled:
		pass


## XP still needed for the next level (HUD).
func xp_to_next() -> int:
	var rs: SquadRunState = run_state()
	return tuning.xp_to_next(rs.level if rs != null else 1)


func _on_enemy_killed(enemy: Node3D, _info: HitInfo) -> void:
	# SquadEnemy leaves its groups in _die() before CombatRules emits enemy_killed, so squad
	# enemies are recognised by their spawn_cost property instead of group membership.
	if not active or enemy == null or not is_instance_valid(enemy) or enemy.get(&"spawn_cost") == null:
		return
	kills += 1
	var cost: int = int(enemy.get(&"spawn_cost")) if enemy.get(&"spawn_cost") != null else 0
	var is_boss: bool = enemy.get(&"size_class") == &"boss"
	add_xp(float(boss_xp) if is_boss and cost <= 0 else float(cost))
	var amount: int = coins_for(cost)
	if amount > 0:
		drop_coins(enemy.global_position + Vector3.UP * 0.6, amount)


## Spawn a flying data coin worth `amount` (or add straight to the wallet without a coin scene).
func drop_coins(at: Vector3, amount: int) -> void:
	if coin_scene == null:
		collect(amount)
		return
	var coin: Node3D = coin_scene.instantiate() as Node3D
	coin.set(&"value", amount)
	coin.set(&"economy", self)
	coin.set(&"pop_angle", _pop_rng.randf() * TAU)
	var parent: Node = get_node_or_null(coin_parent_path) if not coin_parent_path.is_empty() else null
	if parent == null:
		parent = self
	parent.add_child(coin)
	coin.global_position = at
	pending_coins += amount


## Called by a data coin when it reaches the player (or expires).
func coin_arrived(amount: int) -> void:
	pending_coins = maxi(pending_coins - amount, 0)
	collect(amount)


func collect(amount: int) -> void:
	var rs: SquadRunState = run_state()
	if rs != null and amount > 0:
		rs.add_coins(amount)


## The player hero (non-bot), or null.
func player_hero() -> SquadHero:
	for node in get_tree().get_nodes_in_group(&"squad_hero"):
		var hero := node as SquadHero
		if hero != null and not hero.is_bot:
			return hero
	return null


## Collect every coin still in flight (map change).
func flush_coins() -> void:
	for node in get_tree().get_nodes_in_group(&"data_coin"):
		if node.has_method(&"arrive"):
			node.call(&"arrive")
