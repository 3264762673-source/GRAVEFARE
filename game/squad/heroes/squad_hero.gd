class_name SquadHero
extends CharacterBody3D
## One squad hero (player or AI teammate). Reads only `intent` (HeroIntent); the writer named by
## `input_owner` fills it. Owns movement, health/armor, downed/revive, burst + overclock and the
## skill slot scheduler (cooldowns, charges). Class-specific skills live in the child "Kit" node
## (HeroKit subclass). Contract: docs/plan.md "D-34 技术方案"; numbers: docs/design.md §4.
##
## Camera contract: the shoulder camera either sets `camera_node` (any node with
## `camera_basis() -> Basis`; the hero pulls it each tick) or calls set_camera_basis(). Without
## either, movement is relative to the hero's own view yaw. Input layers write intent.aim_point
## from the camera's crosshair ray; AI writes it directly.

const SLOTS: Array[StringName] = [&"primary", &"secondary", &"mobility", &"utility", &"burst"]
const UPGRADE_CATALOG_PATH := "res://game/squad/run/upgrade_catalog.gd"

## Per-level growth (design.md §4): health +12 %, damage +10 % per level above 1.
const HEALTH_PER_LEVEL := 0.12
const DAMAGE_PER_LEVEL := 0.10
const BURST_MAX := 100.0

@export var data: HeroData
## True for AI teammates (name plate, auto upgrades). Rules are identical.
@export var is_bot: bool = false
## 0 = randomize. Crits, spreads and bombardment scatter use this generator.
@export var rng_seed: int = 0

@export_group("Movement")
@export var gravity: float = 20.0
@export var jump_velocity: float = 7.0
@export var coyote_time: float = 0.12
@export var jump_buffer: float = 0.1
@export var ground_accel: float = 60.0
@export var air_accel: float = 18.0
## Body turn rate toward the facing target, radians per second.
@export var turn_speed: float = 14.0
## Seconds the body keeps facing the crosshair after an attack.
@export var aim_hold_time: float = 0.6

@export_group("Downed")
@export var downed_time: float = 15.0
@export var crawl_speed: float = 1.5
@export var revive_time: float = 3.0
@export var revive_range: float = 2.5
@export var revive_health_ratio: float = 0.4

@export_group("Burst")
@export var overclock_time: float = 8.0
## Burst per enemy hit (design.md §4 "命中 +0.6").
@export var burst_per_hit: float = 0.6
## Scale the hit gain by the hit's damage multiplier (one 100 % hit = burst_per_hit, capped at
## 2x), so 12-shot/s guns do not charge 5x faster than a crossbow. False = flat +0.6 per hit.
@export var burst_scale_by_damage: bool = true
@export var burst_per_kill: float = 4.0
## Burst per 1 % of max health lost.
@export var burst_per_health_pct: float = 0.8
@export var overclock_cooldown_speed: float = 3.0
@export var overclock_attack_speed: float = 0.3

@export_group("Shield upgrade")
## Seconds without damage before the upgrade shield refills.
@export var shield_regen_delay: float = 4.0

var hero_id: StringName = &""
var intent: HeroIntent = HeroIntent.new()
## Sole writer of `intent`: &"desktop", &"touch", &"bot", &"script" or &"none".
var input_owner: StringName = &"none"
var camera_basis: Basis = Basis.IDENTITY
var camera_node: Node
## Set by the touch input while it owns the hero: melee primaries turn to the nearest enemy in
## front (design.md §3 "近战主攻自动朝前方 110° 内最近敌人").
var aim_assist: bool = false
## View direction driven by intent.look (radians). Forward = Basis(UP, view_yaw) * -Z.
var view_yaw: float = 0.0
var view_pitch: float = 0.0
var health: float = 100.0
var shield: float = 0.0
var burst: float = 0.0
var overclock_left: float = 0.0
## Downed countdown (seconds); 0 when standing.
var downed_left: float = 0.0
## Seconds of revive progress received while downed.
var revive_progress: float = 0.0
## AI teammates keep their own upgrade stacks (design.md §6); the player reads RunState.
var bot_upgrades: Dictionary = {}
var rng: RandomNumberGenerator = RandomNumberGenerator.new()
var kit: HeroKit
## Last resolved world aim point (crosshair point or view fallback).
var aim_point: Vector3 = Vector3.ZERO
## Local planar velocity for animation: x = right, y = forward (m/s).
var move_local: Vector2 = Vector2.ZERO

