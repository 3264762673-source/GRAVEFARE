class_name XenoBrute
extends Enemy
## D-40 elite "重甲异种" and the M3 boss "突击巨兽" (docs/design_v2.md §16.4, §17.2).
## Circles the marine at 3-6 m, then picks an attack weighted by distance:
## - combo: two normal blade hits and a third, blue-telegraphed (parryable) forward chop;
## - sweep: red (unblockable) fan in front, 30 damage and a 2.5 m knockback;
## - charge: red straight-line run of 8 m, 35 damage;
## - slam (boss only): red 4 m circle.
## After each attack it recovers for 0.8 s. A parry of the third hit, a perfect dodge or dropping to
## 15 % health opens a finisher window; finisher_kind() is cinematic (FinisherStage). Chainsword
## hits only stagger it, never push it. All damage goes through _try_hit -> resolve_enemy_attack.
## Extends Enemy (not XenoEnemy) so the swarm shove / pass-through reactions never apply.

const V2Tuning = preload("res://game/v2/v2_tuning.gd")
const WARNING_PATH := "res://game/v2/enemies/XenoBruteWarning.tscn"
const ATTACK_STATES: Array[StringName] = [
	&"close_in",
	&"combo",
	&"sweep",
	&"charge_windup",
	&"charge",
	&"slam",
	&"recover",
]

## Boss variant: adds the red ground slam and reads the boss tuning keys.
@export var boss: bool = false
## Uniform scale of the Model node (the boss scene sets 1.25); corpses copy it.
@export var model_scale: float = 1.0
## Boss look: a next_pass material (xeno_brute_stripes.gdshader) drawn over the armour.
@export var armor_stripes: ShaderMaterial
## Metres above the feet (before model_scale) where the back stripes start.
@export var stripe_base: float = 1.15
## Set in XenoBrute.tscn. D40-LEAK: no preload() default. The script compiles on a loader thread
## when a level stages XenoBrute.tscn in the background, and a preload default of a scene not yet
## cached leaks one RefCounted per such load in Godot 4.7; _ready falls back to WARNING_PATH.
@export var warning_scene: PackedScene
@export_group("Circling")
@export var keep_min: float = 3.0
@export var keep_max: float = 6.0
## Seconds of circling before an attack is chosen (random in this range, seeded by name).
@export var circle_time_min: float = 0.9
@export var circle_time_max: float = 1.8
@export var strafe_speed_factor: float = 0.6
@export_group("Combo")
@export var combo_damage: float = 18.0
@export var combo_reach: float = 2.7
## Clip seconds (attack_combo) of the three blade hits; the blue telegraph covers the pause
## before the third (docs/execution/D40-ASSET.md: hold at 1.25-1.5 s).
@export var combo_hit_1: float = 0.42
@export var combo_hit_2: float = 0.88
@export var combo_hit_3: float = 1.62
@export var combo_length: float = 2.0
@export var blue_windup: float = 0.55
@export_group("Sweep")
@export var sweep_damage: float = 30.0
@export var sweep_radius: float = 2.5
@export var sweep_half_angle_degrees: float = 60.0
@export var sweep_knockback: float = 2.5
## Red windup: the attack_sweep pull-back (0-0.65 s), then the swing lands.
@export var red_windup: float = 0.75
@export var sweep_length: float = 1.3
@export_group("Charge")
@export var charge_damage: float = 35.0
@export var charge_distance: float = 8.0
@export var charge_speed: float = 13.0
@export var charge_width: float = 1.8
@export var charge_hit_radius: float = 1.5
@export var charge_knockback: float = 3.0
@export_group("Slam (boss)")
@export var slam_damage: float = 40.0
@export var slam_radius: float = 4.0
@export var slam_windup: float = 0.9
## attack_slam clip second where the blades hit the ground.
@export var slam_hit_clip_time: float = 0.9
@export var slam_knockback: float = 3.0
@export var slam_length: float = 1.5
@export_group("Reactions")
@export var recover_time: float = 0.8
## Finisher window after a parried third hit or a perfect dodge.
@export var finisher_window: float = 1.6
@export var low_health_fraction: float = 0.15
@export var low_health_window: float = 3.0
## Let armour and the upper-body rig absorb shots without restarting locomotion.
@export var resist_ranged_knockback: bool = false
## A chainsword hit outside an attack staggers this long (no push).
@export var melee_stagger: float = 0.35
## Share of a shove (parry shockwave, finisher end) a brute actually slides.
@export var shove_factor: float = 0.3
@export var clip_speeds: Dictionary = {
	&"walk": 3.2,
	&"walk_strafe": 3.0,
	&"charge_windup": 0.45,
	&"charge": 1.6,
	&"stagger": 1.0,
}

