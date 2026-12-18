extends Enemy
## Traffic colossus (design.md 敌人 v1): walks at 1.6 m/s with heavy footfalls, charges in a
## straight line (1.0 s LOADING windup, 10 m/s, 30 damage), is stunned for 2 s when it hits a
## wall, and punches for 20 damage. Its server pack takes 150 cumulative damage (x2.5, only
## ranged/explosion hits) and must be destroyed before the colossus can be executed.
## Death always bursts (T4): the enemy body is hidden and FX-01 makes the gibs.

@export_group("Charge")
@export var charge_speed: float = 10.0
@export var charge_windup: float = 1.0
@export var charge_damage: float = 30.0
@export var charge_min_range: float = 5.0
@export var charge_max_range: float = 16.0
@export var charge_cooldown: float = 7.0
@export var charge_max_time: float = 1.6
@export var stun_time: float = 2.0

@export_group("Smash")
@export var smash_damage: float = 20.0
@export var smash_range: float = 2.8

@export_group("Server pack")
@export var pack_health: float = 110.0
@export var pack_multiplier: float = 2.5

@export_group("Presentation")
## Natural ground speed of the delivered walk clip (m/s); playback follows 1.6 m/s.
@export var walk_natural_speed: float = 0.77
## Natural ground speed of the delivered charge clip (m/s); playback follows 10 m/s.
@export var charge_natural_speed: float = 5.1
## One `heavy_step` cue per footfall while walking.
@export var step_interval: float = 0.35

var _pack_left: float = 150.0
var _pack_broken: bool = false
var _attack_kind: StringName = &"slam"
var _attack_clock: float = 0.0
var _charge_cool: float = 0.0
var _charge_dir: Vector3 = Vector3.ZERO
var _charge_left: float = 0.0
var _charge_contact_done: bool = false
var _step_timer: float = 0.0
var _pull: float = 0.0
var _pack_hitbox: Area3D
var _pack_mesh: Node3D


func _ready() -> void:
	super()
	_pack_left = pack_health
	_pack_hitbox = find_child("PackHitbox", true, false) as Area3D
	_pack_mesh = find_child("ServerPack", true, false) as Node3D


func _physics_process(delta: float) -> void:
	_update_presentation_timers(delta)
	_update_disarm(delta)
	if _freeze_left > 0.0 and state != &"dead":
		velocity = Vector3.ZERO
		return
	_state_time += delta
	_attack_cooldown = maxf(0.0, _attack_cooldown - delta)
	_charge_cool = maxf(0.0, _charge_cool - delta)
	if not is_on_floor():
		velocity.y -= gravity * delta
	else:
		velocity.y = 0.0
	var desired := Vector3.ZERO
	if _kick_left > 0.0:
		desired = _update_kick_motion(delta)
	else:
		if target != null and not target.alive and state != &"idle":
			_release_token()
			_set_state(&"idle")
		match state:
			&"idle":
				_look_for_player()
			&"chase":
				desired = _walk(delta)
				_try_start_attack()
			&"windup":
				_face_target(delta)
				_update_windup(delta)
			&"attack":
				_face_target(delta)
				desired = _update_attack(delta)
			&"stagger":
				if _state_time >= data.stagger_time:
					_set_state(&"chase" if target != null else &"idle")
			&"stunned":
				desired = Vector3.ZERO
				if _state_time >= stun_time:
					_set_state(&"chase" if target != null else &"idle")
			&"wounded":
				_wounded_left -= delta
				if _wounded_left <= 0.0:
					desired = _walk(delta) * 0.4
					_try_start_attack()
				else:
					_play_loop(&"walk", data.move_speed * 0.4 / maxf(walk_natural_speed, 0.01))
			&"executed":
				pass
	velocity.x = desired.x
	velocity.z = desired.z
	move_and_slide()
	if _attack_kind == &"charge" and state == &"attack":
		_check_charge_contacts()