var _alive: bool = true
var _downed: bool = false
var _camera_set: bool = false
var _coyote: float = 0.0
var _jump_buffer: float = 0.0
var _air_jumps_used: int = 0
var _aim_hold: float = 0.0
var _since_damage: float = 999.0
var _buffs: Dictionary = {}
var _charges: Dictionary = {}
var _cd_left: Dictionary = {}
var _revive_pending: float = 0.0
var _reviver: Node3D
var _revive_idle: float = 0.0
var _reviving: SquadHero
var _run_state: Node
var _last_level: int = 1
## Code-driven knockback from enemies (colossus slam): horizontal velocity that decays.
var _knock: Vector3 = Vector3.ZERO
var _knock_applied: Vector3 = Vector3.ZERO
@export var knockback_decay: float = 30.0
## True from a jump-pad launch until the hero lands: the arc is kept (no air steering).
var _launched: bool = false

static var _catalog: Script
static var _catalog_checked: bool = false


## Override the upgrade catalog script (tests, or RunFlow with a different catalog). The script
## needs `static func modifier(stacks: Dictionary, stat_name: StringName) -> float`.
static func set_upgrade_catalog(script: Script) -> void:
	_catalog = script
	_catalog_checked = true


func _ready() -> void:
	add_to_group(&"squad_hero")
	if rng_seed != 0:
		rng.seed = rng_seed
	else:
		rng.randomize()
	if data != null:
		hero_id = data.hero_id
	kit = get_node_or_null(^"Kit") as HeroKit
	if kit != null:
		kit.setup(self)
	view_yaw = rotation.y
	for slot in SLOTS:
		_charges[slot] = max_charges(slot)
		_cd_left[slot] = 0.0
	_last_level = squad_level()
	health = max_health()
	SquadEvents.level_up.connect(_on_level_up)


# --- Public contract (plan.md) -----------------------------------------------------------------

func is_alive() -> bool:
	return _alive


func is_downed() -> bool:
	return _downed


## False while downed, dead or stealthed: enemies must not pick this hero.
func is_targetable() -> bool:
	return _alive and not _downed and not has_buff(&"stealth")


## Chest-height point: where enemies aim and the fallback origin of hero shots.
func aim_origin() -> Vector3:
	return global_position + Vector3(0.0, 1.25, 0.0)


func burst_value() -> float:
	return burst


func is_overclocked() -> bool:
	return overclock_left > 0.0


## (seconds until the next charge returns, 0 when full; full cooldown length).
func skill_cooldown(slot: StringName) -> Vector2:
	var total: float = cooldown_total(slot)
	if int(_charges.get(slot, 1)) >= max_charges(slot):
		return Vector2(0.0, total)
	return Vector2(float(_cd_left.get(slot, 0.0)), total)


## (charges available, max charges). Rockets have 3; most skills 1.
func skill_charges(slot: StringName) -> Vector2i:
	return Vector2i(int(_charges.get(slot, 1)), max_charges(slot))


## Refill every skill charge and clear cooldowns (map start, test fixtures).
func refresh_skills() -> void:
	for slot in SLOTS:
		_charges[slot] = max_charges(slot)
		_cd_left[slot] = 0.0


## Rounds left in the magazine; -1 for classes without ammo.
func ammo_count() -> int:
	if kit == null or data == null or data.magazine <= 0:
		return -1
	return kit.ammo


func magazine_size() -> int:
	return data.magazine if data != null else 0


func is_reloading() -> bool:
	return kit != null and kit.is_reloading()


func max_charges(slot: StringName) -> int:
	return kit.max_charges(slot) if kit != null else 1


func cooldown_total(slot: StringName) -> float:
	if data == null:
		return 0.0
	var base: float = kit.cooldown(slot) if kit != null else data.cooldown(slot)
	return base * stat(&"cooldown_scale")


func max_health() -> float:
	var base: float = data.max_health if data != null else 100.0
	return base * (1.0 + HEALTH_PER_LEVEL * float(squad_level() - 1))


## Damage of a 100 % hit right now: base x level growth x temporary damage buffs.
func current_damage() -> float:
	var base: float = data.base_damage if data != null else 12.0
	var dmg: float = base * (1.0 + DAMAGE_PER_LEVEL * float(squad_level() - 1))
	if has_buff(&"damage_up"):
		dmg *= 1.3
	return dmg


