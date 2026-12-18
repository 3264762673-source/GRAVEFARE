extends HeroKit
## PATCH, battle priest (design.md §4): spell form (holy bolts with splash) or shield-hammer form
## (3-hit combo, frontal guard); judgment pillar (damage + heal), light leap with healing trail,
## form switch, divine descent (team heal, revive, damage buff); passive prayer aura.

@export var bolt_scene: PackedScene
@export var pillar_scene: PackedScene
@export var trail_scene: PackedScene
@export var hammer_mults: PackedFloat32Array = PackedFloat32Array([1.5, 1.5, 2.8])
@export var hammer_reach: float = 3.0
@export var hammer_angle: float = 110.0
@export var hammer_interval: float = 0.5
@export var hammer_id: StringName = &"patch_hammer"
## Damage multiplier for hits from the front while in hammer form.
@export var front_guard: float = 0.5
@export var front_guard_angle: float = 120.0
@export var pillar_range: float = 30.0
@export var prayer_radius: float = 8.0
## Fraction of max health healed per second by the prayer aura.
@export var prayer_rate: float = 0.01

## &"spell" or &"hammer".
var form: StringName = &"spell"
var _shot_cd: float = 0.0
var _dash_left: float = 0.0
var _dashing: bool = false
var _dash_dir: Vector3 = Vector3.ZERO
var _dash_start: Vector3 = Vector3.ZERO
var _prayer_t: float = 0.0


func setup(owner_hero: SquadHero) -> void:
	super.setup(owner_hero)
	_show_form_weapons.call_deferred()


func primary_tick(delta: float, held: bool) -> void:
	if form == &"hammer":
		melee_tick(delta, held, hammer_mults, hammer_reach, hammer_angle, hammer_interval, hammer_id, 0.0)
		return
	_shot_cd -= delta
	if not held:
		_shot_cd = maxf(_shot_cd, 0.0)
		return
	if _shot_cd > 0.0001:
		return
	var from: Vector3 = muzzle()
	var dir: Vector3 = hero.aim_direction_from(from)
	CombatEvents.weapon_fired.emit(data().primary_id, muzzle_transform(from, dir))
	launch(bolt_scene, from, dir, data().primary_mult(0), data().primary_id)
	_shot_cd = maxf(_shot_cd, 0.0) + 1.0 / (data().primary_rate * hero.attack_speed_scale())
	hero.notify_primary(data().primary_id)


func skill_id(slot: StringName) -> StringName:
	if slot == &"primary" and form == &"hammer":
		return hammer_id
	return super.skill_id(slot)


func activate(slot: StringName) -> bool:
	match slot:
		&"secondary":
			_pillar()
			return true
		&"mobility":
			_dash_dir = dash_direction()
			_dash_left = data().mobility_duration
			_dashing = true
			_dash_start = hero.global_position
			hero.face_point(hero.global_position + _dash_dir)
			return true
		&"utility":
			set_form(&"spell" if form == &"hammer" else &"hammer")
			return true
		&"burst":
			_descent()
			return true
	return false


func set_form(next: StringName) -> void:
	if next == form:
		return
	form = next
	combo_step = 0
	_shot_cd = 0.0
	_show_form_weapons()
	SquadEvents.form_changed.emit(hero, form)


## Placeholder weapon swap on the hero's mounts (tome in spell form, mace + shield in hammer
## form). Formal models keep the same node names under hand_r / hand_l.
func _show_form_weapons() -> void:
	var hammer: bool = form == &"hammer"
	for path in [^"hand_r/Mace", ^"hand_l/Shield"]:
		var n: Node3D = hero.get_node_or_null(path) as Node3D
		if n != null:
			n.visible = hammer
	var tome: Node3D = hero.get_node_or_null(^"hand_r/Tome") as Node3D
	if tome != null:
		tome.visible = not hammer


func tick(delta: float) -> void:
	super.tick(delta)
	_prayer_t += delta
	if _prayer_t >= 1.0:
		_prayer_t -= 1.0
		for ally in Combat.allies_near(hero.get_tree(), hero.global_position, prayer_radius):
			if ally.health < ally.max_health():
				ally.heal(ally.max_health() * prayer_rate, &"patch_prayer")


func movement_override(delta: float) -> bool:
	if _dash_left > 0.0:
		var step: float = minf(delta, _dash_left)
		_dash_left -= delta
		var speed: float = data().mobility_distance / maxf(data().mobility_duration, 0.01) * step / delta
		hero.velocity = Vector3(_dash_dir.x * speed, minf(hero.velocity.y, 0.0) - hero.gravity * delta, _dash_dir.z * speed)
		return true
	if _dashing:
		_end_dash()
	return false


func incoming_scale(from_position: Vector3) -> float:
	if form != &"hammer":
		return 1.0
	var to: Vector3 = SquadHero._flat(from_position - hero.global_position)
	if to == Vector3.ZERO:
		return 1.0
	if to.dot(SquadHero._flat(hero.facing_direction())) >= cos(deg_to_rad(front_guard_angle * 0.5)):
		return front_guard
	return 1.0


func on_downed() -> void:
	super.on_downed()
	_dash_left = 0.0
	_dashing = false


func _end_dash() -> void:
	_dash_left = 0.0
	_dashing = false
	hero.velocity.x = 0.0
	hero.velocity.z = 0.0
	if trail_scene == null:
		return
	var trail: Node3D = spawn(trail_scene, Transform3D(Basis.IDENTITY, hero.global_position))
	if trail.has_method(&"setup"):
		trail.call(&"setup", _dash_start, hero.global_position)


func _pillar() -> void:
	if pillar_scene == null:
		return
	var at: Vector3 = target_ground(pillar_range)
	hero.face_point(at)
	var pillar: Node3D = spawn(pillar_scene, Transform3D(Basis.IDENTITY, at))
	if pillar.has_method(&"setup"):
		pillar.call(&"setup", hero, data().secondary_mult)


func _descent() -> void:
	# HeroData: burst_mult = heal ratio (50 %), burst_radius = revive radius, burst_duration = buff.
	var heal_ratio: float = data().burst_mult
	for node in hero.get_tree().get_nodes_in_group(&"squad_hero"):
		var ally := node as SquadHero
		if ally == null or not ally.is_alive():
			continue
		if ally.is_downed():
			if ally.global_position.distance_to(hero.global_position) <= data().burst_radius:
				ally.revive(hero, heal_ratio)
			else:
				continue
		else:
			ally.heal(ally.max_health() * heal_ratio, data().burst_id)
		ally.add_buff(&"damage_up", data().burst_duration)