## Attack chosen for the current close-in (&"combo" or &"sweep").
var pending_attack: StringName = &""
## Result of the last _try_hit (&"" when the target was out of reach).
var last_hit_result: StringName = &""
var combo_index: int = 0
var low_health_triggered: bool = false
var _warning: Node3D
var _circle_left: float = 1.0
var _strafe_sign: float = 1.0
var _strafe_flip_left: float = 2.0
var _blue_shown: bool = false
var _charge_dir: Vector3 = Vector3.FORWARD
var _charge_from: Vector3 = Vector3.ZERO
var _anim_clip: StringName = &""
var _forced: StringName = &""


func _ready() -> void:
	super._ready()
	add_to_group(&"xeno_brute")
	add_to_group(&"elite")
	_apply_tuning()
	if warning_scene == null:
		warning_scene = load(WARNING_PATH) as PackedScene
	_warning = warning_scene.instantiate() as Node3D
	_warning.name = "Warning"
	add_child(_warning)
	_circle_left = _rng.randf_range(circle_time_min, circle_time_max)
	_strafe_sign = 1.0 if _rng.randf() < 0.5 else -1.0
	_apply_armor_look()


## Boss red back stripes: a per-instance copy of each surface material with the stripe pass.
func _apply_armor_look() -> void:
	if armor_stripes == null:
		return
	for node in model_root.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var stripes := armor_stripes.duplicate() as ShaderMaterial
		var back_local: Vector3 = (
				mi.global_transform.basis.inverse()
				* global_basis.z
		).normalized()
		stripes.set_shader_parameter(&"back_local", back_local)
		stripes.set_shader_parameter(
				&"base_offset",
				stripe_base * model_scale - (mi.global_position.y - global_position.y)
		)
		for i in mi.mesh.get_surface_count():
			var base := mi.get_active_material(i)
			if base == null:
				continue
			var copy := base.duplicate() as Material
			copy.next_pass = stripes
			mi.set_surface_override_material(i, copy)


## True when the boss stripe pass is on the model (checks).
func has_armor_stripes() -> bool:
	for node in model_root.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if (
				mi != null
				and mi.mesh != null
				and mi.get_surface_override_material(0) != null
				and mi.get_surface_override_material(0).next_pass != null
		):
			return true
	return false


## 数值调试: `v2.brute.*` keys (undeclared keys keep the scene values).
func _apply_tuning() -> void:
	var prefix := "v2.brute.boss_" if boss else "v2.brute."
	data = data.duplicate() as EnemyData
	data.max_health = _num(StringName(prefix + "health"), data.max_health)
	data.move_speed = _num(&"v2.brute.speed", data.move_speed)
	health = data.max_health
	combo_damage = _num(&"v2.brute.combo_damage", combo_damage)
	sweep_damage = _num(&"v2.brute.sweep_damage", sweep_damage)
	sweep_radius = _num(&"v2.brute.sweep_radius", sweep_radius)
	sweep_knockback = _num(&"v2.brute.sweep_knockback", sweep_knockback)
	charge_damage = _num(&"v2.brute.charge_damage", charge_damage)
	charge_distance = _num(&"v2.brute.charge_distance", charge_distance)
	charge_speed = _num(&"v2.brute.charge_speed", charge_speed)
	red_windup = _num(&"v2.brute.red_windup", red_windup)
	blue_windup = _num(&"v2.brute.blue_windup", blue_windup)
	recover_time = _num(&"v2.brute.recover_time", recover_time)
	finisher_window = _num(&"v2.brute.finisher_window", finisher_window)
	low_health_fraction = _num(&"v2.brute.low_health_fraction", low_health_fraction)
	low_health_window = _num(&"v2.brute.low_health_window", low_health_window)
	slam_damage = _num(&"v2.brute.slam_damage", slam_damage)
	slam_radius = _num(&"v2.brute.slam_radius", slam_radius)