func armor() -> float:
	var value: float = data.armor if data != null else 0.0
	if kit != null:
		value += kit.bonus_armor()
	return value


func squad_level() -> int:
	var rs: Node = run_state()
	if rs == null:
		return 1
	return clampi(int(rs.get(&"level")), 1, 20)


func run_state() -> Node:
	if _run_state == null or not is_instance_valid(_run_state):
		_run_state = get_tree().get_first_node_in_group(&"run_state") if is_inside_tree() else null
	return _run_state


## Upgrade stacks that apply to this hero: RunState for the player, bot_upgrades for AI.
func upgrade_stacks_dict() -> Dictionary:
	if is_bot:
		return bot_upgrades
	var rs: Node = run_state()
	if rs == null:
		return {}
	return rs.get(&"upgrades")


## Combined modifier: upgrades (UpgradeCatalog.modifier, 0 without upgrades) plus class passives.
## attack_speed, crit, move_speed, lifesteal, jumps, burst_rate, shield, ... are additive bonuses.
## cooldown_scale is the cooldown multiplier: 1 - UpgradeCatalog.modifier(stacks, &"cooldown_scale"),
## where the catalog returns the fractional reduction (1 - 0.9^n).
func stat(stat_name: StringName) -> float:
	var mod: float = _upgrade_modifier(stat_name)
	if stat_name == &"cooldown_scale":
		return 1.0 - clampf(mod, 0.0, 0.8)
	if kit != null:
		mod += kit.passive_stat(stat_name)
	return mod


## Attack-rate multiplier: upgrades + overclock (+30 %).
func attack_speed_scale() -> float:
	var scale: float = 1.0 + stat(&"attack_speed")
	if is_overclocked():
		scale += overclock_attack_speed
	return scale


func take_damage(amount: float, from_position: Vector3, source_id: StringName) -> void:
	if not _alive or _downed or amount <= 0.0:
		return
	var dmg: float = amount * incoming_scale(from_position)
	_since_damage = 0.0
	if shield > 0.0:
		var absorbed: float = minf(shield, dmg)
		shield -= absorbed
		dmg -= absorbed
	var before: float = health
	health = maxf(health - dmg, 0.0)
	var lost: float = before - health
	if lost > 0.0:
		add_burst(lost / max_health() * 100.0 * burst_per_health_pct)
	SquadEvents.hero_damaged.emit(self, dmg, from_position)
	if health <= 0.0:
		_go_downed(source_id)


## Damage multiplier for an incoming hit: armor, class passives, temporary guards.
func incoming_scale(from_position: Vector3) -> float:
	var a: float = maxf(armor(), 0.0)
	var scale: float = 1.0 - a / (100.0 + a)
	if kit != null:
		scale *= kit.incoming_scale(from_position)
	if has_buff(&"guard"):
		scale *= 0.5
	return scale


## Returns the health actually restored.
func heal(amount: float, source: StringName) -> float:
	if not _alive or _downed or amount <= 0.0:
		return 0.0
	var before: float = health
	health = minf(health + amount, max_health())
	var gained: float = health - before
	if gained > 0.0:
		SquadEvents.hero_healed.emit(self, gained)
	return gained


## Called by the downed hero's ally each tick while holding interact in range.
func add_revive_progress(delta: float, by: Node3D) -> void:
	if not _downed:
		return
	_revive_pending += delta
	_reviver = by


## Stand a downed hero up immediately (PATCH divine descent, scripted revives).
func revive(by: Node3D, health_ratio: float) -> void:
	if not _alive or not _downed:
		return
	_downed = false
	downed_left = 0.0
	revive_progress = 0.0
	health = maxf(max_health() * health_ratio, 1.0)
	SquadEvents.hero_revived.emit(self, by)


## Teleport / new-map revive: also brings back dead heroes. health_ratio of max health.
func revive_full(health_ratio: float = 1.0) -> void:
	var was_down: bool = _downed or not _alive
	_alive = true
	_downed = false
	downed_left = 0.0
	revive_progress = 0.0
	health = maxf(max_health() * health_ratio, 1.0)
	velocity = Vector3.ZERO
	if was_down:
		SquadEvents.hero_revived.emit(self, null)


func teleport_to(pos: Vector3) -> void:
	global_position = pos
	velocity = Vector3.ZERO
	_knock = Vector3.ZERO
	_knock_applied = Vector3.ZERO
	_launched = false


