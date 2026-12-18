extends CharacterBody3D
## Test-only enemy for tests/squad/sq_run_check.gd: exact health, no AI unless `active`, and the
## SquadEnemy contract (receive_hit, is_alive, is_hittable, aim_point, size_class, spawn_cost,
## setup(coeff, map)). Game spawns use the real SQ-ENEMY scenes. Health derives from spawn cost
## unless base_health is set.

@export var base_health: float = 0.0
@export var move_speed: float = 4.5
@export var contact_damage: float = 6.0
@export var contact_range: float = 1.4
@export var contact_interval: float = 1.0
@export var gravity: float = 24.0
@export var is_boss: bool = false
@export var active: bool = true
@export var spawn_cost: int = 6
@export_enum("small", "medium", "large", "boss") var size_name: String = "small"

var size_class: StringName = &"small"
var level: int = 1
var max_health: float = 1.0
var health: float = 1.0
var damage_scale: float = 1.0
var _setup_done: bool = false
var _alive: bool = true
var _contact_left: float = 0.0
var _map_number: int = 1


func setup(coeff: float, map_number: int = 1) -> void:
	_setup_done = true
	_map_number = map_number
	level = 1 + maxi(0, int(floor((coeff - 1.0) / 0.33 + 0.0001)))
	damage_scale = 1.0 + 0.2 * float(level - 1)
	var base: float = base_health if base_health > 0.0 else maxf(float(spawn_cost) * 6.5, 30.0)
	max_health = base if is_boss else base * (1.0 + 0.3 * float(level - 1))
	health = max_health


func _ready() -> void:
	add_to_group(&"enemy")
	add_to_group(&"squad_enemy")
	size_class = StringName(size_name)
	if is_boss:
		size_class = &"boss"
		spawn_cost = 0
	if not _setup_done:
		setup(1.0, 1)
	var model: Node3D = get_node_or_null(^"Model") as Node3D
	if model != null:
		var s: float = {&"small": 0.8, &"medium": 2.0, &"large": 5.0, &"boss": 10.0}.get(size_class, 1.0) / 2.0
		model.scale = Vector3.ONE * s
	_announce.call_deferred()


func _announce() -> void:
	if not is_inside_tree():
		return
	SquadEvents.enemy_spawned.emit(self)
	if size_class == &"boss":
		SquadEvents.boss_spawned.emit(self)


func is_alive() -> bool:
	return _alive


func is_hittable() -> bool:
	return _alive


func aim_point() -> Vector3:
	return global_position + Vector3.UP * 0.5


func receive_hit(info: HitInfo) -> void:
	if not _alive:
		return
	health -= info.damage
	if health <= 0.0:
		health = 0.0
		_alive = false
		info.killed = true
		info.overkill = info.damage > max_health * 0.5
		if size_class == &"boss":
			SquadEvents.boss_defeated.emit(self)
		_remove.call_deferred()


func _remove() -> void:
	queue_free()


func _physics_process(delta: float) -> void:
	if not _alive:
		return
	if not is_on_floor():
		velocity.y -= gravity * delta
	var target: Node3D = _nearest_hero() if active else null
	var flat := Vector3.ZERO
	if target != null:
		flat = target.global_position - global_position
		flat.y = 0.0
		_contact_left -= delta
		if flat.length() <= contact_range and _contact_left <= 0.0:
			_contact_left = contact_interval
			target.call(&"take_damage", contact_damage * damage_scale, global_position, &"placeholder")
	var dir: Vector3 = flat.normalized() if flat.length() > contact_range * 0.8 else Vector3.ZERO
	velocity.x = dir.x * move_speed
	velocity.z = dir.z * move_speed
	move_and_slide()


func _nearest_hero() -> Node3D:
	var best: Node3D = null
	var best_d: float = INF
	for node in get_tree().get_nodes_in_group(&"squad_hero"):
		var hero := node as Node3D
		if hero == null or not bool(hero.call(&"is_targetable")):
			continue
		var d: float = hero.global_position.distance_squared_to(global_position)
		if d < best_d:
			best_d = d
			best = hero
	return best
