extends Node3D
## A data coin dropped by a kill: pops up, then homes in on the player hero and pays its value
## into the wallet on arrival (AI kills pay the player too, design §6). Coins never get lost: they
## arrive after max_lifetime even if the player is unreachable.

@export var pop_time: float = 0.35
@export var pop_speed: float = 4.0
@export var start_speed: float = 6.0
@export var acceleration: float = 30.0
@export var max_speed: float = 40.0
@export var collect_distance: float = 0.9
@export var max_lifetime: float = 4.0
@export var spin_speed: float = 6.0

var value: int = 1
var economy: Node
## Pop direction (radians) chosen by the economy's seeded stream; NAN = pick one here.
var pop_angle: float = NAN
var _age: float = 0.0
var _speed: float = 0.0
var _velocity: Vector3 = Vector3.ZERO
var _done: bool = false


func _ready() -> void:
	add_to_group(&"data_coin")
	var angle: float = pop_angle if not is_nan(pop_angle) else randf() * TAU
	_velocity = Vector3(cos(angle), 1.6, sin(angle)).normalized() * pop_speed
	_speed = start_speed


func _physics_process(delta: float) -> void:
	if _done:
		return
	_age += delta
	rotate_y(spin_speed * delta)
	if _age < pop_time:
		global_position += _velocity * delta
		_velocity.y -= 12.0 * delta
		return
	var hero: Node3D = economy.call(&"player_hero") if economy != null else null
	if hero == null or _age >= max_lifetime:
		arrive()
		return
	var goal: Vector3 = hero.global_position + Vector3.UP * 1.0
	var to_goal: Vector3 = goal - global_position
	var dist: float = to_goal.length()
	_speed = minf(_speed + acceleration * delta, max_speed)
	if dist <= collect_distance or dist <= _speed * delta:
		arrive()
		return
	global_position += to_goal / dist * _speed * delta


func arrive() -> void:
	if _done:
		return
	_done = true
	if economy != null and is_instance_valid(economy):
		economy.call(&"coin_arrived", value)
	queue_free()
