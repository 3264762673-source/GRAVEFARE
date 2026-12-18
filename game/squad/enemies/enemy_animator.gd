class_name EnemyAnimator
extends Node
## Drives the formal model's AnimationPlayer from SquadEnemy state (presentation only; it never
## changes gameplay timing). Locomotion: idle / move by horizontal speed, move playback scaled by
## speed / `move_reference_speed` (the clip's planted-foot ground speed) so feet do not slide.
## Wind-ups follow EnemyClipCue entries (telegraph end = clip impact frame); attacks continue the
## cue or play its attack clip; stagger and light hits play only the first `hit_section` seconds
## of the hit clip and never interrupt a wind-up or attack.
## The enemy calls on_state() on every state change, on_hit() on non-lethal hits and tick()
## every physics frame.

const LOCO_STATES: Array[StringName] = [&"idle", &"chase"]

@export var player_path: NodePath = ^"../Model/AnimationPlayer"
@export var idle_clip: StringName = &"clips/idle"
@export var move_clip: StringName = &"clips/move"
@export var hit_clip: StringName = &"clips/hit"
## Ground speed (m/s) the move clip shows at 1x.
@export var move_reference_speed: float = 1.0
@export var move_min_scale: float = 0.5
@export var move_max_scale: float = 5.0
## Horizontal speed below which the idle clip plays (with 0.1 m/s hysteresis).
@export var idle_below_speed: float = 0.4
@export var hit_flinch: bool = true
## Seconds of the hit clip that play (humanoid hit reactions are 1.6 s long).
@export var hit_section: float = 0.4
## Minimum seconds between light-hit flinches while moving.
@export var hit_cooldown: float = 1.2
## SQ-VFX2 (D-35 §2.4): light flinches are short (<= `light_hit_max` s, in place) and may replay
## after at most `light_hit_gap` s, whatever the scene's older hit_cooldown says.
@export var light_hit_max: float = 0.3
@export var light_hit_gap: float = 0.35
## Stagger lean: the model tips back by `stagger_lean_deg` and returns over `stagger_lean_time`.
@export var stagger_lean_deg: float = 16.0
@export var stagger_lean_time: float = 0.25
@export var blend_time: float = 0.15
## Used for wind-ups without a cue: the clip is stretched over the telegraph.
@export var default_windup_clip: StringName = &"clips/windup"
@export var default_attack_clip: StringName = &"clips/attack"
@export var cues: Array[EnemyClipCue] = []

var player: AnimationPlayer
## Cue of the running wind-up / attack (null for defaults and locomotion).
var current_cue: EnemyClipCue
## &"loco", &"cue" or &"hit".
var mode: StringName = &"loco"
## Clip time where the running wind-up reaches the telegraph end (tests compare against it).
var expected_impact: float = -1.0
var expected_clip: StringName = &""
## Snapshot taken when a wind-up hands over to the attack: {clip, position, expected_clip,
## expected_impact, speed}. Checks compare position with expected_impact (telegraph sync).
var windup_report: Dictionary = {}

var _hit_left: float = 0.0
var _hit_cd: float = 0.0
var _moving: bool = false
var _cue_by_attack: Dictionary[StringName, EnemyClipCue] = {}
## Light flinches started (checks count replays).
var flinch_count: int = 0
## Seconds left of the stagger lean; the lean angle (radians) currently applied.
var lean_left: float = 0.0
var lean_angle: float = 0.0
var _model: Node3D
var _model_rest_x: float = 0.0


func _ready() -> void:
	player = get_node_or_null(player_path) as AnimationPlayer
	_model = get_parent().get_node_or_null(^"Model") as Node3D if get_parent() != null else null
	if _model != null:
		_model_rest_x = _model.rotation.x
	for cue: EnemyClipCue in cues:
		if cue != null:
			_cue_by_attack[cue.attack] = cue


func cue_for(attack: StringName) -> EnemyClipCue:
	return _cue_by_attack.get(attack, null)


func on_state(state: StringName, attack: StringName, duration: float, active: float) -> void:
	if player == null:
		return
	match state:
		&"idle", &"chase":
			if mode != &"hit":
				_play_loco(true)
		&"windup":
			_play_windup(attack, duration)
		&"attack":
			# A wind-up section that ends exactly at the telegraph end has already finished, so
			# read the assigned clip and its last position.
			if player.assigned_animation != &"":
				windup_report = {"clip": StringName(player.assigned_animation), "position": player.current_animation_position,
						"expected_clip": expected_clip, "expected_impact": expected_impact, "speed": player.speed_scale}
			_play_attack(attack, active)
		&"recover":
			pass
		&"stagger":
			_play_hit(true)
			_start_lean()
		&"dead":
			_set_lean(0.0)
			lean_left = 0.0
		_:
			# Custom boss states (phase_shift, landing) use a cue named after the state.
			if cue_for(state) != null:
				_play_windup(state, duration)


func on_hit(state: StringName) -> void:
	if player == null or not hit_flinch or _hit_cd > 0.0 or not LOCO_STATES.has(state):
		return
	_play_hit(false)