## Jump pads call this with a ballistic velocity computed for this hero's `gravity`; horizontal
## control is suspended until the hero lands so the arc reaches the pad's target.
func apply_launch(launch: Vector3) -> void:
	velocity = launch
	_knock = Vector3.ZERO
	_knock_applied = Vector3.ZERO
	_launched = true


func is_launched() -> bool:
	return _launched


## Enemy knockback: `knock_velocity` in m/s (horizontal part decays, vertical part lifts).
func apply_knockback(knock_velocity: Vector3) -> void:
	if not _alive:
		return
	_knock = Vector3(knock_velocity.x, 0.0, knock_velocity.z)
	if knock_velocity.y > 0.0:
		velocity.y = maxf(velocity.y, knock_velocity.y)


## Enemy root: no movement (attacks and skills still work) for `seconds`.
func apply_root(seconds: float) -> void:
	if _alive and not _downed:
		add_buff(&"rooted", seconds)


func is_rooted() -> bool:
	return has_buff(&"rooted")


## Hand the intent to a new writer; the previous writer's held inputs are released.
func set_input_owner(new_owner: StringName) -> void:
	if new_owner == input_owner:
		return
	input_owner = new_owner
	intent.clear()


func set_camera_basis(b: Basis) -> void:
	camera_basis = b
	_camera_set = true


## Converts a world direction into intent.move for writers without a camera (AI).
func world_to_move(dir: Vector3) -> Vector2:
	var fwd: Vector3 = _flat(-camera_basis.z)
	var right: Vector3 = _flat(camera_basis.x)
	var d: Vector3 = _flat(dir)
	return Vector2(d.dot(right), d.dot(fwd)).limit_length(1.0)


func view_direction() -> Vector3:
	return (Basis(Vector3.UP, view_yaw) * Basis(Vector3.RIGHT, view_pitch) * Vector3.FORWARD).normalized()


func facing_direction() -> Vector3:
	return -global_transform.basis.z


## Normalized direction from `from` to the current aim point.
func aim_direction_from(from: Vector3) -> Vector3:
	var d: Vector3 = aim_point - from
	if d.length() < 0.05:
		return view_direction()
	return d.normalized()


## True while the body faces the crosshair (attacking or just attacked).
func is_aiming() -> bool:
	return _aim_hold > 0.0 or intent.primary or (kit != null and kit.is_attacking())


func add_buff(buff: StringName, seconds: float) -> void:
	_buffs[buff] = maxf(float(_buffs.get(buff, 0.0)), seconds)


func has_buff(buff: StringName) -> bool:
	return float(_buffs.get(buff, 0.0)) > 0.0


func clear_buff(buff: StringName) -> void:
	_buffs.erase(buff)


func add_burst(amount: float) -> void:
	if is_overclocked() or amount <= 0.0 or not _alive:
		return
	var gain: float = amount * (1.0 + stat(&"burst_rate"))
	gain *= _tuned(&"squad.hero.burst_gain", data.burst_gain if data != null else 1.0)
	var before: float = burst
	burst = minf(burst + gain, BURST_MAX)
	if burst != before:
		SquadEvents.burst_changed.emit(self, burst)
		if burst >= BURST_MAX:
			SquadEvents.skill_ready.emit(self, &"burst")


## Shorten a slot's current cooldown (SUDO kill passive).
func reduce_cooldown(slot: StringName, seconds: float) -> void:
	if int(_charges.get(slot, 1)) >= max_charges(slot):
		return
	_cd_left[slot] = float(_cd_left.get(slot, 0.0)) - seconds


## Kits call this for every primary attack (shot or swing) so presentation can react.
func notify_primary(skill_id: StringName = &"") -> void:
	_aim_hold = aim_hold_time
	var id: StringName = skill_id if skill_id != &"" else (data.primary_id if data != null else &"")
	SquadEvents.skill_used.emit(self, &"primary", id)


## CombatRules calls this on the attacker after every resolved enemy hit.
func on_hit_dealt(info: HitInfo, _execution: bool) -> void:
	if burst_scale_by_damage:
		var ref: float = maxf(current_damage(), 0.001)
		add_burst(burst_per_hit * minf(info.damage / ref, 2.0))
	else:
		add_burst(burst_per_hit)
	if info.killed:
		add_burst(burst_per_kill)
	var steal: float = stat(&"lifesteal")
	if steal > 0.0:
		heal(info.damage * steal, &"lifesteal")
	if kit != null:
		kit.on_hit_dealt(info)


