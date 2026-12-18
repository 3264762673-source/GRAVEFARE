extends Node3D
## Authoritative timed damage volume. The visible pool matches these exported gameplay values.

@export var radius: float = 2.4
@export var duration: float = 5.0
@export var tick_interval: float = 0.5
@export var damage: float = 5.0

var system: OccultSystem
var remaining: float = 0.0
var _tick_left: float = 0.0
var _level: int = 1


func configure(owner_system: OccultSystem, weapon_level: int) -> void:
	system = owner_system
	_level = weapon_level
	duration += 0.75 * float(_level - 1)
	damage += 1.5 * float(_level - 1)
	remaining = duration
	_tick_left = 0.05
	var pool := get_node_or_null("Pool") as MeshInstance3D
	if pool != null:
		pool.scale = Vector3(radius, radius, radius)


func _ready() -> void:
	add_to_group(&"occult_zone")


func _physics_process(delta: float) -> void:
	if system == null or not is_instance_valid(system.player) or not system.player.alive:
		queue_free()
		return
	remaining -= delta
	if remaining <= 0.0:
		queue_free()
		return
	_tick_left -= delta
	if _tick_left > 0.0:
		return
	_tick_left += tick_interval
	var visual_time := fmod((duration - remaining) / maxf(duration, 0.01), 1.0)
	var pool := get_node_or_null("Pool") as MeshInstance3D
	if pool != null:
		pool.set_instance_shader_parameter(&"progress", visual_time)
	for node in get_tree().get_nodes_in_group(&"enemy"):
		var enemy := node as Enemy
		if enemy == null or not enemy.is_hittable():
			continue
		var at := enemy.aim_point()
		if Vector2(at.x - global_position.x, at.z - global_position.z).length() > radius:
			continue
		var query := PhysicsRayQueryParameters3D.create(global_position + Vector3.UP * 0.2, at, 1)
		if not get_world_3d().direct_space_state.intersect_ray(query).is_empty():
			continue
		system.deal_hit(enemy, at, &"holy_water", damage, Vector3.DOWN)


func _exit_tree() -> void:
	if is_instance_valid(system):
		system.prune_transients()
