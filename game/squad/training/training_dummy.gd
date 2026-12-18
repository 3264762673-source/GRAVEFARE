extends CharacterBody3D
## Minimal training dummy for squad hero tests and the practice area: group `enemy`, implements
## the SquadEnemy surface heroes use (receive_hit, is_alive, is_hittable, aim_point, size_class,
## apply_knockback, apply_root). Records every hit. `immortal` dummies refill instead of dying.

@export var max_health: float = 100000.0
@export var immortal: bool = true
## small / medium / large / boss (area checks use it for body radius).
@export var size_class: StringName = &"medium"
@export var spawn_cost: int = 0
@export var gravity: float = 20.0

var health: float = 0.0
## [{"id": weapon_id, "damage": float, "killed": bool, "melee": bool}] in arrival order.
var hits: Array[Dictionary] = []
var rooted_for: float = 0.0
var root_calls: int = 0
var knockbacks: Array[Vector3] = []
var _alive: bool = true
var _knock: Vector3 = Vector3.ZERO


func _ready() -> void:
	add_to_group(&"enemy")
	health = max_health


func receive_hit(info: HitInfo) -> void:
	if not _alive:
		return
	health -= info.damage
	if health <= 0.0:
		if immortal:
			health = max_health
		else:
			health = 0.0
			_alive = false
			info.killed = true
	hits.append({"id": info.weapon_id, "damage": info.damage, "killed": info.killed, "melee": info.is_melee})


func is_alive() -> bool:
	return _alive


func is_hittable() -> bool:
	return _alive


func aim_point() -> Vector3:
	return global_position + Vector3(0.0, 1.0, 0.0)


func apply_knockback(impulse: Vector3) -> void:
	knockbacks.append(impulse)
	_knock = Vector3(impulse.x, 0.0, impulse.z)


func apply_root(seconds: float) -> void:
	root_calls += 1
	rooted_for = maxf(rooted_for, seconds)


## Clear records and stand at full health (tests).
func reset_dummy() -> void:
	hits.clear()
	knockbacks.clear()
	root_calls = 0
	rooted_for = 0.0
	health = max_health
	_alive = true
	_knock = Vector3.ZERO
	velocity = Vector3.ZERO


func damage_by(id: StringName) -> Array[float]:
	var out: Array[float] = []
	for h in hits:
		if StringName(h["id"]) == id:
			out.append(float(h["damage"]))
	return out


func _physics_process(delta: float) -> void:
	if rooted_for > 0.0:
		rooted_for -= delta
	velocity.x = _knock.x
	velocity.z = _knock.z
	_knock = _knock.move_toward(Vector3.ZERO, 40.0 * delta)
	if not is_on_floor():
		velocity.y -= gravity * delta
	move_and_slide()
