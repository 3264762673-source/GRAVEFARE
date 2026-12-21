class_name SquadEnemy
extends CharacterBody3D
## Base of every squad-mode enemy (design.md §5, §8; plan.md D-34 SquadEnemy).
## Code drives all gameplay motion (CharacterBody3D + NavigationAgent3D, knockback by code).
## States: idle, chase, windup (telegraph), attack, recover, stagger, dead; subclasses add their
## own (boss phase shift, landing). Every non-idle state has a timeout.
## Perception (sight 40 m with a line-of-sight ray, hearing 12 m) and path refresh run at a
## reduced, per-instance staggered rate. Target = nearest selectable hero; a `taunt_source`
## node (meta `taunt_radius`, optional meta `taunt_hero`) within range overrides it.
## Damage reaches heroes through `take_damage(amount, from_position, source_id)`; heroes hit the
## enemy through HitInfo + CombatRules.resolve(), which calls receive_hit().
## Presentation: SquadEvents.telegraph / enemy_spawned, CombatEvents.enemy_attack /
## enemy_state_changed / enemy_killed (sent by CombatRules). Effects never write back.

signal state_changed(state: StringName)

const STATE_IDLE := &"idle"
const STATE_CHASE := &"chase"
const STATE_WINDUP := &"windup"
const STATE_ATTACK := &"attack"
const STATE_RECOVER := &"recover"
const STATE_STAGGER := &"stagger"
const STATE_DEAD := &"dead"

## Collision layers (project.godot layer_names): 1 world, 2 player, 3 enemy, 4 enemy hitbox,
## 8 enemy projectile, 9 hero turret / cover wall (blocks enemies and their projectiles).
const MASK_WORLD: int = 1
const MASK_HERO: int = 2
const MASK_ENEMY: int = 4
const MASK_COVER: int = 256

@export var def: EnemyDef
@export var gravity: float = 24.0
## Seconds between perception / target updates (staggered per instance).
@export var perception_interval: float = 0.25
## Seconds between navigation path refreshes while chasing.
@export var repath_interval: float = 0.5
## Seconds a target that is out of sight is still chased (towards its last known position).
@export var memory_time: float = 4.0
@export var turn_speed: float = 8.0
## Any windup / attack / recover / stagger state ends after this many seconds.
@export var state_timeout: float = 8.0
## Seconds the shattered body stays in the tree (hidden) before queue_free.
@export var corpse_time: float = 1.0
## Large enemies and bosses shove heroes aside instead of being blocked (design.md §8).
@export var push_heroes: bool = false
@export var hero_push_speed: float = 6.0
## Small / medium enemies slide out of the way when a hero walks into them (m/s; 0 = never).
@export var yield_speed: float = 0.0
## Hits below this fraction of max health do not stagger. 0 never staggers.
@export var stagger_time: float = 0.35
## Immune to roots (traps) and knockback stun.
@export var control_immune: bool = false
## Flying enemies ignore gravity and navigation.
@export var flying: bool = false
## Optional spawn-time awareness: the enemy starts hunting the nearest hero immediately.
@export var aggro_on_spawn: bool = false
## Placeholder locomotion bob of the Model node while moving (hop for imps, step for walkers).
@export var bob_height: float = 0.0
@export var bob_rate: float = 8.0

var level: int = 1
var max_health: float = 1.0
var health: float = 1.0
## Shield from a 护盾网管 link; absorbs damage before health.
var shield: float = 0.0
var shield_source: Node3D
var damage_scale: float = 1.0
## Read from `def`, so the spawn director can query a fresh instance before it enters the tree.
var size_class: StringName:
	get:
		return StringName(def.size_class) if def != null else &"small"
var spawn_cost: int:
	get:
		return def.spawn_cost if def != null else 0
var state: StringName = STATE_IDLE
var target: Node3D
## True while the current target is directly sensed (seen or heard this perception tick).
var target_sensed: bool = false
## True when the last perception tick had a clear line of sight to the target.
var target_visible: bool = false
## Per-instance AI cost profiling for tests (microseconds, accumulated while `profile` is set).
var profile: bool = false
var profile_usec: int = 0
var profile_think_usec: int = 0
## Attack id of the last hero hit (tests and presentation read it).
var last_hit_attack: StringName = &""
## Direction of the latest telegraph (lines, sweeps, charges); presentation reads it with the
## SquadEvents.telegraph signal, whose `radius` is always the judgment radius of that move.
var telegraph_direction: Vector3 = Vector3.FORWARD
## Tests set this to log every area judgment as {attack, radius}.
var record_judgments: bool = false
var judgment_log: Array[Dictionary] = []

var _setup_done: bool = false
var _state_time: float = 0.0
var _think_left: float = 0.0
var _repath_left: float = 0.0
var _nav_goal: Vector3 = Vector3.INF
var _unseen_time: float = 0.0
var _last_known: Vector3 = Vector3.ZERO
var _knock_velocity: Vector3 = Vector3.ZERO
var _knock_left: float = 0.0
var _root_left: float = 0.0
var _push_left: float = 0.0
var _shake_left: float = 0.0
var _cooldowns: Dictionary[StringName, float] = {}
var _heroes: Array[Node3D] = []
## Current attack: id, windup length, active length, locked position / direction / radius.
var _attack: StringName = &""
var _attack_windup: float = 0.0
var _attack_active: float = 0.2
var _attack_pos: Vector3 = Vector3.ZERO
var _attack_dir: Vector3 = Vector3.FORWARD
var _attack_radius: float = 0.0
var _attack_hit: Dictionary[Node3D, bool] = {}
var _model_rest: Vector3 = Vector3.ZERO
var _bob_phase: float = 0.0
var _last_ray_visible: Node3D
var _weak_areas: Array[Area3D] = []
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
## Seed of `_rng` (D-36 replay): set by the spawn director from the map seed before the enemy
## enters the tree; 0 = randomize (normal play, enemies placed in scenes or by checks).
var rng_seed: int = 0

