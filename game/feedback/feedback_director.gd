class_name FeedbackDirector
extends Node
## Executes hit feedback by tier (research.md §4.2): target-only freeze, global hit-stop and slow
## motion, directional camera kick, shake and execution punch-in. Subscribes to CombatEvents only;
## never changes damage, health or other gameplay results. Time effects count unscaled frame time
## (delta / time_scale) so they end on schedule even while the game runs slowed.
## FEEL-02 applies a per-weapon profile on top of the tier table, so one tier reads differently for
## the axe, Glock, AK and MP-133, and caps repeated camera/time feedback under automatic fire.

@export var tiers: FeedbackTiers = preload("res://game/data/feedback_tiers.tres")
## Per-weapon overrides on top of the tier table (FEEL-02); unknown weapon ids keep the table.
@export var weapon_feels: WeaponFeels = preload("res://game/feedback/weapon_feels.tres")
## Global strength of camera motion (settings slider, 0 disables kicks and shakes).
@export_range(0.0, 1.0) var camera_strength: float = 1.0
## Minimum real seconds between two global time effects (unscaled clock). Rapid kills cannot chain
## hit-stops or slow motion; a target-only freeze is unaffected.
@export_range(0.0, 1.0, 0.01) var time_effect_min_interval: float = 0.18

var camera: Camera3D
var field_mode: bool = false
## Last time-scale effect, for checks: {"tier": int, "kind": "slowmo"|"hitstop", "scale": float}.
var last_time_effect: Dictionary = {}
## Last hit feel after the weapon profile, for checks:
## {"weapon": String, "tier": int, "freeze": float, "kick": float, "roll": float, "burst": bool}.
var last_hit_feel: Dictionary = {}
## Global time effects actually applied since the last reset (checks the interval cap).
var time_effects_applied: int = 0
## Last world cue handled, for checks: {"kind": String, "distance": float, "amplitude": float}.
var last_cue: Dictionary = {}
var _time_left: float = 0.0
var _clock: float = 0.0
var _last_time_at: float = -1000.0
var _last_burst_at: Dictionary = {} ## StringName -> seconds on the unscaled clock
var _shake_left: float = 0.0
var _shake_total: float = 0.0
var _shake_amp: float = 0.0
var _kick: Vector2 = Vector2.ZERO
var _fov_punch: float = 0.0
var _rng := RandomNumberGenerator.new()
## D-29 multi-kill: kills inside this window (unscaled seconds) count as one burst.
@export_range(0.05, 1.0, 0.01) var multikill_window: float = 0.35
## Camera shake and FOV punch added per extra kill of the burst (capped at three extras).
@export_range(0.0, 1.0, 0.01) var multikill_shake: float = 0.22
@export_range(0.0, 4.0, 0.05) var multikill_fov: float = 1.2
var _kill_times: Array[float] = []
## Largest burst since reset (checks) and how many multi-kill punches ran.
var best_multikill: int = 0
var multikills_triggered: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.seed = 99
	CombatEvents.hit_landed.connect(_on_hit)
	CombatEvents.enemy_killed.connect(_on_enemy_killed_burst)
	CombatEvents.enemy_cue.connect(_on_enemy_cue)
	CombatEvents.explosion.connect(_on_explosion)
	CombatEvents.player_damaged.connect(_on_player_damaged)
	CombatEvents.overclock_started.connect(_on_overclock_started)
	CombatEvents.player_died.connect(func(_killer: StringName) -> void: reset())
	CombatEvents.level_started.connect(func(_id: StringName, _ch: int) -> void: reset())


func reset() -> void:
	Engine.time_scale = 1.0
	_time_left = 0.0
	_last_time_at = -1000.0
	_last_burst_at.clear()
	_kill_times.clear()
	best_multikill = 0
	multikills_triggered = 0
	_shake_left = 0.0
	_shake_total = 0.0
	_shake_amp = 0.0
	_kick = Vector2.ZERO
	_fov_punch = 0.0
	last_time_effect = {}
	last_hit_feel = {}
	time_effects_applied = 0
	last_cue = {}
	if _camera_alive():
		if field_mode:
			camera.field_pulse.clear()
		camera.set(&"feedback_kick", Vector2.ZERO)
		camera.set(&"punch_fov", 0.0)


## Two or more kills inside one short window (a rocket, a rail beam, a shotgun through a line)
## punch the camera harder than the sum of the single kills. Presentation only.
func _on_enemy_killed_burst(_enemy: Node3D, _info: HitInfo) -> void:
	_kill_times.append(_clock)
	while _kill_times.size() > 0 and _clock - _kill_times[0] > multikill_window:
		_kill_times.pop_front()
	var count: int = _kill_times.size()
	best_multikill = maxi(best_multikill, count)
	if count < 2 or not _camera_alive():
		return
	multikills_triggered += 1
	var extra: float = float(mini(count - 1, 3))
	_start_shake(0.35 + multikill_shake * extra, 0.18 + 0.05 * extra)
	_fov_punch = maxf(_fov_punch, multikill_fov * extra)


