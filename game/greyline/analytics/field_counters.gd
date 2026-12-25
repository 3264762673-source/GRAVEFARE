extends RefCounted
## CombatEvents is a read-only source. No I/O, formatting or gameplay changes
## inside a combat callback. The owner takes snapshots at coarse boundaries.

const GUNS := [&"bolter", &"rail", &"heavy_minigun", &"glock17", &"ak74n", &"mp133"]
const CAUSES := [
	&"xeno",
	&"xeno_spitter",
	&"xeno_winged",
	&"xeno_brute",
	&"xeno_brute_boss",
	&"xeno_bloater",
	&"xeno_witch",
	&"scroller",
	&"fall",
	&"steam",
	&"d54_steam",
	&"molten",
	&"lava",
	&"fire",
	&"train",
	&"crush",
	&"hazard",
	&"void",
	&"explosion",
]
const ZONES := [
	&"core",
	&"deck",
	&"gallery",
	&"entry",
	&"low_pass",
	&"pump",
	&"tunnel",
	&"ground_north",
	&"ground_south",
	&"hall",
	&"lift",
	&"bottom",
	&"rim",
	&"ring_high",
	&"grate_walk",
	&"ring_mid",
	&"ring_low",
]

var active := false
var first := ""
var counts: Dictionary = {}
var fire: Dictionary = {}


static func death(cause: StringName, chapter: int, mission: Node, player: Node) -> Dictionary:
	var zone: StringName = &"objective"
	if chapter == 2 or chapter == 4:
		var area: StringName = mission.zone_of(player.global_position)
		zone = area if area in ZONES else &"unknown"
	return { "cause": cause if cause in CAUSES else &"other", "area": zone }


static func route(chapter: int, mission: Node) -> Dictionary:
	if not is_instance_valid(mission):
		return {}
	var stats: Dictionary = mission.stats
	var facts := {
		"peak_enemies": clampi(int(stats.get("peak_alive", 0)), 0, 255),
		"armor_gained": clampi(int(stats.get("armor_gained", 0)), 0, 99999),
	}
	match chapter:
		2:
			if not mission.shut_order.is_empty():
				facts["valve_first"] = "high" if mission.shut_order[0] == &"high" else "low"
				facts["valves"] = mini(mission.shut_order.size(), 2)
		3:
			if not mission.switch_order.is_empty():
				facts["switch_first"] = "s1" if mission.switch_order[0] == &"s1" else "s2"
				facts["switches"] = mini(mission.switch_order.size(), 2)
			facts["cart_down"] = clampi(mission.cart_disables, 0, 9999)
			facts["repairs"] = clampi(mission.cart_repairs, 0, 9999)
		4:
			facts["brake"] = bool(mission.brake.used)
			facts["recoveries"] = clampi(mission.dock_recoveries, 0, 9999)
		5:
			if stats.get("core_route", "") in ["wing", "yard"]:
				facts["path"] = stats.core_route
			facts["weight"] = bool(stats.get("counterweight", false))
			facts["catches"] = clampi(int(stats.get("rail_catches", 0)), 0, 9999)
			if int(stats.get("alive_at_departure", -1)) >= 0:
				facts["departure_alive"] = mini(int(stats.alive_at_departure), 255)
	return facts


func bind(bus: Node) -> void:
	bus.weapon_fired.connect(_shot)
	bus.enemy_killed.connect(_count.bind("kills").unbind(2))
	bus.hit_landed.connect(_count.bind("hits").unbind(1))
	bus.player_damaged.connect(_damage)
	bus.player_healed.connect(_heal)
	bus.pickup_collected.connect(_pickup)
	bus.reload_started.connect(_reload)
	bus.reload_finished.connect(_count.bind("reloads").unbind(1))
	bus.weapon_switched.connect(_count.bind("switches").unbind(1))
	bus.dry_fire.connect(_count.bind("dry").unbind(1))
	bus.execution_started.connect(_count.bind("executions").unbind(1))
	bus.melee_swung.connect(_attack.bind("melee").unbind(1))
	bus.kicked.connect(_attack.bind("kicks").unbind(1))


func reset() -> void:
	active = false
	counts.clear()
	fire.clear()
	first = ""


func _count(key: String, amount: int = 1) -> void:
	if active:
		counts[key] = clampi(int(counts.get(key, 0)) + amount, 0, 999999)


func _attack(key: String) -> void:
	if active:
		_count(key)
		if first.is_empty():
			first = "attack"


func _shot(weapon: StringName, _muzzle: Transform3D) -> void:
	if not active:
		return
	_attack("shots")
	var key: StringName = weapon if weapon in GUNS else &"other"
	fire[key] = mini(999999, int(fire.get(key, 0)) + 1)


func _damage(amount: float, _direction: Vector3, _source: StringName) -> void:
	_count("damage", roundi(amount))


func _heal(amount: float, _source: StringName) -> void:
	_count("healing", roundi(amount))


func _pickup(kind: StringName, amount: int) -> void:
	_count("pickups")
	if kind == &"ammo" or String(kind).begins_with("ammo_"):
		_count("ammo_taken", amount)


func _reload(_weapon: StringName, empty: bool) -> void:
	_count("reload_starts")
	if empty:
		_count("empty_reload")