@onready var agent: NavigationAgent3D = get_node_or_null(^"NavigationAgent3D") as NavigationAgent3D
@onready var model_root: Node3D = get_node_or_null(^"Model") as Node3D
## Face-screen marker. With a formal model this is the model's own (bone-attached) HeadAnchor,
## found by name under `Model`; the root-level marker is the placeholder fallback.
@onready var head_anchor: Node3D = _model_marker(&"HeadAnchor")
## Body centre marker: where heroes aim and where sight rays start.
@onready var aim_marker: Node3D = get_node_or_null(^"AimPoint") as Node3D
## Wind-up glows (forehead glitch, eye, antenna, fists): every node named TelegraphGlow* under
## the enemy, usually parented to a model anchor; shown while winding up.
@onready var telegraph_glows: Array[Node3D] = _find_glows()
## Formal-model animation driver (EnemyAnimator child), null for placeholder bodies.
@onready var animator: EnemyAnimator = get_node_or_null(^"Animator") as EnemyAnimator


## Enemy level from the run difficulty coefficient (design.md §5 等级缩放).
static func level_for(coeff: float) -> int:
	return 1 + maxi(0, int(floor((coeff - 1.0) / 0.33 + 0.0001)))


## Scale stats for the current difficulty. Call before or after adding to the tree.
## `map_number` is 1-based and only matters for bosses with `map_health_scale`. Bosses also take
## the enemy-level health multiplier on top of the map scale (design.md §6, SQ-RUN projection).
func setup(coeff: float, map_number: int = 1) -> void:
	_setup_done = true
	level = level_for(coeff)
	damage_scale = 1.0 + 0.2 * float(level - 1)
	if def == null:
		return
	var level_scale: float = 1.0 + 0.3 * float(level - 1)
	if def.size_class == "boss":
		var scale_index: int = clampi(map_number - 1, 0, maxi(0, def.map_health_scale.size() - 1))
		var map_scale: float = def.map_health_scale[scale_index] if def.map_health_scale.size() > 0 else 1.0
		max_health = def.max_health * map_scale * level_scale
	else:
		max_health = def.max_health * level_scale
	health = max_health


func _ready() -> void:
	add_to_group(&"enemy")
	add_to_group(&"squad_enemy")
	if rng_seed != 0:
		_rng.seed = rng_seed
	else:
		_rng.randomize()
	if not _setup_done:
		_auto_setup()
	if model_root != null:
		_model_rest = model_root.position
	for node: Node in find_children("*", "Area3D", true, false):
		if node.is_in_group(&"weakpoint") or bool(node.get_meta(&"weakpoint", false)):
			_weak_areas.append(node as Area3D)
	# Stagger the periodic AI work so 40 enemies do not think on the same frame.
	_think_left = _rng.randf_range(0.0, perception_interval)
	_repath_left = _rng.randf_range(0.0, repath_interval)
	_on_ready()
	_announce_spawn.call_deferred()


func _auto_setup() -> void:
	var run_state: Node = get_tree().get_first_node_in_group(&"run_state") if is_inside_tree() else null
	var coeff: float = 1.0
	var map_number: int = 1
	if run_state != null:
		if run_state.has_method(&"coeff"):
			coeff = float(run_state.call(&"coeff"))
		var index_value: Variant = run_state.get(&"map_index")
		if index_value != null:
			map_number = maxi(1, int(index_value))
	setup(coeff, map_number)


func _announce_spawn() -> void:
	if not is_inside_tree():
		return
	SquadEvents.enemy_spawned.emit(self)
	if size_class == &"boss":
		SquadEvents.boss_spawned.emit(self)
	if aggro_on_spawn:
		_refresh_heroes()
		var nearest: Node3D = _nearest_selectable(INF)
		if nearest != null:
			alert(nearest)


# --- Public interface (plan.md SquadEnemy) ---------------------------------------------------

func is_alive() -> bool:
	return state != STATE_DEAD


func is_hittable() -> bool:
	return is_alive()


func aim_point() -> Vector3:
	if aim_marker != null:
		return aim_marker.global_position
	if head_anchor != null:
		return head_anchor.global_position.lerp(global_position, 0.35)
	var h: float = def.height if def != null else 1.0
	return global_position + Vector3.UP * h * 0.55


## Localized display name (boss bars, kill feed).
func display_name() -> String:
	if def == null:
		return ""
	return GameText.text(def.name_key, def.name_default, {})


func health_ratio() -> float:
	return clampf(health / maxf(1.0, max_health), 0.0, 1.0)


## Start hunting `hero` right away (spawn director, boss summons, hits).
func alert(hero: Node3D) -> void:
	if not is_alive() or not _selectable(hero):
		return
	_set_target(hero, true)


