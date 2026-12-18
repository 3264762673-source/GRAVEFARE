extends Enemy
## Keyboard warrior (design.md 敌人 v1): keeps 8-14 m, fires a slow mojibake bolt
## (8 m/s, 14 damage) after a 0.6 s windup, and retreats when the player closes in.
## The monitor head is a x2 weak point; 30 damage to the keyboard breaks it and leaves
## only the close-range smash. Movement is code-driven; playback rate follows move speed.

@export_group("Ranged attack")
@export var preferred_min_range: float = 8.0
@export var preferred_max_range: float = 14.0
@export var fire_max_range: float = 16.0
@export var bolt_scene: PackedScene = preload("res://game/enemies/GlitchBolt.tscn")
@export var bolt_speed: float = 8.0
@export var bolt_damage: float = 14.0

@export_group("Keyboard and smash")
## Damage the keyboard hitbox absorbs before it shatters (independent of body health).
@export var keyboard_health: float = 22.0
@export var smash_damage: float = 15.0
@export var smash_range: float = 2.2
@export var smash_cooldown: float = 1.6

@export_group("Clip speeds")
## Natural ground speeds measured from the delivered in-place clips (m/s).
@export var walk_back_natural_speed: float = 1.23
@export var strafe_natural_speed: float = 1.0

var _has_keyboard: bool = true
var _keyboard_damage: float = 0.0
var _attack_kind: StringName = &"ranged"
var _fire_done: bool = false
var _strafe_dir: float = 1.0
var _strafe_timer: float = 0.0
var _keyboard_hitbox: Area3D
var _keyboard_mesh: Node3D
var _keyboard_shard: Node3D


func _ready() -> void:
	super()
	_keyboard_hitbox = find_child("KeyboardHitbox", true, false) as Area3D
	_keyboard_mesh = find_child("Keyboard", true, false) as Node3D
	_keyboard_shard = find_child("KeyboardShard", true, false) as Node3D
	if _keyboard_shard != null:
		_keyboard_shard.visible = false


func _physics_process(delta: float) -> void:
	_update_presentation_timers(delta)
	_update_disarm(delta)
	if _freeze_left > 0.0 and state != &"dead":
		velocity = Vector3.ZERO
		return
	_state_time += delta
	_attack_cooldown = maxf(0.0, _attack_cooldown - delta)
	_strafe_timer = maxf(0.0, _strafe_timer - delta)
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
				desired = _keep_distance(delta)
				_try_start_attack()
			&"windup":
				_face_target(delta)
				_update_windup()
			&"attack":
				_face_target(delta)
				_update_attack()
			&"stagger":
				if _state_time >= data.stagger_time:
					_set_state(&"chase" if target != null else &"idle")
			&"wounded":
				_wounded_left -= delta
				if _wounded_left <= 0.0:
					desired = _keep_distance(delta) * 0.35
					_try_start_attack()
				else:
					_play_loop(&"wounded", data.move_speed * 0.35 / 0.40)
			&"executed":
				pass
	velocity.x = desired.x
	velocity.z = desired.z
	move_and_slide()


## Hold 8-14 m: back off when close, close in when far, otherwise strafe to stay a moving target.
## Forward travel uses walk_back played in reverse (the shipped walk_forward clip is far slower
## than the 2.8 m/s design speed).
func _keep_distance(delta: float) -> Vector3:
	if target == null:
		return Vector3.ZERO
	var to := target.global_position - global_position
	to.y = 0.0
	var dist := to.length()
	if dist < 0.05:
		return Vector3.ZERO
	var dir := to.normalized()
	_face_dir(dir, delta)
	if dist < preferred_min_range or (dist <= preferred_max_range and not _can_see(target)):
		_play_loop(&"walk_back", data.move_speed / maxf(walk_back_natural_speed, 0.01))
		return -dir * data.move_speed
	if dist > preferred_max_range:
		var clip_speed: float = -data.move_speed / maxf(walk_back_natural_speed, 0.01)
		_play_loop(&"walk_back", clip_speed)
		return dir * data.move_speed
	if _strafe_timer <= 0.0:
		_strafe_timer = 1.6
		_strafe_dir = -_strafe_dir
	var side := Vector3(-dir.z, 0.0, dir.x) * _strafe_dir
	# The clips' planted feet travel +X for strafe_left and -X for strafe_right (measured), so
	# the body has to travel the opposite way for the foot to stay planted.
	var clip: StringName = &"strafe_right" if _strafe_dir > 0.0 else &"strafe_left"
	_play_loop(clip, 0.6 / maxf(strafe_natural_speed, 0.01))
	return side * 0.6