func tick(delta: float, horizontal_speed: float, state: StringName) -> void:
	_tick_lean(delta)
	if player == null:
		return
	_hit_cd = maxf(0.0, _hit_cd - delta)
	if mode == &"hit":
		_hit_left -= delta
		if _hit_left <= 0.0:
			mode = &"loco"
			if LOCO_STATES.has(state):
				_play_loco(true)
		return
	if mode != &"loco" or not LOCO_STATES.has(state):
		return
	var moving: bool = horizontal_speed > (idle_below_speed - 0.1 if _moving else idle_below_speed)
	if moving != _moving:
		_moving = moving
		_play_loco(false)
	if _moving:
		player.speed_scale = clampf(horizontal_speed / maxf(0.01, move_reference_speed), move_min_scale, move_max_scale)


## Playback multiplier the move clip needs at `speed` m/s.
func move_scale_for(speed: float) -> float:
	return clampf(speed / maxf(0.01, move_reference_speed), move_min_scale, move_max_scale)


func _play_loco(force: bool) -> void:
	mode = &"loco"
	current_cue = null
	var clip: StringName = move_clip if _moving else idle_clip
	if not player.has_animation(clip):
		return
	if force or player.current_animation != clip:
		player.play(clip, blend_time)
	if not _moving:
		player.speed_scale = 1.0


func _play_windup(attack: StringName, duration: float) -> void:
	var cue: EnemyClipCue = cue_for(attack)
	current_cue = cue
	mode = &"cue"
	var clip: StringName = cue.clip if cue != null else default_windup_clip
	if not player.has_animation(clip):
		expected_clip = &""
		expected_impact = -1.0
		return
	var length: float = player.get_animation(clip).length
	var from: float = clampf(cue.windup_from, 0.0, length) if cue != null else 0.0
	var impact: float = length
	if cue != null and cue.impact_at >= 0.0:
		impact = minf(cue.impact_at, length)
	expected_clip = clip
	expected_impact = impact
	_start(clip, from, -1.0, blend_time)
	player.speed_scale = (impact - from) / duration if duration > 0.01 and impact > from else 1.0


func _play_attack(attack: StringName, active: float) -> void:
	var cue: EnemyClipCue = cue_for(attack)
	mode = &"cue"
	if cue != null and cue.attack_clip != &"" and player.has_animation(cue.attack_clip):
		var anim: Animation = player.get_animation(cue.attack_clip)
		var to: float = cue.attack_to if cue.attack_to > cue.attack_from else anim.length
		_start(cue.attack_clip, cue.attack_from, to, 0.08)
		player.speed_scale = (to - cue.attack_from) / active if cue.attack_fit_active and active > 0.01 else cue.attack_speed
		return
	if cue != null:
		player.speed_scale = cue.follow_speed
		return
	if player.has_animation(default_attack_clip):
		_start(default_attack_clip, 0.0, -1.0, 0.05)
		player.speed_scale = 1.0


## Light flinch (`heavy` false): first min(hit_section, light_hit_max) s, replay gap light_hit_gap.
## Stagger (`heavy` true): the full hit_section, plus the lean.
func _play_hit(heavy: bool = false) -> void:
	if not player.has_animation(hit_clip):
		return
	var length: float = player.get_animation(hit_clip).length
	var section: float = hit_section if heavy else minf(hit_section, light_hit_max)
	mode = &"hit"
	current_cue = null
	_hit_left = minf(section, length)
	_hit_cd = minf(hit_cooldown, light_hit_gap)
	if not heavy:
		flinch_count += 1
	_start(hit_clip, 0.0, minf(section + 0.05, length), 0.06)
	player.speed_scale = 1.0


## Stagger lean on the model root (procedural; works with or without a hit clip).
func _start_lean() -> void:
	if _model == null:
		return
	lean_left = stagger_lean_time
	_set_lean(deg_to_rad(stagger_lean_deg) * (1.0 if player != null and player.has_animation(hit_clip) else 1.25))


func _tick_lean(delta: float) -> void:
	if lean_left <= 0.0:
		return
	lean_left = maxf(0.0, lean_left - delta)
	var k: float = lean_left / maxf(stagger_lean_time, 0.001)
	# Snap back quickly, settle softly.
	_set_lean(deg_to_rad(stagger_lean_deg) * k * k)


func _set_lean(angle: float) -> void:
	lean_angle = angle
	if _model != null and is_instance_valid(_model):
		_model.rotation.x = _model_rest_x - angle


## play_section() keeps the position when the same clip is already playing; seek restarts it.
func _start(clip: StringName, from: float, to: float, blend: float) -> void:
	var length: float = player.get_animation(clip).length
	var end_time: float = to if to > from else -1.0
	player.play_section(clip, from, end_time, blend)
	player.seek(clampf(from, 0.0, length), true)


# --- Hit-stop (SQ-FEEL) ------------------------------------------------------------------------

var _feel_frozen: bool = false
var _feel_speed: float = 1.0


## Hit-stop hold from SquadEnemy.hit_freeze: playback speed 0 while frozen, the saved speed back
## afterwards. Calling it again while frozen re-saves a speed the animator wrote in between (a hit
## or stagger clip started during the freeze), so the clip still waits for the freeze to end; a
## speed written just before the release (a telegraphed wind-up) is kept, not overwritten.
func set_frozen(on: bool) -> void:
	if player == null:
		return
	if on:
		if not _feel_frozen or not is_zero_approx(player.speed_scale):
			_feel_speed = player.speed_scale
		_feel_frozen = true
		player.speed_scale = 0.0
	elif _feel_frozen:
		_feel_frozen = false
		if is_zero_approx(player.speed_scale):
			player.speed_scale = _feel_speed


## True while a hit-stop holds the clip.
func is_frozen() -> bool:
	return _feel_frozen
