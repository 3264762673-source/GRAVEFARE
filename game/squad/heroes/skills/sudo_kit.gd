extends HeroKit
## SUDO, agile hunter (design.md §4): repeating crossbow (holding 1 s charges a piercing bolt),
## kunai fan, smoke blink + stealth, snare trap, hunter's mark volley; passive crit + kill refund.
## Charged bolt rule: while primary is held, charge builds; once it reaches `charge_time` the next
## shot is the piercing bolt and the charge restarts (auto-fire continues between them).

@export var bolt_scene: PackedScene
@export var charged_bolt_scene: PackedScene
@export var kunai_scene: PackedScene
@export var trap_scene: PackedScene
@export var mark_bolt_scene: PackedScene
@export var charge_time: float = 1.0
@export var charged_mult: float = 4.5
@export var charged_id: StringName = &"sudo_bolt_charged"
@export var stealth_time: float = 2.0
@export var trap_range: float = 15.0
@export var mark_max: int = 8
@export var mark_range: float = 60.0
@export var mark_cone_deg: float = 120.0
@export var crit_bonus: float = 0.25
@export var kill_mobility_refund: float = 1.0

## Primary charge in seconds (HUD / FX may read it).
var charge: float = 0.0
var _shot_cd: float = 0.0
## Enemies marked by the last burst.
var marked: Array[Node3D] = []


func primary_tick(delta: float, held: bool) -> void:
	_shot_cd -= delta
	if not held or is_reloading():
		charge = 0.0
		_shot_cd = maxf(_shot_cd, 0.0)
		return
	charge += delta
	if _shot_cd > 0.0001:
		return
	if not consume_ammo():
		return
	var charged: bool = charge >= charge_time
	var from: Vector3 = muzzle()
	var dir: Vector3 = hero.aim_direction_from(from)
	var id: StringName = charged_id if charged else data().primary_id
	CombatEvents.weapon_fired.emit(id, muzzle_transform(from, dir))
	if charged:
		charge = 0.0
		launch(charged_bolt_scene, from, dir, charged_mult, id)
	else:
		launch(bolt_scene, from, dir, data().primary_mult(0), id)
	# Carry the remainder so the rate stays exact at any frame rate.
	_shot_cd = maxf(_shot_cd, 0.0) + 1.0 / (data().primary_rate * hero.attack_speed_scale())
	hero.notify_primary(id)


func activate(slot: StringName) -> bool:
	match slot:
		&"secondary":
			_kunai()
			return true
		&"mobility":
			_blink()
			return true
		&"utility":
			_trap()
			return true
		&"burst":
			_mark()
			return true
	return false


func passive_stat(stat_name: StringName) -> float:
	return crit_bonus if stat_name == &"crit" else 0.0


func on_hit_dealt(info: HitInfo) -> void:
	if info.killed:
		hero.reduce_cooldown(&"mobility", kill_mobility_refund)


func _kunai() -> void:
	var hand: Node3D = hero.get_node_or_null(^"hand_l") as Node3D
	var from: Vector3 = hand.global_position if hand != null else hero.aim_origin()
	var dir: Vector3 = hero.aim_direction_from(from)
	hero.face_point(hero.aim_point)
	var n: int = maxi(data().secondary_count, 1)
	# secondary_spread_deg is the angle between neighbouring kunai (5 x 15 deg = 60 deg fan).
	var fan: float = deg_to_rad(data().secondary_spread_deg) * float(n - 1)
	CombatEvents.weapon_fired.emit(data().secondary_id, muzzle_transform(from, dir))
	for i in n:
		var t: float = 0.0 if n == 1 else float(i) / float(n - 1) - 0.5
		var d: Vector3 = dir.rotated(Vector3.UP, -t * fan)
		launch(kunai_scene, from, d, data().secondary_mult, data().secondary_id)


func _blink() -> void:
	var dir: Vector3 = dash_direction()
	var from: Vector3 = hero.global_position + Vector3.UP * 0.9
	var reach: float = data().mobility_distance
	var space: PhysicsDirectSpaceState3D = hero.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * reach, 1, [hero.get_rid()])
	var hit: Dictionary = space.intersect_ray(q)
	if not hit.is_empty():
		reach = maxf(from.distance_to(hit["position"]) - 0.6, 0.0)
	var dest: Vector3 = ground_at(hero.global_position + dir * reach + Vector3.UP * 0.5)
	hero.teleport_to(dest)
	hero.face_point(dest + dir)
	hero.add_buff(&"stealth", stealth_time)


func _trap() -> void:
	if trap_scene == null:
		return
	var at: Vector3 = target_ground(trap_range)
	var trap: Node3D = spawn(trap_scene, Transform3D(Basis.IDENTITY, at))
	if trap.has_method(&"setup"):
		trap.call(&"setup", hero)


func _mark() -> void:
	marked.clear()
	var eye: Vector3 = hero.aim_origin()
	var view: Vector3 = hero.aim_direction_from(eye)
	var cos_half: float = cos(deg_to_rad(mark_cone_deg * 0.5))
	var space: PhysicsDirectSpaceState3D = hero.get_world_3d().direct_space_state
	var found: Array[Node3D] = []
	for e in Combat.enemies(hero.get_tree()):
		var p: Vector3 = Combat.enemy_point(e)
		var to: Vector3 = p - eye
		if to.length() > mark_range or to.normalized().dot(view) < cos_half:
			continue
		if not Combat.line_clear(space, eye, p):
			continue
		found.append(e)
	found.sort_custom(func(a: Node3D, b: Node3D) -> bool: return a.global_position.distance_to(eye) < b.global_position.distance_to(eye))
	for i in mini(found.size(), mark_max):
		marked.append(found[i])
	var waves: int = maxi(data().burst_count, 1)
	for w in waves:
		after(data().burst_duration * float(w) / float(waves), _mark_volley)


func _mark_volley() -> void:
	var from: Vector3 = muzzle()
	for e in marked:
		if Combat.enemy_alive(e):
			var dir: Vector3 = (Combat.enemy_point(e) - from).normalized()
			launch(mark_bolt_scene, from, dir, data().burst_mult, data().burst_id, e)
	CombatEvents.weapon_fired.emit(data().burst_id, muzzle_transform(from, hero.facing_direction()))