## Combat noise (gunfire, skills): heroes making noise within hearing range are noticed.
func hear_noise(at: Vector3, source: Node3D) -> void:
	if def == null or not is_alive():
		return
	if target == null and at.distance_to(global_position) <= def.hearing_range:
		alert(source)


## Hero knockback (ROOT third slash, shield bash). Code-driven displacement, scaled by size.
## Also scaled by the live `feel.knockback_scale` tuning value (SQ-FEEL).
func apply_knockback(knock_velocity: Vector3, seconds: float = 0.3) -> void:
	if not is_alive() or def == null or def.knockback_scale <= 0.0:
		return
	_knock_velocity = knock_velocity * def.knockback_scale * _FeelRules.tuned(self, &"feel.knockback_scale")
	_knock_left = maxf(_knock_left, seconds)
	if not control_immune and state in [STATE_WINDUP, STATE_ATTACK] and def.knockback_scale >= 0.5:
		_end_attack()
		_set_state(STATE_STAGGER)
		if animator != null and is_hit_frozen():
			animator.set_frozen(true)


## Hero root (SUDO trap): no movement for `seconds`; attacks in reach still happen.
func apply_root(seconds: float) -> void:
	if not is_alive() or control_immune:
		return
	_root_left = maxf(_root_left, seconds)


func is_rooted() -> bool:
	return _root_left > 0.0


# --- Hit-stop (SQ-FEEL) ------------------------------------------------------------------------

const _FeelRules = preload("res://game/squad/feel/feel_rules.gd")

## Model jitter (m) along the hit direction while hit-frozen, per metre of body height (clamped).
@export var hit_freeze_jitter: float = 0.03

## Real-clock (Time.get_ticks_usec) end of the current hit freeze; 0 = not frozen.
var _freeze_until_usec: int = 0
var _freeze_start_usec: int = 0
## Jitter axis in this body's local space (horizontal hit direction).
var _freeze_dir: Vector3 = Vector3.RIGHT


## Hit-stop from SquadFeel: AI, movement, timers, knockback and animation pause until `seconds` of
## real time from now (a pending knockback therefore starts when the freeze ends). A longer freeze
## already running is kept: the maximum of the remaining times, never a sum. `direction` is the
## attack's travel direction (world); the model jitters along its horizontal part.
## Telegraphed states (wind-up, attack, boss phase shift / landing) keep their timers and clip
## running and only jitter: their ground telegraph counts down on its own, so pausing the attack
## would let it land after the warning ended (design: telegraph = judgment).
func hit_freeze(seconds: float, direction: Vector3 = Vector3.ZERO) -> void:
	if seconds <= 0.0:
		return
	var now: int = Time.get_ticks_usec()
	var until: int = now + int(seconds * 1000000.0)
	if until > _freeze_until_usec:
		if _freeze_until_usec <= now:
			_freeze_start_usec = now
		_freeze_until_usec = until
		var flat: Vector3 = Vector3(direction.x, 0.0, direction.z)
		if flat.length_squared() < 0.0001:
			flat = global_basis.x
		_freeze_dir = (global_basis.inverse() * flat.normalized()).normalized()
		if not is_alive() and is_inside_tree() and not get_tree().process_frame.is_connected(_dead_freeze_tick):
			# The dead body no longer ticks: release a held death clip on the real clock.
			get_tree().process_frame.connect(_dead_freeze_tick)
	# Re-applied on every call: this hit's receive_hit may have just started a hit clip.
	if animator != null and (not is_alive() or _freeze_holds_ai()):
		animator.set_frozen(true)
	if is_alive() and not state_changed.is_connected(_on_freeze_state_changed):
		state_changed.connect(_on_freeze_state_changed)


## True while a hit freeze is running (real clock).
func is_hit_frozen() -> bool:
	return Time.get_ticks_usec() < _freeze_until_usec


## True when a hit freeze pauses the AI in the current state (not in telegraphed states).
func _freeze_holds_ai() -> bool:
	return state == STATE_IDLE or state == STATE_CHASE or state == STATE_RECOVER or state == STATE_STAGGER


## Short melee push from SquadCombat.hit (SQ-FEEL): scaled like apply_knockback, but it never
## interrupts an attack and never replaces a stronger knockback that is still running.
func apply_hit_push(push_velocity: Vector3, seconds: float) -> void:
	if not is_alive() or def == null or def.knockback_scale <= 0.0:
		return
	var scaled: Vector3 = push_velocity * def.knockback_scale * _FeelRules.tuned(self, &"feel.knockback_scale")
	if _knock_left > 0.0 and _knock_velocity.length() >= scaled.length():
		return
	_knock_velocity = scaled
	_knock_left = maxf(_knock_left, seconds)


## First step of _physics_process: true while a freeze holds the AI (the rest of the tick is
## skipped). Jitters the model along the hit direction, then puts the model and the animation back
## when the freeze ends.
func _freeze_step() -> bool:
	if _freeze_until_usec == 0:
		return false
	var now: int = Time.get_ticks_usec()
	if now < _freeze_until_usec:
		if model_root != null:
			var total: float = maxf(1.0, float(_freeze_until_usec - _freeze_start_usec))
			var fade: float = clampf(float(_freeze_until_usec - now) / total, 0.0, 1.0)
			var side: float = 1.0 if Engine.get_physics_frames() % 2 == 0 else -1.0
			var height: float = clampf(def.height if def != null else 1.0, 0.6, 4.0)
			model_root.position = _model_rest + _freeze_dir * side * hit_freeze_jitter * height * (0.4 + 0.6 * fade)
		var hold: bool = _freeze_holds_ai()
		if animator != null:
			animator.set_frozen(hold)
		return hold
	_end_freeze()
	return false


