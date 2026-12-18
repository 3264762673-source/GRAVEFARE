extends HeroKit
## DAEMON, heavy gunner (design.md §4): spin-up minigun (moves slower while firing), 3 stored
## rockets, auto turret (max 2), cover wall, orbital bombardment; passive: braced when still.

@export var spinup_time: float = 0.4
@export var firing_speed_scale: float = 0.7
@export var bullet_spread_deg: float = 2.0
@export var rocket_scene: PackedScene
@export var rocket_charges: int = 3
@export var turret_scene: PackedScene
@export var max_turrets: int = 2
@export var turret_distance: float = 1.6
@export var wall_scene: PackedScene
@export var wall_distance: float = 2.5
@export var orbital_range: float = 40.0
## Blast radius of each orbital shell.
@export var shell_radius: float = 3.0
@export var orbital_delay: float = 0.25
@export var still_guard: float = 0.8

## 0..spinup_time; the barrel fires once it reaches spinup_time.
var spin: float = 0.0
var firing: bool = false
var turrets: Array[Node3D] = []
var _shot_cd: float = 0.0
var _held: bool = false


func max_charges(slot: StringName) -> int:
	return rocket_charges if slot == &"secondary" else 1


func primary_tick(delta: float, held: bool) -> void:
	_held = held
	if held and not is_reloading():
		spin = minf(spin + delta, spinup_time)
	else:
		spin = maxf(spin - delta * 2.0, 0.0)
	firing = held and spin >= spinup_time and not is_reloading()
	if not firing:
		_shot_cd = 0.0
		return
	_shot_cd -= delta
	var shots: int = 0
	while _shot_cd <= 0.0 and shots < 4:
		if not consume_ammo():
			break
		_fire_bullet()
		shots += 1
		_shot_cd += 1.0 / (data().primary_rate * hero.attack_speed_scale())
	if shots > 0:
		hero.notify_primary(data().primary_id)
	_shot_cd = maxf(_shot_cd, -0.5)


func activate(slot: StringName) -> bool:
	match slot:
		&"secondary":
			_rocket()
			return true
		&"mobility":
			_turret()
			return true
		&"utility":
			_wall()
			return true
		&"burst":
			_orbital()
			return true
	return false


func speed_scale() -> float:
	return firing_speed_scale if _held and spin > 0.0 else 1.0


func incoming_scale(_from_position: Vector3) -> float:
	var planar := Vector2(hero.velocity.x, hero.velocity.z).length()
	if planar < 0.3 and hero.intent.move.length() < 0.1:
		return still_guard
	return 1.0


func is_attacking() -> bool:
	return _held


func _fire_bullet() -> void:
	var from: Vector3 = muzzle()
	var dir: Vector3 = spread_dir(hero.aim_direction_from(from), bullet_spread_deg)
	CombatEvents.weapon_fired.emit(data().primary_id, muzzle_transform(from, dir))
	hitscan(from, dir, data().primary_range, data().primary_mult(0), data().primary_id)


func _rocket() -> void:
	var from: Vector3 = muzzle()
	var dir: Vector3 = hero.aim_direction_from(from)
	hero.face_point(hero.aim_point)
	CombatEvents.weapon_fired.emit(data().secondary_id, muzzle_transform(from, dir))
	launch(rocket_scene, from, dir, data().secondary_mult, data().secondary_id)


func _turret() -> void:
	if turret_scene == null:
		return
	var dir: Vector3 = SquadHero._flat(hero.aim_point - hero.global_position)
	if dir == Vector3.ZERO:
		dir = SquadHero._flat(hero.facing_direction())
	var at: Vector3 = ground_at(hero.global_position + dir * turret_distance + Vector3.UP)
	var turret: Node3D = spawn(turret_scene, Transform3D(Basis.looking_at(dir, Vector3.UP), at))
	if turret.has_method(&"setup"):
		turret.call(&"setup", hero)
	var alive: Array[Node3D] = []
	for t in turrets:
		if is_instance_valid(t):
			alive.append(t)
	turrets = alive
	turrets.append(turret)
	while turrets.size() > max_turrets:
		var old: Node3D = turrets.pop_front()
		if is_instance_valid(old):
			old.queue_free()


func _wall() -> void:
	if wall_scene == null:
		return
	var dir: Vector3 = SquadHero._flat(hero.aim_point - hero.global_position)
	if dir == Vector3.ZERO:
		dir = SquadHero._flat(hero.facing_direction())
	var at: Vector3 = ground_at(hero.global_position + dir * wall_distance + Vector3.UP)
	var wall: Node3D = spawn(wall_scene, Transform3D(Basis.looking_at(dir, Vector3.UP), at))
	if wall.has_method(&"setup"):
		wall.call(&"setup", hero)


func _orbital() -> void:
	var center: Vector3 = target_ground(orbital_range)
	var shells: int = maxi(data().burst_count, 1)
	var area: float = data().burst_radius
	for i in shells:
		var offset := Vector2.from_angle(hero.rng.randf() * TAU) * area * sqrt(hero.rng.randf())
		var p: Vector3 = center + Vector3(offset.x, 0.0, offset.y)
		after(orbital_delay + data().burst_duration * float(i) / float(shells), _shell.bind(p), true)


func _shell(p: Vector3) -> void:
	if hero == null or not is_instance_valid(hero):
		return
	Combat.explode(hero, ground_at(p), shell_radius, data().burst_mult, data().burst_id)