func _num(key: StringName, fallback: float) -> float:
	return V2Tuning.number(self, key, fallback)


## Mission spawners call this right after adding the brute (same signature as XenoEnemy).
func setup_swarm(
		player: FpsPlayer,
		_is_flanker: bool = false,
		_side_point: Vector3 = Vector3.INF
) -> void:
	_notice(player)


## Force the next attack (&"combo", &"sweep", &"charge" or &"slam"); checks and scripted beats.
func force_attack(kind: StringName) -> void:
	_forced = kind
	_circle_left = 0.0
	_attack_cooldown = 0.0


func warning() -> Node3D:
	return _warning


func aim_point() -> Vector3:
	return global_position + Vector3(0.0, 1.6 * model_scale, 0.0)


func can_hold_token() -> bool:
	return is_alive() and (state == &"chase" or state in ATTACK_STATES)


func token_revoked() -> void:
	_has_token = false
	if state == &"close_in":
		_set_state(&"chase")


# ---------- Damage and defence reactions ----------


func receive_hit(info: HitInfo) -> void:
	if not is_alive():
		return
	if state == &"executed" and info.attacker != _executioner:
		return
	health -= info.damage * damage_taken_multiplier()
	if target == null:
		_notice(info.attacker as FpsPlayer)
	if health <= 0.0:
		info.killed = true
		info.overkill = info.overkill or info.damage >= data.max_health * 1.5
		_hide_warning()
		_die(info)
		return
	if state == &"executed":
		return
	if _check_low_health():
		return
	# Heavy armour: gunfire never interrupts; a chainsword staggers only between attacks.
	if (
			info.is_melee
			and not (state in ATTACK_STATES and state != &"close_in" and state != &"recover")
	):
		stagger_for(melee_stagger)


## Third (blue) combo hit parried: stagger + finisher window + vulnerable. The first two combo hits
## only count as a block here (no stagger, no window).
func on_parried(_player: Node3D) -> void:
	if not is_alive():
		return
	if state == &"combo" and combo_index < 2:
		make_vulnerable(_defence_number(&"v2.defence.vulnerable_time", 2.2))
		return
	_interrupt_attack()
	make_vulnerable(_defence_number(&"v2.defence.vulnerable_time", 2.2))
	stagger_for(finisher_window)
	open_finisher_window(finisher_window)


## Blocked: vulnerable, but the heavy body does not flinch mid-combo.
func on_blocked(_player: Node3D) -> void:
	if not is_alive():
		return
	make_vulnerable(_defence_number(&"v2.defence.vulnerable_time", 2.2))


## Perfect dodge: stumble and open the finisher window (§16.4).
func on_perfect_dodged(_player: Node3D) -> void:
	if not is_alive():
		return
	_interrupt_attack()
	stagger_for(finisher_window)
	open_finisher_window(finisher_window)


func is_executable() -> bool:
	if not is_alive() or state == &"executed":
		return false
	return finisher_window_open()


func finisher_kind() -> StringName:
	return &"cinematic"


## FinisherStage calls this on the contact frame: launched by the upward slash, then falls.
func play_finisher_reaction() -> void:
	_play_clip(&"executed", 1.0, 0.0)


func apply_ranged_knockback(impulse: Vector3) -> void:
	if not resist_ranged_knockback:
		apply_knockback(impulse)


## Chainsword / weapon knockback: no slide, a short stagger between attacks only.
func apply_knockback(_impulse: Vector3) -> void:
	if not is_alive() or state == &"executed":
		return
	if not (state in ATTACK_STATES) or state == &"close_in" or state == &"recover":
		stagger_for(melee_stagger)


