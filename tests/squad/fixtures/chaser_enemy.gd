extends CharacterBody3D
## Minimal moving enemy stand-in for bot tests: group `enemy`, chases the nearest targetable hero
## (respects is_targetable / taunt like SquadEnemy), slaps for `damage` every `attack_interval`
## within `reach`, takes hits through receive_hit. Not shipped (tests/ is excluded from exports).

@export var max_health: float = 120.0
@export var speed: float = 3.5
@export var reach: float = 1.6
@export var damage: float = 4.0
@export var attack_interval: float = 1.2
@export var gravity: float = 20.0
@export var size_class: StringName = &"small"
## False = stands still (target practice).
@export var chase: bool = true
@export var respawn: bool = false

var health: float = 0.0
var hits: int = 0
var _alive: bool = true
var _attack_cd: float = 0.0
var _home: Vector3 = Vector3.ZERO
var _knock: Vector3 = Vector3.ZERO
var _root_left: float = 0.0


func _ready() -> void:
	add_to_group(&"enemy")
	health = max_health
	_home = global_position


func receive_hit(info: HitInfo) -> void:
	if not _alive:
		return
	hits += 1
	health -= info.damage
	if health <= 0.0:
		info.killed = true
		_alive = false
		visible = false
		collision_layer = 0
		if respawn:
			get_tree().create_timer(4.0, false, true).timeout.connect(_respawn)


func _respawn() -> void:
	if not is_inside_tree():
		return
	global_position = _home
	health = max_health
	_alive = true
	visible = true
	collision_layer = 4


func is_alive() -> bool:
	return _alive


func is_hittable() -> bool:
	return _alive


func aim_point() -> Vector3:
	return global_position + Vector3(0.0, 0.9, 0.0)


func apply_knockback(v: Vector3, _seconds: float = 0.3) -> void:
	_knock = Vector3(v.x, 0.0, v.z)


func apply_root(seconds: float) -> void:
	_root_left = maxf(_root_left, seconds)


func _physics_process(delta: float) -> void:
	if not _alive:
		return
	_attack_cd -= delta
	_root_left -= delta
	var target: Node3D = _target()
	var v := Vector3.ZERO
	if target != null and chase and _root_left <= 0.0:
		var to: Vector3 = target.global_position - global_position
		to.y = 0.0
		if to.length() > reach * 0.8:
			v = to.normalized() * speed
		if to.length() <= reach and _attack_cd <= 0.0:
			_attack_cd = attack_interval
			CombatEvents.enemy_attack.emit(self, &"chaser_slap")
			target.call(&"take_damage", damage, global_position, &"chaser")
	velocity.x = v.x + _knock.x
	velocity.z = v.z + _knock.z
	_knock = _knock.move_toward(Vector3.ZERO, 30.0 * delta)
	if not is_on_floor():
		velocity.y -= gravity * delta
	move_and_slide()


func _target() -> Node3D:
	var best: Node3D = null
	var best_d: float = 30.0
	for node in get_tree().get_nodes_in_group(&"taunt_source"):
		var t := node as Node3D
		if t != null and t.global_position.distance_to(global_position) <= float(t.get_meta(&"taunt_radius", 10.0)):
			return t
	for node in get_tree().get_nodes_in_group(&"squad_hero"):
		var h := node as Node3D
		if h == null or not bool(h.call(&"is_targetable")):
			continue
		var d: float = h.global_position.distance_to(global_position)
		if d < best_d:
			best_d = d
			best = h
	return best
