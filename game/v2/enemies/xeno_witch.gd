class_name XenoWitch
extends Enemy
## M5 boss "异种女巫" (docs/design_v2.md §18.3): an adult young woman possessed by the hive,
## hovering 0.5 m. 3000 health in three phases of 1000. She never walks; she teleports.
## Attacks (all through FpsPlayer.resolve_enemy_attack with a kind):
##   bolt volley   normal       3 psychic bolts (WitchBolt), blockable;
##   spear         parry (blue) 0.7 s blue windup, one heavy bolt; a parry reflects it: 150 damage
##                              to her and a 1.5 s stagger (on_parried);
##   nova          unblockable  1.0 s red windup, then a 6 m ground ring; only a dodge out of it
##                              (or a dodge's i-frames) avoids it; pillars inside are broken;
##   summon        at every phase start (the mission spawns the adds through `summon_requested`).
## Teleport after `teleport_damage` damage or `close_time` seconds with the marine within
## `close_range` (cue "witch_teleport_warn" + afterimage, then she reappears across the arena).
## Phase end: health of the phase gone -> kneel 4 s, executable (cinematic, non-lethal). The
## FinisherStage plays, fps_player then calls on_execution_finished: she screams, teleports and
## starts the next phase. The third execution is lethal: she falls and dissolves into spores (no
## dismemberment, no gore burst).

signal phase_started(phase: int)
## The mission spawns this phase's adds (count by kind) at the arena edge.
signal summon_requested(phase: int)
signal teleported(from: Vector3, to: Vector3)
signal defeated()

const BOLT_SCENE_PATH := "res://game/v2/enemies/WitchBolt.tscn"
const ACTIVE_STATES: Array[StringName] = [
	&"float",
	&"volley",
	&"spear",
	&"nova",
	&"summon",
	&"stagger",
]

@export var phase_health: float = 1000.0
@export var phases: int = 3
@export_group("Attacks")
@export var bolt_damage: float = 10.0
@export var bolt_speed: float = 16.0
@export var volley_count: int = 3
@export var volley_interval: float = 0.32
@export var spear_damage: float = 30.0
@export var spear_speed: float = 22.0
@export var spear_windup: float = 0.7
@export var spear_reflect_damage: float = 150.0
@export var spear_stagger: float = 1.5
@export var nova_windup: float = 1.0
@export var nova_radius: float = 6.0
@export var nova_damage: float = 35.0
@export var attack_gap_min: float = 1.1
@export var attack_gap_max: float = 1.9
@export_group("Teleport")
@export var teleport_damage: float = 220.0
@export var close_range: float = 4.0
@export var close_time: float = 3.0
@export var teleport_warn: float = 0.45
@export_group("Phase end")
@export var kneel_time: float = 4.0
@export var dissolve_time: float = 2.2
@export var ring_scene: PackedScene

var phase: int = 1
## Damage taken since the last teleport (teleport trigger).
var damage_since_teleport: float = 0.0
var close_left: float = 0.0
var last_attack: StringName = &""
var teleport_count: int = 0
var volley_fired: int = 0
## Arena centre and radius the teleports and summons use (set by the mission).
var arena_center: Vector3 = Vector3.ZERO
var arena_radius: float = 13.0
## Attack order override for checks (&"volley", &"spear", &"nova"); empty = scripted rotation.
var forced_attack: StringName = &""
## Stops the attack loop (checks drive one attack at a time).
var hold_attacks: bool = false
var _gap_left: float = 1.5
var _rotation_index: int = 0
var _teleport_left: float = -1.0
var _teleport_to: Vector3 = Vector3.ZERO
var _ring: Node3D
var _hover: Node3D
var _anim_clip: StringName = &""
var _dissolve_left: float = -1.0
var _model_meshes: Array[GeometryInstance3D] = []
## Set by a non-lethal execution: the next arrival starts the next phase (summon).
var _finish_teleport_next_phase: bool = false


func _ready() -> void:
	super._ready()
	add_to_group(&"xeno_witch")
	add_to_group(&"elite")
	add_to_group(&"boss")
	health = phase_health
	_hover = model_root.get_node_or_null("Hover") as Node3D
	for node in model_root.find_children("*", "GeometryInstance3D", true, false):
		_model_meshes.append(node as GeometryInstance3D)
	if ring_scene != null:
		_ring = ring_scene.instantiate() as Node3D
		_ring.name = "NovaRing"
		add_child(_ring)
		_ring.visible = false
	_rng.seed = hash(name)
	_set_state(&"float")


