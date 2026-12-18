extends StaticBody3D
## Fixture target for tests/doom/m1_weapons.gd: records hits, kicks and knockbacks without any
## presentation. Lives in the `enemy` group (or `kickable` only) so the real weapon paths find it.

var health: float = 60.0
## Set false before adding to the tree for kickable-only props.
var enemy_group: bool = true
var hits: Array[HitInfo] = []
var kicks: Array = []
var knockbacks: Array[Vector3] = []


func _ready() -> void:
	collision_layer = 8
	collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.6, 1.2, 0.4)
	shape.shape = box
	shape.position = Vector3(0, 1.0, 0)
	add_child(shape)
	if enemy_group:
		add_to_group(&"enemy")


func aim_point() -> Vector3:
	return global_position + Vector3.UP * 1.25


func is_hittable() -> bool:
	return health > 0.0


func is_alive() -> bool:
	return health > 0.0


func is_executable() -> bool:
	return false


func receive_hit(info: HitInfo) -> void:
	hits.append(info)
	health -= info.damage
	if health <= 0.0:
		info.killed = true


func on_kicked(direction: Vector3, kicker: Node3D) -> void:
	kicks.append({"direction": direction, "kicker": kicker})


func apply_knockback(impulse: Vector3) -> void:
	knockbacks.append(impulse)
