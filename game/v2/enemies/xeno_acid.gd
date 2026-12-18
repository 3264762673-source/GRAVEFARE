extends Area3D
## D40-MONSTERS: the spitter's acid glob (docs/design_v2.md §18.4). Flies straight at `speed` and
## sweeps a ray each physics step (world + player) so it cannot tunnel through thin walls.
## On the marine it goes through FpsPlayer.resolve_enemy_attack as a `normal` attack: block reduces
## it, parry negates it, and a dodge's invulnerability lets the glob fly on. On the world it bursts
## and leaves a short-lived acid puddle on the floor below. Live globs are capped (`max_alive`).

const PUDDLE_SCENE := "res://game/v2/enemies/XenoAcidPuddle.tscn"

@export var speed: float = 14.0
@export var damage: float = 12.0
@export var lifetime: float = 2.2
@export var max_alive: int = 24
## Radius around the marine's chest that counts as a hit (on top of the swept ray).
@export var hit_radius: float = 0.55
@export var source_id: StringName = &"xeno_spitter"
@export var leaves_puddle: bool = true

static var _alive: Array[Node] = []

var shooter: Node3D
var direction: Vector3 = Vector3.FORWARD
## Last defence result against the marine (&"" until it reached the marine). Checks read it.
var last_result: StringName = &""
var _age: float = 0.0
var _ignore_player: bool = false
var _exclude: Array[RID] = []


## Globs currently in flight (all spitters).
static func live_count() -> int:
	_alive = _alive.filter(func(n: Node) -> bool: return is_instance_valid(n))
	return _alive.size()


func _enter_tree() -> void:
	_alive.append(self)


func _exit_tree() -> void:
	_alive.erase(self)


## Fire from `from` along `dir`. `by` (the spitter) is excluded from the sweep.
func launch(from: Vector3, dir: Vector3, by: Node3D) -> void:
	global_position = from
	direction = dir.normalized() if dir.length() > 0.001 else Vector3.FORWARD
	shooter = by
	if by is CollisionObject3D:
		_exclude.append((by as CollisionObject3D).get_rid())
	if absf(direction.dot(Vector3.UP)) < 0.99:
		look_at(global_position + direction, Vector3.UP)


func _physics_process(delta: float) -> void:
	_age += delta
	if _age >= lifetime:
		queue_free()
		return
	var from := global_position
	var to := from + direction * speed * delta
	var player := get_tree().get_first_node_in_group(&"player") as FpsPlayer
	if player != null and player.alive and not _ignore_player:
		var chest := player.global_position + Vector3(0, 0.95, 0)
		if _segment_distance(from, to, chest) <= hit_radius:
			var result := _strike(player)
			if result == &"dodged" or result == &"perfect_dodge" or result == &"immune":
				# Evaded: the glob flies on and can no longer hit this marine.
				_ignore_player = true
				_exclude.append(player.get_rid())
			else:
				_splash(chest - direction * 0.3, false)
				return
	var query := PhysicsRayQueryParameters3D.create(from, to, 1, _exclude)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		_splash(hit.position as Vector3, true)
		return
	global_position = to


func _strike(player: FpsPlayer) -> StringName:
	if player.defence_enabled:
		last_result = player.resolve_enemy_attack(self, damage, &"normal", source_id)
	else:
		player.take_damage(damage, global_position, source_id)
		last_result = &"hit"
	return last_result


func _splash(at: Vector3, world: bool) -> void:
	if world and leaves_puddle and is_inside_tree():
		var down := PhysicsRayQueryParameters3D.create(
				at + Vector3(0, 0.2, 0),
				at + Vector3(0, -4.0, 0),
				1
		)
		var floor_hit := get_world_3d().direct_space_state.intersect_ray(down)
		if not floor_hit.is_empty() and ResourceLoader.exists(PUDDLE_SCENE):
			var puddle := (load(PUDDLE_SCENE) as PackedScene).instantiate() as Node3D
			get_parent().add_child(puddle)
			puddle.global_position = (floor_hit.position as Vector3) + Vector3(0, 0.03, 0)
	queue_free()


static func _segment_distance(a: Vector3, b: Vector3, p: Vector3) -> float:
	var ab := b - a
	var len2 := ab.length_squared()
	if len2 < 0.000001:
		return a.distance_to(p)
	var t := clampf((p - a).dot(ab) / len2, 0.0, 1.0)
	return (a + ab * t).distance_to(p)
