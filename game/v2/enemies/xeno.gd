class_name XenoEnemy
extends Enemy
## V2 swarm enemy (docs/design_v2.md §7). Reuses the v0.1.1 melee AI and adds:
## - flankers (about 30%) that path through a side waypoint before closing in;
## - chainsword reactions: survivors stagger 0.5 s in place, killed / shoved bodies stop blocking
##   the player for `pass_through_time` so the player can walk through the gap (§6);
## - instant aggro on spawn (swarms always know where the marine is).

## Seconds a shoved or staggered xeno ignores collisions with the player (player layer 2).
@export var pass_through_time: float = 0.6
## Metres a chainsword hit pushes a surviving xeno along the swing direction.
@export var shove_distance: float = 1.6
## PT-V2: xenos that hug the marine below and beside the view hit unseen. A xeno closer than this
## steps back out to `keep_distance` so its bite comes from where the player can see it.
@export var keep_distance: float = 1.25
## Seconds a xeno must wait after its own bite before it may bite again (on top of the shared
## attack cooldown), so a single biter reads as a rhythm rather than a constant drain.
@export var bite_rest: float = 0.6
## Opening pack (design §4 "a small pack feeding at the far end"): > 0 keeps this xeno feeding
## until the marine comes within this radius, it is hit, or a packmate within `pack_alert_radius`
## wakes. 0 = normal sight / hearing (gate swarms).
@export var wake_radius: float = 0.0
@export var pack_alert_radius: float = 6.0
## D-40 (docs/design_v2.md §16.2): share of xenos that bite with a parryable charged pounce (blue
## telegraph, longer windup). Rolled once per instance from the instance name, so restarts repeat.
@export_range(0.0, 1.0, 0.01) var charge_ratio: float = 0.15
@export var charge_windup: float = 0.55
## Glory kill (§17.1) also allowed at or below this fraction of max health.
@export_range(0.0, 1.0, 0.01) var glory_health_fraction: float = 0.3

## D54-FEEL three-stage strike (委托 B §五), plain Xeno only (subclasses keep their own attacks).
## Windup seconds for the normal bite (charged pounces keep charge_windup). Key v2.d54.xeno_windup.
@export_range(0.25, 0.4, 0.01) var strike_windup: float = 0.34
## Share of the windup after which the strike direction is locked and turning is rate limited.
@export_range(0.0, 1.0, 0.01) var strike_lock_fraction: float = 0.45
## Turn rate cap (degrees/s) from the lock to the end of the strike. Key v2.d54.xeno_lock_turn.
@export var strike_lock_turn_deg: float = 90.0
## Body shift toward the locked direction during the first strike_lunge_time of the attack (m).
@export var strike_lunge: float = 0.2
@export var strike_lunge_time: float = 0.08
## Claw sweep window after the attack starts (s): the hit only lands where the claw is passing.
## A negative start means the claw is already moving when the attack state begins (the first
## attack tick covers the sweep from the right side to the front, like the classic first-frame bite).
@export var strike_window_start: float = -0.02
@export var strike_window_end: float = 0.10
## Claw sweep half-angle (degrees) from the attacking (right) side across the front.
@export var strike_half_angle: float = 40.0
## Claw tip reach from the xeno centre (m) and the target body radius added to it.
@export var strike_reach: float = 1.3
@export var strike_target_radius: float = 0.4
## Extra seconds of readable recovery after a whiff (on top of the data's attack_recover).
@export var whiff_recover: float = 0.2
## Spacing: xenos steer apart inside this centre distance (shoulder width, m). Key
## v2.d54.xeno_shoulder.
@export var shoulder_width: float = 1.1
@export var separation_speed: float = 5.0
## Xenos without an attack token hold this distance and drift to the open side (side fill).
@export var support_distance: float = 2.0
## Max speed (m/s) a xeno may keep pressing toward the marine once its body touches him.
@export var contact_push_speed: float = 0.4