func _end_freeze() -> void:
	if not is_instance_valid(self):
		return
	_freeze_until_usec = 0
	if model_root != null:
		model_root.position = _model_rest
	if animator != null:
		animator.set_frozen(false)


## Real-clock release for a body that died frozen (it no longer runs _physics_process).
func _dead_freeze_tick() -> void:
	if is_inside_tree() and Time.get_ticks_usec() < _freeze_until_usec:
		return
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree != null and tree.process_frame.is_connected(_dead_freeze_tick):
		tree.process_frame.disconnect(_dead_freeze_tick)
	_end_freeze()


## A death during a freeze puts the model back (the dead body no longer ticks); the killing hit's
## own freeze then holds the death clip on a real-clock timer.
func _on_freeze_state_changed(next: StringName) -> void:
	if next == STATE_DEAD and _freeze_until_usec != 0:
		_end_freeze()


## 护盾网管 link: grant `amount` shield while linked to `source`.
func add_shield_link(source: Node3D, amount: float) -> void:
	if not is_alive():
		return
	shield_source = source
	shield = maxf(shield, amount)


func remove_shield_link(source: Node3D) -> void:
	if shield_source == source:
		shield_source = null
		shield = 0.0


## Apply a resolved hit (called by CombatRules.resolve). Sets info.killed.
## Weak point hits (info.is_weakpoint, or an impact inside a `weakpoint` hitbox) take
## def.weakpoint_multiplier here; attackers flag the hit and do not pre-multiply.
func receive_hit(info: HitInfo) -> void:
	if not is_hittable():
		return
	if not info.is_weakpoint and _impact_on_weakpoint(info.position):
		info.is_weakpoint = true
	if info.is_weakpoint and def != null:
		info.damage *= def.weakpoint_multiplier
	var amount: float = _modify_damage(info.damage, info)
	info.damage = amount
	if shield > 0.0:
		var absorbed: float = minf(shield, amount)
		shield -= absorbed
		amount -= absorbed
	health -= amount
	# Formal models flinch through EnemyAnimator; large ones keep this additive shake.
	_shake_left = 0.12 if animator == null or not animator.hit_flinch else 0.0
	if info.attacker != null and (target == null or not target_sensed):
		alert(info.attacker)
	if health <= 0.0:
		health = 0.0
		info.killed = true
		_die(info)
		return
	_after_damage(amount, info)
	if animator != null and state != STATE_DEAD:
		animator.on_hit(state)
	if def != null and def.stagger_fraction > 0.0 and amount >= max_health * def.stagger_fraction \
			and state != STATE_STAGGER and not control_immune:
		_end_attack()
		_set_state(STATE_STAGGER)


# --- Main loop ---------------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if state == STATE_DEAD:
		return
	if _freeze_step():
		return
	# 「再来一次」 removes the heroes from the tree at once while enemies are only queued for
	# deletion, so for one frame the target and the yield list can hold detached heroes
	# (D36-FULLRUN run1: 8 × get_global_transform on a node outside the tree).
	if target != null and (not is_instance_valid(target) or not target.is_inside_tree()):
		target = null
		target_sensed = false
		target_visible = false
	var t0: int = Time.get_ticks_usec() if profile else 0
	_state_time += delta
	_tick_timers(delta)
	_think_left -= delta
	if _think_left <= 0.0:
		_think_left += perception_interval
		var t1: int = Time.get_ticks_usec() if profile else 0
		_think()
		if profile:
			profile_think_usec += Time.get_ticks_usec() - t1
	var desired: Vector3 = _state_step(delta)
	if _root_left > 0.0:
		desired = Vector3(0.0, desired.y if flying else 0.0, 0.0)
	if _knock_left > 0.0:
		desired = _knock_velocity
		_knock_velocity = _knock_velocity.move_toward(Vector3.ZERO, _knock_velocity.length() * delta * 3.0)
	desired += _yield_to_heroes()
	_move(desired, delta)
	if push_heroes:
		_push_overlapping_heroes(delta)
	_update_shake(delta)
	if animator != null:
		animator.tick(delta, Vector2(velocity.x, velocity.z).length(), state)
	if profile:
		profile_usec += Time.get_ticks_usec() - t0


func _tick_timers(delta: float) -> void:
	_knock_left = maxf(0.0, _knock_left - delta)
	_root_left = maxf(0.0, _root_left - delta)
	for key: StringName in _cooldowns.keys():
		_cooldowns[key] = maxf(0.0, _cooldowns[key] - delta)
	if target != null and not target_sensed:
		_unseen_time += delta