# ---------- Queries ----------

## Total health left over all phases, 0..1 (mission objective progress).
func total_health_ratio() -> float:
	var left := maxf(0.0, health) + float(phases - phase) * phase_health
	if state == &"dead" or state == &"dying":
		left = 0.0
	return clampf(left / (phase_health * float(phases)), 0.0, 1.0)


func is_alive() -> bool:
	return state != &"dead" and state != &"dying"


func is_hittable() -> bool:
	return is_alive() and state != &"executed" and state != &"kneel" and state != &"teleport"


func is_executable() -> bool:
	return state == &"kneel"


func finisher_kind() -> StringName:
	return &"cinematic"


## Non-lethal for phases 1–2 (fps_player calls on_execution_finished instead of killing).
func execution_is_lethal() -> bool:
	return phase >= phases


func aim_point() -> Vector3:
	return global_position + Vector3(0, 1.55, 0)


func can_hold_token() -> bool:
	return false


# ---------- Damage ----------


func receive_hit(info: HitInfo) -> void:
	if not is_alive():
		return
	if state == &"executed":
		if info.attacker == _executioner and phase >= phases:
			_final_death(info)
		return
	if not is_hittable():
		return
	_take(info.damage * damage_taken_multiplier(), info.attacker as FpsPlayer)


## Shared damage path (weapons, reflected spear). Never kills: an emptied phase kneels.
func _take(amount: float, from: FpsPlayer) -> void:
	if amount <= 0.0 or not is_hittable():
		return
	if target == null and from != null:
		target = from
	health -= amount
	damage_since_teleport += amount
	flash(0.08)
	if health <= 0.0:
		health = 0.0
		_kneel()
		return
	if damage_since_teleport >= teleport_damage and state != &"stagger":
		start_teleport()


func _will_burst(_info: HitInfo) -> bool:
	return false


func _kneel() -> void:
	_cancel_attack()
	_teleport_left = -1.0
	_set_state(&"kneel")
	open_finisher_window(kneel_time)
	CombatEvents.enemy_cue.emit(self, &"witch_kneel")


## Called by fps_player after a non-lethal (phase 1–2) execution: scream, teleport, next phase.
func on_execution_finished(_player: Node3D) -> void:
	if not is_alive():
		return
	_executioner = null
	CombatEvents.enemy_cue.emit(self, &"witch_scream")
	phase += 1
	health = phase_health
	damage_since_teleport = 0.0
	_teleport_to = _far_point()
	_set_state(&"teleport")
	_teleport_left = teleport_warn
	_finish_teleport_next_phase = true
	CombatEvents.enemy_cue.emit(self, &"witch_teleport_warn")
	_spawn_afterimage()


func begin_execution(executioner: Node3D) -> void:
	_executioner = executioner
	_finisher_left = 0.0
	_set_state(&"executed")
	velocity = Vector3.ZERO


## FinisherStage contact frame.
func play_finisher_reaction() -> void:
	# D40-WINGFIX: `executed` holds the kneel until ~0.28 s, then falls backwards to the floor.
	_play_clip(&"executed", 1.0, 0.0, true)


func _final_death(info: HitInfo) -> void:
	info.killed = true
	info.overkill = false
	# Restrained end (design §18.3): no gibs, no blood. GoreFX only bleeds members of "enemy", and
	# enemy_killed follows in this frame, so she leaves the group before the kill is announced.
	remove_from_group(&"enemy")
	_cancel_attack()
	_release_token()
	_clear_defence_state()
	state = &"dying"
	CombatEvents.enemy_state_changed.emit(self, &"dead")
	collision_layer = 0
	collision_mask = 0
	for hitbox in find_children("*", "Area3D", true, false):
		(hitbox as Area3D).set_deferred(&"monitorable", false)
		(hitbox as Area3D).collision_layer = 0
	if _hover != null:
		_hover.position.y = 0.0
	# The lethal execution already laid her down (executed); death_down keeps her on the floor.
	_play_clip(&"death_down" if _anim != null and _anim.has_animation(&"death_down") else &"death", 1.0, 0.1)
	_dissolve_left = dissolve_time
	CombatEvents.enemy_cue.emit(self, &"witch_dissolve")
	defeated.emit()