var flanker: bool = false
## True for the charged-pounce biters (decided in _apply_tuning; training xenos never charge).
var charger: bool = false
## World point a flanker walks to before chasing directly; cleared once reached.
var flank_point: Vector3 = Vector3.INF
var _pass_left: float = 0.0
var _rest_left: float = 0.0
var _strike_prev_angle: float = INF
var _whiffed: bool = false
## 0..1 pose weights read by XenoStrikePose: windup (coil), strike (sweep), recover.
var strike_phase: StringName = &""
var strike_progress: float = 0.0


func _ready() -> void:
	super._ready()
	add_to_group(&"xeno")
	_apply_tuning()
	_fit_eyes.call_deferred()


## 数值调试 (V2 突围战): bite damage and move speed on a per-instance copy of the shared data.
## Also rolls the charged-pounce share; the training xeno skips this whole method (fixed drills).
func _apply_tuning() -> void:
	var tuning_script: Script = load("res://game/v2/v2_tuning.gd") as Script
	var ratio: float = float(tuning_script.call(&"number", self, &"v2.defence.charge_ratio", charge_ratio))
	charger = rolls_charger(String(name), ratio)
	charge_windup = float(tuning_script.call(&"number", self, &"v2.defence.charge_windup", charge_windup))
	var bite: float = float(tuning_script.call(&"number", self, &"v2.xeno_bite", data.attack_damage))
	var speed: float = float(tuning_script.call(&"number", self, &"v2.xeno_speed", data.move_speed))
	if not is_equal_approx(bite, data.attack_damage) or not is_equal_approx(speed, data.move_speed):
		data = data.duplicate() as EnemyData
		data.attack_damage = bite
		data.lunge_damage = bite
		data.move_speed = speed


## The eye glints hang under a bone of a centimetre-scaled rig; undo the inherited scale so the
## authored metre sizes and offsets hold whatever the import scale is.
func _fit_eyes() -> void:
	var eyes := find_child("Eyes", true, false) as Node3D
	if eyes == null or not eyes.is_inside_tree():
		return
	var parent_scale: Vector3 = (eyes.get_parent() as Node3D).global_transform.basis.get_scale()
	if parent_scale.x > 0.0001:
		eyes.scale = Vector3.ONE / parent_scale


## Called by the mission spawner right after the xeno enters the tree.
func setup_swarm(player: FpsPlayer, is_flanker: bool, side_point: Vector3) -> void:
	flanker = is_flanker
	flank_point = side_point if is_flanker else Vector3.INF
	_notice(player)


## Opening-pack setup: feed in place until woken (see wake_radius).
func setup_feeding(radius: float) -> void:
	wake_radius = radius
	add_to_group(&"xeno_feeding")


func _look_for_player() -> void:
	if wake_radius <= 0.0:
		super._look_for_player()
		return
	var player := get_tree().get_first_node_in_group(&"player") as FpsPlayer
	if player != null and player.alive and player.global_position.distance_to(global_position) <= wake_radius:
		_notice(player)


func hear_noise(at: Vector3, player: FpsPlayer) -> void:
	if wake_radius <= 0.0:
		super.hear_noise(at, player)
	elif player != null and player.global_position.distance_to(global_position) <= wake_radius:
		_notice(player)


func _notice(player: FpsPlayer) -> void:
	# A deferred packmate wake-up can land after a restart freed this xeno's level.
	if not is_inside_tree():
		return
	var was_feeding := wake_radius > 0.0 and target == null
	super._notice(player)
	if was_feeding and target != null:
		wake_radius = 0.0
		remove_from_group(&"xeno_feeding")
		for node in get_tree().get_nodes_in_group(&"xeno_feeding"):
			var mate := node as XenoEnemy
			if mate != null and mate != self and mate.global_position.distance_to(global_position) <= pack_alert_radius:
				mate.call_deferred(&"_notice", player)