func on_kicked(direction: Vector3, kicker: Node3D) -> void:
	apply_knockback(direction)
	if kicker != null:
		set_meta(&"kicked_by", kicker)


func shove(velocity_xz: Vector3, seconds: float) -> void:
	super.shove(velocity_xz * shove_factor, seconds)


func apply_disarm(seconds: float) -> void:
	if not is_alive():
		return
	_disarm_left = maxf(_disarm_left, seconds)
	_interrupt_attack()
	if state in ATTACK_STATES or state == &"windup" or state == &"attack":
		stagger_for(minf(seconds, 0.6))


func _interrupt_attack() -> void:
	super._interrupt_attack()
	_hide_warning()


## Drop to low_health_fraction: stagger and hold a finisher window for low_health_window seconds.
func _check_low_health() -> bool:
	if low_health_triggered or health > data.max_health * low_health_fraction:
		return false
	low_health_triggered = true
	_interrupt_attack()
	stagger_for(1.0)
	open_finisher_window(low_health_window)
	return true


func _try_hit(damage: float, reach: float) -> void:
	last_hit_result = &""
	if target == null or not target.alive:
		return
	var in_reach := _target_distance() <= reach
	if not in_reach and target.defence_enabled and target.is_dodging():
		var from_start := target.dodge_start_position - global_position
		from_start.y = 0.0
		in_reach = from_start.length() <= reach and target.dodge_invulnerable()
	if not in_reach:
		return
	if target.defence_enabled:
		last_hit_result = target.resolve_enemy_attack(self, damage, attack_kind, data.id)
	else:
		target.take_damage(damage, global_position, data.id)
		last_hit_result = &"hit"
	CombatEvents.enemy_attack.emit(self, data.attack_id)


## Knock the marine back `distance` metres from this brute after a landed red attack.
func _knock_target(distance: float) -> void:
	if target != null and is_instance_valid(target) and target.has_method(&"shove_from"):
		target.call(&"shove_from", global_position, distance)


func _spawn_corpse(info: HitInfo) -> void:
	if ragdoll_scene == null:
		return
	var corpse := ragdoll_scene.instantiate() as Node3D
	get_parent().add_child(corpse)
	corpse.global_transform = global_transform
	var corpse_model := corpse.get_node_or_null("Model") as Node3D
	if corpse_model != null:
		corpse_model.scale = Vector3.ONE * model_scale
	if corpse.has_method(&"launch"):
		corpse.call(&"launch", info.direction, info.tier >= HitInfo.TIER_EXECUTION, info.position)
	corpse_launched.emit(corpse)


func reset_enemy() -> void:
	super.reset_enemy()
	low_health_triggered = false
	_hide_warning()


# ---------- State machine ----------


func _set_state(next: StringName) -> void:
	var was := state
	super._set_state(next)
	if next == was and next != &"stagger":
		return
	if next != &"charge" and next != &"charge_windup" and next != &"sweep" and next != &"slam":
		_hide_warning()
	match next:
		&"combo":
			combo_index = 0
			_blue_shown = false
		&"sweep":
			windup_time = red_windup
			telegraph(&"unblockable", red_windup)
			_warning.call(
					&"show_fan",
					self,
					sweep_radius,
					deg_to_rad(sweep_half_angle_degrees),
					red_windup
			)
		&"charge_windup":
			windup_time = red_windup
			telegraph(&"unblockable", red_windup)
			_warning.call(&"show_line", self, charge_distance, charge_width, red_windup)
		&"charge":
			attack_kind = &"unblockable"
			_charge_dir = -global_basis.z
			_charge_dir.y = 0.0
			_charge_dir = _charge_dir.normalized()
			_charge_from = global_position
			_warning.call(&"lock")
			# Keep the red glow lit for the run (the state change ended the windup telegraph).
			telegraph(&"unblockable", charge_distance / maxf(charge_speed, 0.1))
		&"slam":
			windup_time = slam_windup
			telegraph(&"unblockable", slam_windup)
			_warning.call(&"show_circle", self, slam_radius, slam_windup)
		&"chase":
			_circle_left = _rng.randf_range(circle_time_min, circle_time_max)


