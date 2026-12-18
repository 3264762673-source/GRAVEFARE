extends HeroKit
## ROOT, firewall warrior (design.md §4): energy greatsword 3-hit combo, shoulder cannon spread,
## shield charge, firewall (blocks enemy shots + taunts), ground-splitting slam; passive armor.

@export var swing_interval: float = 0.45
@export var swing_angle: float = 110.0
## Horizontal knockback speed (m/s) of the third swing.
@export var third_knockback: float = 9.0
@export var cannon_spread_deg: float = 7.0
@export var dash_hit_radius: float = 1.4
## Knockback speed applied to small enemies hit by the charge.
@export var charge_knockback: float = 14.0
@export var charge_guard: float = 0.5
@export var firewall_scene: PackedScene
@export var firewall_distance: float = 1.6
@export var slam_leap_velocity: float = 9.0
@export var slam_guard_time: float = 3.0
@export var low_health_armor: float = 30.0

var _dash_left: float = 0.0
var _charging: bool = false
var _dash_dir: Vector3 = Vector3.ZERO
var _dash_hit: Array = []
var _dash_mask: int = 0
var _leap_t: float = -1.0
var _taunt_left: float = 0.0
var _firewall_node: Node3D


func primary_tick(delta: float, held: bool) -> void:
	melee_tick(delta, held, data().primary_mults, data().primary_range, swing_angle, swing_interval, data().primary_id, third_knockback)


func activate(slot: StringName) -> bool:
	match slot:
		&"secondary":
			_cannon()
			return true
		&"mobility":
			if _leap_t >= 0.0:
				return false
			_start_charge()
			return true
		&"utility":
			_firewall()
			return true
		&"burst":
			if _charging:
				_end_charge()
			_leap_t = 0.0
			hero.velocity = Vector3(0.0, slam_leap_velocity, 0.0)
			return true
	return false


func tick(delta: float) -> void:
	super.tick(delta)
	if _taunt_left > 0.0:
		_taunt_left -= delta
		if _taunt_left <= 0.0:
			_end_taunt()


func is_attacking() -> bool:
	return super.is_attacking() or _leap_t >= 0.0


func movement_override(delta: float) -> bool:
	if _dash_left > 0.0:
		var step: float = minf(delta, _dash_left)
		_dash_left -= delta
		var speed: float = data().mobility_distance / maxf(data().mobility_duration, 0.01) * step / delta
		hero.velocity = Vector3(_dash_dir.x * speed, minf(hero.velocity.y, 0.0) - hero.gravity * delta, _dash_dir.z * speed)
		_charge_hits()
		return true
	if _charging:
		_end_charge()
	if _leap_t >= 0.0:
		_leap_t += delta
		hero.velocity.x = 0.0
		hero.velocity.z = 0.0
		hero.velocity.y -= hero.gravity * 1.5 * delta
		if (_leap_t > 0.2 and hero.is_on_floor()) or _leap_t > 1.5:
			_slam()
		return true
	return false


func bonus_armor() -> float:
	return low_health_armor if hero.health < hero.max_health() * 0.5 else 0.0


func incoming_scale(_from_position: Vector3) -> float:
	return charge_guard if _charging else 1.0


func on_downed() -> void:
	super.on_downed()
	if _charging:
		_end_charge()
	_leap_t = -1.0
	_end_taunt()


func _cannon() -> void:
	var back: Node3D = hero.get_node_or_null(^"back") as Node3D
	var from: Vector3 = (back.global_position + Vector3.UP * 0.35) if back != null else hero.aim_origin()
	var dir: Vector3 = hero.aim_direction_from(from)
	hero.face_point(hero.aim_point)
	CombatEvents.weapon_fired.emit(data().secondary_id, muzzle_transform(from, dir))
	for i in data().secondary_count:
		hitscan(from, spread_dir(dir, cannon_spread_deg), data().secondary_range, data().secondary_mult, data().secondary_id)


func _start_charge() -> void:
	_dash_dir = dash_direction()
	_dash_left = data().mobility_duration
	_charging = true
	_dash_hit.clear()
	hero.face_point(hero.global_position + _dash_dir)
	# Pass through enemy bodies while charging; world geometry still stops the hero.
	_dash_mask = hero.collision_mask
	hero.collision_mask = 1


func _end_charge() -> void:
	_dash_left = 0.0
	_charging = false
	if _dash_mask != 0:
		hero.collision_mask = _dash_mask
		_dash_mask = 0
	hero.velocity.x = 0.0
	hero.velocity.z = 0.0


func _charge_hits() -> void:
	var center: Vector3 = hero.global_position + _dash_dir * 0.6
	for e in Combat.enemies_near(hero.get_tree(), center, dash_hit_radius):
		if _dash_hit.has(e):
			continue
		_dash_hit.append(e)
		var p: Vector3 = Combat.enemy_point(e)
		Combat.hit(hero, e, data().mobility_mult, data().mobility_id, p, _dash_dir, true)
		if StringName(str(e.get(&"size_class"))) == &"small" and Combat.enemy_alive(e) and e.has_method(&"apply_knockback"):
			var side: Vector3 = SquadHero._flat(e.global_position - hero.global_position)
			e.call(&"apply_knockback", (_dash_dir + side * 0.5).normalized() * charge_knockback)


func _firewall() -> void:
	var dir: Vector3 = SquadHero._flat(hero.aim_point - hero.global_position)
	if dir == Vector3.ZERO:
		dir = SquadHero._flat(hero.facing_direction())
	hero.face_point(hero.global_position + dir)
	if firewall_scene != null:
		# The shield is carried in front of the body (it turns with ROOT's facing).
		if _firewall_node != null and is_instance_valid(_firewall_node):
			_firewall_node.queue_free()
		_firewall_node = firewall_scene.instantiate() as Node3D
		hero.add_child(_firewall_node)
		_firewall_node.position = Vector3(0.0, 0.0, -firewall_distance)
		if _firewall_node.has_method(&"setup"):
			_firewall_node.call(&"setup", hero)
	# Enemies within taunt_radius prefer this hero (SQ-ENEMY reads group + meta).
	hero.set_meta(&"taunt_radius", data().utility_radius)
	hero.set_meta(&"taunt_hero", hero)
	hero.add_to_group(&"taunt_source")
	_taunt_left = data().utility_duration


func _end_taunt() -> void:
	_taunt_left = 0.0
	if hero.is_in_group(&"taunt_source"):
		hero.remove_from_group(&"taunt_source")


func _slam() -> void:
	_leap_t = -1.0
	Combat.explode(hero, hero.global_position, data().burst_radius, data().burst_mult, data().burst_id)
	hero.add_buff(&"guard", slam_guard_time)