func receive_hit(info: HitInfo) -> void:
	super.receive_hit(info)
	if info.is_melee and not info.killed and is_alive():
		_open_gap()
		var flat := Vector3(info.direction.x, 0.0, info.direction.z)
		if flat.length() > 0.01:
			# Shove along the swing: shove_distance over 0.35 s (apply_knockback slide length).
			apply_knockback(flat.normalized() * (shove_distance / 0.35))


## Stop blocking the player for a moment so the swept gap is walkable.
func _open_gap() -> void:
	_pass_left = pass_through_time
	collision_mask = collision_mask & ~2
	collision_layer = 0


func _physics_process(delta: float) -> void:
	if _pass_left > 0.0:
		_pass_left -= delta
		if _pass_left <= 0.0 and is_alive():
			collision_layer = 4
			collision_mask = 7
	if _rest_left > 0.0:
		_rest_left -= delta
		_attack_cooldown = maxf(_attack_cooldown, _rest_left)
	var was_attack := state == &"attack"
	super._physics_process(delta)
	if was_attack and state != &"attack":
		_rest_left = bite_rest


func _chase(delta: float) -> Vector3:
	strike_phase = &""
	var base := _chase_core(delta)
	if not uses_strike() or target == null:
		return base
	return _spaced(base)


## D54-FEEL spacing on top of the chase: shoulder-width separation from other xenos, side fill for
## xenos without an attack token, and a cap on how hard a body may press into the marine.
func _spaced(base: Vector3) -> Vector3:
	var to_target := target.global_position - global_position
	to_target.y = 0.0
	var dist := to_target.length()
	var toward := to_target / maxf(dist, 0.001)
	var push := Vector3.ZERO
	var width := _strike_number(&"v2.d54.xeno_shoulder", shoulder_width)
	var crowd_side := 0.0
	var blocked: Array[Vector3] = []
	for node in get_tree().get_nodes_in_group(&"xeno"):
		var mate := node as XenoEnemy
		if mate == null or mate == self or not mate.is_alive():
			continue
		var away := global_position - mate.global_position
		away.y = 0.0
		var d := away.length()
		if d < width and d > 0.001:
			push += away / d * (1.0 - d / width)
			blocked.append(-away / d)
		if d < support_distance * 1.6:
			crowd_side += signf(toward.cross(Vector3.UP).dot(-away))
	var motion := base
	var tokens := AttackTokens.find(self)
	var free_token := tokens == null or tokens.holders(data.token_kind).size() < int(tokens.capacity.get(data.token_kind, 1))
	var front_row := _has_token or (free_token and _attack_cooldown <= 0.0)
	if not front_row and dist < support_distance + 0.6 and dist > 0.01:
		# Back row: hold support distance and slide around the marine toward the emptier side.
		var tangent := toward.cross(Vector3.UP) * (-1.0 if crowd_side > 0.0 else 1.0)
		var radial := toward * clampf((dist - support_distance) * 3.0, -1.0, 1.0)
		motion = (tangent * 0.7 + radial) * data.move_speed * 0.55
	var desired := _without_closing(motion, blocked) + push * separation_speed
	if dist < 0.38 + 0.4 + 0.25:
		var press := desired.dot(toward)
		if press > contact_push_speed:
			desired -= toward * (press - contact_push_speed)
	desired.y = 0.0
	return desired


## Drop the velocity component that would close in on a packmate already inside shoulder width.
static func _without_closing(velocity_xz: Vector3, toward_mates: Array[Vector3]) -> Vector3:
	var v := velocity_xz
	for dir: Vector3 in toward_mates:
		var closing := v.dot(dir)
		if closing > 0.0:
			v -= dir * closing
	return v


