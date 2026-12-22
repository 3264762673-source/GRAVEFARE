class_name SquadRunStats
extends Node
## Run statistics for the failure / ending screens (design §6 结束与结算): who downed the squad,
## per-map records, kills, damage per hero (MVP), upgrades and one advice line.
## Listens to SquadEvents / CombatEvents only; never changes gameplay state.

## Per-map records: {"index", "map_id", "seconds", "chests"}.
var maps: Array[Dictionary] = []
## hero_id -> damage dealt.
var hero_damage: Dictionary = {}
var chests_opened: int = 0
var chests_this_map: int = 0
## Enemy id and display name that last damaged each hero (instance id -> [id, name]).
var _last_attacker: Dictionary = {}
## Last hero to go down and what downed them.
var killer_id: StringName = &""
var killer_name: String = ""
var last_phase: StringName = &""
var map_started_at: float = 0.0


func _ready() -> void:
	CombatEvents.hit_landed.connect(_on_hit_landed)
	SquadEvents.hero_damaged.connect(_on_hero_damaged)
	SquadEvents.hero_downed.connect(_on_hero_downed)
	SquadEvents.chest_opened.connect(_on_chest_opened)


func reset() -> void:
	maps.clear()
	hero_damage.clear()
	chests_opened = 0
	chests_this_map = 0
	_last_attacker.clear()
	killer_id = &""
	killer_name = ""


func begin_map(elapsed: float) -> void:
	map_started_at = elapsed
	chests_this_map = 0


func end_map(index: int, map_id: StringName, elapsed: float) -> void:
	maps.append({"index": index, "map_id": map_id, "seconds": elapsed - map_started_at, "chests": chests_this_map})


func mvp_hero() -> StringName:
	var best: StringName = &""
	var best_damage: float = -1.0
	for id in hero_damage.keys():
		if float(hero_damage[id]) > best_damage:
			best_damage = float(hero_damage[id])
			best = StringName(id)
	return best


## One-line suggestion for the failure screen, from where and how the run ended.
func advice(phase: StringName, map_index: int, upgrade_count: int) -> String:
	if killer_id == &"colossus" or killer_id == &"trending":
		return GameText.text("squad.advice.circle", "Step out of red circles. Heavy enemies hit hard.", {})
	if phase == SquadObjectiveState.STEP_CHARGE or phase == SquadObjectiveState.STEP_GUARDIAN:
		if upgrade_count < map_index * 4:
			return GameText.text("squad.advice.chests", "Open chests before activating the teleporter. Twice as many enemies appear as it charges.", {})
		return GameText.text("squad.advice.burst", "Save Overclock for the guardian. Revive downed teammates quickly.", {})
	if upgrade_count > map_index * 10:
		return GameText.text("squad.advice.speed", "Enemies grow stronger over time. Activate the teleporter once you have enough upgrades.", {})
	return GameText.text("squad.advice.revive", "Stay close so teammates can revive you. Supply stations restore 40% HP.", {})


func _on_hit_landed(info: HitInfo) -> void:
	var hero := info.attacker as SquadHero
	if hero == null:
		return
	hero_damage[hero.hero_id] = float(hero_damage.get(hero.hero_id, 0.0)) + info.damage


func _on_hero_damaged(hero: Node3D, _amount: float, from_position: Vector3) -> void:
	var attacker: Node3D = _nearest_enemy(from_position)
	if attacker == null:
		return
	var id: StringName = &"enemy"
	var name_text: String = ""
	var def: Resource = attacker.get(&"def") as Resource
	if def != null:
		id = StringName(str(def.get(&"id")))
		name_text = GameText.text(str(def.get(&"name_key")), str(def.get(&"name_default")), {})
	elif attacker.get(&"size_class") == &"boss":
		id = &"boss"
	_last_attacker[hero.get_instance_id()] = [id, name_text]


func _on_hero_downed(hero: Node3D) -> void:
	var entry: Array = _last_attacker.get(hero.get_instance_id(), [&"", ""])
	killer_id = StringName(entry[0])
	killer_name = String(entry[1])


func _on_chest_opened(_chest: Node3D, _id: StringName) -> void:
	chests_opened += 1
	chests_this_map += 1


func _nearest_enemy(p: Vector3) -> Node3D:
	var best: Node3D = null
	var best_d: float = 9.0 # within 3 m of the hit origin
	for node in get_tree().get_nodes_in_group(&"enemy"):
		var e := node as Node3D
		if e == null:
			continue
		var d: float = e.global_position.distance_squared_to(p)
		if d < best_d:
			best_d = d
			best = e
	return best