## Try to use a slot (also the public path for scripts). Returns true when the skill fired.
func use_skill(slot: StringName) -> bool:
	if not _alive or _downed or kit == null:
		return false
	if slot == &"burst":
		return _try_burst()
	if int(_charges.get(slot, 0)) <= 0:
		return false
	if not kit.activate(slot):
		return false
	var had_full: bool = int(_charges[slot]) >= max_charges(slot)
	_charges[slot] = int(_charges[slot]) - 1
	if had_full:
		_cd_left[slot] = cooldown_total(slot)
	_aim_hold = aim_hold_time
	SquadEvents.skill_used.emit(self, slot, kit.skill_id(slot))
	return true


# --- Tick ---------------------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if camera_node != null and is_instance_valid(camera_node) and camera_node.has_method(&"camera_basis"):
		camera_basis = camera_node.call(&"camera_basis")
	_apply_look()
	if not _camera_set and camera_node == null:
		camera_basis = Basis(Vector3.UP, view_yaw)
	_resolve_aim_point()
	_tick_timers(delta)
	if kit != null:
		kit.tick_pending(delta)
	if not _alive:
		_tick_body_only(delta)
		intent.clear_one_shots()
		return
	if _downed:
		_tick_downed(delta)
		intent.clear_one_shots()
		return
	_tick_revive_others(delta)
	if intent.burst_pressed:
		use_skill(&"burst")
	if intent.secondary_pressed:
		use_skill(&"secondary")
	if intent.mobility_pressed:
		use_skill(&"mobility")
	if intent.utility_pressed:
		use_skill(&"utility")
	if kit != null:
		kit.primary_tick(delta, intent.primary)
		kit.tick(delta)
	if intent.jump_pressed:
		_jump_buffer = jump_buffer
	# A skill that drives the body (dash, leap) also owns its facing.
	var overridden: bool = kit != null and kit.movement_override(delta)
	if not overridden:
		_move(delta)
		_face(delta)
	else:
		_knock_applied = Vector3.ZERO
	move_and_slide()
	if is_on_floor():
		_coyote = coyote_time
		_air_jumps_used = 0
		if _launched and velocity.y <= 0.0:
			_launched = false
	_update_move_local()
	intent.clear_one_shots()


func _apply_look() -> void:
	if intent.look != Vector2.ZERO:
		view_yaw = wrapf(view_yaw - intent.look.x, -PI, PI)
		view_pitch = clampf(view_pitch - intent.look.y, deg_to_rad(-75.0), deg_to_rad(75.0))
		intent.look = Vector2.ZERO


func _resolve_aim_point() -> void:
	if intent.aim_point != Vector3.ZERO:
		aim_point = intent.aim_point
	else:
		aim_point = aim_origin() + view_direction() * 60.0


func _tick_timers(delta: float) -> void:
	for key in _buffs.keys():
		var left: float = float(_buffs[key]) - delta
		if left <= 0.0:
			_buffs.erase(key)
		else:
			_buffs[key] = left
	if _aim_hold > 0.0:
		_aim_hold -= delta
	var cd_speed: float = overclock_cooldown_speed if is_overclocked() else 1.0
	for slot in SLOTS:
		var maxc: int = max_charges(slot)
		if int(_charges.get(slot, maxc)) >= maxc:
			continue
		var left2: float = float(_cd_left.get(slot, 0.0)) - delta * cd_speed
		while left2 <= 0.0 and int(_charges[slot]) < maxc:
			_charges[slot] = int(_charges[slot]) + 1
			SquadEvents.skill_ready.emit(self, slot)
			if int(_charges[slot]) < maxc:
				left2 += cooldown_total(slot)
		_cd_left[slot] = maxf(left2, 0.0)
	if overclock_left > 0.0:
		overclock_left -= delta
		if overclock_left <= 0.0:
			overclock_left = 0.0
			SquadEvents.burst_ended.emit(self)
	_since_damage += delta
	var smax: float = max_health() * stat(&"shield")
	if smax <= 0.0:
		shield = 0.0
	elif _since_damage >= shield_regen_delay:
		shield = smax
	else:
		shield = minf(shield, smax)


