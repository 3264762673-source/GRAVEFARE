class_name ClosetTrigger
extends Node3D
## D-30 Doom-style monster closet. The pack does not exist in the level until the player
## opens a door, takes a key, finds a secret wall, takes a weapon pad or walks into the zone.
## Spawns are registered as extra kills (the clear objective keeps only the first-hall guards),
## aggroed at once, and arrive staggered so the surprise reads.

signal sprung(count: int)

enum Kind { DOOR, KEY, SECRET, PAD, ZONE }

@export var trigger_kind: Kind = Kind.DOOR
## DOOR: grid cell of the door (metadata/cell). KEY: &"red"/&"blue". SECRET: secret_index.
## PAD: weapon id. ZONE: the player entering within `zone_radius` springs it.
@export var door_cell: Vector2i = Vector2i(-1, -1)
@export var key_color: StringName = &""
@export var secret_index: int = -1
@export var weapon_id: StringName = &""
@export var zone_radius: float = 4.0
## Seconds between the trigger and the first spawn.
@export var delay: float = 0.35
## One entry per enemy: scene + data + offset (x/z metres) from this node.
@export var scenes: Array[PackedScene] = []
@export var datas: Array[EnemyData] = []
@export var offsets: Array[Vector2] = []
## Spacing between consecutive spawns (seconds).
@export var stagger: float = 0.18

## Doom pays for its closets: clearing the whole pack drops an ammo box and a health pack where
## the first enemy stood.
@export var reward_health: PackedScene = preload("res://game/level/PickupHealth.tscn")
@export var reward_ammo: PackedScene = preload("res://game/level/PickupAmmo9.tscn")

var fired: bool = false
var rewarded: bool = false
var spawned: Array[Enemy] = []
## World positions where the pack appeared (for checks).
var spawn_points: Array[Vector3] = []


func _ready() -> void:
	add_to_group(&"closet")
	match trigger_kind:
		Kind.DOOR:
			CombatEvents.door_opened.connect(_on_door_opened)
		Kind.KEY, Kind.PAD:
			CombatEvents.pickup_collected.connect(_on_pickup)
		Kind.SECRET:
			CombatEvents.secret_found.connect(_on_secret)
	set_physics_process(trigger_kind == Kind.ZONE)
	CombatEvents.enemy_killed.connect(_on_enemy_killed)


func _physics_process(_delta: float) -> void:
	if fired:
		return
	var player := get_tree().get_first_node_in_group(&"player") as FpsPlayer
	if player != null and player.alive and player.global_position.distance_to(global_position) <= zone_radius:
		spring(player)


func _on_door_opened(door: Node3D) -> void:
	if fired or door == null:
		return
	var cell: Variant = door.get_meta(&"cell", Vector2i(-2, -2))
	if cell is Vector2i and cell == door_cell:
		_spring_player.call_deferred()


func _on_secret(index: int) -> void:
	if not fired and index == secret_index:
		_spring_player.call_deferred()


func _on_pickup(kind: StringName, _amount: int) -> void:
	if fired:
		return
	if trigger_kind == Kind.KEY and kind == StringName("key_%s" % key_color):
		_spring_player.call_deferred()
	elif trigger_kind == Kind.PAD and kind == StringName("weapon_%s" % weapon_id):
		_spring_player.call_deferred()


func _spring_player() -> void:
	var player := get_tree().get_first_node_in_group(&"player") as FpsPlayer
	if player != null and player.alive:
		spring(player)


## Spawn the pack now (also called by checks). Returns the number of enemies that will be created.
func spring(player: FpsPlayer) -> int:
	if fired:
		return 0
	fired = true
	var count: int = mini(scenes.size(), offsets.size())
	GameState.register_enemies(count)
	GameState.notify(&"closet.sprung", "A hidden closet opened!", {})
	_stage(player, count)
	sprung.emit(count)
	return count


func _stage(player: FpsPlayer, count: int) -> void:
	if delay > 0.0:
		await get_tree().create_timer(delay).timeout
	for i in count:
		if not is_inside_tree():
			return
		_spawn_one(player, i)
		if stagger > 0.0 and i < count - 1:
			await get_tree().create_timer(stagger).timeout


func _spawn_one(player: FpsPlayer, index: int) -> void:
	var scene: PackedScene = scenes[index]
	if scene == null:
		return
	var enemy := scene.instantiate() as Enemy
	if enemy == null:
		return
	if index < datas.size() and datas[index] != null:
		enemy.data = datas[index]
	get_parent().add_child(enemy)
	var offset: Vector2 = offsets[index]
	enemy.global_position = global_position + Vector3(offset.x, 0.0, offset.y)
	enemy.call(&"_notice", player)
	spawned.append(enemy)
	spawn_points.append(enemy.global_position)


func _on_enemy_killed(_enemy: Node3D, _info: HitInfo) -> void:
	if not fired or rewarded or spawned.size() < mini(scenes.size(), offsets.size()):
		return
	for e in spawned:
		if is_instance_valid(e) and e.is_alive():
			return
	rewarded = true
	_drop_reward.call_deferred()


func _drop_reward() -> void:
	var parent := get_parent()
	if parent == null or not is_inside_tree() or spawn_points.is_empty():
		return
	var base: Vector3 = spawn_points[0]
	var items: Array[PackedScene] = [reward_ammo, reward_health]
	for i in items.size():
		if items[i] == null:
			continue
		var item := items[i].instantiate() as Node3D
		parent.add_child(item)
		item.global_position = base + Vector3(0.6 * float(i), 0.05, 0.0)