## Walk toward the player; use a direct line when visible, otherwise the navigation path.
func _walk(delta: float) -> Vector3:
	if target == null:
		return Vector3.ZERO
	var to := target.global_position - global_position
	to.y = 0.0
	var dist := to.length()
	if dist < 0.05:
		return Vector3.ZERO
	var dir := to.normalized()
	_face_dir(dir, delta)
	_play_loop(&"walk", data.move_speed / maxf(walk_natural_speed, 0.01))
	_step_timer -= delta
	if _step_timer <= 0.0:
		_step_timer = step_interval
		CombatEvents.enemy_cue.emit(self, &"heavy_step")
	if not _can_see(target):
		agent.target_position = target.global_position
		var next := agent.get_next_path_position()
		var nav := next - global_position
		nav.y = 0.0
		if nav.length() > 0.1:
			dir = nav.normalized()
	return dir * data.move_speed


func _try_start_attack() -> bool:
	if target == null or not target.alive or not _can_see(target):
		return false
	var dist := _target_distance()
	if dist <= smash_range and _attack_cooldown <= 0.0:
		if not _acquire_heavy():
			return false
		_attack_kind = &"slam"
		_attack_clock = 0.0
		_hit_done = false
		_set_state(&"windup")
		return true
	if dist >= charge_min_range and dist <= charge_max_range and _charge_cool <= 0.0:
		if not _acquire_heavy():
			return false
		_attack_kind = &"charge"
		_attack_clock = 0.0
		_hit_done = false
		_set_state(&"windup")
		CombatEvents.enemy_attack.emit(self, &"colossus_charge")
		return true
	return false


func _acquire_heavy() -> bool:
	var tokens := AttackTokens.find(self)
	if tokens != null and not tokens.acquire(self, data.token_kind, is_on_screen()):
		return false
	_has_token = tokens != null
	return true


func _update_windup(delta: float) -> void:
	_attack_clock += delta
	_play_loop(&"charge_windup" if _attack_kind == &"charge" else &"slam", 1.0)
	if _attack_kind == &"charge":
		if not _hit_done and _attack_clock >= charge_windup:
			_hit_done = true
			_start_charge()
		return
	var windup_end := _marker_time(&"slam", &"windup_end", 1.45)
	if not _hit_done and _attack_clock >= windup_end:
		_hit_done = true
		_set_state(&"attack")


func _start_charge() -> void:
	_attack_kind = &"charge"
	_hit_done = true
	_charge_contact_done = false
	_charge_left = charge_max_time
	var to := target.global_position - global_position if target != null else -global_basis.z
	to.y = 0.0
	_charge_dir = to.normalized() if to.length() > 0.01 else -global_basis.z
	velocity = _charge_dir * charge_speed
	CombatEvents.enemy_cue.emit(self, &"heavy_step")
	_set_state(&"attack")


func _update_attack(delta: float) -> Vector3:
	if _attack_kind == &"charge":
		_charge_left -= delta
		if _charge_left <= 0.0:
			_finish_charge(false)
			return Vector3.ZERO
		return _charge_dir * charge_speed
	_attack_clock += delta
	var hit_at := _marker_time(&"slam", &"hit", 1.80)
	if not _hit_done and _attack_clock >= hit_at:
		_hit_done = true
		if target != null and target.alive and _target_distance() <= smash_range + 0.3:
			target.take_damage(smash_damage, global_position, data.id)
			CombatEvents.enemy_attack.emit(self, &"colossus_slam")
	var recover := _marker_time(&"slam", &"recover", 2.5)
	if _attack_clock >= recover:
		_attack_cooldown = data.attack_cooldown
		_release_token()
		_set_state(&"chase" if target != null else &"idle")
	return Vector3.ZERO


## Charge contact: damage the player once; any wall hit starts the 2 s stun.
func _check_charge_contacts() -> void:
	for i in get_slide_collision_count():
		var collision := get_slide_collision(i)
		var body := collision.get_collider() as Node
		if body == null:
			continue
		if body.is_in_group(&"player"):
			if not _charge_contact_done and body.has_method(&"take_damage"):
				_charge_contact_done = true
				body.call(&"take_damage", charge_damage, global_position, data.id)
				CombatEvents.enemy_attack.emit(self, &"colossus_charge_hit")
			continue
		# The floor is world geometry too; only a side-facing wall ends the charge.
		if absf(collision.get_normal().y) > 0.5:
			continue
		if body is CollisionObject3D and ((body as CollisionObject3D).collision_layer & 1) != 0:
			CombatEvents.enemy_cue.emit(self, &"wall_impact")
			_finish_charge(true)
			return