func apply_knockback(_impulse: Vector3) -> void:
	pass


func shove(_velocity_xz: Vector3, _seconds: float) -> void:
	pass


func on_kicked(_direction: Vector3, _kicker: Node3D) -> void:
	pass


# ---------- Defence hooks ----------

## Spear parried: it flies back, 150 damage and a 1.5 s stagger (never a one-shot).
func on_parried(player: Node3D) -> void:
	if not is_alive() or state == &"kneel":
		return
	CombatEvents.enemy_cue.emit(self, &"witch_spear_reflected")
	_take(spear_reflect_damage, player as FpsPlayer)
	if state == &"kneel" or not is_alive():
		return
	_cancel_attack()
	_set_state(&"stagger")
	_stagger_override = spear_stagger


func on_blocked(_player: Node3D) -> void:
	pass


func on_perfect_dodged(_player: Node3D) -> void:
	pass


## An elite: a parry of a plain bolt is a block (fps_player._parry_rewarded).
func parry_counts_as_block() -> bool:
	return true


# ---------- State machine ----------


func _physics_process(delta: float) -> void:
	_update_presentation_timers(delta)
	_update_defence_timers(delta)
	if state == &"dead":
		return
	if state == &"dying":
		_update_dissolve(delta)
		return
	_state_time += delta
	velocity = Vector3.ZERO
	if target == null:
		var p := get_tree().get_first_node_in_group(&"player") as FpsPlayer
		if p != null and p.alive:
			target = p
	if target != null and state in ACTIVE_STATES:
		_face_target(delta)
		_update_close(delta)
		if state == &"teleport" or not is_alive():
			return
	match state:
		&"float":
			_update_float(delta)
		&"volley":
			_update_volley()
		&"spear":
			if _state_time >= spear_windup and not _hit_done:
				_hit_done = true
				end_telegraph()
				_fire_bolt(&"parry", spear_damage, spear_speed, true)
			if _state_time >= spear_windup + 0.5:
				_end_attack()
		&"nova":
			_update_nova()
		&"summon":
			if _state_time >= 1.5:
				_end_attack()
		&"stagger":
			if _state_time >= (_stagger_override if _stagger_override > 0.0 else 0.6):
				_set_state(&"float")
		&"teleport":
			_teleport_left -= delta
			# The body vanishes for the second half of the warning (the afterimage stays).
			model_root.visible = _teleport_left > teleport_warn * 0.5
			if _teleport_left <= 0.0:
				_arrive()
		&"kneel":
			if _finisher_left <= 0.0:
				# Not executed in time: she recovers with a sliver of the phase and fights on.
				health = phase_health * 0.15
				_set_state(&"float")
		&"executed":
			pass


func _update_float(delta: float) -> void:
	if target == null or not target.alive or hold_attacks:
		return
	_gap_left -= delta
	if _gap_left > 0.0:
		return
	start_attack(_next_attack())


## Marine within close_range for close_time seconds (any active state) -> teleport away.
func _update_close(delta: float) -> void:
	if hold_attacks or not target.alive:
		return
	var to := target.global_position - global_position
	to.y = 0.0
	if to.length() < close_range:
		close_left += delta
		if close_left >= close_time:
			close_left = 0.0
			start_teleport()
	else:
		close_left = maxf(0.0, close_left - delta)


func _next_attack() -> StringName:
	if forced_attack != &"":
		return forced_attack
	var rotation_list: Array[StringName] = [&"volley", &"spear", &"volley", &"nova"]
	if phase >= 2:
		rotation_list = [&"volley", &"spear", &"nova", &"volley", &"spear"]
	if phase >= 3:
		rotation_list = [&"spear", &"nova", &"volley", &"nova", &"spear", &"volley"]
	var pick := rotation_list[_rotation_index % rotation_list.size()]
	_rotation_index += 1
	return pick