func _on_hit(info: HitInfo) -> void:
	var tier: int = clampi(info.tier, 1, 5)
	var profile: WeaponFeel = weapon_feels.profile_for(info.weapon_id) if weapon_feels != null else null
	var freeze: float = tiers.value(tiers.target_freeze, tier)
	var kick: float = tiers.value(tiers.camera_kick, tier)
	var shake: float = tiers.value(tiers.shake_amplitude, tier)
	var shake_time: float = tiers.value(tiers.shake_time, tier)
	var fov: float = tiers.value(tiers.fov_punch, tier)
	var roll: float = 0.0
	var refractory: float = 0.0
	if profile != null:
		freeze *= profile.freeze_scale
		kick = kick * profile.kick_scale + profile.kick_add
		shake *= profile.shake_scale
		fov += profile.fov_add
		roll = profile.contact_roll
		refractory = profile.burst_refractory
	# One swing or one shotgun blast gives one camera/screen/time burst. Every target still
	# freezes; only the shared feedback is deduplicated.
	var burst: bool = _burst_allowed(info.weapon_id, refractory)
	if freeze > 0.0 and info.target != null and info.target.has_method(&"hit_freeze"):
		info.target.call(&"hit_freeze", freeze)
	if tier == 2 and freeze > 0.0 and burst:
		# T2 freezes presentation too, but never the whole simulation clock.
		var effects := get_tree().get_first_node_in_group(&"effects_director")
		if effects != null and effects.has_method(&"hold"):
			effects.call(&"hold", freeze)
	if burst:
		var slowmo: float = tiers.value(tiers.slowmo_time, tier)
		var hitstop: float = tiers.value(tiers.global_freeze, tier)
		if slowmo > 0.0:
			_apply_time_scale(tiers.slowmo_scale, slowmo, tier, "slowmo")
		elif hitstop > 0.0:
			_apply_time_scale(0.05, hitstop, tier, "hitstop")
		if field_mode and _camera_alive():
			if info.is_melee:
				camera.field_pulse.request(Vector2(-1.0, 0.28), 0.34, 0.14)
			elif info.killed:
				camera.field_pulse.request(Vector2.UP, 0.19, 0.12)
		else:
			_kick_camera(info.direction, kick)
		if profile != null and profile.kick_cap > 0.0:
			_kick = _kick.limit_length(deg_to_rad(profile.kick_cap))
		if not field_mode:
			_start_shake(shake, shake_time)
		_fov_punch = maxf(_fov_punch, fov)
		_contact_roll(info.direction, roll)
	last_hit_feel = {
		"weapon": String(info.weapon_id), "tier": tier, "freeze": freeze,
		"kick": kick, "roll": roll, "burst": burst,
	}


## True when this weapon may start a new shared burst; records the burst start time.
func _burst_allowed(weapon_id: StringName, refractory: float) -> bool:
	if refractory <= 0.0:
		return true
	var last: float = float(_last_burst_at.get(weapon_id, -1000.0))
	if _clock - last < refractory:
		return false
	_last_burst_at[weapon_id] = _clock
	return true


## Colossus footfall: a small, distance-scaled camera shake (design.md enemy_cue).
func _on_enemy_cue(enemy: Node3D, cue: StringName) -> void:
	if cue != &"heavy_step" or enemy == null or not _camera_alive() or camera_strength <= 0.0:
		return
	var dist := camera.global_position.distance_to(enemy.global_position)
	if dist > 18.0:
		return
	var falloff := clampf(1.0 - dist / 18.0, 0.0, 1.0)
	var amplitude := 0.55 * falloff
	var seconds := 0.12 + 0.06 * falloff
	_start_shake(amplitude, seconds)
	last_cue = {"kind": "heavy_step", "distance": dist, "amplitude": amplitude}


## Explosion: distance-scaled shake plus the tier-4 slow motion; no global hit-stop.
func _on_explosion(position: Vector3, radius: float) -> void:
	if not _camera_alive():
		return
	var dist := camera.global_position.distance_to(position)
	var reach := maxf(radius, 1.0) + 4.0
	if dist > reach:
		return
	var falloff := clampf(1.0 - dist / reach, 0.0, 1.0)
	var amplitude := tiers.value(tiers.shake_amplitude, 4) * falloff
	if field_mode:
		var away: Vector3 = camera.global_basis.inverse() * (camera.global_position - position)
		camera.field_pulse.request(Vector2(away.x, -absf(away.z) - 0.1), 0.55 * falloff, 0.21)
		last_cue = {"kind": "explosion", "distance": dist, "amplitude": 0.55 * falloff}
		return
	_start_shake(amplitude, tiers.value(tiers.shake_time, 4))
	_apply_time_scale(tiers.slowmo_scale, tiers.value(tiers.slowmo_time, 4), 4, "slowmo")
	last_cue = {"kind": "explosion", "distance": dist, "amplitude": amplitude}