func _chase_core(delta: float) -> Vector3:
	# Too close to the marine (under the gun, beside the camera): back off to keep_distance.
	if target != null and state == &"chase":
		var away := global_position - target.global_position
		away.y = 0.0
		if away.length() < keep_distance * 0.8 and away.length() > 0.01:
			_face_target(delta)
			return away.normalized() * data.move_speed * 0.6
	if flanker and flank_point != Vector3.INF and target != null:
		var to_flank := flank_point - global_position
		to_flank.y = 0.0
		# Leave the flank once close to it or once the marine is already within reach.
		if to_flank.length() < 1.5 or _target_distance() < 4.0:
			flank_point = Vector3.INF
		else:
			_repath -= delta
			if _repath <= 0.0:
				_repath = repath_interval
				agent.target_position = flank_point
			var next := agent.get_next_path_position()
			var dir := next - global_position
			dir.y = 0.0
			if dir.length() < 0.05:
				dir = to_flank
			dir = dir.normalized()
			_face_dir(dir, delta)
			return dir * data.move_speed
	return super._chase(delta)


func is_executable() -> bool:
	# Glory kill (§17.1): staggered (chainsword survivor, blocked, shoved), vulnerable, in a
	# finisher window, or at <= 30 % health.
	if not is_alive() or state == &"executed":
		return false
	return state == &"stagger" or is_vulnerable() or finisher_window_open() \
		or health <= data.max_health * glory_health_fraction


func finisher_kind() -> StringName:
	return &"glory"


## Make this xeno a charged-pounce biter (checks and scripted encounters).
func set_charger(value: bool) -> void:
	charger = value


## Deterministic charged-pounce roll for an instance name (restarts repeat the same chargers).
static func rolls_charger(instance_name: String, ratio: float) -> bool:
	var roll := RandomNumberGenerator.new()
	roll.seed = hash("charge|%s" % instance_name)
	return roll.randf() < ratio


func _set_state(next: StringName) -> void:
	var was := state
	super._set_state(next)
	if next == &"windup" and was != &"windup":
		if charger:
			windup_time = charge_windup
			telegraph(&"parry", charge_windup)
		elif uses_strike():
			windup_time = _strike_number(&"v2.d54.xeno_windup", strike_windup)
	if next == &"attack":
		_strike_prev_angle = INF
		_whiffed = false


## The D54 three-stage strike applies to the plain Xeno scene script only; spitters, bloaters,
## winged, raiders and the training drills keep their own attack timing.
func uses_strike() -> bool:
	var script := get_script() as Script
	return script != null and script.resource_path == "res://game/v2/enemies/xeno.gd"


func _strike_number(key: StringName, fallback: float) -> float:
	var tuning_script: Script = load("res://game/v2/v2_tuning.gd") as Script
	return float(tuning_script.call(&"number", self, key, fallback))


func _windup_seconds() -> float:
	return windup_time if windup_time > 0.0 else data.attack_windup


## Windup: track the marine until the lock, then turn at most strike_lock_turn_deg per second so
## a marine who reads the coil and strafes early leaves the strike line.
func _windup_tick(delta: float) -> void:
	if not uses_strike():
		super._windup_tick(delta)
		return
	strike_phase = &"windup"
	strike_progress = clampf(_state_time / maxf(_windup_seconds(), 0.01), 0.0, 1.0)
	if strike_progress < strike_lock_fraction:
		# Plant and square the shoulders on the marine quickly (twice the chase turn rate).
		if target != null:
			var to := target.global_position - global_position
			to.y = 0.0
			if to.length() > 0.01:
				rotation.y = lerp_angle(rotation.y, atan2(-to.x, -to.z), clampf(data.turn_speed * 2.0 * delta, 0.0, 1.0))
	else:
		_face_target_limited(delta)


func _face_target_limited(delta: float) -> void:
	if target == null:
		return
	var to := target.global_position - global_position
	to.y = 0.0
	if to.length() < 0.01:
		return
	var want := atan2(-to.x, -to.z)
	var max_step := deg_to_rad(_strike_number(&"v2.d54.xeno_lock_turn", strike_lock_turn_deg)) * delta
	rotation.y += clampf(wrapf(want - rotation.y, -PI, PI), -max_step, max_step)


