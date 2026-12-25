class_name FpsPlayer
extends CharacterBody3D
## First-person player body: movement, look, health. Reads only `intent` (PlayerIntent).
## Weapons, melee and interaction live in child nodes and read the same intent.

signal health_changed(health: float, max_health: float)
signal died(killer_id: StringName)
signal overclock_value_changed(value: float, max_value: float)
signal execution_changed(active: bool)
## V2 power armour: emitted whenever armour changes (absorbs damage before health).
signal armor_changed(armor: float, max_armor: float)
## V2 defence (docs/design_v2.md §16): one resolved enemy attack. `result` is one of hit, blocked,
## parried, dodged, perfect_dodge, immune (same values resolve_enemy_attack returns).
signal defence_event(result: StringName, attacker: Node3D)
## D-40b Mk.V zeal gauge 0–100 changed (presentation: ZealBar).
signal zeal_changed(value: float)
## D-40b zeal started (true, 8 s) or ended (false).
signal zeal_active_changed(active: bool)

const V2Tuning = preload("res://game/v2/v2_tuning.gd")
## Third-person finisher stage (D40-ELITE). Used for `cinematic` targets when the file exists.
const FINISHER_STAGE_PATH := "res://game/v2/finisher/FinisherStage.tscn"
const FIELD_GLORY_CONTACT: float = 0.53
const FIELD_STAGE_PATH: String = "res://game/induction/FieldCloseup.tscn"
const SPARK_SCENE_PATH := "res://game/v2/combat/DefenceSpark.tscn"

@export var balance: Balance
## Eye height above the feet (design.md: 1.65 m).
@export var eye_height: float = 1.65
@export var max_pitch_degrees: float = 85.0
## D54-FEEL (委托 B §三): seconds from rest to 63 % of the target ground speed (strafe start
## 0.08-0.12 s). The acceleration follows the current target speed, so heavy-weapon or aim speed
## scaling keeps the same start time. 0 falls back to Balance.ground_accel. Tuning key
## v2.d54.strafe_start_time.
@export var strafe_start_time: float = 0.09
## D54-FEEL: braking (m/s²) for velocity that no longer points along the input: release, reversal
## and sideways drift after a direction change. Stop distance at walk speed is v²/2a ≈ 0.3 m.
## Tuning key v2.d54.ground_brake.
@export var ground_brake: float = 95.0
## D54-FEEL recoil split (委托 B §二/§五): automatic weapons give the camera only a small, fast
## impulse (critically damped, back to zero within ~0.12 s of the last shot) so the player can track
## a strafing target after a burst; the gun body carries the visible recoil (view_model.gd).
@export var auto_camera_kick_scale: float = 0.6
@export var auto_camera_stiffness: float = 1600.0

## V2 power armour (docs/design_v2.md §5). 0 disables the layer (classic chapters). Damage is taken
## from armour first; the remainder goes to health. Only V2 mission code grants armour back.
var max_armor: float = 0.0
var armor: float = 0.0
## Actual loss associated with the synchronous player_damaged signal, including overkill.
var armor_loss: float = 0.0
var health_loss: float = 0.0
var shell_broken: bool = false
## V2 has no overclock (no gauge gain, no activation); classic chapters keep it on.
var overclock_enabled: bool = true
## V2 missions: Q blocks/parries, Space dodges (game_root sets this in V2 mode). False keeps the
## classic kick/jump and makes resolve_enemy_attack identical to take_damage.
var defence_enabled: bool = false
## Local lesson only. Keep movement, evasion and execution on the same player.
var field_mode: bool = false
var aim_toggle: bool = true:
	set(value):
		if aim_toggle != value and field_mode:
			intent.aim = false
		aim_toggle = value
## Optional stage scene override (checks); null loads FINISHER_STAGE_PATH when it exists.
var finisher_stage_scene: PackedScene
## Kind of the running execution: &"none" (classic), &"glory" or &"cinematic".
var execution_kind: StringName = &"none"
## Last time-scale owned by the perfect-dodge slow motion (checks).
var defence_slowmo_active: bool = false
## Where the current dodge started (an attack that would have reached this point is evaded).
var dodge_start_position: Vector3 = Vector3.ZERO

## D-40b power-armour stage (docs/design_v2.md §18.2): 1 = Mk.I. game_root applies the stage and its
## table at every V2 level start (apply_armor_tier). The stage values below are the single source
## for the defence and mission code: the stage override when the table row sets one, otherwise
## the base V2 tuning value (Mk.I overrides nothing).
var armor_tier: int = 1
var armor_tiers: V2ArmorTiers
## Armour capacity without a stage override (game_root.v2_armor).
var base_max_armor: float = 100.0
## Armour per melee kill; the V2 mission scripts grant this (base: v2.melee_armor).
var melee_kill_armor: float:
	get:
		return _stage_value(&"melee_kill_armor", &"v2.melee_armor", 6.0)
## Armour per perfect parry (base: v2.defence.parry_armor).
var parry_armor: float:
	get:
		return _stage_value(&"parry_armor", &"v2.defence.parry_armor", 15.0)
## Share of the damage that still lands through a block (base: v2.defence.block_damage_multiplier).
var block_damage_multiplier: float:
	get:
		return _stage_value(&"block_damage_multiplier", &"v2.defence.block_damage_multiplier", 0.2)
var dodge_distance: float:
	get:
		return _stage_value(&"dodge_distance", &"v2.defence.dodge_distance", 4.0)
var dodge_cooldown: float:
	get:
		return _stage_value(&"dodge_cooldown", &"v2.defence.dodge_cooldown", 0.6)
## Mk.IV: the next melee within v2.armor.perfect_dodge_melee_window after a perfect dodge deals
## this many times its damage (1 = no bonus).
var perfect_dodge_melee_mult: float:
	get:
		return _stage_value(&"perfect_dodge_melee_mult", &"", 1.0)
## Mk.V: zeal builds and X starts it.
var zeal_enabled: bool:
	get:
		return armor_tiers != null and armor_tiers.zeal_enabled(armor_tier)
## Zeal gauge 0–100: execution +40, perfect parry +20, melee kill +5 (only while zeal_enabled).
var zeal: float = 0.0
var zeal_active: bool = false
## Real seconds left in the running zeal.
var zeal_left: float = 0.0
## Real seconds left in which the next melee swing gets perfect_dodge_melee_mult.
var melee_bonus_left: float = 0.0
var _melee_bonus_armed: bool = false