func _state_step(delta: float) -> Vector3:
	if state != STATE_IDLE and state != STATE_CHASE and _state_time > state_timeout:
		_end_attack()
		_set_state(STATE_CHASE if target != null else STATE_IDLE)
	match state:
		STATE_IDLE:
			return _idle_motion(delta)
		STATE_CHASE:
			if target == null:
				_set_state(STATE_IDLE)
				return Vector3.ZERO
			if _try_attack(_target_distance()):
				return Vector3.ZERO
			return _chase_motion(delta)
		STATE_WINDUP:
			_face_dir(_attack_dir, delta)
			if _state_time >= _attack_windup:
				_set_state(STATE_ATTACK)
				CombatEvents.enemy_attack.emit(self, _attack)
				_attack_fire(_attack)
			return _windup_motion(_attack, delta)
		STATE_ATTACK:
			var motion: Vector3 = _attack_motion(_attack, delta)
			if _state_time >= _attack_active:
				_end_attack()
				_set_state(STATE_RECOVER)
			return motion
		STATE_RECOVER:
			if def == null or _state_time >= def.attack_recover:
				_set_state(STATE_CHASE if target != null else STATE_IDLE)
			return Vector3.ZERO
		STATE_STAGGER:
			if _state_time >= stagger_time:
				_set_state(STATE_CHASE if target != null else STATE_IDLE)
			return Vector3.ZERO
	return _custom_state_step(state, delta)


func _move(desired: Vector3, delta: float) -> void:
	velocity.x = desired.x
	velocity.z = desired.z
	if flying:
		velocity.y = desired.y
	elif is_on_floor() and velocity.y <= 0.0:
		velocity.y = -0.5
	else:
		velocity.y -= gravity * delta
	move_and_slide()


# --- Perception and targeting --------------------------------------------------------------

func _think() -> void:
	_refresh_heroes()
	var taunter: Node3D = _taunt_target()
	if taunter != null:
		_set_target(taunter, true)
		target_visible = has_line_of_sight(taunter)
		return
	if target != null and not _selectable(target):
		target = null
		target_sensed = false
		_on_target_lost()
	var sensed: Node3D = _nearest_sensed()
	if sensed != null:
		_set_target(sensed, true)
		target_visible = sensed == _last_ray_visible or has_line_of_sight(sensed)
		return
	target_sensed = false
	target_visible = false
	if target != null and _unseen_time > memory_time:
		target = null


func _set_target(hero: Node3D, sensed: bool) -> void:
	var was_idle: bool = target == null
	target = hero
	target_sensed = sensed
	if sensed:
		_unseen_time = 0.0
		_last_known = hero.global_position
	if state == STATE_IDLE:
		_set_state(STATE_CHASE)
	if was_idle:
		_on_target_acquired()


func _refresh_heroes() -> void:
	_heroes.clear()
	for node: Node in get_tree().get_nodes_in_group(&"squad_hero"):
		var hero: Node3D = node as Node3D
		if hero != null:
			_heroes.append(hero)


## Alive, not downed, not stealthed (SquadHero.is_targetable()).
func _selectable(hero: Node3D) -> bool:
	if hero == null or not is_instance_valid(hero) or not hero.is_inside_tree():
		return false
	if hero.has_method(&"is_targetable"):
		return bool(hero.call(&"is_targetable"))
	if hero.has_method(&"is_alive"):
		return bool(hero.call(&"is_alive"))
	return true


## Heroes that can be damaged by area attacks: alive and not downed (stealth does not protect).
func _damageable(hero: Node3D) -> bool:
	if hero == null or not is_instance_valid(hero) or not hero.is_inside_tree():
		return false
	if hero.has_method(&"is_alive") and not bool(hero.call(&"is_alive")):
		return false
	if hero.has_method(&"is_downed") and bool(hero.call(&"is_downed")):
		return false
	return hero.has_method(&"take_damage")


func _taunt_target() -> Node3D:
	for node: Node in get_tree().get_nodes_in_group(&"taunt_source"):
		var source: Node3D = node as Node3D
		if source == null:
			continue
		var radius: float = float(source.get_meta(&"taunt_radius", 10.0))
		if source.global_position.distance_to(global_position) > radius:
			continue
		var hero: Node3D = _taunt_owner(source)
		if hero != null and _selectable(hero):
			return hero
	return null


## The hero behind a taunt source: meta `taunt_hero`, else the nearest `squad_hero` ancestor
## (the firewall node may be a child of ROOT), else the source itself.
func _taunt_owner(source: Node3D) -> Node3D:
	if source.has_meta(&"taunt_hero"):
		return source.get_meta(&"taunt_hero") as Node3D
	var node: Node = source
	while node != null:
		if node.is_in_group(&"squad_hero"):
			return node as Node3D
		node = node.get_parent()
	return source


## Nearest selectable hero that is heard (within hearing range) or seen (sight range + ray).
## Rays are cast nearest-first and stop at the first visible hero (at most one per hero).
func _nearest_sensed() -> Node3D:
	if def == null:
		return null
	var candidates: Array[Node3D] = []
	for hero: Node3D in _heroes:
		if _selectable(hero) and hero.global_position.distance_to(global_position) <= def.sight_range:
			candidates.append(hero)
	candidates.sort_custom(func(a: Node3D, b: Node3D) -> bool:
		return a.global_position.distance_squared_to(global_position) < b.global_position.distance_squared_to(global_position))
	_last_ray_visible = null
	for hero: Node3D in candidates:
		if hero.global_position.distance_to(global_position) <= def.hearing_range:
			return hero
		if has_line_of_sight(hero):
			_last_ray_visible = hero
			return hero
	return null


func _nearest_selectable(max_distance: float) -> Node3D:
	var best: Node3D = null
	var best_d: float = max_distance
	for hero: Node3D in _heroes:
		if not _selectable(hero):
			continue
		var d: float = hero.global_position.distance_to(global_position)
		if d < best_d:
			best_d = d
			best = hero
	return best