func _play_state_anim(next: StringName) -> void:
	match next:
		&"idle", &"recover":
			_play_clip(&"idle")
		&"chase", &"close_in":
			_play_clip(&"walk_strafe", float(clip_speeds.get(&"walk_strafe", 3.0)))
		&"combo":
			_play_clip(&"attack_combo", 1.0, 0.08)
		&"sweep":
			# Stretch the 0.65 s pull-back over the red windup.
			_play_clip(&"attack_sweep", 0.8 / maxf(red_windup + 0.05, 0.1), 0.08)
		&"charge_windup":
			_play_clip(&"attack_charge", float(clip_speeds.get(&"charge_windup", 0.45)))
		&"charge":
			_play_clip(&"attack_charge", float(clip_speeds.get(&"charge", 1.6)))
		&"slam":
			_play_clip(&"attack_slam", slam_hit_clip_time / maxf(slam_windup, 0.1), 0.08)
		&"stagger":
			_play_clip(&"stagger", float(clip_speeds.get(&"stagger", 1.0)), 0.08, true)
		&"executed":
			# Reel while the stage's actor closes in; play_finisher_reaction() launches it.
			_play_clip(&"stagger", 0.7, 0.05, true)


func _play_clip(
		clip: StringName,
		speed: float = 1.0,
		blend: float = 0.15,
		restart: bool = false
) -> void:
	if _anim == null or not _anim.has_animation(clip):
		return
	if clip == _anim_clip and _anim.is_playing() and not restart:
		_anim.speed_scale = speed if _freeze_left <= 0.0 else 0.0
		return
	_anim_clip = clip
	_anim.play(clip, blend)
	if restart:
		_anim.seek(0.0, true)
	_anim.speed_scale = speed if _freeze_left <= 0.0 else 0.0


func _update_presentation_timers(delta: float) -> void:
	var was_frozen := _freeze_left > 0.0
	super._update_presentation_timers(delta)
	if was_frozen and _freeze_left <= 0.0:
		# A follow-up shot can pause an ongoing stagger. Entering the state
		# again would rewind the clip while the finisher clock keeps running.
		if resist_ranged_knockback and state == &"stagger" and _anim != null:
			_anim.speed_scale = float(clip_speeds.get(&"stagger", 1.0))
			return
		# Re-apply the state clip speed the base reset to 1.0.
		_anim_clip = &""
		_play_state_anim(state)


func _physics_process(delta: float) -> void:
	_update_presentation_timers(delta)
	_update_disarm(delta)
	_update_defence_timers(delta)
	if _freeze_left > 0.0 and state != &"dead":
		velocity = Vector3.ZERO
		return
	_state_time += delta
	_attack_cooldown = maxf(0.0, _attack_cooldown - delta)
	if not is_on_floor():
		velocity.y -= gravity * delta
	else:
		velocity.y = 0.0
	var desired := Vector3.ZERO
	if _kick_left > 0.0:
		desired = _update_kick_motion(delta)
	else:
		if target != null and not target.alive and state != &"idle" and state != &"executed":
			_release_token()
			_set_state(&"idle")
		match state:
			&"idle":
				_look_for_player()
			&"chase":
				desired = _circle(delta)
			&"close_in":
				desired = _close_in(delta)
			&"combo":
				desired = _combo(delta)
			&"sweep":
				_sweep(delta)
			&"charge_windup":
				_face_target(delta)
				if _state_time >= red_windup:
					_set_state(&"charge")
			&"charge":
				desired = _charge()
			&"slam":
				_slam(delta)
			&"recover":
				if _state_time >= recover_time:
					_end_attack()
			&"stagger":
				if (
						_state_time
						>= (_stagger_override if _stagger_override > 0.0 else data.stagger_time)
				):
					_end_attack()
			&"executed":
				pass
	if not is_alive():
		return
	velocity.x = desired.x
	velocity.z = desired.z
	move_and_slide()
	if state == &"charge" and is_on_wall() and _state_time > 0.1:
		_begin_recover()
	elif state == &"chase" and is_on_wall():
		_strafe_sign = -_strafe_sign