## Who writes `intent`: &"desktop" (keyboard/mouse), &"touch", &"script" (tests/bots), &"none".
var input_owner: StringName = &"desktop"
var intent: PlayerIntent = PlayerIntent.new()
var health: float = 100.0
var alive: bool = true
## True while an execution animation runs: the player is invulnerable and cannot move.
var locked: bool = false
var invulnerable: bool = false
var pitch: float = 0.0
## Overclock gauge (design.md 超频暴走). M0 accumulates; activation effects come in M1.
var overclock: float = 0.0
var overclock_on: bool = false
## Seconds left in the current overclock and the current cap (10 s, +1 s per kill, max 16 s).
var overclock_remaining: float = 0.0
var overclock_cap: float = 0.0
var execution_target: Node3D
var _execution_left: float = 0.0
## Jump input keeps this long so a press just before landing still jumps (Balance.jump_buffer_time).
var jump_buffer_left: float = 0.0
## Time left where a jump off a just-left ledge is still allowed (Balance.coyote_time).
var _coyote_left: float = 0.0
## Footsteps: horizontal distance since the last step, previous grounded state and fall speed.
var _step_distance: float = 0.0
var _was_on_floor: bool = true
var _fall_speed: float = 0.0
# Defence state (docs/design_v2.md §16.1, §16.3).
var _block_active: bool = false
var _parry_window_left: float = 0.0
var _parry_cooldown_left: float = 0.0
var _block_time: float = 0.0
var _dodge_left: float = 0.0
var _dodge_time: float = 0.0
var _dodge_total: float = 0.32
var _dodge_iframes: float = 0.22
var _dodge_speed: float = 12.5
var _dodge_dir: Vector3 = Vector3.ZERO
var _dodge_cooldown_left: float = 0.0
var _dodge_cooldown_total: float = 0.6
var _slowmo_left: float = 0.0
var _slowmo_scale: float = 1.0
var _execution_total: float = 0.6
var _execution_pitch: float = 0.0
var _execution_stage: Node
var _glory_contact_done: bool = false
var _execution_head_offset: float = 0.0
var _push_left: float = 0.0
var _push_velocity: Vector3 = Vector3.ZERO
# D40-MAGNET swing assist: yaw still to turn (radians), lunge velocity and time left.
var _magnet_left: float = 0.0
var _magnet_total: float = 0.0
var _magnet_turn_left: float = 0.0
var _magnet_velocity: Vector3 = Vector3.ZERO
var _magnet_stop: bool = false

@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/Camera
@onready var weapons: WeaponSystem = $Weapons
@onready var occult: OccultSystem = $Occult
@onready var view_model: Node3D = $Head/Camera/ViewModel


func _ready() -> void:
	if balance == null:
		balance = load("res://game/data/balance.tres") as Balance
	health = balance.max_health
	head.position.y = eye_height
	add_to_group(&"player")
	var info: Dictionary = GameState.protagonist_info()
	view_model.call(&"set_hands", load(String(info.hand_scene)) as PackedScene)
	GameState.protagonist_changed.connect(_on_protagonist_changed)
	weapons.reset_loadout()
	view_model.call(&"reset_pose")
	camera.call(&"reset_view")


func _on_protagonist_changed(_id: StringName) -> void:
	var info: Dictionary = GameState.protagonist_info()
	view_model.call(&"set_hands", load(String(info.hand_scene)) as PackedScene)
	if weapons.current != null:
		view_model.call(&"show_weapon", weapons.current)


## Hand the controller to a new writer, releasing held inputs from the previous one.
func set_input_owner(owner_id: StringName) -> void:
	if owner_id == input_owner:
		return
	if field_mode and weapons != null:
		weapons.clear_field_requests()
	input_owner = owner_id
	intent.clear()


func forward_dir() -> Vector3:
	return -camera.global_basis.z


func eye_position() -> Vector3:
	return camera.global_position