func has_line_of_sight(hero: Node3D) -> bool:
	var to: Vector3 = _hero_aim(hero)
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(aim_point(), to, MASK_WORLD)
	query.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(query).is_empty()


func _hero_aim(hero: Node3D) -> Vector3:
	if hero.has_method(&"aim_origin"):
		return hero.call(&"aim_origin")
	return hero.global_position + Vector3.UP * 1.2


func _target_distance() -> float:
	if target == null:
		return INF
	var to: Vector3 = target.global_position - global_position
	to.y = 0.0
	return to.length()


func _flat_dir_to(point: Vector3) -> Vector3:
	var to: Vector3 = point - global_position
	to.y = 0.0
	return to.normalized() if to.length() > 0.001 else -global_basis.z


# --- Movement helpers ---------------------------------------------------------------------

## Chase goal: the target while sensed, its last known position while remembered.
func _chase_goal() -> Vector3:
	if target == null:
		return global_position
	return target.global_position if target_sensed else _last_known


## Desired horizontal velocity towards `goal` along the navigation path (direct if no path).
func _nav_velocity(goal: Vector3, speed: float, delta: float) -> Vector3:
	var dir: Vector3 = Vector3.ZERO
	if agent != null and not flying and _nav_ready():
		_repath_left -= delta
		if _repath_left <= 0.0 or _nav_goal == Vector3.INF:
			_repath_left = repath_interval
			if _nav_goal == Vector3.INF or goal.distance_to(_nav_goal) > 0.75:
				_nav_goal = goal
				agent.target_position = goal
		var next: Vector3 = agent.get_next_path_position()
		dir = next - global_position
		dir.y = 0.0
	if dir.length() < 0.1:
		dir = goal - global_position
		dir.y = 0.0
	if dir.length() < 0.05:
		return Vector3.ZERO
	dir = dir.normalized()
	_face_dir(dir, delta)
	return dir * speed


func _nav_ready() -> bool:
	return NavigationServer3D.map_get_iteration_id(agent.get_navigation_map()) > 0


func _face_dir(dir: Vector3, delta: float) -> void:
	var flat: Vector3 = Vector3(dir.x, 0.0, dir.z)
	if flat.length() < 0.001:
		return
	var want: float = atan2(-flat.x, -flat.z)
	rotation.y = lerp_angle(rotation.y, want, clampf(turn_speed * delta, 0.0, 1.0))


func _face_target(delta: float) -> void:
	if target != null:
		_face_dir(target.global_position - global_position, delta)


func _move_speed() -> float:
	return def.move_speed if def != null else 3.0


func _yield_to_heroes() -> Vector3:
	if yield_speed <= 0.0 or def == null:
		return Vector3.ZERO
	var push: Vector3 = Vector3.ZERO
	for hero: Node3D in _heroes:
		if not is_instance_valid(hero) or not hero.is_inside_tree():
			continue
		var away: Vector3 = global_position - hero.global_position
		away.y = 0.0
		var reach: float = def.radius + 0.45
		if away.length() < reach and absf(hero.global_position.y - global_position.y) < 2.0:
			push += away.normalized() * yield_speed * (1.0 - away.length() / reach + 0.3)
	return push


func _push_overlapping_heroes(delta: float) -> void:
	_push_left -= delta
	if _push_left > 0.0 or def == null:
		return
	_push_left = 0.1
	for hero: Node3D in _heroes:
		if not is_instance_valid(hero) or not _damageable(hero):
			continue
		var away: Vector3 = hero.global_position - global_position
		away.y = 0.0
		if away.length() < def.radius + 0.6 and absf(hero.global_position.y - global_position.y) < def.height:
			var dir: Vector3 = away.normalized() if away.length() > 0.01 else -global_basis.z
			knock_hero(hero, dir * hero_push_speed)


func _update_shake(delta: float) -> void:
	if model_root == null:
		return
	if _shake_left > 0.0:
		_shake_left = maxf(0.0, _shake_left - delta)
		var amp: float = 0.05 * (def.height if def != null else 1.0) * 0.1 + 0.03
		model_root.position = _model_rest + Vector3(sin(_shake_left * 120.0) * amp, 0.0, cos(_shake_left * 97.0) * amp)
		if _shake_left <= 0.0:
			model_root.position = _model_rest
	elif not flying:
		_model_bob(delta)


# --- Attacks -------------------------------------------------------------------------------

## Begin an attack: lock position/direction/radius, send the telegraph, wait `windup` seconds.
## The same `radius` is what _attack_fire() uses for hit tests (telegraph = judgment).
## With `announce` false the caller sends its own telegraphs (several aim circles per move).
func start_attack(id: StringName, windup: float, active: float, kind: StringName, at: Vector3, radius: float,
		announce: bool = true) -> void:
	_attack = id
	_attack_windup = windup
	_attack_active = active
	_attack_pos = at
	_attack_radius = radius
	_attack_hit.clear()
	if target != null:
		_attack_dir = _flat_dir_to(target.global_position)
	else:
		_attack_dir = -global_basis.z
	telegraph_direction = _attack_dir
	_set_state(STATE_WINDUP)
	if announce:
		telegraph(kind, at, radius, windup)


func cooldown_ready(id: StringName) -> bool:
	return float(_cooldowns.get(id, 0.0)) <= 0.0