## Strike: the body shifts forward along the locked line, the claw sweeps from the right side
## across the front between strike_window_start and _end, and only a marine inside the swept slice
## (and within reach) is hit. A miss plays the longer whiff recovery.
func _attack_tick(delta: float) -> Vector3:
	if not uses_strike():
		return super._attack_tick(delta)
	var t := _state_time
	strike_phase = &"strike" if t < strike_window_end else &"recover"
	strike_progress = clampf(t / maxf(strike_window_end, 0.01), 0.0, 1.0) if strike_phase == &"strike" \
		else clampf((t - strike_window_end) / maxf(_attack_recover_time() - strike_window_end, 0.01), 0.0, 1.0)
	_face_target_limited(delta)
	var desired := Vector3.ZERO
	if t < strike_lunge_time:
		desired = -global_basis.z * (strike_lunge / maxf(strike_lunge_time, 0.01))
	if not _hit_done and t >= strike_window_start and target != null:
		var k := clampf((t - strike_window_start) / maxf(strike_window_end - strike_window_start, 0.01), 0.0, 1.0)
		var claw := deg_to_rad(strike_half_angle) * (1.0 - 2.0 * k)
		var prev := deg_to_rad(strike_half_angle) if _strike_prev_angle == INF else _strike_prev_angle
		_strike_prev_angle = claw
		var lo := minf(prev, claw)
		var hi := maxf(prev, claw)
		if _claw_hits(target.global_position, lo, hi):
			_hit_done = true
			_try_hit(data.attack_damage, INF)
		elif target.defence_enabled and target.is_dodging() and target.dodge_invulnerable() \
				and _claw_hits(target.dodge_start_position, lo, hi):
			# The claw crosses the spot the marine dodged out of during his i-frames: an evaded
			# attack (dodge / perfect dodge cues), resolved by the player's defence.
			_hit_done = true
			_try_hit(data.attack_damage, INF)
		elif t >= strike_window_end:
			_hit_done = true
			_whiffed = true
		if _hit_done and _telegraph_kind != &"":
			end_telegraph()
	return desired


## True when a body at `point` overlaps the claw slice [lo, hi] (radians, + = xeno's right).
func _claw_hits(point: Vector3, lo: float, hi: float) -> bool:
	var local := global_basis.inverse() * (point - global_position)
	var dist := Vector2(local.x, local.z).length()
	if dist > strike_reach + strike_target_radius:
		return false
	var angle := atan2(local.x, -local.z)
	var margin := asin(clampf(strike_target_radius / maxf(dist, 0.01), 0.0, 1.0))
	return angle >= lo - margin and angle <= hi + margin


func _attack_recover_time() -> float:
	if not uses_strike():
		return super._attack_recover_time()
	return data.attack_recover + strike_window_end + (whiff_recover if _whiffed else 0.0)


## V2-XENO clip timing (docs/execution/V2-ART.md): `slap` thrusts at 0.6-0.7 s, so it plays at
## ~2x to land inside windup 0.35 s + attack; `lunge` is a 2 s leap squeezed into the 0.4 s lunge
## state; `chase` is authored at ~4.5 m/s for the 5.2 m/s move speed.
@export var clip_speeds: Dictionary = {
	&"chase": 1.15, &"slap": 2.0, &"hit_front": 1.8, &"lunge": 2.4, &"idle": 1.0,
}


func _play_state_anim(next: StringName) -> void:
	match next:
		&"idle":
			_play(&"idle", float(clip_speeds.get(&"idle", 1.0)))
		&"chase":
			_play(&"chase", float(clip_speeds.get(&"chase", 1.15)))
		&"windup":
			# The charged pounce stretches the same bite over its longer windup.
			var stretch := 0.35 / maxf(charge_windup, 0.1) if charger else 1.0
			_play(&"slap", float(clip_speeds.get(&"slap", 2.0)) * stretch)
		&"stagger":
			_play(&"hit_front", float(clip_speeds.get(&"hit_front", 1.8)))
		&"lunge":
			_play(&"lunge", float(clip_speeds.get(&"lunge", 2.4)))
		_:
			super._play_state_anim(next)


func passing_through() -> bool:
	return _pass_left > 0.0
