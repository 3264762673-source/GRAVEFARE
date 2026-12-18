class_name AmbushTrigger
extends Area3D
## D-29 Doom-style ambush. Two ways to spring it, once per level:
##  * walk into the volume, or
##  * collect the weapon pad named in `weapon_trigger` (the pack spawns around the player the
##    moment the new gun is in hand, so the first thing it meets is a test of that gun).
## The pack is registered as extra kills and aggroed at once. Pad-triggered packs spawn on a ring
## around the player at spots with an unobstructed line from the player's eye, so nobody appears
## inside a wall.

signal sprung()
signal cleared()

## Enemy scene to spawn; the chapter's Scroller variant.
@export var enemy_scene: PackedScene
@export var enemy_data: EnemyData
## Offsets from this node (metres, x/z) used for volume-triggered packs.
@export var spawn_offsets: Array[Vector2] = [Vector2(-3.0, -3.0), Vector2(3.0, -3.0), Vector2(0.0, -5.0)]
## Weapon id whose pad springs this ambush (empty = walk-in volume only).
@export var weapon_trigger: StringName = &""
@export var pack_size: int = 3
@export var ring_radius: Vector2 = Vector2(5.0, 8.0)

## Reward for clearing the pack: a health pack and an ammo box where the ambush started.
@export var reward_health: PackedScene = preload("res://game/level/PickupHealth.tscn")
@export var reward_ammo: PackedScene = preload("res://game/level/PickupAmmo9.tscn")

var fired: bool = false
var rewarded: bool = false
var spawned: Array[Enemy] = []


func _ready() -> void:
	add_to_group(&"ambush")
	body_entered.connect(_on_body_entered)
	if weapon_trigger != &"":
		CombatEvents.pickup_collected.connect(_on_pickup)
	CombatEvents.enemy_killed.connect(_on_enemy_killed)


func _on_body_entered(body: Node) -> void:
	if weapon_trigger != &"" or fired or not (body is FpsPlayer) or not (body as FpsPlayer).alive:
		return
	spring(body as FpsPlayer)


func _on_enemy_killed(_enemy: Node3D, _info: HitInfo) -> void:
	if not fired or rewarded or spawned.is_empty():
		return
	for e in spawned:
		if is_instance_valid(e) and e.is_alive():
			return
	rewarded = true
	cleared.emit()
	_drop_reward.call_deferred()


func _drop_reward() -> void:
	var parent := get_parent()
	if parent == null or not is_inside_tree():
		return
	var spots: Array[Vector3] = [global_position + Vector3(-0.7, 0.05, 0.0), global_position + Vector3(0.7, 0.05, 0.0)]
	var scenes: Array[PackedScene] = [reward_health, reward_ammo]
	for i in 2:
		if scenes[i] == null:
			continue
		var item := scenes[i].instantiate() as Node3D
		parent.add_child(item)
		item.global_position = spots[i]
	GameState.notify(&"ambush.cleared", "Ambush cleared", {})


func _on_pickup(kind: StringName, _amount: int) -> void:
	if fired or weapon_trigger == &"" or kind != StringName("weapon_%s" % weapon_trigger):
		return
	var player := get_tree().get_first_node_in_group(&"player") as FpsPlayer
	if player != null and player.alive:
		spring(player)


## Spawn the pack now (also called by checks). Returns the number of enemies created.
func spring(player: FpsPlayer) -> int:
	if fired or enemy_scene == null:
		return 0
	fired = true
	var points: Array[Vector3] = _points_around(player) if weapon_trigger != &"" else _fixed_points()
	var parent := get_parent()
	for point in points:
		var enemy := enemy_scene.instantiate() as Enemy
		if enemy == null:
			continue
		if enemy_data != null:
			enemy.data = enemy_data
		parent.add_child(enemy)
		enemy.global_position = point
		enemy.call(&"_notice", player)
		spawned.append(enemy)
	GameState.register_enemies(spawned.size())
	GameState.notify(&"ambush.sprung", "Ambush!", {})
	sprung.emit()
	set_deferred(&"monitoring", false)
	return spawned.size()


func _fixed_points() -> Array[Vector3]:
	var result: Array[Vector3] = []
	for offset in spawn_offsets:
		result.append(global_position + Vector3(offset.x, 0.0, offset.y))
	return result


## Ring around the player, nearest-to-farthest radii, first `pack_size` spots with a clear line.
func _points_around(player: FpsPlayer) -> Array[Vector3]:
	var result: Array[Vector3] = []
	var space := player.get_world_3d().direct_space_state
	var eye: Vector3 = player.eye_position()
	var base_angle: float = player.rotation.y + PI * 0.5
	for ring in 2:
		var radius: float = lerpf(ring_radius.x, ring_radius.y, float(ring))
		for step in 12:
			if result.size() >= pack_size:
				return result
			var angle: float = base_angle + float(step) * TAU / 12.0 * (1.0 if step % 2 == 0 else -1.0)
			var dir := Vector3(cos(angle), 0.0, sin(angle))
			var target: Vector3 = player.global_position + dir * radius
			var query := PhysicsRayQueryParameters3D.create(eye, target + Vector3(0, 1.6, 0), 1, [player.get_rid()])
			if not space.intersect_ray(query).is_empty():
				continue
			var too_close := false
			for existing in result:
				if existing.distance_to(target) < 1.6:
					too_close = true
			if not too_close:
				result.append(target)
	return result