func _try_burst() -> bool:
	if burst < BURST_MAX or is_overclocked():
		return false
	if not kit.activate(&"burst"):
		return false
	burst = 0.0
	SquadEvents.burst_changed.emit(self, burst)
	overclock_left = overclock_time
	_aim_hold = aim_hold_time
	kit.on_overclock_started()
	SquadEvents.skill_used.emit(self, &"burst", kit.skill_id(&"burst"))
	SquadEvents.burst_started.emit(self)
	return true


func _move(delta: float) -> void:
	if _launched:
		_apply_gravity_and_jump(delta)
		return
	var move: Vector2 = intent.move.limit_length(1.0)
	var wish: Vector3 = _flat(camera_basis.x) * move.x + _flat(-camera_basis.z) * move.y
	var speed: float = move_speed()
	var target: Vector3 = wish * speed
	if is_rooted():
		target = Vector3.ZERO
	var accel: float = ground_accel if is_on_floor() else air_accel
	# Walk velocity excludes last tick's knockback so the push never compounds.
	var walk := Vector3(velocity.x - _knock_applied.x, 0.0, velocity.z - _knock_applied.z)
	var horizontal: Vector3 = walk.move_toward(target, accel * delta)
	velocity.x = horizontal.x + _knock.x
	velocity.z = horizontal.z + _knock.z
	_knock_applied = _knock
	_knock = _knock.move_toward(Vector3.ZERO, knockback_decay * delta)
	_apply_gravity_and_jump(delta)


## Optional live tuning (Studio "数值调试"): when a GameTuning autoload exists and declares
## `squad.hero.<id>.move_speed` / `squad.hero.burst_gain`, those override the HeroData values.
## Keys the tuning table does not declare keep the .tres values: the generated GameTuning has no
## `has_key()` and returns 0 for undeclared keys, so the declared set is read from the table itself.
func _tuned(key: StringName, fallback: float) -> float:
	var tuning: Node = get_node_or_null(^"/root/GameTuning")
	if tuning == null or not tuning.has_method(&"number_value"):
		return fallback
	if tuning.has_method(&"has_key"):
		if not bool(tuning.call(&"has_key", key)):
			return fallback
	elif not _tuning_declares(key):
		return fallback
	var v: Variant = tuning.call(&"number_value", key)
	if typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT:
		if tuning.has_method(&"value_token") and tuning.has_method(&"mark_applied"):
			tuning.call(&"mark_applied", key, tuning.call(&"value_token", key))
		return float(v)
	return fallback


static var _tuning_keys: Dictionary = {}
static var _tuning_keys_loaded: bool = false


## True when res://tuning/gameplay.json declares `key` (read once per session).
static func _tuning_declares(key: StringName) -> bool:
	if not _tuning_keys_loaded:
		_tuning_keys_loaded = true
		var table: JSON = load("res://tuning/gameplay.json") as JSON if ResourceLoader.exists("res://tuning/gameplay.json") else null
		if table != null and table.data is Dictionary:
			var fields: Variant = (table.data as Dictionary).get("fields")
			if fields is Array:
				for field: Variant in fields as Array:
					if field is Dictionary and (field as Dictionary).has("key"):
						_tuning_keys[StringName(str((field as Dictionary)["key"]))] = true
	return _tuning_keys.has(key)


func move_speed() -> float:
	var base: float = data.move_speed if data != null else 6.5
	base = _tuned(StringName("squad.hero.%s.move_speed" % hero_id), base)
	var scale: float = 1.0 + stat(&"move_speed")
	if kit != null:
		scale *= kit.speed_scale()
	return base * scale


