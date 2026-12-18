extends SquadBoss
## 热搜巨兽, teleporter guardian (design.md §5): 10 m boss, 6000 x map multiplier health.
## Phase 1: fist slam (red circle `slam_radius` in front) + homing "trending" missiles (each
##   aimed at a hero, telegraphed with the blast radius it explodes with).
## Phase 2: speakers summon imps + sweeping laser (`sweep_length` fan of `sweep_angle`).
## Phase 3: enraged speed-up + consecutive shock rings (expanding to `ring_radius`; jumping
##   over the front avoids a ring).
## Optional landing: when `drop_height` > 0 it falls from above onto its spawn point with a red
## circle of `land_radius` (design.md §6 守卫在旁落下).

const ATTACK_SLAM := &"trending_slam"
const ATTACK_MISSILES := &"trending_missiles"
const ATTACK_SUMMON := &"trending_summon"
const ATTACK_SWEEP := &"trending_sweep"
const ATTACK_RINGS := &"trending_rings"
const ATTACK_LANDING := &"trending_landing"
const STATE_LANDING := &"landing"

@export_group("Landing")
@export var drop_height: float = 28.0
@export var land_radius: float = 7.0
@export var land_damage_scale: float = 1.0
@export_group("Slam")
@export var slam_radius: float = 6.0
## Slam circle centre distance in front of the boss.
@export var slam_reach: float = 6.5
@export var slam_windup: float = 1.4
@export var slam_knockback: float = 12.0
@export_group("Missiles")
@export var missile_scene: PackedScene = preload("res://game/squad/enemies/TrendingMissile.tscn")
@export var missile_blast_radius: float = 2.5
@export var missiles_per_hero: int = 2
@export var missile_speed: float = 11.0
@export var missile_windup: float = 1.0
@export var missile_damage_scale: float = 0.5
@export_group("Summon")
@export var minion_scene: PackedScene = preload("res://game/squad/enemies/Imp.tscn")
@export var summon_count: int = 4
@export var summon_spread: float = 7.0
@export var summon_windup: float = 1.2
@export var max_minions: int = 10
@export_group("Sweep laser")
@export var sweep_length: float = 26.0
@export var sweep_angle: float = 120.0
@export var sweep_time: float = 1.6
@export var sweep_windup: float = 1.2
## Beam half-width in metres.
@export var sweep_width: float = 0.9
@export var sweep_damage_scale: float = 0.7
@export_group("Shock rings")
@export var ring_radius: float = 16.0
@export var ring_count: int = 3
@export var ring_interval: float = 0.8
@export var ring_speed: float = 14.0
@export var ring_windup: float = 1.0
## Heroes this far or more above the ground at the ring front are jumping over it.
@export var ring_jump_clearance: float = 0.7
@export var ring_band: float = 1.2
@export var ring_damage_scale: float = 0.6
@export_group("Phase 3")
@export var enraged_speed_scale: float = 1.5

var _minions: Array[Node3D] = []
var _rings: Array[Dictionary] = []
var _sweep_from: float = 0.0
var _landing_point: Vector3 = Vector3.ZERO


func _on_ready() -> void:
	if drop_height > 0.0:
		_begin_landing.call_deferred()


func _begin_landing() -> void:
	if not is_inside_tree() or not is_alive():
		return
	_landing_point = global_position
	global_position += Vector3.UP * drop_height
	_set_state(STATE_LANDING)
	var fall_time: float = sqrt(2.0 * drop_height / maxf(1.0, gravity))
	telegraph(ATTACK_LANDING, _landing_point, land_radius, fall_time)


func _custom_state_step(current: StringName, delta: float) -> Vector3:
	if current == STATE_LANDING:
		if is_on_floor() and _state_time > 0.1:
			damage_heroes_in_radius(_landing_point, land_radius, def.damage * land_damage_scale, ATTACK_LANDING, 10.0, 0.0, 4.0)
			_set_state(STATE_CHASE if target != null else STATE_IDLE)
		return Vector3.ZERO
	return super._custom_state_step(current, delta)