func _try_start_attack() -> bool:
	if target == null or not target.alive or _attack_cooldown > 0.0:
		return false
	var dist := _target_distance()
	if _has_keyboard:
		if dist < 2.0 or dist > fire_max_range or not _can_see(target):
			return false
		_attack_kind = &"ranged"
	else:
		if dist > smash_range or not _can_see(target):
			return false
		_attack_kind = &"smash"
	var tokens := AttackTokens.find(self)
	if tokens != null and not tokens.acquire(self, data.token_kind, is_on_screen()):
		return false
	_has_token = tokens != null
	_fire_done = false
	_set_state(&"windup")
	return true


func _update_windup() -> void:
	if _attack_kind == &"ranged":
		var windup_end := _marker_time(&"attack_ranged", &"windup_end", 0.6)
		var fire_at := _marker_time(&"attack_ranged", &"fire", 0.75)
		if not _fire_done and _state_time >= maxf(windup_end, data.attack_windup) and _state_time >= fire_at:
			_fire_bolt()
			_fire_done = true
			_set_state(&"attack")
		return
	var hit_at := _marker_time(&"smash", &"hit", 1.53)
	if not _fire_done and _state_time >= hit_at:
		_fire_done = true
		if target != null and target.alive and _target_distance() <= smash_range + 0.3 and _can_see(target):
			target.take_damage(smash_damage, global_position, data.id)
			CombatEvents.enemy_attack.emit(self, &"keyboard_smash")
		_set_state(&"attack")


func _update_attack() -> void:
	var recover: float = data.attack_recover if _attack_kind == &"ranged" else 0.3
	if _state_time < recover:
		return
	_attack_cooldown = smash_cooldown if _attack_kind == &"smash" else data.attack_cooldown
	_release_token()
	_set_state(&"chase" if target != null else &"idle")


func _fire_bolt() -> void:
	if target == null or bolt_scene == null:
		return
	var muzzle := model_root.find_child("MuzzleScreen", true, false) as Node3D
	var from := muzzle.global_position if muzzle != null else aim_point() + Vector3(0, 0.4, 0)
	var dir := (target.eye_position() - from).normalized()
	var bolt := bolt_scene.instantiate() as Node3D
	get_parent().add_child(bolt)
	bolt.global_position = from
	if bolt.has_method(&"setup"):
		bolt.call(&"setup", dir, bolt_speed, bolt_damage, self)
	CombatEvents.enemy_attack.emit(self, &"glitch_bolt")


func receive_hit(info: HitInfo) -> void:
	if is_alive() and _has_keyboard and _is_keyboard_hit(info):
		_keyboard_damage += info.damage
		if _keyboard_damage >= keyboard_health:
			_break_keyboard()
	super(info)


## Only ranged weapon hits that physically land on the keyboard count (not melee or explosions).
func _is_keyboard_hit(info: HitInfo) -> bool:
	if info.is_melee or info.weapon_id == &"explosion" or info.is_weakpoint:
		return false
	if _keyboard_hitbox == null:
		return false
	var shape_node := _keyboard_hitbox.get_node_or_null("Shape") as CollisionShape3D
	var box: BoxShape3D = null
	if shape_node != null:
		box = shape_node.shape as BoxShape3D
	if box == null:
		return false
	var local := _keyboard_hitbox.global_transform.affine_inverse() * info.position
	return absf(local.x) <= box.size.x * 0.5 and absf(local.y) <= box.size.y * 0.5 and absf(local.z) <= box.size.z * 0.5


func _break_keyboard() -> void:
	_has_keyboard = false
	_keyboard_damage = keyboard_health
	if _keyboard_mesh != null:
		_keyboard_mesh.visible = false
	if _keyboard_shard != null:
		_keyboard_shard.visible = true
	CombatEvents.enemy_cue.emit(self, &"keyboard_broken")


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
		_anim.play(clip, 0.15, speed)
	else:
		_anim.speed_scale = speed


func _play_state_anim(next: StringName) -> void:
	match next:
		&"idle":
			_play(&"idle")
		&"windup":
			if _attack_kind == &"smash":
				_play(&"smash")
			else:
				_play(&"attack_ranged")
		&"stagger":
			_play(&"hit_front", 1.6)
		&"wounded", &"executed":
			_play(&"wounded")
