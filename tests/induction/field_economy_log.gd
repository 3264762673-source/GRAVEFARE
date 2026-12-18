extends RefCounted
## A passive ledger shared by the two intent pilots. A reserve on its own
## excludes the rounds already committed to the current magazine.

var _hero: Node
var _mission: Node
var _checks: RefCounted
var _samples: Array[Dictionary] = []
var _stats: Dictionary = {
	"fired": 0,
	"reloaded": 0,
	"dry": 0,
	"deaths": 0,
	"pickups": {},
	"heals": {},
}


func _init(checks: RefCounted, hero: Node, mission: Node, bus: Node) -> void:
	_hero = hero
	_mission = mission
	_checks = checks
	_stats["samples"] = _samples
	_stats["low_health"] = hero.health
	_stats["low_armor"] = hero.armor
	_stats["pads"] = {}
	_checks.data["economy"] = _stats
	for id: StringName in [&"weapon_pickup", &"pickup", &"armor_shard"]:
		var count: int = 0
		for target: Node in hero.get_tree().get_nodes_in_group(id):
			if mission.get_parent().is_ancestor_of(target):
				count += 1
		_stats["pads"][id] = count
	bus.weapon_fired.connect(_fired)
	bus.pickup_collected.connect(_picked)
	bus.reload_finished.connect(_reload)
	bus.dry_fire.connect(_dry)
	bus.player_healed.connect(_healed)
	bus.player_died.connect(_died)
	bus.player_damaged.connect(_damaged)
	mission.checkpoint_reached.connect(_snapshot)
	mission.completed.connect(_finish)
	_snapshot(&"arrival")


func _snapshot(id: StringName) -> void:
	var kit: Node = _hero.weapons
	_samples.append(
			{
				"mark": id,
				"game_s": snappedf(_mission.stats.time, 0.01),
				"health": snappedf(_hero.health, 0.1),
				"armor": _hero.armor,
				"bolt": int(kit.magazine[&"bolter"]) + kit.reserve_for(&"bolt"),
				"cell": int(kit.magazine[&"rail"]) + kit.reserve_for(&"cell"),
				"kills": _mission.stats.kills,
			}
	)


func _fired(id: StringName, _at: Transform3D) -> void:
	if id == &"bolter":
		_stats.fired += 1


func _reload(id: StringName) -> void:
	if id == &"bolter":
		_stats.reloaded += 1


func _dry(_id: StringName) -> void:
	_stats.dry += 1


func _picked(kind: StringName, amount: int) -> void:
	_stats.pickups[kind] = int(_stats.pickups.get(kind, 0)) + amount


func _healed(amount: float, kind: StringName) -> void:
	_stats.heals[kind] = float(_stats.heals.get(kind, 0.0)) + amount


func _damaged(_amount: float, _dir: Vector3, _id: StringName) -> void:
	_stats.low_health = minf(_stats.low_health, _hero.health)
	_stats.low_armor = minf(_stats.low_armor, _hero.armor)


func _died(_killer: StringName) -> void:
	_stats.deaths += 1


func _finish(_result: Dictionary) -> void:
	_snapshot(&"exit")
	_checks.check(_samples.size() == 4, "two checkpoint snapshots between arrival and exit")
	_checks.check(_stats.fired > 0 and _stats.reloaded > 0, "pilot spent and refilled its starter")
	if _stats.deaths == 0:
		var supplied: int = int(_stats.pickups.get(&"ammo_bolt", 0))
		_checks.check(
				_samples[0].bolt + supplied - _stats.fired == _samples[-1].bolt,
				"all units from start, supply and expenditure accounted for"
		)
	print("FIELD_ECONOMY_LEDGER ", JSON.stringify(_stats))