func _custom_state_duration(next: StringName) -> float:
	if next == STATE_LANDING:
		return sqrt(2.0 * drop_height / maxf(1.0, gravity))
	return super._custom_state_duration(next)


func _modify_damage(amount: float, info: HitInfo) -> float:
	if state == STATE_LANDING:
		return 0.0
	return super._modify_damage(amount, info)


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if is_alive():
		_step_rings(delta)


func _chase_motion(delta: float) -> Vector3:
	if target_sensed and _target_distance() <= slam_reach:
		_face_target(delta)
		return Vector3.ZERO
	return super._chase_motion(delta)


func _move_speed() -> float:
	var speed: float = super._move_speed()
	return speed * enraged_speed_scale if phase >= 3 else speed


func _pick_move(distance: float) -> StringName:
	var options: Array[StringName] = []
	match phase:
		1:
			if distance <= slam_reach + slam_radius * 0.8:
				options.append(ATTACK_SLAM)
			options.append(ATTACK_MISSILES)
		2:
			if _alive_minions() < max_minions:
				options.append(ATTACK_SUMMON)
			if distance <= sweep_length:
				options.append(ATTACK_SWEEP)
			if distance <= slam_reach + slam_radius * 0.8:
				options.append(ATTACK_SLAM)
		_:
			if distance <= ring_radius:
				options.append(ATTACK_RINGS)
			if distance <= slam_reach + slam_radius * 0.8:
				options.append(ATTACK_SLAM)
			options.append(ATTACK_MISSILES)
	var usable: Array[StringName] = []
	for move: StringName in options:
		if cooldown_ready(move):
			usable.append(move)
	if usable.is_empty():
		return &""
	return usable[_rng.randi() % usable.size()]


func _move_cooldown(move: StringName) -> float:
	match move:
		ATTACK_SLAM:
			return 3.5
		ATTACK_MISSILES:
			return 6.0
		ATTACK_SUMMON:
			return 12.0
		ATTACK_SWEEP:
			return 6.0
		ATTACK_RINGS:
			return 7.0
	return 4.0


func _start_move(move: StringName) -> bool:
	match move:
		ATTACK_SLAM:
			var center: Vector3 = global_position + _flat_dir_to(_chase_goal()) * slam_reach
			start_attack(ATTACK_SLAM, slam_windup, 0.25, ATTACK_SLAM, center, slam_radius)
		ATTACK_MISSILES:
			start_attack(ATTACK_MISSILES, missile_windup, 0.6, ATTACK_MISSILES, aim_point(), missile_blast_radius, false)
			# One aim circle per targeted hero, same radius as the missile blast.
			for hero: Node3D in _missile_targets():
				telegraph(ATTACK_MISSILES, hero.global_position, missile_blast_radius, missile_windup)
		ATTACK_SUMMON:
			start_attack(ATTACK_SUMMON, summon_windup, 0.2, ATTACK_SUMMON, global_position, summon_spread)
		ATTACK_SWEEP:
			start_attack(ATTACK_SWEEP, sweep_windup, sweep_time, ATTACK_SWEEP, global_position, sweep_length)
		ATTACK_RINGS:
			start_attack(ATTACK_RINGS, ring_windup, ring_interval * float(ring_count - 1) + 0.2, ATTACK_RINGS,
					global_position, ring_radius)
		_:
			return false
	return true


func _missile_targets() -> Array[Node3D]:
	var found: Array[Node3D] = []
	for hero: Node3D in _heroes:
		if _selectable(hero) and hero.global_position.distance_to(global_position) <= def.sight_range:
			found.append(hero)
	return found


func _windup_motion(id: StringName, delta: float) -> Vector3:
	if id == ATTACK_SLAM or id == ATTACK_SWEEP or id == ATTACK_RINGS:
		_face_dir(_attack_dir, delta)
	return Vector3.ZERO


