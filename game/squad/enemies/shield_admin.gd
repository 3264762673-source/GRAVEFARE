extends SquadEnemy
## 护盾网管 (design.md §5): medium 2 m support. The router antenna flashes blue for the
## telegraph time, then blue links give every other enemy within `link_radius` (10 m) a shield
## of 50% of its max health. Links break beyond `break_radius` or when the admin dies; the
## shield is not refilled until the next link cycle. The router on its back is a weak point
## (Area3D in group `weakpoint`, def.weakpoint_multiplier = 2). It defends itself with a slow
## packet bolt. Bosses are not shielded (agent choice: keeps boss health bars predictable).

signal link_added(enemy: Node3D)
signal link_removed(enemy: Node3D)

@export var link_radius: float = 10.0
@export var break_radius: float = 12.0
@export var shield_fraction: float = 0.5
@export var link_cooldown: float = 8.0
## Preferred distance from the target: stays behind its allies.
@export var keep_distance: float = 14.0
@export var bolt_scene: PackedScene = preload("res://game/squad/enemies/EnemyOrb.tscn")
@export var bolt_speed: float = 10.0
@export var max_fire_distance: float = 22.0

const ATTACK_LINK := &"admin_link"
const ATTACK_BOLT := &"admin_bolt"

var links: Array[SquadEnemy] = []
## Refreshed at perception rate so the per-frame attack check stays cheap.
var _has_candidates: bool = false


func _think() -> void:
	super._think()
	_check_links()
	_has_candidates = not _link_candidates().is_empty()
	# Supports allies even before it has a hero target of its own.
	if state == STATE_IDLE and _has_candidates and cooldown_ready(ATTACK_LINK):
		_start_link()


func _try_attack(distance: float) -> bool:
	if cooldown_ready(ATTACK_LINK) and _has_candidates:
		_start_link()
		return true
	if target_visible and distance <= max_fire_distance and cooldown_ready(ATTACK_BOLT):
		set_cooldown(ATTACK_BOLT, def.attack_cooldown)
		start_attack(ATTACK_BOLT, def.telegraph_time, 0.1, ATTACK_BOLT, aim_point(), 0.35)
		return true
	return false


## Antenna flashes blue for the telegraph time; the circle is the 10 m link range.
func _start_link() -> void:
	set_cooldown(ATTACK_LINK, link_cooldown)
	start_attack(ATTACK_LINK, def.telegraph_time, 0.1, ATTACK_LINK, router_point(), link_radius)


## World position of the router weak point (model RouterAnchor; follows the spine bone).
func router_point() -> Vector3:
	var router: Node3D = _model_marker(&"RouterAnchor")
	return router.global_position if router != null else aim_point()


func _attack_fire(id: StringName) -> void:
	if id == ATTACK_LINK:
		for ally: SquadEnemy in _link_candidates():
			ally.add_shield_link(self, ally.max_health * shield_fraction)
			if not links.has(ally):
				links.append(ally)
				link_added.emit(ally)
		return
	if target != null:
		fire_projectile(bolt_scene, aim_point() + _attack_dir * 0.7, _hero_aim(target), bolt_speed, def.damage)


func _link_candidates() -> Array[SquadEnemy]:
	var found: Array[SquadEnemy] = []
	for node: Node in get_tree().get_nodes_in_group(&"squad_enemy"):
		var ally: SquadEnemy = node as SquadEnemy
		if ally == null or ally == self or not ally.is_alive() or ally.size_class == &"boss":
			continue
		if ally.global_position.distance_to(global_position) > link_radius:
			continue
		if ally.shield_source == self and ally.shield > 0.0:
			continue
		found.append(ally)
	return found


func _check_links() -> void:
	for i: int in range(links.size() - 1, -1, -1):
		var ally: SquadEnemy = links[i]
		var broken: bool = not is_instance_valid(ally) or not ally.is_alive() or ally.shield_source != self \
				or ally.global_position.distance_to(global_position) > break_radius
		if broken:
			if is_instance_valid(ally):
				ally.remove_shield_link(self)
			links.remove_at(i)
			link_removed.emit(ally)


func _chase_motion(delta: float) -> Vector3:
	if target == null:
		return Vector3.ZERO
	var distance: float = _target_distance()
	if target_sensed and distance < keep_distance - 2.0:
		_face_target(delta)
		return -_flat_dir_to(target.global_position) * _move_speed() * 0.6
	if target_sensed and distance <= keep_distance + 2.0:
		_face_target(delta)
		return Vector3.ZERO
	return super._chase_motion(delta)


func _on_death(_info: HitInfo) -> void:
	for ally: SquadEnemy in links:
		if is_instance_valid(ally):
			ally.remove_shield_link(self)
			link_removed.emit(ally)
	links.clear()