## Keep 3-6 m away, strafing around the marine; choose an attack once the circle time is up.
func _circle(delta: float) -> Vector3:
	if target == null:
		return Vector3.ZERO
	var to := target.global_position - global_position
	to.y = 0.0
	var dist := to.length()
	_circle_left -= delta
	_strafe_flip_left -= delta
	if _strafe_flip_left <= 0.0:
		_strafe_flip_left = _rng.randf_range(1.6, 3.2)
		_strafe_sign = -_strafe_sign
	if _circle_left <= 0.0 and _attack_cooldown <= 0.0 and _disarm_left <= 0.0:
		var choice := _choose_attack(dist)
		if choice != &"":
			var tokens := AttackTokens.find(self)
			if tokens == null or tokens.acquire(self, data.token_kind, is_on_screen()):
				_has_token = true
				_forced = &""
				_start_attack(choice, dist)
				return Vector3.ZERO
		_circle_left = 0.4
	var dir := Vector3.ZERO
	if dist > keep_max + 1.0:
		# Far away: path in.
		_repath -= delta
		if _repath <= 0.0:
			_repath = repath_interval
			agent.target_position = target.global_position
		dir = agent.get_next_path_position() - global_position
		dir.y = 0.0
		if dir.length() < 0.05 or agent.is_navigation_finished():
			dir = to
		dir = dir.normalized()
		_face_dir(dir, delta)
		return dir * data.move_speed
	var radial := to.normalized() if dist > 0.01 else -global_basis.z
	var side := Vector3(-radial.z, 0.0, radial.x) * _strafe_sign
	var pull := 0.0
	if dist < keep_min:
		pull = -1.0
	elif dist > keep_max:
		pull = 1.0
	dir = (side + radial * pull).normalized()
	_face_target(delta)
	return dir * data.move_speed * strafe_speed_factor


func _choose_attack(dist: float) -> StringName:
	if _forced != &"":
		return _forced
	if target == null or not _can_see(target):
		return &""
	var weights := {}
	if dist <= 4.5:
		weights[&"combo"] = 3.0 if dist < 3.5 else 1.5
	if dist <= 4.0:
		weights[&"sweep"] = 2.0
	if dist >= 4.0 and dist <= charge_distance + 1.0:
		weights[&"charge"] = 3.0
	if boss and dist <= slam_radius + 1.0:
		weights[&"slam"] = 2.0
	var total := 0.0
	for w: float in weights.values():
		total += w
	if total <= 0.0:
		return &""
	var roll := _rng.randf() * total
	for key: StringName in weights:
		roll -= float(weights[key])
		if roll <= 0.0:
			return key
	return weights.keys()[0]


func _start_attack(kind: StringName, dist: float) -> void:
	match kind:
		&"combo", &"sweep":
			pending_attack = kind
			var reach := combo_reach - 0.5 if kind == &"combo" else sweep_radius - 0.5
			if dist <= reach:
				_set_state(kind)
			else:
				_set_state(&"close_in")
		&"charge":
			_set_state(&"charge_windup")
		&"slam":
			_set_state(&"slam")


## Walk in until the chosen melee attack reaches (gives up after 1.6 s and attacks anyway).
func _close_in(delta: float) -> Vector3:
	if target == null:
		return Vector3.ZERO
	var reach := combo_reach - 0.5 if pending_attack == &"combo" else sweep_radius - 0.5
	var to := target.global_position - global_position
	to.y = 0.0
	if to.length() <= reach or _state_time >= 1.6:
		_set_state(pending_attack)
		return Vector3.ZERO
	_face_dir(to.normalized(), delta)
	return to.normalized() * data.move_speed


## Clip second of combo hit `index` (0-2).
func combo_hit_time(index: int) -> float:
	return [combo_hit_1, combo_hit_2, combo_hit_3][clampi(index, 0, 2)]