func _attack_fire(id: StringName) -> void:
	match id:
		ATTACK_SLAM:
			damage_heroes_in_radius(_attack_pos, slam_radius, def.damage, ATTACK_SLAM, slam_knockback, 0.0, 4.0)
		ATTACK_MISSILES:
			var launch: Vector3 = global_position + Vector3.UP * def.height * 0.85
			for hero: Node3D in _missile_targets():
				for i: int in missiles_per_hero:
					var spread: Vector3 = Vector3(_rng.randf_range(-3.0, 3.0), 4.0, _rng.randf_range(-3.0, 3.0))
					fire_projectile(missile_scene, launch + spread * 0.3, launch + spread * 3.0, missile_speed,
							def.damage * missile_damage_scale, hero, missile_blast_radius)
		ATTACK_SUMMON:
			for i: int in summon_count:
				var minion: Node3D = spawn_minion(minion_scene, global_position, summon_spread)
				if minion != null:
					_minions.append(minion)
		ATTACK_SWEEP:
			_sweep_from = -deg_to_rad(sweep_angle) * 0.5
		ATTACK_RINGS:
			for i: int in ring_count:
				_rings.append({"center": global_position, "delay": ring_interval * float(i), "front": 0.0,
						"hit": {}})
				if i > 0:
					telegraph(ATTACK_RINGS, global_position, ring_radius, ring_interval * float(i))


func _attack_motion(id: StringName, _delta: float) -> Vector3:
	if id == ATTACK_SWEEP:
		_sweep_step()
	return Vector3.ZERO


## The beam sweeps from -angle/2 to +angle/2 around the locked attack direction.
func _sweep_step() -> void:
	var t: float = clampf(_state_time / maxf(0.01, sweep_time), 0.0, 1.0)
	var beam_angle: float = lerpf(-deg_to_rad(sweep_angle) * 0.5, deg_to_rad(sweep_angle) * 0.5, t)
	var beam_dir: Vector3 = _attack_dir.rotated(Vector3.UP, beam_angle)
	telegraph_direction = beam_dir
	for hero: Node3D in _heroes:
		if _attack_hit.has(hero):
			continue
		var off: Vector3 = hero.global_position - _attack_pos
		off.y = 0.0
		var along: float = off.dot(beam_dir)
		if along < 0.0 or along > sweep_length:
			continue
		if (off - beam_dir * along).length() > sweep_width + 0.4:
			continue
		_attack_hit[hero] = true
		log_judgment(ATTACK_SWEEP, sweep_length)
		hit_hero(hero, def.damage * sweep_damage_scale, ATTACK_SWEEP)


func _step_rings(delta: float) -> void:
	for i: int in range(_rings.size() - 1, -1, -1):
		var ring: Dictionary = _rings[i]
		var wait: float = float(ring["delay"]) - delta
		ring["delay"] = wait
		if wait > 0.0:
			continue
		var front: float = float(ring["front"]) + ring_speed * delta
		ring["front"] = front
		var hit: Dictionary = ring["hit"]
		var center: Vector3 = ring["center"]
		for hero: Node3D in _heroes:
			if hit.has(hero) or not is_instance_valid(hero):
				continue
			var off: Vector3 = hero.global_position - center
			var above: float = off.y
			off.y = 0.0
			var d: float = off.length()
			if d > ring_radius or absf(d - front) > ring_band:
				continue
			hit[hero] = true
			if above > ring_jump_clearance:
				continue
			log_judgment(ATTACK_RINGS, ring_radius)
			if hit_hero(hero, def.damage * ring_damage_scale, ATTACK_RINGS):
				knock_hero(hero, off.normalized() * 6.0 + Vector3.UP * 3.0)
		if front >= ring_radius + ring_band:
			_rings.remove_at(i)


func _alive_minions() -> int:
	for i: int in range(_minions.size() - 1, -1, -1):
		if not is_instance_valid(_minions[i]) or not (_minions[i] as SquadEnemy).is_alive():
			_minions.remove_at(i)
	return _minions.size()


func _on_phase_started(next: int) -> void:
	if next >= 3:
		_rings.clear()