func _apply_gravity_and_jump(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= gravity * delta
		_coyote -= delta
	if _jump_buffer > 0.0:
		_jump_buffer -= delta
		if _coyote > 0.0:
			velocity.y = jump_velocity
			_coyote = 0.0
			_jump_buffer = 0.0
		elif not is_on_floor() and _air_jumps_used < int(stat(&"jumps")):
			velocity.y = jump_velocity
			_air_jumps_used += 1
			_jump_buffer = 0.0


## Body faces the crosshair while aiming/attacking (strafe and backpedal allowed), otherwise the
## movement direction. Facing is kept when idle.
func _face(delta: float) -> void:
	var want: Vector3 = Vector3.ZERO
	if is_aiming():
		want = _flat(aim_point - global_position)
	else:
		want = _flat(Vector3(velocity.x, 0.0, velocity.z))
		if want.length() < 0.05 or Vector2(velocity.x, velocity.z).length() < 0.5:
			want = Vector3.ZERO
	if want == Vector3.ZERO:
		return
	var target_yaw: float = atan2(-want.x, -want.z)
	rotation.y = rotate_toward(rotation.y, target_yaw, turn_speed * delta)


## Instantly face a world point (kits use it when an attack starts).
func face_point(point: Vector3) -> void:
	var want: Vector3 = _flat(point - global_position)
	if want != Vector3.ZERO:
		rotation.y = atan2(-want.x, -want.z)


func _update_move_local() -> void:
	var b: Basis = global_transform.basis
	var v := Vector3(velocity.x, 0.0, velocity.z)
	move_local = Vector2(v.dot(b.x), v.dot(-b.z))


func _tick_body_only(delta: float) -> void:
	velocity.x = 0.0
	velocity.z = 0.0
	if not is_on_floor():
		velocity.y -= gravity * delta
	move_and_slide()


func _go_downed(_source_id: StringName) -> void:
	if _downed or not _alive:
		return
	_downed = true
	downed_left = downed_time
	revive_progress = 0.0
	health = 0.0
	shield = 0.0
	intent.primary = false
	if is_overclocked():
		overclock_left = 0.0
		SquadEvents.burst_ended.emit(self)
	if kit != null:
		kit.on_downed()
	SquadEvents.hero_downed.emit(self)


func _tick_downed(delta: float) -> void:
	# Revive progress arrives from allies; the bleed-out timer pauses while being revived.
	if _revive_pending > 0.0:
		revive_progress += _revive_pending
		_revive_pending = 0.0
		_revive_idle = 0.0
		if revive_progress >= revive_time:
			revive(_reviver, revive_health_ratio)
			return
	else:
		_revive_idle += delta
		if _revive_idle > 0.2:
			revive_progress = 0.0
		downed_left -= delta
		if downed_left <= 0.0:
			_die()
			return
	var move: Vector2 = intent.move.limit_length(1.0)
	var wish: Vector3 = _flat(camera_basis.x) * move.x + _flat(-camera_basis.z) * move.y
	velocity.x = wish.x * crawl_speed
	velocity.z = wish.z * crawl_speed
	if not is_on_floor():
		velocity.y -= gravity * delta
	if wish.length() > 0.05:
		rotation.y = rotate_toward(rotation.y, atan2(-wish.x, -wish.z), turn_speed * 0.5 * delta)
	move_and_slide()
	_update_move_local()


func _die() -> void:
	_downed = false
	_alive = false
	downed_left = 0.0
	revive_progress = 0.0
	SquadEvents.hero_died.emit(self)


## Holding interact next to a downed ally feeds its revive progress.
func _tick_revive_others(delta: float) -> void:
	_reviving = null
	if not intent.interact:
		return
	var best: SquadHero = null
	var best_d: float = revive_range
	for node in get_tree().get_nodes_in_group(&"squad_hero"):
		var other := node as SquadHero
		if other == null or other == self or not other.is_downed():
			continue
		var d: float = other.global_position.distance_to(global_position)
		if d <= best_d:
			best_d = d
			best = other
	if best != null:
		_reviving = best
		best.add_revive_progress(delta, self)


## The downed ally this hero is reviving this tick, or null (HUD / animation).
func reviving_target() -> SquadHero:
	return _reviving


func _on_level_up(_level: int) -> void:
	var new_level: int = squad_level()
	if new_level == _last_level:
		return
	var old_max: float = (data.max_health if data != null else 100.0) * (1.0 + HEALTH_PER_LEVEL * float(_last_level - 1))
	_last_level = new_level
	if _alive and not _downed:
		health = minf(health + maxf(max_health() - old_max, 0.0), max_health())


func _upgrade_modifier(stat_name: StringName) -> float:
	if not _catalog_checked:
		_catalog_checked = true
		if ResourceLoader.exists(UPGRADE_CATALOG_PATH):
			var script: Script = load(UPGRADE_CATALOG_PATH) as Script
			if script != null:
				for m in script.get_script_method_list():
					if String(m.get("name", "")) == "modifier":
						_catalog = script
						break
	if _catalog == null:
		return 0.0
	return float(_catalog.call(&"modifier", upgrade_stacks_dict(), stat_name))


static func _flat(v: Vector3) -> Vector3:
	var f := Vector3(v.x, 0.0, v.z)
	return f.normalized() if f.length() > 0.0001 else Vector3.ZERO