func _combo(delta: float) -> Vector3:
	_face_target(delta)
	var t := _state_time
	if combo_index == 2 and not _blue_shown and t >= combo_hit_3 - blue_windup:
		_blue_shown = true
		windup_time = blue_windup
		telegraph(&"parry", blue_windup)
	if combo_index < 3 and t >= combo_hit_time(combo_index):
		if combo_index < 2:
			attack_kind = &"normal"
		if _in_cone(combo_reach, 75.0):
			_try_hit(combo_damage, combo_reach)
		if state != &"combo":
			# Parried / perfect-dodged inside the hit: the reaction already took over.
			return Vector3.ZERO
		combo_index += 1
		if combo_index == 3:
			end_telegraph()
	if t >= combo_length:
		_begin_recover()
		return Vector3.ZERO
	# Press forward a little; the third hit lunges.
	var dist := _target_distance()
	var speed := 0.0
	if dist > 1.8:
		speed = 3.0 if combo_index == 2 and t >= combo_hit_3 - 0.12 else 1.2
	return -global_basis.z * speed


func _sweep(delta: float) -> void:
	if _state_time < red_windup * 0.7:
		_face_target(delta)
	if not _hit_done and _state_time >= red_windup + 0.05:
		_hit_done = true
		if _in_cone(sweep_radius, sweep_half_angle_degrees):
			_try_hit(sweep_damage, sweep_radius)
			if last_hit_result == &"hit":
				_knock_target(sweep_knockback)
		if state != &"sweep":
			return
		end_telegraph()
		_hide_warning()
	if _state_time >= red_windup + 0.55:
		_begin_recover()


func _charge() -> Vector3:
	var travelled := global_position - _charge_from
	travelled.y = 0.0
	if not _hit_done and target != null:
		var near := _target_distance() <= charge_hit_radius
		if not near and target.defence_enabled and target.is_dodging():
			var from_start := target.dodge_start_position - global_position
			from_start.y = 0.0
			near = from_start.length() <= charge_hit_radius
		if near:
			_hit_done = true
			_try_hit(charge_damage, charge_hit_radius + 0.3)
			if state != &"charge":
				return Vector3.ZERO
			if last_hit_result == &"hit" or last_hit_result == &"blocked":
				_knock_target(charge_knockback)
				_begin_recover()
				return Vector3.ZERO
	if (
			travelled.length() >= charge_distance
			or _state_time >= charge_distance / maxf(charge_speed, 0.1) + 0.4
	):
		_begin_recover()
		return Vector3.ZERO
	return _charge_dir * charge_speed


func _slam(delta: float) -> void:
	if _state_time < slam_windup * 0.6:
		_face_target(delta)
	if not _hit_done and _state_time >= slam_windup:
		_hit_done = true
		_try_hit(slam_damage, slam_radius)
		if state != &"slam":
			return
		if last_hit_result == &"hit":
			_knock_target(slam_knockback)
		end_telegraph()
		_hide_warning()
	if _state_time >= slam_windup + slam_length * 0.5:
		_begin_recover()


func _begin_recover() -> void:
	if _telegraph_kind != &"":
		end_telegraph()
	_hide_warning()
	_set_state(&"recover")


func _end_attack() -> void:
	_release_token()
	_attack_cooldown = maxf(_attack_cooldown, data.attack_cooldown)
	_set_state(&"chase" if target != null else &"idle")


func _in_cone(reach: float, half_angle_degrees: float) -> bool:
	if target == null:
		return false
	if _point_in_cone(target.global_position, reach, half_angle_degrees):
		return true
	return (
			target.defence_enabled
			and target.is_dodging()
			and _point_in_cone(target.dodge_start_position, reach, half_angle_degrees)
	)


func _point_in_cone(point: Vector3, reach: float, half_angle_degrees: float) -> bool:
	var to := point - global_position
	to.y = 0.0
	if to.length() > reach:
		return false
	if to.length() < 0.6:
		return true
	var facing := -global_basis.z
	facing.y = 0.0
	return rad_to_deg(facing.normalized().angle_to(to.normalized())) <= half_angle_degrees


func _hide_warning() -> void:
	if _warning != null and is_instance_valid(_warning):
		_warning.call(&"hide_warning")