## Start an attack now (checks call this directly).
func start_attack(kind: StringName) -> void:
	if not is_alive() or not (state in ACTIVE_STATES):
		return
	last_attack = kind
	match kind:
		&"volley":
			volley_fired = 0
			_set_state(&"volley")
		&"spear":
			_set_state(&"spear")
			telegraph(&"parry", spear_windup)
		&"nova":
			_set_state(&"nova")
			telegraph(&"unblockable", nova_windup)
			if _ring != null:
				_ring.visible = true
				_ring.call(&"show_warning", nova_radius, nova_windup)
		&"summon":
			_set_state(&"summon")
			summon_requested.emit(phase)


func _update_volley() -> void:
	var due := 0.35 + float(volley_fired) * volley_interval
	if volley_fired < volley_count and _state_time >= due:
		volley_fired += 1
		_fire_bolt(&"normal", bolt_damage, bolt_speed, false)
	if volley_fired >= volley_count and _state_time >= due + 0.4:
		_end_attack()


func _update_nova() -> void:
	if not _hit_done and _state_time >= nova_windup:
		_hit_done = true
		end_telegraph()
		_detonate_nova()
	if _state_time >= nova_windup + 0.6:
		if _ring != null:
			_ring.visible = false
		_end_attack()


## The ring lands: the marine inside (flat distance) is hit with kind unblockable; pillars inside
## break.
func _detonate_nova() -> void:
	CombatEvents.enemy_cue.emit(self, &"witch_nova")
	if _ring != null:
		_ring.call(&"burst")
	if target != null and is_instance_valid(target) and target.alive:
		var to := target.global_position - global_position
		to.y = 0.0
		if to.length() <= nova_radius and absf(target.global_position.y - global_position.y) < 3.0:
			target.resolve_enemy_attack(self, nova_damage, &"unblockable", data.id)
	for pillar in get_tree().get_nodes_in_group(&"witch_pillar"):
		var p3 := pillar as Node3D
		if p3 == null or not pillar.has_method(&"shatter"):
			continue
		var d := p3.global_position - global_position
		d.y = 0.0
		if d.length() <= nova_radius + 1.0:
			pillar.call(&"shatter")


func _fire_bolt(kind: StringName, damage: float, speed: float, heavy: bool) -> void:
	if target == null or not ResourceLoader.exists(BOLT_SCENE_PATH):
		return
	var bolt := (load(BOLT_SCENE_PATH) as PackedScene).instantiate() as Node3D
	bolt.name = "WitchSpear" if heavy else "WitchBolt"
	get_parent().add_child(bolt, true)
	var hand := get_node_or_null("Model/HandRBone/HandR") as Node3D
	var from := aim_point() + global_basis * Vector3(0.35, 0.15, -0.6)
	if hand != null and hand.global_position.distance_to(aim_point()) < 2.0:
		from = hand.global_position
	bolt.global_position = from
	var aim := target.global_position + Vector3(0, 1.3, 0)
	bolt.call(&"launch", self, target, (aim - from).normalized() * speed, damage, kind, heavy)
	CombatEvents.enemy_attack.emit(self, &"witch_spear" if heavy else &"witch_bolt")


func _end_attack() -> void:
	_gap_left = _rng.randf_range(attack_gap_min, attack_gap_max)
	_set_state(&"float")


func _cancel_attack() -> void:
	if _telegraph_kind != &"":
		end_telegraph()
	if _ring != null:
		_ring.visible = false


# ---------- Teleport ----------

## Warn (afterimage + cue), then reappear on the far side of the arena.
func start_teleport() -> void:
	if not is_alive() or state == &"teleport" or state == &"kneel" or state == &"executed":
		return
	_cancel_attack()
	damage_since_teleport = 0.0
	close_left = 0.0
	_teleport_to = _far_point()
	_set_state(&"teleport")
	_teleport_left = teleport_warn
	CombatEvents.enemy_cue.emit(self, &"witch_teleport_warn")
	_spawn_afterimage()


func _arrive() -> void:
	var from := global_position
	global_position = _teleport_to
	teleport_count += 1
	model_root.visible = true
	teleported.emit(from, _teleport_to)
	CombatEvents.enemy_cue.emit(self, &"witch_teleport_in")
	_play_clip(&"teleport_in", 1.0, 0.0)
	if _finish_teleport_next_phase:
		_finish_teleport_next_phase = false
		if _hover != null:
			_hover.position.y = 0.5
		_set_state(&"float")
		phase_started.emit(phase)
		start_attack(&"summon")
		return
	_gap_left = 0.6
	_set_state(&"float")