## The interactable (door, secret wall) the player is looking at within reach, or null.
func interact_target() -> Node:
	var from := eye_position()
	var to := from + forward_dir() * balance.interact_range
	var query := PhysicsRayQueryParameters3D.create(from, to, 1, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return _proximity_target()
	var node := hit.collider as Node
	while node != null:
		if node.is_in_group(&"interactable"):
			return node
		node = node.get_parent()
	return _proximity_target()


## Interactables in group `proximity_interactable` (the V2 relay console) also answer when the
## player stands within their `interact_radius` and roughly faces them, so a large console does
## not need pixel-precise aim. Only targets that currently offer a prompt count.
func _proximity_target() -> Node:
	if not is_inside_tree():
		return null
	var best: Node3D = null
	var best_d := INF
	var fwd := forward_dir()
	fwd.y = 0.0
	for node in get_tree().get_nodes_in_group(&"proximity_interactable"):
		var target := node as Node3D
		if target == null or not target.has_method(&"interact_prompt"):
			continue
		var radius_value: Variant = target.get(&"interact_radius")
		var radius: float = float(radius_value) if radius_value != null else 3.0
		var to := target.global_position - global_position
		to.y = 0.0
		var d := to.length()
		if d > radius or d >= best_d:
			continue
		if d > 0.6 and fwd.length() > 0.01 and fwd.normalized().dot(to.normalized()) < 0.25:
			continue
		if String(target.call(&"interact_prompt")).is_empty():
			continue
		best = target
		best_d = d
	return best


func _physics_process(delta: float) -> void:
	if field_mode:
		intent.block = false
		if not can_aim() or locked or not alive:
			intent.aim = false
	if locked:
		_update_execution(delta)
	elif field_mode and intent.melee:
		# Revalidate before same-tick turn, movement and weapon selection.
		var offered := weapons.fire_execution_target()
		if offered != null:
			weapons._field_execute(offered)
	# Overclock runs on real time: hit-stop and slow motion must not stretch a 10 s power-up.
	_update_overclock(delta / maxf(Engine.time_scale, 0.001))
	_update_armor_stage(delta / maxf(Engine.time_scale, 0.001))
	_update_defence(delta)
	if intent.overclock:
		intent.overclock = false
		if alive and not locked:
			# Classic chapters: overclock. V2 (overclock off): Mk.V zeal. One never starts the other.
			if overclock_enabled:
				start_overclock()
			else:
				start_zeal()
	_apply_look()
	if intent.interact:
		intent.interact = false
		if alive and not locked:
			var target := interact_target()
			if target != null:
				target.call(&"interact", self)
	var wish := Vector3.ZERO
	if alive and not locked:
		var move: Vector2 = intent.move.limit_length(1.0)
		var basis_flat := Basis(Vector3.UP, rotation.y)
		wish = basis_flat * Vector3(move.x, 0.0, -move.y)
	var speed: float = balance.walk_speed
	if input_owner == &"touch":
		# Use the old full-forward speed as the reference in every direction.
		speed = balance.sprint_speed * 0.5
	elif intent.sprint and intent.move.y > 0.1 and not intent.aim:
		speed = balance.sprint_speed
	if intent.aim:
		speed *= balance.aim_move_multiplier
	if _block_active:
		speed *= _tuned(&"v2.defence.block_move_multiplier", 0.55)
	var target := wish * speed
	var on_floor := is_on_floor()
	var was_on_floor := on_floor
	# Coyote time: refresh only while genuinely grounded (not the tick after a jump).
	if on_floor and velocity.y <= 0.05:
		_coyote_left = balance.coyote_time
	else:
		_coyote_left = maxf(0.0, _coyote_left - delta)
	# Jump buffer: remember a press through the last moments of a fall.
	if intent.jump:
		jump_buffer_left = balance.jump_buffer_time
	else:
		jump_buffer_left = maxf(0.0, jump_buffer_left - delta)
	intent.jump = false
	var horizontal := Vector3(velocity.x, 0.0, velocity.z)
	if on_floor:
		horizontal = _ground_velocity(horizontal, target, delta)
	elif wish.length() < 0.05:
		# No air input keeps the jump's momentum instead of braking it to zero.
		horizontal = horizontal.move_toward(Vector3.ZERO, balance.air_drag * delta)
	else:
		horizontal = horizontal.move_toward(target, balance.air_accel * delta)
	var fall_speed := maxf(-velocity.y, 0.0)
	velocity.x = horizontal.x
	velocity.z = horizontal.z
	if _dodge_left > 0.0 or _push_left > 0.0:
		# Dodge / shove: a fixed horizontal slide that ignores steering; the view never turns.
		var slide := _dodge_dir * _dodge_speed if _dodge_left > 0.0 else _push_velocity
		velocity.x = slide.x
		velocity.z = slide.z
	elif _magnet_left > 0.0:
		_update_magnet(delta)
	var can_jump := jump_buffer_left > 0.0 and _coyote_left > 0.0 and alive and not locked
	if can_jump:
		velocity.y = sqrt(2.0 * balance.gravity * balance.jump_height)
		jump_buffer_left = 0.0
		_coyote_left = 0.0
	elif not on_floor:
		velocity.y -= balance.gravity * delta
	var before := global_position
	move_and_slide()
	if _magnet_stop:
		# The lunge ends on the spot instead of coasting on its speed (like the dodge).
		_magnet_stop = false
		velocity.x = 0.0
		velocity.z = 0.0
	_update_view_state()
	_update_steps(delta, before, was_on_floor, fall_speed)
	_decay_overheal(delta)


## D54-FEEL ground movement. Along the input the speed rises at a constant rate that reaches 63 %
## of the target speed after strafe_start_time; velocity off the input direction (release,
## reversal, the old direction after a turn) brakes at ground_brake, so a release stops in ~0.3 m
## and a wall or pillar contact keeps its tangential part (move_and_slide does the sliding).
func _ground_velocity(horizontal: Vector3, target: Vector3, delta: float) -> Vector3:
	var target_speed := target.length()
	if strafe_start_time <= 0.0:
		var rate := balance.ground_accel if target_speed >= horizontal.length() else balance.ground_decel
		return horizontal.move_toward(target, rate * delta)
	var brake := _tuned(&"v2.d54.ground_brake", ground_brake)
	if target_speed < 0.01:
		return horizontal.move_toward(Vector3.ZERO, brake * delta)
	var accel := 0.63 * target_speed / maxf(_tuned(&"v2.d54.strafe_start_time", strafe_start_time), 0.01)
	if is_on_wall():
		# Against a wall or pillar foot the velocity is the slide tangent: steer the whole vector
		# toward the input and let move_and_slide keep the tangential part (no sideways braking).
		return horizontal.move_toward(target, accel * delta)
	var dir := target / target_speed
	var along := horizontal.dot(dir)
	var side := horizontal - dir * along
	if along < target_speed:
		along = minf(along + (maxf(accel, brake) if along < 0.0 else accel) * delta, target_speed)
	else:
		along = maxf(along - brake * delta, target_speed)
	side = side.move_toward(Vector3.ZERO, brake * delta)
	return dir * along + side


## A rifle can shoulder its iron sights without owning Far Beacon's optic.
func can_aim() -> bool:
	var held: WeaponData = weapons.current
	return held != null and held.kind == WeaponData.Kind.FIREARM and (
			not field_mode or held.id != &"rail" or held.sniper_scope)


## The shared intent is the only latch. Ownership transfers, pauses and
## executions already clear it, so an old press can never resume by itself.
func field_aim_edge(pressed: bool) -> void:
	if not alive or locked or not can_aim():
		intent.aim = false
	elif not aim_toggle:
		intent.aim = pressed
	elif pressed:
		intent.aim = not intent.aim


func can_use_scope() -> bool:
	var held: WeaponData = weapons.current
	return held != null and held.kind == WeaponData.Kind.FIREARM and (not field_mode or held.sniper_scope)


## Aim/sprint FOV targets and semantics; presentation only, gameplay already read the intent.
func _update_view_state() -> void:
	var data := weapons.current
	var aim_active := intent.aim and alive and not locked and can_aim()
	var aim_fov: float = data.aim_fov_degrees if data != null else 70.0
	var aim_time: float = data.aim_time if data != null else 0.18
	camera.call(&"set_aim", aim_active, aim_fov, aim_time)
	var planar := Vector2(velocity.x, velocity.z).length()
	var sprinting := intent.sprint and intent.move.y > 0.1 and not intent.aim \
		and alive and not locked and planar > balance.walk_speed * 1.02
	camera.call(&"set_sprint", sprinting)


## Footsteps every ~2.2 m of ground travel (sprinting widens the stride with speed) and a landing
## impact when a fall of at least 3 m/s ends. Silent while standing, airborne or execution-locked.
func _update_steps(_delta: float, before: Vector3, was_on_floor: bool, fall_speed: float) -> void:
	var on_floor := is_on_floor()
	if on_floor and not was_on_floor and fall_speed >= 3.0 and alive and not locked:
		var impact := clampf(fall_speed / 10.0, 0.2, 1.5)
		CombatEvents.player_landed.emit(impact)
		camera.call(&"add_landing", impact)
		view_model.call(&"play_landing", impact)
		_step_distance = 0.0
	if not on_floor or not alive or locked:
		_step_distance = 0.0
		return
	var moved := Vector2(global_position.x - before.x, global_position.z - before.z).length()
	if moved <= 0.0001:
		return
	_step_distance += moved
	var speed := Vector2(velocity.x, velocity.z).length()
	var stride := 2.2 * clampf(speed / maxf(balance.walk_speed, 0.1), 1.0, balance.sprint_speed / maxf(balance.walk_speed, 0.1))
	if _step_distance >= stride:
		_step_distance = fmod(_step_distance, stride)
		var surface: StringName = &"metal" if GameState.chapter == 2 or GameState.chapter == 4 else &"floor"
		CombatEvents.player_footstep.emit(surface)


## Camera recoil from a shot, in degrees (x horizontal, y vertical), scaled by the weapon's camera
## kick and by the feedback strength setting (0 disables presentation kicks, not the gun model).
func apply_weapon_camera_kick(kick: Vector2, data: WeaponData) -> void:
	if data == null:
		return
	if field_mode:
		var heavy: bool = data.id in [&"rail", &"heavy_minigun", &"plasma", &"rocket"]
		var push := Vector2(clampf(kick.x * 0.06, -0.15, 0.15), 1.0)
		camera.field_shot(push, heavy)
		return
	var strength := _camera_strength()
	if strength <= 0.0:
		return
	var vertical_scale := data.cam_kick_pitch_degrees / maxf(data.recoil_vertical, 0.01)
	var horizontal_scale := data.cam_kick_yaw_degrees / maxf(data.recoil_horizontal, 0.01)
	var degrees := Vector2(kick.x * horizontal_scale, -kick.y * vertical_scale) * strength
	var stiffness := data.cam_spring_stiffness
	var damping := data.cam_spring_damping
	if data.automatic:
		degrees *= auto_camera_kick_scale
		stiffness = maxf(stiffness, auto_camera_stiffness)
		damping = 2.0 * sqrt(stiffness)
	camera.add_spring_kick(degrees, stiffness, damping)


## Melee swings push the view along the swing; the laser axe sweeps wider than the hatchet.
func apply_melee_camera_kick(data: WeaponData) -> void:
	if field_mode:
		# Hand and cloth lead. The view moves only on a confirmed contact.
		return
	var strength := _camera_strength()
	if strength <= 0.0 or data == null:
		return
	camera.add_spring_kick(Vector2(data.cam_kick_yaw_degrees, -data.cam_kick_pitch_degrees) * strength, data.cam_spring_stiffness, data.cam_spring_damping)


## Kick: a short shove forward (view dips and rolls a little).
func apply_kick_camera_kick(data: WeaponData) -> void:
	var strength := _camera_strength()
	if strength <= 0.0 or data == null:
		return
	camera.add_spring_kick(Vector2(0.4, -0.8) * strength, data.cam_spring_stiffness, data.cam_spring_damping)


## The pause-menu slider writes FeedbackDirector.camera_strength; camera kicks follow it without
## adding a second setting. 1 when the director is absent (headless fixtures).
func _camera_strength() -> float:
	var root := get_parent()
	var feedback := root.get_node_or_null("FeedbackDirector") if root != null else null
	if feedback == null:
		return 1.0
	var value: Variant = feedback.get(&"camera_strength")
	return float(value) if value != null else 1.0


func _apply_look() -> void:
	var look: Vector2 = intent.look
	intent.look = Vector2.ZERO
	apply_look_delta(look)


## Apply one already-scaled look delta. Desktop events use this immediately; touch and test
## replay keep using intent.look and reach the same function on the physics tick.
func apply_look_delta(look: Vector2) -> void:
	if not alive or locked:
		return
	# Aiming lowers mouse sensitivity smoothly with the same blend as the FOV.
	if weapons.current != null and weapons.current.kind == WeaponData.Kind.FIREARM:
		var aim_mix: float = float(camera.call(&"aim_amount"))
		look *= lerpf(1.0, weapons.current.aim_look_multiplier, aim_mix)
	view_model.call(&"add_sway", look)
	rotation.y -= look.x
	pitch = clampf(pitch - look.y, -deg_to_rad(max_pitch_degrees), deg_to_rad(max_pitch_degrees))
	head.rotation.x = pitch


## D40-MAGNET: turn `yaw` radians and slide by the horizontal vector `lunge` over `seconds` (the
## first part of a chainsword swing). The turn is added on top of the player's own look input,
## frame by frame, so the mouse keeps full control during and right after it; the lunge goes
## through move_and_slide (walls stop it) and ends on the spot. A dodge or shove cancels the rest.
func start_melee_magnet(yaw: float, lunge: Vector3, seconds: float) -> void:
	if not alive or locked:
		return
	_magnet_total = maxf(seconds, 0.02)
	_magnet_left = _magnet_total
	_magnet_turn_left = yaw
	_magnet_velocity = Vector3(lunge.x, 0.0, lunge.z) / _magnet_total


## True while a magnet turn / lunge is running (checks).
func melee_magnet_active() -> bool:
	return _magnet_left > 0.0


func cancel_melee_magnet() -> void:
	_magnet_left = 0.0
	_magnet_turn_left = 0.0
	_magnet_velocity = Vector3.ZERO


func _update_magnet(delta: float) -> void:
	var step := minf(delta, _magnet_left)
	var k := step / maxf(_magnet_left, 0.0001)
	var turn := _magnet_turn_left * k
	rotation.y += turn
	_magnet_turn_left -= turn
	_magnet_left -= step
	velocity.x = _magnet_velocity.x
	velocity.z = _magnet_velocity.z
	if _magnet_left <= 0.0:
		_magnet_left = 0.0
		_magnet_turn_left = 0.0
		_magnet_velocity = Vector3.ZERO
		_magnet_stop = true


func _decay_overheal(delta: float) -> void:
	if health > balance.max_health:
		health = maxf(balance.max_health, health - balance.overheal_decay * delta)
		health_changed.emit(health, balance.max_health)


## Apply damage from an enemy attack. `from_position` is where the attack came from.
func take_damage(amount: float, from_position: Vector3, source_id: StringName) -> void:
	if not alive or invulnerable or amount <= 0.0:
		return
	if zeal_active:
		amount *= _tuned(&"v2.armor.zeal_damage_taken", 0.5)
	var to_health := amount
	var before_armor: float = armor
	var before_health: float = health
	if armor > 0.0:
		var absorbed := minf(armor, amount)
		armor -= absorbed
		to_health = amount - absorbed
		armor_changed.emit(armor, max_armor)
	health = maxf(0.0, health - to_health)
	armor_loss = before_armor - armor
	health_loss = before_health - health
	shell_broken = before_armor > 0.0 and armor <= 0.0
	var to_source := from_position - global_position
	to_source.y = 0.0
	CombatEvents.player_damaged.emit(amount, to_source.normalized(), source_id)
	health_changed.emit(health, balance.max_health)
	if health <= 0.0:
		alive = false
		intent.clear()
		# The death screen must not inherit a tilted view or a leftover spring.
		camera.call(&"reset_view")
		view_model.call(&"reset_pose")
		CombatEvents.player_died.emit(source_id)
		died.emit(source_id)


## Heal up to max_health, or up to overheal_max when allow_overheal is set (health packs).
func heal(amount: float, source: StringName, allow_overheal: bool = false) -> float:
	if not alive or amount <= 0.0:
		return 0.0
	var cap: float = balance.overheal_max if allow_overheal else balance.max_health
	if health >= cap:
		return 0.0
	var before := health
	health = minf(cap, health + amount)
	var gained := health - before
	CombatEvents.player_healed.emit(gained, source)
	health_changed.emit(health, balance.max_health)
	return gained


## V2: configure the armour layer (max 0 turns it off) and fill it.
func set_armor_capacity(maximum: float) -> void:
	max_armor = maxf(0.0, maximum)
	armor = max_armor
	armor_changed.emit(armor, max_armor)


## V2: add armour up to max_armor. Returns the amount actually gained.
func add_armor(amount: float) -> float:
	if not alive or amount <= 0.0 or max_armor <= 0.0:
		return 0.0
	var before := armor
	armor = minf(max_armor, armor + amount)
	if armor != before:
		armor_changed.emit(armor, max_armor)
	return armor - before


## Put the player back at a spawn point with full health (level restart).
func respawn(at: Transform3D) -> void:
	var was_overclock := overclock_on
	global_transform = Transform3D(Basis(Vector3.UP, at.basis.get_euler().y), at.origin)
	velocity = Vector3.ZERO
	pitch = 0.0
	head.rotation.x = 0.0
	health = balance.max_health
	armor = max_armor
	alive = true
	locked = false
	invulnerable = false
	execution_target = null
	_reset_defence()
	_reset_zeal()
	overclock = 0.0
	overclock_on = false
	overclock_remaining = 0.0
	overclock_cap = 0.0
	jump_buffer_left = 0.0
	_coyote_left = 0.0
	_step_distance = 0.0
	_was_on_floor = true
	_fall_speed = 0.0
	intent.clear()
	weapons.reset_loadout()
	occult.reset_run()
	view_model.call(&"reset_pose")
	camera.call(&"reset_view")
	health_changed.emit(health, balance.max_health)
	armor_changed.emit(armor, max_armor)
	overclock_value_changed.emit(overclock, balance.overclock_max)
	if was_overclock:
		CombatEvents.overclock_changed.emit(overclock)
		CombatEvents.overclock_ended.emit()


# ---------- Combat hooks (called by CombatRules / WeaponSystem) ----------

func damage_multiplier() -> float:
	var mult := 2.0 if overclock_on else 1.0
	if zeal_active:
		mult *= _tuned(&"v2.armor.zeal_damage", 1.5)
	# Mk.IV: a swing that starts inside the perfect-dodge window keeps the bonus for all its hits.
	if weapons != null and weapons.swinging and (_melee_bonus_armed or melee_bonus_left > 0.0):
		_melee_bonus_armed = true
		melee_bonus_left = 0.0
		mult *= maxf(1.0, perfect_dodge_melee_mult)
	return mult


# ---------- D-40b power-armour stages and Mk.V zeal ----------

## Apply power-armour stage `tier` (clamped to the table) from `table` (null = Mk.I without
## overrides): armour capacity is filled to the stage maximum, the defence values follow the
## stage, and zeal is cleared when the stage has none.
func apply_armor_tier(tier: int, table: V2ArmorTiers) -> void:
	armor_tiers = table
	armor_tier = table.clamp_tier(tier) if table != null else 1
	set_armor_capacity(_stage_value(&"max_armor", &"", base_max_armor))
	_melee_bonus_armed = false
	melee_bonus_left = 0.0
	_reset_zeal()


## Stage override of `field`, else the tuning value `key` (empty key: `fallback`).
func _stage_value(field: StringName, key: StringName, fallback: float) -> float:
	if armor_tiers != null:
		var v := armor_tiers.value(self, armor_tier, field)
		if v >= 0.0:
			return v
	return fallback if key == &"" else _tuned(key, fallback)


## Add zeal (Mk.V only, not while it runs). Returns the amount actually gained.
func add_zeal(amount: float) -> float:
	if not zeal_enabled or zeal_active or amount <= 0.0:
		return 0.0
	var before := zeal
	zeal = minf(100.0, zeal + amount)
	if zeal != before:
		zeal_changed.emit(zeal)
	return zeal - before


## X in V2 with a full gauge: 8 s of zeal (damage x1.5, damage taken x0.5, armour +5/s).
func start_zeal() -> bool:
	if not zeal_enabled or zeal_active or not alive or zeal < 100.0:
		return false
	zeal_active = true
	zeal_left = _tuned(&"v2.armor.zeal_duration", 8.0)
	zeal_active_changed.emit(true)
	return true


func zeal_full() -> bool:
	return zeal >= 100.0


## Gauge fill 0–1 for the HUD: the stored zeal, or the time left while zeal runs.
func zeal_ratio() -> float:
	if zeal_active:
		return clampf(zeal_left / maxf(0.01, _tuned(&"v2.armor.zeal_duration", 8.0)), 0.0, 1.0)
	return clampf(zeal / 100.0, 0.0, 1.0)


## Real-time stage timers: the zeal run (armour regeneration, end) and the Mk.IV melee window.
func _update_armor_stage(real_delta: float) -> void:
	melee_bonus_left = maxf(0.0, melee_bonus_left - real_delta)
	if _melee_bonus_armed and (weapons == null or not weapons.swinging):
		_melee_bonus_armed = false
	if not zeal_active:
		return
	add_armor(_tuned(&"v2.armor.zeal_armor_per_second", 5.0) * real_delta)
	zeal_left -= real_delta
	if zeal_left <= 0.0:
		_reset_zeal()


func _reset_zeal() -> void:
	var was_active := zeal_active
	var had_zeal := zeal > 0.0
	zeal_active = false
	zeal_left = 0.0
	zeal = 0.0
	if had_zeal:
		zeal_changed.emit(zeal)
	if was_active:
		zeal_active_changed.emit(false)


func overclock_active() -> bool:
	return overclock_on


## Seconds left in the current overclock (0 when not active). HUD reads this name (IMP-05).
func overclock_time_left() -> float:
	return overclock_remaining if overclock_on else 0.0


## Current cap of this overclock: 10 s + 1 s per kill, up to 16 s. HUD reads this name (IMP-05).
func overclock_time_cap() -> float:
	return overclock_cap if overclock_on else 0.0


## Open overclock: only with a full gauge. Infinite ammo, no reloads, +30 % rate, double damage,
## laser axe in slot 1; nearby enemies are shoved out of the way. Returns false when not ready.
func start_overclock() -> bool:
	if not overclock_enabled or overclock_on or not alive or balance == null or overclock < balance.overclock_max:
		return false
	overclock_on = true
	overclock_remaining = balance.overclock_duration
	overclock_cap = balance.overclock_duration
	weapons.on_overclock_started()
	var here := global_position
	for node in get_tree().get_nodes_in_group(&"enemy"):
		var enemy := node as Node3D
		if not is_instance_valid(enemy) or not bool(enemy.call(&"is_alive")):
			continue
		var to := enemy.global_position - here
		to.y = 0.0
		if to.length() > 4.0 or to.length() < 0.01:
			continue
		if enemy.has_method(&"apply_knockback"):
			enemy.call(&"apply_knockback", to.normalized() * 6.0 + Vector3.UP * 1.2)
	CombatEvents.overclock_started.emit()
	CombatEvents.overclock_changed.emit(overclock)
	overclock_value_changed.emit(overclock, balance.overclock_max)
	return true


func _update_overclock(delta: float) -> void:
	if not overclock_on:
		return
	overclock_remaining -= delta
	if overclock_remaining > 0.0:
		return
	overclock_remaining = 0.0
	overclock_on = false
	overclock = 0.0
	overclock_cap = 0.0
	weapons.on_overclock_ended()
	CombatEvents.overclock_changed.emit(overclock)
	CombatEvents.overclock_ended.emit()
	overclock_value_changed.emit(overclock, balance.overclock_max)


## Extend the running overclock by one kill (+1 s), capped at overclock_max_duration.
func _extend_overclock() -> void:
	if not overclock_on:
		return
	overclock_cap = minf(balance.overclock_max_duration, overclock_cap + balance.overclock_kill_extension)
	overclock_remaining = minf(overclock_cap, overclock_remaining + balance.overclock_kill_extension)


## Called after every hit this player dealt: overclock gain and close-kill healing.
func on_hit_dealt(info: HitInfo, execution: bool) -> void:
	if execution:
		# Execution supply: the held caliber (MP-133: 2) tops up its pool (design.md 规则与状态).
		weapons.add_execution_ammo()
	if overclock_on and info.killed:
		_extend_overclock()
	if info.killed and zeal_enabled:
		if execution:
			add_zeal(_tuned(&"v2.armor.zeal_per_execution", 40.0))
		elif info.is_melee and info.weapon_id != &"parry":
			add_zeal(_tuned(&"v2.armor.zeal_per_melee_kill", 5.0))
	var gain: float = 0.0 if overclock_on else info.damage * balance.overclock_per_damage
	if info.killed:
		if execution:
			gain += balance.overclock_per_execution
		elif info.is_melee:
			gain += balance.overclock_per_melee_kill
		else:
			gain += balance.overclock_per_kill
		var heal_amount: float = 0.0
		if execution:
			heal_amount = balance.execution_heal
		elif info.distance <= balance.close_kill_distance:
			heal_amount = float(info.target.get(&"close_kill_heal")) if info.target.get(&"close_kill_heal") != null else 10.0
		if heal_amount > 0.0:
			var gained := heal(heal_amount, &"execution" if execution else &"close_kill")
			if gained > 0.0 and not GameState.has_seen_hint(&"close_kill"):
				GameState.mark_hint(&"close_kill")
				GameState.notify(&"hint.close_kill", "Close kills restore health", {})
	add_overclock(gain)


func add_overclock(amount: float) -> void:
	if not overclock_enabled or overclock_on or amount <= 0.0:
		return
	var before := overclock
	overclock = minf(balance.overclock_max, overclock + amount)
	if overclock != before:
		CombatEvents.overclock_changed.emit(overclock)
		overclock_value_changed.emit(overclock, balance.overclock_max)


# ---------- V2 defence: block, parry, dodge (docs/design_v2.md §16) ----------

## True while Q is held in a V2 mission (blocking also covers the parry window).
func is_blocking() -> bool:
	return _block_active


## True during the first parry_window seconds of a block press that was off cooldown.
func in_parry_window() -> bool:
	return _block_active and _parry_window_left > 0.0


func is_dodging() -> bool:
	return _dodge_left > 0.0


## Dodge i-frames: the first dodge_iframes seconds of a dodge.
func dodge_invulnerable() -> bool:
	return _dodge_left > 0.0 and _dodge_time < _dodge_iframes


## 0..1 of the dodge cooldown left (1 right after a dodge ends, 0 when ready). HUD and touch read it.
func dodge_cooldown_fraction() -> float:
	if _dodge_left > 0.0:
		return 1.0
	return clampf(_dodge_cooldown_left / maxf(_dodge_cooldown_total, 0.01), 0.0, 1.0)


## Seconds left before a new Q press may open a parry window (mashing protection).
func parry_cooldown_left() -> float:
	return _parry_cooldown_left


## Weapons ask this before firing or swinging: blocking holds fire (F still swings or executes),
## dodging holds both.
func defence_holds_attack(swing: bool = false) -> bool:
	if _dodge_left > 0.0:
		return true
	return _block_active and not swing


## Every enemy attack on a V2 player lands here (Enemy._try_hit). `kind` is normal, parry
## (blue telegraph) or unblockable (red telegraph). Damage is applied inside. Returns hit, blocked,
## parried, dodged, perfect_dodge or immune. With defence off this is take_damage.
func resolve_enemy_attack(attacker: Node3D, damage: float, kind: StringName, source_id: StringName) -> StringName:
	var from: Vector3 = attacker.global_position if attacker != null and is_instance_valid(attacker) else global_position
	if not defence_enabled:
		if not alive or invulnerable:
			return &"immune"
		take_damage(damage, from, source_id)
		return &"hit"
	if not alive:
		return &"immune"
	var result: StringName = &"hit"
	if invulnerable:
		result = &"immune"
	elif dodge_invulnerable():
		result = &"perfect_dodge" if _dodge_time <= _tuned(&"v2.defence.perfect_dodge_window", 0.15) else &"dodged"
	elif _block_active and kind != &"unblockable":
		result = &"parried" if _parry_window_left > 0.0 and _parry_rewarded(attacker, kind) else &"blocked"
	match result:
		&"hit":
			take_damage(damage, from, source_id)
			if kind == &"unblockable" and _block_active:
				# A red attack breaks the guard: full damage and a shove away from the attacker.
				shove_from(from, _tuned(&"v2.defence.guard_break_push", 2.0))
				_spawn_spark(attacker, &"guard_break")
		&"blocked":
			take_damage(damage * block_damage_multiplier, from, source_id)
			_spawn_spark(attacker, &"blocked")
			_defence_camera_push(0.5)
			view_model.call(&"play_block_impact", false)
		&"parried":
			add_armor(parry_armor)
			add_zeal(_tuned(&"v2.armor.zeal_per_parry", 20.0))
			_spawn_spark(attacker, &"parried")
			_defence_camera_push(1.2)
			view_model.call(&"play_block_impact", true)
			_parry_shockwave(attacker)
		&"perfect_dodge":
			_start_slowmo(_tuned(&"v2.defence.perfect_dodge_time_scale", 0.4), _tuned(&"v2.defence.perfect_dodge_slowmo", 0.25))
			if perfect_dodge_melee_mult > 1.0:
				melee_bonus_left = _tuned(&"v2.armor.perfect_dodge_melee_window", 1.5)
	if attacker != null and is_instance_valid(attacker) and result != &"hit" and result != &"immune":
		CombatEvents.enemy_cue.emit(attacker, result)
		var hook: StringName = &""
		match result:
			&"parried":
				hook = &"on_parried"
			&"blocked":
				hook = &"on_blocked"
			&"perfect_dodge":
				hook = &"on_perfect_dodged"
		if hook != &"" and attacker.has_method(hook):
			attacker.call(hook, self)
	defence_event.emit(result, attacker)
	return result


## A parry inside the window earns the parry reward (armour, spark, shockwave, zeal) for a blue
## attack or a regular enemy's attack. An elite's plain hits (D40-ELITE: the first two hits of the
## triple combo, no blue light) count as a block; an attacker can also ask for that through
## parry_counts_as_block() -> bool.
func _parry_rewarded(attacker: Node3D, kind: StringName) -> bool:
	if kind == &"parry":
		return true
	if attacker == null or not is_instance_valid(attacker):
		return true
	if attacker.has_method(&"parry_counts_as_block") and bool(attacker.call(&"parry_counts_as_block")):
		return false
	return not attacker.is_in_group(&"elite")


func _update_defence(delta: float) -> void:
	var real_delta := delta / maxf(Engine.time_scale, 0.001)
	if _slowmo_left > 0.0:
		_slowmo_left -= real_delta
		if _slowmo_left <= 0.0:
			_end_slowmo()
	_parry_window_left = maxf(0.0, _parry_window_left - delta)
	if _push_left > 0.0:
		_push_left = maxf(0.0, _push_left - delta)
	if _dodge_left > 0.0:
		_dodge_time += delta
		_dodge_left -= delta
		if _dodge_left <= 0.0:
			_dodge_left = 0.0
			_dodge_cooldown_left = _dodge_cooldown_total
			# End on the spot (about 4 m travelled) instead of coasting on the dodge speed.
			velocity.x = 0.0
			velocity.z = 0.0
	else:
		_dodge_cooldown_left = maxf(0.0, _dodge_cooldown_left - delta)
	if not _block_active:
		_parry_cooldown_left = maxf(0.0, _parry_cooldown_left - delta)
	var can_act := defence_enabled and alive and not locked
	var wants_dodge := intent.dodge
	intent.dodge = false
	if can_act and wants_dodge and _dodge_left <= 0.0 and _dodge_cooldown_left <= 0.0:
		_start_dodge()
	var wants_block := can_act and intent.block and _dodge_left <= 0.0
	if wants_block and not _block_active:
		_block_active = true
		_block_time = 0.0
		if _parry_cooldown_left <= 0.0:
			_parry_window_left = _tuned(&"v2.defence.parry_window", 0.33)
		else:
			_parry_window_left = 0.0
		view_model.call(&"set_guard", true)
	elif not wants_block and _block_active:
		_end_block()
	if _block_active:
		_block_time += delta


func _end_block() -> void:
	_block_active = false
	_parry_window_left = 0.0
	# Any release restarts the cooldown, so mashing Q cannot reopen the window (§16.3).
	_parry_cooldown_left = _tuned(&"v2.defence.parry_cooldown", 0.25)
	view_model.call(&"set_guard", false)


func _start_dodge() -> void:
	cancel_melee_magnet()
	if _block_active:
		_end_block()
	_dodge_total = _tuned(&"v2.defence.dodge_time", 0.32)
	_dodge_iframes = _tuned(&"v2.defence.dodge_iframes", 0.22)
	_dodge_cooldown_total = dodge_cooldown
	_dodge_speed = dodge_distance / maxf(_dodge_total, 0.05)
	var move: Vector2 = intent.move.limit_length(1.0)
	var basis_flat := Basis(Vector3.UP, rotation.y)
	# Along the current move input; straight back without input.
	var local := Vector3(move.x, 0.0, -move.y) if move.length() > 0.2 else Vector3(0.0, 0.0, 1.0)
	_dodge_dir = (basis_flat * local).normalized()
	_dodge_left = _dodge_total
	_dodge_time = 0.0
	dodge_start_position = global_position
	if field_mode:
		camera.start_field_dodge(_dodge_total, local)
	view_model.call(&"play_dodge", _dodge_total, move.x)


## Parry shockwave: other enemies within parry_shove_radius slide away and stagger 0.5 s.
func _parry_shockwave(attacker: Node3D) -> void:
	var radius := _tuned(&"v2.defence.parry_shove_radius", 3.0)
	var seconds := _tuned(&"v2.defence.parry_shove_stagger", 0.5)
	_shove_enemies(radius, 1.5, seconds, attacker)


## Push every live enemy within `radius` (except `skip`) `distance` metres away over `seconds`.
func _shove_enemies(radius: float, distance: float, seconds: float, skip: Node3D = null) -> int:
	var count := 0
	if not is_inside_tree():
		return count
	for node in get_tree().get_nodes_in_group(&"enemy"):
		var enemy := node as Node3D
		if enemy == null or enemy == skip or not is_instance_valid(enemy) or not bool(enemy.call(&"is_alive")):
			continue
		var to := enemy.global_position - global_position
		to.y = 0.0
		if to.length() > radius:
			continue
		var dir := to.normalized() if to.length() > 0.01 else -forward_dir()
		if enemy.has_method(&"shove"):
			enemy.call(&"shove", dir * (distance / maxf(seconds, 0.05)), seconds)
		elif enemy.has_method(&"apply_knockback"):
			enemy.call(&"apply_knockback", dir * (distance / 0.35))
		count += 1
	return count


## Push the marine `distance` metres away from `origin` over 0.2 s (guard break, elite knock-back).
func shove_from(origin: Vector3, distance: float) -> void:
	cancel_melee_magnet()
	var away := global_position - origin
	away.y = 0.0
	if away.length() < 0.01:
		away = -forward_dir()
	_push_left = 0.2
	_push_velocity = away.normalized() * (distance / 0.2)


## Old private name kept for callers written before shove_from was public.
func _shove_from(from: Vector3, distance: float) -> void:
	shove_from(from, distance)


## Perfect-dodge slow motion on real time. Ends by restoring 1.0 only while the scale is still
## ours, so FeedbackDirector hit-stops keep their own restore (§16.3).
func _start_slowmo(scale: float, seconds: float) -> void:
	if seconds <= 0.0:
		return
	_slowmo_scale = scale
	_slowmo_left = seconds
	defence_slowmo_active = true
	if Engine.time_scale > scale:
		Engine.time_scale = scale


func _end_slowmo() -> void:
	_slowmo_left = 0.0
	if defence_slowmo_active and is_equal_approx(Engine.time_scale, _slowmo_scale):
		Engine.time_scale = 1.0
	defence_slowmo_active = false


func _defence_camera_push(degrees: float) -> void:
	var strength := _camera_strength()
	if strength > 0.0:
		camera.add_spring_kick(Vector2(0.0, degrees) * strength, 160.0, 16.0)


func _spawn_spark(attacker: Node3D, kind: StringName) -> void:
	if not is_inside_tree() or not ResourceLoader.exists(SPARK_SCENE_PATH):
		return
	var spark := (load(SPARK_SCENE_PATH) as PackedScene).instantiate() as Node3D
	get_parent().add_child(spark)
	var at := eye_position() + forward_dir() * 0.9 + Vector3(0, -0.25, 0)
	if attacker != null and is_instance_valid(attacker):
		var to := attacker.global_position - global_position
		to.y = 0.0
		if to.length() > 0.01:
			at = eye_position() + to.normalized() * 0.9 + Vector3(0, -0.25, 0)
	spark.global_position = at
	if spark.has_method(&"burst"):
		spark.call(&"burst", kind)


func _reset_defence() -> void:
	cancel_melee_magnet()
	if defence_slowmo_active:
		_end_slowmo()
	_block_active = false
	_parry_window_left = 0.0
	_parry_cooldown_left = 0.0
	_dodge_left = 0.0
	_dodge_cooldown_left = 0.0
	_push_left = 0.0
	_glory_contact_done = false
	execution_kind = &"none"
	if _execution_stage != null and is_instance_valid(_execution_stage):
		_execution_stage.queue_free()
	_execution_stage = null
	view_model.call(&"set_guard", false)


## V2 tuning value (res://tuning/gameplay.json) with the design default when undeclared.
func _tuned(key: StringName, fallback: float) -> float:
	return V2Tuning.number(self, key, fallback)


# ---------- Execution ----------

## Leave a Grey Line chapter without resolving an abandoned contact. A pause
## that can resume must keep the stage and the actor's exact pose intact.
func discard_field_execution() -> void:
	if not field_mode or not locked or execution_kind == &"none":
		return
	if execution_kind == &"glory":
		head.position = Vector3(0.0, eye_height, 0.0)
		head.rotation.x = _execution_pitch
		pitch = _execution_pitch
		_execution_head_offset = 0.0
	var stage: Node = _execution_stage
	_execution_stage = null
	execution_kind = &"none"
	execution_target = null
	_execution_left = 0.0
	locked = false
	invulnerable = false
	if is_instance_valid(stage):
		if stage.get_parent() != null:
			stage.get_parent().remove_child(stage)
		stage.queue_free()
	execution_changed.emit(false)


## Nearest executable enemy within range and the view cone, or null.
func find_execution_target() -> Node3D:
	var best: Node3D = null
	var best_squared: float = INF
	var reach_squared: float = balance.execution_range * balance.execution_range
	var forward := forward_dir()
	var flat_forward := Vector3(forward.x, 0.0, forward.z).normalized()
	for node in get_tree().get_nodes_in_group(&"enemy"):
		var enemy := node as Node3D
		if enemy == null or (field_mode and enemy.is_queued_for_deletion()) or not enemy.call(&"is_executable"):
			continue
		var to := enemy.global_position - global_position
		# The two foundry walks overlap in plan. Keep the facing cone
		# horizontal, but include the drop when choosing a touch action.
		if field_mode and absf(to.y) > 1.25:
			continue
		var vertical_squared: float = to.y * to.y if field_mode else 0.0
		to.y = 0.0
		var planar_squared: float = to.length_squared()
		var dist_squared: float = planar_squared + vertical_squared
		if dist_squared > reach_squared or dist_squared >= best_squared:
			continue
		if planar_squared > 0.0025 and rad_to_deg(flat_forward.angle_to(to.normalized())) > balance.execution_cone_degrees:
			continue
		if field_mode and not weapons._line_clear(eye_position(), enemy.call(&"aim_point"), enemy):
			continue
		best_squared = dist_squared
		best = enemy
	return best


func start_execution(target: Node3D) -> void:
	if locked or target == null:
		return
	var kind: StringName = &"none"
	if target.has_method(&"finisher_kind"):
		kind = StringName(target.call(&"finisher_kind"))
	if kind == &"cinematic":
		var stage_scene := _finisher_stage_scene()
		if stage_scene != null:
			_start_cinematic(target, stage_scene)
			return
		kind = &"glory"
	if kind == &"glory":
		_start_glory(target)
		return
	locked = true
	invulnerable = true
	execution_target = target
	execution_kind = &"none"
	_execution_total = balance.execution_duration
	_execution_left = balance.execution_duration
	velocity = Vector3.ZERO
	intent.clear()
	target.call(&"begin_execution", self)
	CombatEvents.execution_started.emit(target)
	execution_changed.emit(true)
	view_model.call(&"play_swing", &"swing_axe", balance.execution_duration)


func _finisher_stage_scene() -> PackedScene:
	if finisher_stage_scene != null:
		return finisher_stage_scene
	if field_mode:
		return load(FIELD_STAGE_PATH) as PackedScene
	if ResourceLoader.exists(FINISHER_STAGE_PATH):
		return load(FINISHER_STAGE_PATH) as PackedScene
	return null


func _begin_finisher(target: Node3D, kind: StringName, seconds: float) -> void:
	if _block_active:
		_end_block()
	_dodge_left = 0.0
	locked = true
	invulnerable = true
	execution_target = target
	execution_kind = kind
	_execution_total = seconds
	_execution_left = seconds
	_glory_contact_done = false
	velocity = Vector3.ZERO
	intent.clear()
	target.call(&"begin_execution", self)
	CombatEvents.execution_started.emit(target)
	execution_changed.emit(true)


## First-person glory kill (§17.1): 0.8 s, locked and invulnerable, the camera lunges at the
## target and locks on, a downward chainsword chop, then control returns.
func _start_glory(target: Node3D) -> void:
	_begin_finisher(target, &"glory", _tuned(&"v2.finisher.glory_time", 0.8))
	_execution_pitch = pitch
	_execution_head_offset = 0.0
	view_model.call(&"play_glory", _execution_total)


## Third-person cinematic (§17.2): the FinisherStage owns camera and actors; we settle on finished.
func _start_cinematic(target: Node3D, stage_scene: PackedScene) -> void:
	_begin_finisher(target, &"cinematic", 999.0)
	var stage := stage_scene.instantiate()
	_execution_stage = stage
	var host: Node = get_parent()
	var level: Variant = host.get(&"level") if host != null else null
	if level is Node and is_instance_valid(level as Node):
		host = level as Node
	host.add_child(stage)
	stage.connect(&"finished", _on_finisher_stage_finished, CONNECT_ONE_SHOT)
	stage.call(&"play", self, target)


func _on_finisher_stage_finished() -> void:
	if execution_kind != &"cinematic":
		return
	_execution_left = 0.0
	var stage := _execution_stage
	_execution_stage = null
	_finish_execution()
	if stage != null and is_instance_valid(stage):
		stage.queue_free()


func _update_execution(delta: float) -> void:
	if execution_kind == &"cinematic":
		# The stage drives the camera and calls finished; a freed target ends it safely.
		if _execution_stage == null or not is_instance_valid(_execution_stage):
			_finish_execution()
		return
	if execution_target != null and is_instance_valid(execution_target):
		# Keep the camera locked on the victim during the execution.
		var to := execution_target.global_position - global_position
		rotation.y = lerp_angle(rotation.y, atan2(-to.x, -to.z), clampf(delta * 12.0, 0.0, 1.0))
		if execution_kind == &"glory":
			_update_glory_camera(delta)
	_execution_left -= delta
	# Contact follows the hand arc. Keep the original protection, camera
	# recovery and mission locks until the end of the full performance.
	if field_mode and execution_kind == &"glory" and not _glory_contact_done:
		if _execution_left <= _execution_total * (1.0 - FIELD_GLORY_CONTACT):
			_glory_contact_done = true
			var victim := execution_target
			if is_instance_valid(victim) and not victim.is_queued_for_deletion() and victim.call(&"is_alive"):
				var resolved := _resolve_execution(victim, &"glory")
				if resolved and locked and execution_target == victim:
					add_armor(_tuned(&"v2.finisher.small_armor", 25.0))
			if not locked:
				return
	if _execution_left > 0.0:
		return
	_finish_execution()


## Glory camera: lunge in over the first 35 %, aim at the chest, ease back over the last 30 %.
## Only head.position/pitch move; both return exactly to the pre-finisher values.
func _update_glory_camera(delta: float) -> void:
	var k := 1.0 - clampf(_execution_left / maxf(_execution_total, 0.01), 0.0, 1.0)
	var lunge := smoothstep(0.0, 0.35, k) * (1.0 - smoothstep(0.7, 1.0, k))
	if field_mode:
		# The helmet is a parent of the lens. Attenuate its move here so
		# a quiet lens also gets a quiet approach, without changing yaw,
		# the hand performance, the target or the execution clock.
		lunge *= clampf(_camera_strength(), 0.0, 1.0)
	_execution_head_offset = lunge * _tuned(&"v2.finisher.glory_lunge", 0.6)
	head.position = Vector3(0.0, eye_height, -_execution_head_offset)
	if field_mode and lunge == 0.0:
		head.rotation.x = _execution_pitch
		return
	var aim: Vector3 = execution_target.call(&"aim_point")
	var to := aim - head.global_position
	var want := atan2(to.y, Vector2(to.x, to.z).length())
	var target_pitch := lerpf(_execution_pitch, want, lunge)
	head.rotation.x = lerp_angle(head.rotation.x, target_pitch, clampf(delta * 14.0, 0.0, 1.0))
	if k >= 0.999:
		head.rotation.x = _execution_pitch


func _finish_execution() -> void:
	var target := execution_target
	var kind := execution_kind
	execution_target = null
	locked = false
	invulnerable = false
	execution_kind = &"none"
	if kind == &"glory":
		head.position = Vector3(0.0, eye_height, 0.0)
		pitch = _execution_pitch
		head.rotation.x = pitch
		_execution_head_offset = 0.0
	execution_changed.emit(false)
	var early_contact := kind == &"glory" and _glory_contact_done
	if is_instance_valid(target):
		if not early_contact:
			_resolve_execution(target, kind)
		CombatEvents.execution_finished.emit(target)
	elif early_contact:
		# Release attack tokens even if the actor retired during recovery.
		CombatEvents.execution_finished.emit(null)
	if kind == &"glory":
		if not early_contact:
			add_armor(_tuned(&"v2.finisher.small_armor", 25.0))
		_shove_enemies(_tuned(&"v2.finisher.shove_radius", 4.0), 2.0, 0.5)
	elif kind == &"cinematic":
		add_armor(_tuned(&"v2.finisher.elite_armor", 100.0))
		_shove_enemies(_tuned(&"v2.finisher.elite_shove_radius", 4.0), 3.0, 0.6)


func _resolve_execution(target: Node3D, kind: StringName) -> bool:
	# D40-M5 non-lethal execution (boss phase finishers): a target whose
	# execution_is_lethal() returns false is not killed; it is told the execution ended and
	# the execution zeal is granted here (no kill reaches on_hit_dealt).
	var lethal := not target.has_method(&"execution_is_lethal") or bool(target.call(&"execution_is_lethal"))
	if lethal:
		var info := HitInfo.new()
		info.attacker = self
		info.target = target
		info.position = target.call(&"aim_point")
		info.direction = (info.position - eye_position()).normalized()
		info.normal = -info.direction
		info.weapon_id = &"axe" if kind == &"none" else &"chainsword"
		info.is_melee = true
		info.distance = global_position.distance_to(target.global_position)
		info.region = &"torso"
		info.damage = 9999.0
		return CombatRules.resolve(info, true, overclock_on).killed
	else:
		if zeal_enabled:
			add_zeal(_tuned(&"v2.armor.zeal_per_execution", 40.0))
		if target.has_method(&"on_execution_finished"):
			target.call(&"on_execution_finished", self)
		return true