func set_cooldown(id: StringName, seconds: float) -> void:
	_cooldowns[id] = seconds


func telegraph(kind: StringName, at: Vector3, radius: float, duration: float) -> void:
	SquadEvents.telegraph.emit(self, kind, at, radius, duration)


## Damage one hero (alive, not downed). Returns true when the hero took the hit.
func hit_hero(hero: Node3D, amount: float, attack_id: StringName) -> bool:
	if not _damageable(hero):
		return false
	var source: StringName = def.id if def != null else &"enemy"
	hero.call(&"take_damage", amount * damage_scale, global_position, source)
	last_hit_attack = attack_id
	return true


## Damage every hero whose horizontal distance to `center` is within `radius` (and `inner`
## or more, for rings) and vertically within `height`. Optional outward knockback.
func damage_heroes_in_radius(center: Vector3, radius: float, amount: float, attack_id: StringName,
		knock_speed: float = 0.0, inner: float = 0.0, height: float = 4.0) -> int:
	_refresh_heroes()
	var count: int = 0
	for hero: Node3D in _heroes:
		var off: Vector3 = hero.global_position - center
		var vertical: float = absf(off.y)
		off.y = 0.0
		var d: float = off.length()
		if d > radius or d < inner or vertical > height:
			continue
		_log_judgment(attack_id, radius)
		if hit_hero(hero, amount, attack_id):
			count += 1
			if knock_speed > 0.0:
				knock_hero(hero, (off.normalized() if d > 0.01 else -global_basis.z) * knock_speed + Vector3.UP * knock_speed * 0.4)
	return count


## Knock a hero away (SquadHero.apply_knockback; other bodies are ignored).
func knock_hero(hero: Node3D, knock_velocity: Vector3) -> void:
	if hero.has_method(&"apply_knockback"):
		hero.call(&"apply_knockback", knock_velocity)


## Root a hero: no movement for `seconds` (SquadHero.apply_root).
func root_hero(hero: Node3D, seconds: float) -> void:
	if hero.has_method(&"apply_root"):
		hero.call(&"apply_root", seconds)


## Spawn an enemy projectile scene (layer 8) next to this enemy.
func fire_projectile(scene: PackedScene, from: Vector3, to: Vector3, speed: float, amount: float,
		homing: Node3D = null, blast_radius: float = -1.0) -> Node3D:
	if scene == null or get_parent() == null:
		return null
	var projectile: Node3D = scene.instantiate() as Node3D
	if blast_radius >= 0.0:
		projectile.set(&"blast_radius", blast_radius)
	projectile.set(&"attack_id", _attack)
	get_parent().add_child(projectile)
	projectile.global_position = from
	var dir: Vector3 = (to - from).normalized() if to.distance_to(from) > 0.01 else -global_basis.z
	projectile.call(&"launch", self, dir, speed, amount * damage_scale, def.id if def != null else &"enemy", homing)
	return projectile


## Instantiate a minion scene near `around` and point it at the current target.
func spawn_minion(scene: PackedScene, around: Vector3, spread: float) -> Node3D:
	if scene == null or get_parent() == null:
		return null
	var minion: Node3D = scene.instantiate() as Node3D
	var angle: float = _rng.randf() * TAU
	var offset: Vector3 = Vector3(cos(angle), 0.0, sin(angle)) * _rng.randf_range(spread * 0.5, spread)
	if minion.has_method(&"setup"):
		minion.call(&"setup", 1.0 + 0.33 * float(level - 1), 1)
	get_parent().add_child(minion)
	minion.global_position = Vector3(around.x, global_position.y, around.z) + offset
	if target != null and minion.has_method(&"alert"):
		minion.call(&"alert", target)
	return minion


func _end_attack() -> void:
	if _attack != &"":
		_on_attack_end(_attack)
	_attack = &""


func _set_state(next: StringName) -> void:
	if state == next or state == STATE_DEAD:
		return
	state = next
	_state_time = 0.0
	if animator != null:
		animator.on_state(next, _attack, _state_anim_duration(next), _attack_active)
	for glow: Node3D in telegraph_glows:
		glow.visible = next == STATE_WINDUP or next == &"phase_shift"
	state_changed.emit(next)
	CombatEvents.enemy_state_changed.emit(self, next)


## Telegraph length the animator lines the wind-up clip up with.
func _state_anim_duration(next: StringName) -> float:
	if next == STATE_WINDUP:
		return _attack_windup
	return _custom_state_duration(next)


func _model_marker(marker: StringName) -> Node3D:
	if model_root != null:
		var found: Node3D = model_root.find_child(String(marker), true, false) as Node3D
		if found != null:
			return found
	return get_node_or_null(NodePath(String(marker))) as Node3D


func _find_glows() -> Array[Node3D]:
	var found: Array[Node3D] = []
	for node: Node in find_children("TelegraphGlow*", "Node3D", true, false):
		found.append(node as Node3D)
	return found


