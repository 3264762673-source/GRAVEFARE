class_name SquadSpawnEntry
extends Resource
## One enemy type the spawn director can buy. Cost, size and per-type alive limits come from the
## scene's EnemyDef (`def` property) or its `spawn_cost` property; the fields below are fallbacks
## for scenes without them.

@export var scene: PackedScene
## Relative pick weight among affordable entries.
@export var weight: float = 10.0
## Pack size range bought in one purchase (each member costs the full spawn cost).
@export var pack_min: int = 1
@export var pack_max: int = 1
@export var fallback_cost: int = 10
@export_enum("small", "medium", "large", "boss") var fallback_size: String = "small"
## 0 = no per-type limit.
@export var fallback_max_alive: int = 0
@export var fallback_max_alive_charging: int = 0

var _resolved: bool = false
var _cost: int = 0
var _size: StringName = &"small"
var _max_alive: int = 0
var _max_alive_charging: int = 0


func cost() -> int:
	_resolve()
	return _cost


func size_class() -> StringName:
	_resolve()
	return _size


func is_small() -> bool:
	return size_class() == &"small"


func max_alive(charging: bool) -> int:
	_resolve()
	return _max_alive_charging if charging and _max_alive_charging > 0 else _max_alive


## Read EnemyDef numbers from the packed scene without instantiating it.
func _resolve() -> void:
	if _resolved:
		return
	_resolved = true
	_cost = fallback_cost
	_size = StringName(fallback_size)
	_max_alive = fallback_max_alive
	_max_alive_charging = fallback_max_alive_charging
	if scene == null:
		return
	# Base scene first, then each inheriting scene's overrides on top.
	var chain: Array[SceneState] = []
	var state: SceneState = scene.get_state()
	while state != null and chain.size() < 8:
		chain.push_front(state)
		state = state.get_base_scene_state()
	for s in chain:
		if s.get_node_count() > 0:
			_read_root(s)


func _read_root(state: SceneState) -> void:
	for i in state.get_node_property_count(0):
		var prop: StringName = state.get_node_property_name(0, i)
		var value: Variant = state.get_node_property_value(0, i)
		if prop == &"def" and value is Resource:
			var def: Resource = value as Resource
			_cost = int(def.get(&"spawn_cost")) if def.get(&"spawn_cost") != null else _cost
			if def.get(&"size_class") != null:
				_size = StringName(str(def.get(&"size_class")))
			if def.get(&"max_alive") != null:
				_max_alive = int(def.get(&"max_alive"))
			if def.get(&"max_alive_charging") != null:
				_max_alive_charging = int(def.get(&"max_alive_charging"))
		elif prop == &"spawn_cost":
			_cost = int(value)
		elif prop == &"size_class" or prop == &"size_name":
			_size = StringName(str(value))
