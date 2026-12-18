extends Node3D
## D40-MONSTERS: acid puddle left where a spitter glob hits the world. Lasts `lifetime`, fades out
## and burns a marine standing in it with small plain take_damage ticks (not a telegraphed attack,
## so it is not routed through resolve_enemy_attack). At most `max_alive` puddles exist.

@export var lifetime: float = 3.0
@export var radius: float = 0.8
@export var damage_per_second: float = 4.0
@export var tick: float = 0.5
@export var max_alive: int = 8
@export var source_id: StringName = &"xeno_spitter"

static var _alive: Array[Node] = []

var _age: float = 0.0
var _tick_left: float = 0.0
var _material: StandardMaterial3D
var _base_alpha: float = 1.0

@onready var _mesh: MeshInstance3D = $Mesh


static func live_count() -> int:
	_alive = _alive.filter(func(n: Node) -> bool: return is_instance_valid(n))
	return _alive.size()


func _ready() -> void:
	_alive = _alive.filter(func(n: Node) -> bool: return is_instance_valid(n))
	_alive.append(self)
	while _alive.size() > max_alive:
		var oldest: Node = _alive.pop_front()
		if is_instance_valid(oldest):
			oldest.queue_free()
	_material = _mesh.get_active_material(0) as StandardMaterial3D
	if _material != null:
		_material = _material.duplicate() as StandardMaterial3D
		_mesh.set_surface_override_material(0, _material)
		_base_alpha = _material.albedo_color.a
	rotation.y = randf() * TAU


func _exit_tree() -> void:
	_alive.erase(self)


func _physics_process(delta: float) -> void:
	_age += delta
	if _age >= lifetime:
		queue_free()
		return
	var fade := clampf((lifetime - _age) / 0.6, 0.0, 1.0)
	if _material != null:
		_material.albedo_color.a = _base_alpha * fade
	_tick_left -= delta
	if _tick_left > 0.0:
		return
	var player := get_tree().get_first_node_in_group(&"player") as FpsPlayer
	if player == null or not player.alive:
		return
	var to := player.global_position - global_position
	if absf(to.y) < 0.6 and Vector2(to.x, to.z).length() <= radius:
		_tick_left = tick
		player.take_damage(damage_per_second * tick, global_position, source_id)