func _die(info: HitInfo) -> void:
	_end_attack()
	_set_state(STATE_DEAD)
	remove_from_group(&"squad_enemy")
	remove_from_group(&"enemy")
	velocity = Vector3.ZERO
	shield = 0.0
	collision_layer = 0
	collision_mask = 0
	for hitbox: Node in find_children("*", "Area3D", true, false):
		(hitbox as Area3D).set_deferred(&"monitorable", false)
		(hitbox as Area3D).collision_layer = 0
	# SQ-VFX2: the body holds briefly (hit freeze + flash read), then dissolves in steps with a
	# glowing edge and is hidden at the end. SQ-FX bursts data blocks on CombatEvents.enemy_killed
	# (sent by CombatRules right after this returns). Presentation only; collision is already off.
	_start_dissolve(info)
	_on_death(info)
	set_physics_process(false)
	get_tree().create_timer(corpse_time).timeout.connect(_free_corpse)


## Death dissolve seconds by size class (D-35 board §2.4 / SQ-VFX2).
const DISSOLVE_SECONDS: Dictionary[StringName, float] = {
	&"small": 0.35, &"medium": 0.5, &"large": 0.8, &"boss": 1.2}
## Seconds the dead body holds still before it starts to dissolve.
const DISSOLVE_HOLD: float = 0.08


func _start_dissolve(info: HitInfo) -> void:
	if model_root == null:
		return
	var fx_script: Script = load("res://effects/squad/hit/squad_body_fx.gd") as Script
	var palette: Script = load("res://effects/squad/hit/squad_hit_palette.gd") as Script
	var fx: Node = fx_script.call(&"of", self, model_root) as Node if fx_script != null else null
	if fx == null:
		model_root.visible = false
		return
	var edge: Color = palette.call(&"color_for", info.weapon_id if info != null else &"",
			Color(0.35, 1.0, 1.0)) as Color
	fx.call(&"dissolve", float(DISSOLVE_SECONDS.get(size_class, 0.5)), DISSOLVE_HOLD, edge)


func _free_corpse() -> void:
	if not is_instance_valid(self) or is_queued_for_deletion():
		return
	# Keep the corpse until its dissolve has finished (corpse_time is only the minimum).
	var fx: Node = get_node_or_null(^"SquadBodyFx")
	if fx != null and bool(fx.get(&"dissolving")):
		if not fx.is_connected(&"dissolve_finished", _free_corpse):
			fx.connect(&"dissolve_finished", _free_corpse, CONNECT_ONE_SHOT | CONNECT_DEFERRED)
		return
	if model_root != null:
		model_root.visible = false
	queue_free()


func _impact_on_weakpoint(point: Vector3) -> bool:
	if point == Vector3.ZERO:
		return false
	for area: Area3D in _weak_areas:
		for shape_node: Node in area.get_children():
			var cs: CollisionShape3D = shape_node as CollisionShape3D
			if cs == null or cs.shape == null:
				continue
			var local: Vector3 = cs.global_transform.affine_inverse() * point
			var box: BoxShape3D = cs.shape as BoxShape3D
			if box != null:
				var half: Vector3 = box.size * 0.5 + Vector3.ONE * 0.15
				if absf(local.x) <= half.x and absf(local.y) <= half.y and absf(local.z) <= half.z:
					return true
			elif local.length() <= 0.6:
				return true
	return false


func log_judgment(attack_id: StringName, radius: float) -> void:
	_log_judgment(attack_id, radius)


func _log_judgment(attack_id: StringName, radius: float) -> void:
	if record_judgments:
		judgment_log.append({"attack": attack_id, "radius": radius})


# --- Virtual hooks ---------------------------------------------------------------------------

func _on_ready() -> void:
	pass


## The target became unselectable (stealth, downed): normal enemies drop the aimed wind-up;
## bosses finish their telegraphed area moves.
func _on_target_lost() -> void:
	if state == STATE_WINDUP and size_class != &"boss":
		_end_attack()
		_set_state(STATE_RECOVER)


## The enemy just went from no target to a target (pack alerts, roars).
func _on_target_acquired() -> void:
	pass


## Return true after calling start_attack() when an attack should begin now.
func _try_attack(_distance: float) -> bool:
	return false


## Called once when the windup ends.
func _attack_fire(_id: StringName) -> void:
	pass


func _windup_motion(_id: StringName, _delta: float) -> Vector3:
	return Vector3.ZERO


func _attack_motion(_id: StringName, _delta: float) -> Vector3:
	return Vector3.ZERO


func _on_attack_end(_id: StringName) -> void:
	pass


func _chase_motion(delta: float) -> Vector3:
	return _nav_velocity(_chase_goal(), _move_speed(), delta)


func _idle_motion(_delta: float) -> Vector3:
	return Vector3.ZERO


func _custom_state_step(_state: StringName, _delta: float) -> Vector3:
	return Vector3.ZERO


func _modify_damage(amount: float, _info: HitInfo) -> float:
	return amount


func _after_damage(_amount: float, _info: HitInfo) -> void:
	pass


func _on_death(_info: HitInfo) -> void:
	pass


## Length of a custom state (boss phase shift, landing) for its EnemyClipCue.
func _custom_state_duration(_next: StringName) -> float:
	return 0.0


## Placeholder locomotion presentation (formal models animate through EnemyAnimator).
func _model_bob(delta: float) -> void:
	if bob_height <= 0.0 or animator != null:
		return
	var flat_speed: float = Vector2(velocity.x, velocity.z).length()
	if flat_speed > 0.3:
		_bob_phase += delta * bob_rate
		model_root.position = _model_rest + Vector3.UP * absf(sin(_bob_phase)) * bob_height
	else:
		model_root.position = model_root.position.lerp(_model_rest, clampf(delta * 10.0, 0.0, 1.0))