func _on_player_damaged(amount: float, from_direction: Vector3, _source: StringName) -> void:
	if field_mode and _camera_alive():
		var wearer: Node = get_node_or_null("../Player")
		var broken: bool = wearer != null and wearer.shell_broken
		if broken or (amount >= 15.0 and not from_direction.is_zero_approx()):
			var local: Vector3 = camera.global_basis.inverse() * from_direction
			camera.field_pulse.request(Vector2(-local.x * 0.28, -1.0), 0.60 if broken else 0.28, 0.17)
		return
	# Being hit shoves the view away from the attacker, scaled by damage.
	_kick_camera(-from_direction, clampf(amount / 12.0, 0.3, 2.0))
	_start_shake(clampf(amount / 30.0, 0.15, 0.8), 0.18)


func _on_overclock_started() -> void:
	_apply_time_scale(0.05, tiers.overclock_freeze, 5, "hitstop", true)


func _apply_time_scale(scale: float, seconds: float, tier: int, kind: String, force: bool = false) -> void:
	if seconds <= 0.0:
		return
	if not force and _clock - _last_time_at < time_effect_min_interval:
		return
	_last_time_at = _clock
	time_effects_applied += 1
	Engine.time_scale = minf(Engine.time_scale, scale)
	_time_left = maxf(_time_left, seconds)
	last_time_effect = {"tier": tier, "kind": kind, "scale": scale, "seconds": seconds}


## Presentation hook for other feedback nodes (D47 V2 kill feel): a small directional camera
## push that composes with this director's own per-frame kick writer instead of overwriting it.
func kick(direction: Vector3, degrees: float) -> void:
	_kick_camera(direction, degrees)


## Presentation hook for other feedback nodes (D47 V2 kill feel): camera shake only.
func shake_for(amplitude: float, seconds: float) -> void:
	_start_shake(amplitude, seconds)


## Live camera push vector before the next per-frame spring write (presentation checks).
func active_kick() -> Vector2:
	return _kick


## Push the camera along the hit direction (seen from the camera).
func _kick_camera(direction: Vector3, degrees: float) -> void:
	if degrees <= 0.0 or camera_strength <= 0.0 or not _camera_alive():
		return
	var local := camera.global_basis.inverse() * direction
	if field_mode:
		camera.field_pulse.request(Vector2(-local.x, 0.48), degrees * 0.46, 0.14)
		return
	_kick += Vector2(-local.x, absf(local.z) * 0.5 + 0.3).normalized() * deg_to_rad(degrees) * camera_strength


## Directional contact roll on the camera's faster spring; 0 does nothing. Respects the slider.
func _contact_roll(direction: Vector3, degrees: float) -> void:
	if degrees <= 0.0 or camera_strength <= 0.0 or not _camera_alive():
		return
	if not camera.has_method(&"add_roll_kick"):
		return
	var side: float = 1.0
	if direction.length_squared() > 1e-4:
		var local := camera.global_basis.inverse() * direction
		side = -1.0 if local.x >= 0.0 else 1.0
	camera.call(&"add_roll_kick", side * degrees * camera_strength, 320.0, 30.0)


## The camera belongs to the current player; a level restart can free it before this resets.
func _camera_alive() -> bool:
	if camera != null and is_instance_valid(camera):
		return true
	camera = null
	return false


func _start_shake(amplitude: float, seconds: float) -> void:
	if amplitude <= 0.0 or seconds <= 0.0 or camera_strength <= 0.0:
		return
	if field_mode and _camera_alive():
		camera.field_pulse.request(Vector2.DOWN, minf(0.32, amplitude * 0.36), seconds)
		return
	_shake_amp = maxf(_shake_amp if _shake_left > 0.0 else 0.0, amplitude * camera_strength)
	_shake_left = maxf(_shake_left, seconds)
	_shake_total = maxf(_shake_left, 0.01)


func _process(delta: float) -> void:
	# Use unscaled time so effects end on schedule during slow motion.
	var real_delta := delta / maxf(Engine.time_scale, 0.001)
	_clock += real_delta
	if _time_left > 0.0:
		_time_left -= real_delta
		if _time_left <= 0.0:
			_time_left = 0.0
			Engine.time_scale = 1.0
	if not _camera_alive():
		return
	_kick = _kick.lerp(Vector2.ZERO, clampf(real_delta * 14.0, 0.0, 1.0))
	var shake := Vector2.ZERO
	if _shake_left > 0.0:
		_shake_left -= real_delta
		var k := clampf(_shake_left / _shake_total, 0.0, 1.0)
		shake = Vector2(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1)) * deg_to_rad(_shake_amp) * k
	camera.set(&"feedback_kick", Vector2(_kick.x + shake.x, _kick.y + shake.y))
	_fov_punch = move_toward(_fov_punch, 0.0, real_delta * 30.0)
	camera.set(&"punch_fov", 0.0 if field_mode else _fov_punch)