func _finish_charge(stunned: bool) -> void:
	_charge_left = 0.0
	_charge_cool = charge_cooldown
	velocity = Vector3.ZERO
	_release_token()
	if stunned:
		_set_state(&"stunned")
	else:
		_set_state(&"chase" if target != null else &"idle")


func receive_hit(info: HitInfo) -> void:
	if is_alive() and not _pack_broken and _is_pack_hit(info):
		info.damage *= pack_multiplier
		info.is_weakpoint = true
		info.region = &"backpack"
		_pack_left -= info.damage
		if _pack_left <= 0.0:
			_break_pack()
	super(info)


## The pack is behind the torso. Only ranged/explosion hits qualify; melee and explosions
## (weapon_id explosion) never count as a region hit.
func _is_pack_hit(info: HitInfo) -> bool:
	if info.is_melee or info.weapon_id == &"explosion" or info.weapon_id == &"kick":
		return false
	if _pack_hitbox == null:
		return false
	var shape_node := _pack_hitbox.get_node_or_null("Shape") as CollisionShape3D
	var box: BoxShape3D = null
	if shape_node != null:
		box = shape_node.shape as BoxShape3D
	if box == null:
		return false
	var local := _pack_hitbox.global_transform.affine_inverse() * info.position
	return absf(local.x) <= box.size.x * 0.5 and absf(local.y) <= box.size.y * 0.5 and absf(local.z) <= box.size.z * 0.5


func _break_pack() -> void:
	_pack_broken = true
	_pack_left = 0.0
	if _pack_mesh != null:
		_pack_mesh.visible = false
	CombatEvents.enemy_cue.emit(self, &"pack_broken")


func can_be_executed() -> bool:
	return _pack_broken


func on_kicked(direction: Vector3, kicker: Node3D) -> void:
	if not is_alive():
		return
	_interrupt_attack()
	set_meta(&"kicked", true)
	if kicker != null:
		set_meta(&"kicked_by", kicker)
	# The colossus only flinches: no displacement, but the meta must still clear afterwards.
	_kick_dir = Vector3.ZERO
	_kick_push_speed = 0.0
	_kick_left = kick_time
	velocity = Vector3.ZERO
	_set_state(&"stagger")


func apply_knockback(impulse: Vector3) -> void:
	if not is_alive():
		return
	_interrupt_attack()
	var flat := Vector3(impulse.x, 0.0, impulse.z)
	if flat.length() < 0.01:
		return
	_kick_dir = flat.normalized()
	_kick_push_speed = flat.length() * 0.35
	_kick_left = 0.25
	velocity = _kick_dir * _kick_push_speed
	_set_state(&"stagger")


func _marker_time(clip: StringName, marker: StringName, fallback: float) -> float:
	if _anim == null or not _anim.has_animation(clip):
		return fallback
	var anim := _anim.get_animation(clip)
	if anim == null or not anim.get_marker_names().has(marker):
		return fallback
	return anim.get_marker_time(marker)


func _play_loop(clip: StringName, speed: float) -> void:
	if _anim == null or not _anim.has_animation(clip):
		return
	if _anim.current_animation != clip:
		_anim.play(clip, 0.2, speed)
	else:
		_anim.speed_scale = speed


func _play_state_anim(next: StringName) -> void:
	match next:
		&"idle":
			_play(&"idle")
		&"windup":
			_play(&"charge_windup" if _attack_kind == &"charge" else &"slam")
		&"attack":
			if _attack_kind == &"charge":
				_play(&"charge", charge_speed / maxf(charge_natural_speed, 0.01))
		&"stagger":
			_play(&"hit", 1.6)
		&"stunned":
			_play(&"stunned")
		&"wounded", &"executed":
			_play(&"hit_heavy")