## A point on the arena ring roughly opposite the marine.
func _far_point() -> Vector3:
	var away := Vector3(0, 0, 1)
	if target != null and is_instance_valid(target):
		away = arena_center - target.global_position
		away.y = 0.0
		if away.length() < 0.5:
			away = arena_center - global_position
			away.y = 0.0
	if away.length() < 0.01:
		away = Vector3(0, 0, 1)
	var dir := away.normalized().rotated(Vector3.UP, _rng.randf_range(-0.6, 0.6))
	# 0.8 of the radius keeps her clear of the four pillars at 8.5 m (diagonals).
	return Vector3(arena_center.x, arena_center.y, arena_center.z) + dir * (arena_radius * 0.8)


## A fading ghost of the model where she stood (presentation only).
func _spawn_afterimage() -> void:
	var ghost := Node3D.new()
	ghost.name = "WitchAfterimage"
	get_parent().add_child(ghost)
	ghost.global_transform = global_transform
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.85, 0.25, 0.9, 0.45)
	for mesh in _model_meshes:
		var mi := mesh as MeshInstance3D
		if mi == null or mi.mesh == null or not mi.is_visible_in_tree():
			continue
		var copy := MeshInstance3D.new()
		copy.mesh = mi.mesh
		copy.skin = mi.skin
		copy.material_override = mat
		copy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ghost.add_child(copy)
		copy.global_transform = mi.global_transform
	var tween := ghost.create_tween()
	tween.tween_property(mat, ^"albedo_color:a", 0.0, 0.6)
	tween.tween_callback(ghost.queue_free)


# ---------- Presentation ----------


func _update_dissolve(delta: float) -> void:
	_dissolve_left -= delta
	var k := clampf(1.0 - _dissolve_left / maxf(dissolve_time, 0.01), 0.0, 1.0)
	model_root.scale = Vector3.ONE * lerpf(1.0, 0.6, k)
	model_root.position.y = -0.4 * k
	for mesh in _model_meshes:
		mesh.transparency = k
	if _dissolve_left <= 0.0:
		state = &"dead"
		visible = false
		set_physics_process(false)


func _set_state(next: StringName) -> void:
	if next == &"teleport":
		_release_token()
	super._set_state(next)
	if _hover != null:
		_hover.position.y = 0.0 if next == &"kneel" or next == &"executed" else 0.5


func _play_state_anim(next: StringName) -> void:
	match next:
		&"float":
			_play_clip(&"idle")
		&"volley":
			_play_clip(&"cast", 1.0, 0.1, true)
		&"spear":
			_play_clip(&"cast_heavy", 1.4 / maxf(spear_windup + 0.7, 0.1), 0.1, true)
		&"nova":
			_play_clip(&"nova", 1.2 / maxf(nova_windup + 0.3, 0.1), 0.1, true)
		&"summon":
			_play_clip(&"summon", 1.0, 0.1, true)
		&"stagger":
			_play_clip(&"hit", 0.8, 0.05, true)
		&"teleport":
			_play_clip(&"teleport_out", 1.0, 0.05, true)
		&"kneel":
			_play_clip(&"kneel", 1.0, 0.1, true)
		&"executed":
			# Hold the finished kneel pose until the FinisherStage contact plays `executed`
			# (play_finisher_reaction); replaying `kneel` would stand her up first.
			pass


func _play_clip(
		clip: StringName,
		speed: float = 1.0,
		blend: float = 0.15,
		restart: bool = false
) -> void:
	if _anim == null or not _anim.has_animation(clip):
		return
	if clip == _anim_clip and _anim.is_playing() and not restart:
		return
	_anim_clip = clip
	_anim.play(clip, blend, speed)
	if restart:
		_anim.seek(0.0, true)


func _face_target(delta: float) -> void:
	if target == null:
		return
	var to := target.global_position - global_position
	to.y = 0.0
	if to.length() < 0.05:
		return
	rotation.y = lerp_angle(rotation.y, atan2(-to.x, -to.z), clampf(delta * 6.0, 0.0, 1.0))
