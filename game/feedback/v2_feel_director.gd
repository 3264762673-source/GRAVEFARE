class_name V2FeelDirector
extends Node
## V2-only kill feel (D47-FEEL): a short hit-stop on elite kills / executions, a little camera
## kick, a low impact cue, a kill-count streak with a HUD callout and a raised kill cue, one
## 0.12 s final-kill slow motion per run, and one extra layer of the existing gore effects on
## elites and executions.
##
## Presentation only. It subscribes to CombatEvents and never writes damage, health, ammo,
## wave counts or any other gameplay state. The streak counter lives here, not in GameState.
## The V2 HUD creates it, so classic M1 play (V2 HUD hidden) never runs this feedback.

const STREAK_STEP: int = 10
const ELITE_HITSTOP: float = 0.05
const EXECUTION_HITSTOP: float = 0.05
const STREAK_HITSTOP: float = 0.03
const FINAL_SLOWMO_SECONDS: float = 0.12
const FINAL_SLOWMO_SCALE: float = 0.2
## A last-enemy slow motion only makes sense after a real fight, not on the first lone prop.
const FINAL_MIN_KILLS: int = 3

## D48-AUDIO: physical contact clips (CC0-1.0) recalled for V2 feedback. They live outside
## the shared SfxLibrary, so this node owns small local voice pools and plays them directly.
const D48_DIR: String = "res://audio/field_takes"
const CONTACTS := {&"execution_impact": "body1", &"mk2_core": "seat"}
const D48_FALLBACKS: Dictionary = {
	&"execution_impact": &"hit_flesh_heavy",
	&"streak_10": &"kill_confirm",
	&"mk2_core": &"pickup_treasure",
}
const D48_MAX_VOICES: int = 4
## A rebuilt V2Hall may call play_armor_core on top of the pickup event; one cue per window.
const ARMOR_CORE_DEDUPE_MS: int = 500

@export_range(0.02, 0.1, 0.001) var elite_hitstop: float = ELITE_HITSTOP
@export_range(0.0, 2.0, 0.05) var elite_kick: float = 0.7
@export_range(0.02, 0.1, 0.001) var execution_hitstop: float = EXECUTION_HITSTOP
@export_range(0.0, 2.0, 0.05) var execution_kick: float = 0.8
## Contact inside the FinisherStage: the blade lands a few tenths after execution_started.
@export_range(0.02, 0.1, 0.001) var execution_contact_hitstop: float = 0.05
@export_range(0.01, 0.1, 0.001) var streak_hitstop: float = STREAK_HITSTOP
@export_range(0.05, 1.0, 0.01) var final_slowmo_seconds: float = FINAL_SLOWMO_SECONDS
@export_range(0.05, 1.0, 0.01) var final_slowmo_scale: float = FINAL_SLOWMO_SCALE
## Extra existing gore spray on elite kills / executions / execution contact.
@export var extra_gore: bool = true
## D48-AUDIO stream folder (checks override it to prove the missing-file fallback).
@export var d48_stream_dir: String = D48_DIR

## Kill streak counting (presentation-only; resets on a new level or the player's death).
var streak: int = 0
var best_streak: int = 0
var streak_events: int = 0
var elite_kills: int = 0
var executions: int = 0
var execution_contacts: int = 0
var final_slowmo_triggered: bool = false
## Time effects actually applied (checks) and the last one:
## {"kind": String, "scale": float, "seconds": float}; last_applied_scale survives the restore
## so checks can prove the stop was applied even after the clock is back at 1.0.
var time_effects_applied: int = 0
var last_time_effect: Dictionary = {}
var last_applied_scale: float = 1.0
## Last audio cue routed through AudioDirector: {"id": String, "tag": String, "pitch": float}.
var last_cue: Dictionary = {}
## Last camera push in degrees (checks that an elite kill or execution kicked the view).
var last_camera_kick: float = 0.0
## How many extra gore layers this node requested (checks).
var gore_layers: int = 0
## Tracked overclock state (read from the bus only; another presentation layer owns the screen).
var overclock_active: bool = false
var last_damage: Dictionary = {}

## D48-AUDIO counters/last record for checks. `d48_play_counts` counts delivered requests,
## `d48_fallbacks` counts missing-stream substitutions, `d48_skipped` counts inactive skips.
var d48_played: int = 0
var d48_fallbacks: int = 0
var d48_skipped: int = 0
var d48_play_counts: Dictionary = {}
var last_d48_cue: Dictionary = {}
var last_d48_fallback: Dictionary = {}
var d48_audio_active: bool = false

var _d48_cache: Dictionary = {}
var _d48_flat: Array[AudioStreamPlayer] = []
var _d48_spatial: Array[AudioStreamPlayer3D] = []
var _d48_next_flat: int = 0
var _d48_next_spatial: int = 0
var _last_mk2_msec: int = -100000

var _kills: int = 0
var _final_done: bool = false
var _pending_final: bool = false
var _time_left: float = 0.0
var _applied_scale: float = 1.0
var _resume_scale: float = 1.0
var _resume_dodge: bool = false
var _has_time_effect: bool = false
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	add_to_group(&"v2_feel")
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.seed = 47
	d48_audio_active = DisplayServer.get_name() != "headless" and AudioServer.get_driver_name() != "Dummy"
	CombatEvents.enemy_killed.connect(_on_enemy_killed)
	CombatEvents.execution_started.connect(_on_execution_started)
	CombatEvents.player_damaged.connect(_on_player_damaged)
	CombatEvents.overclock_started.connect(_on_overclock_started)
	CombatEvents.overclock_ended.connect(_on_overclock_ended)
	CombatEvents.pickup_collected.connect(_on_pickup_collected)
	CombatEvents.player_died.connect(func(_killer: StringName) -> void: reset())
	CombatEvents.level_started.connect(func(_id: StringName, _ch: int) -> void: reset())
	# D-50-PERF: prefetch the contact streams once, off the first execution / streak /
	# armour-core cue. `_d48_stream` only loads and caches; nothing is played here.
	_warm_d48_streams.call_deferred()


func _warm_d48_streams() -> void:
	for id: StringName in D48_FALLBACKS.keys():
		_d48_stream(id)


func _exit_tree() -> void:
	_release_time_effect()
	for player: AudioStreamPlayer in _d48_flat:
		if is_instance_valid(player):
			player.queue_free()
	for player: AudioStreamPlayer3D in _d48_spatial:
		if is_instance_valid(player):
			player.queue_free()
	_d48_flat.clear()
	_d48_spatial.clear()
	_d48_cache.clear()


## Clears the per-run counters and any time effect this node owns.
func reset() -> void:
	streak = 0
	best_streak = 0
	streak_events = 0
	elite_kills = 0
	executions = 0
	execution_contacts = 0
	final_slowmo_triggered = false
	time_effects_applied = 0
	last_time_effect = {}
	last_applied_scale = 1.0
	last_cue = {}
	last_camera_kick = 0.0
	gore_layers = 0
	last_damage = {}
	d48_played = 0
	d48_fallbacks = 0
	d48_skipped = 0
	d48_play_counts = {}
	last_d48_cue = {}
	last_d48_fallback = {}
	_last_mk2_msec = -100000
	_kills = 0
	_final_done = false
	_pending_final = false
	_release_time_effect()


## Presentation enabled only while the V2 HUD is on screen. Classic M1 keeps its own feedback.
func _active() -> bool:
	return visible_parent() != null


func visible_parent() -> Control:
	var parent := get_parent() as Control
	if parent != null and parent.visible:
		return parent
	return null


func _on_enemy_killed(enemy: Node3D, info: HitInfo) -> void:
	if not _active():
		return
	_kills += 1
	streak += 1
	best_streak = maxi(best_streak, streak)
	var elite: bool = enemy != null and is_instance_valid(enemy) and enemy.is_in_group(&"elite")
	if elite:
		elite_kills += 1
		_impact(elite_hitstop, "elite_kill")
		_kick(info.direction if info != null else Vector3.FORWARD, elite_kick)
		_play_cue(&"hit_flesh_heavy", _event_position(enemy, info), -2.0, 0.72, "elite_impact")
		_extra_gore(enemy, info, 1.0)
	if streak % STREAK_STEP == 0:
		_streak_cue()
	if not _pending_final:
		_pending_final = true
		_resolve_final_kill.call_deferred()


func _on_execution_started(enemy: Node3D) -> void:
	if not _active():
		return
	executions += 1
	execution_contacts = 0
	# The cinematic FinisherStage opens with its own 0.25 slow motion; adding a global stop here
	# would suppress it. Its blade contact below carries the 0.04-0.06 s hit-stop instead.
	if not _is_cinematic(enemy):
		_impact(execution_hitstop, "execution")
	var dir: Vector3 = (enemy.global_position - _player_position()).normalized() if _valid(enemy) else Vector3.FORWARD
	_kick(dir, execution_kick)
	_play_cue(&"hit_flesh_heavy", _event_position(enemy, null), -1.0, 0.68, "execution_impact")
	_extra_gore(enemy, null, 1.15)


## Called by FinisherStage contact frames (presentation hook; the stage owns its camera).
func execution_contact(enemy: Node3D, index: int) -> void:
	if not _active() or index != 1:
		return
	execution_contacts += 1
	_impact(execution_contact_hitstop, "execution_contact")
	_kick((enemy.global_position - _player_position()).normalized() if _valid(enemy) else Vector3.FORWARD, 0.5)
	_play_cue(&"hit_flesh_heavy", _event_position(enemy, null), 0.0, 0.62, "execution_contact_impact")
	play_d48_cue(&"execution_impact", _event_position(enemy, null), -1.0, 1.0, "execution_contact")
	_extra_gore(enemy, null, 1.3)


func _on_player_damaged(amount: float, _from_direction: Vector3, source: StringName) -> void:
	# Read-only record; the base FeedbackDirector owns the damage kick.
	last_damage = {"amount": amount, "source": String(source)}


func _on_overclock_started() -> void:
	# Another presentation layer owns the screen effect; this only tracks the state.
	overclock_active = true


func _on_overclock_ended() -> void:
	overclock_active = false


## D48-AUDIO: V2Hall's ArmorCore emits this pickup event on Mk.II grant. The live checked-in
## scene still carries the pre-D48 embedded script, so the bus event is the integration point;
## a rebuilt scene may also call play_armor_core directly and is deduped there.
func _on_pickup_collected(kind: StringName, _amount: int) -> void:
	if kind == &"armor_core":
		play_armor_core(_player_position())


## Plays the Mk.II armor-core cue once per grant. Returns true when a cue (or dedupe) was accepted.
func play_armor_core(at: Vector3 = Vector3.ZERO) -> bool:
	var now: int = Time.get_ticks_msec()
	if now - _last_mk2_msec < ARMOR_CORE_DEDUPE_MS:
		return true
	_last_mk2_msec = now
	return play_d48_cue(&"mk2_core", at, 0.0, 1.0, "armor_core")


## Every ten kills: 0.03 s hit-stop, "连杀 ×N" fading over 2 s, and the kill cue one step up.
func _streak_cue() -> void:
	streak_events += 1
	_impact(streak_hitstop, "streak")
	var steps: int = maxi(1, streak / STREAK_STEP)
	var pitch: float = pow(2.0, float(steps) / 12.0)
	_play_cue(&"kill_confirm", Vector3.ZERO, 1.0, pitch, "streak")
	# D48-AUDIO: the 10-streak confirmation sting sits on top of the existing kill cue.
	play_d48_cue(&"streak_10", Vector3.ZERO, 0.0, 1.0, "streak_10")
	var hud := get_tree().get_first_node_in_group(&"v2_hud")
	if hud != null and hud.has_method(&"show_streak"):
		hud.call(&"show_streak", streak)


## Last living enemy of the level / wave: one 0.12 s slow motion per run.
func _resolve_final_kill() -> void:
	_pending_final = false
	if not _active() or _final_done or _kills < FINAL_MIN_KILLS:
		return
	# Only a real V2 mission owns a final-enemy beat; the training room has no wave to close.
	if get_tree().get_first_node_in_group(&"v2_mission") == null:
		return
	var alive: int = 0
	for node: Node in get_tree().get_nodes_in_group(&"enemy"):
		if node.has_method(&"is_alive") and bool(node.call(&"is_alive")):
			alive += 1
	if alive > 0:
		return
	_final_done = true
	final_slowmo_triggered = true
	_begin_time_effect(final_slowmo_scale, final_slowmo_seconds, "final_kill")
	_kick(Vector3.FORWARD, 1.0)
	_play_cue(&"kill_confirm", Vector3.ZERO, 2.0, 0.84, "final")
	_play_cue(&"hit_flesh_heavy", Vector3.ZERO, -1.0, 0.55, "final_impact")


# ------------------------------------------------------------------ presentation helpers

func _impact(seconds: float, kind: String) -> void:
	_begin_time_effect(0.05, seconds, kind)


func _begin_time_effect(scale: float, seconds: float, kind: String) -> void:
	if seconds <= 0.0 or get_tree().paused or Engine.time_scale <= 0.0:
		return
	# The hit writer can finish between an elite kill and its deferred
	# final beat. A live timer alone does not imply ownership of the clock.
	var current: float = Engine.time_scale
	if not _has_time_effect or not is_equal_approx(current, _applied_scale):
		_release_time_effect()
		if current <= scale:
			return
		_resume_scale = current
		_resume_dodge = current < 1.0 and _dodge_active()
	_applied_scale = minf(current, scale)
	_has_time_effect = true
	Engine.time_scale = _applied_scale
	_time_left = maxf(_time_left, seconds)
	time_effects_applied += 1
	last_applied_scale = scale
	last_time_effect = {"kind": kind, "scale": scale, "seconds": seconds}


func _process(delta: float) -> void:
	if not _has_time_effect:
		return
	if get_tree().paused or not is_equal_approx(Engine.time_scale, _applied_scale):
		_release_time_effect()
		return
	# Unscaled frame time, so a 0.05 s stop ends after 0.05 real seconds even at 0.05 time scale.
	var real_delta: float = delta / maxf(Engine.time_scale, 0.001)
	_time_left -= real_delta
	if _time_left <= 0.0:
		_release_time_effect()


func _release_time_effect() -> void:
	if _has_time_effect and is_equal_approx(Engine.time_scale, _applied_scale):
		# The player's unscaled dodge timer keeps running during a hit.
		# It only restores the clock itself if it still owns the scale.
		Engine.time_scale = 1.0 if _resume_dodge and not _dodge_active() else _resume_scale
	_time_left = 0.0
	_has_time_effect = false
	_resume_scale = 1.0
	_resume_dodge = false
	_applied_scale = 1.0


func _dodge_active() -> bool:
	var wearer := _player()
	return wearer != null and wearer.get(&"defence_slowmo_active") == true


func _kick(direction: Vector3, degrees: float) -> void:
	last_camera_kick = maxf(last_camera_kick, degrees)
	var feedback := _feedback()
	if feedback != null and feedback.has_method(&"kick"):
		feedback.call(&"kick", direction, degrees)


## D48-AUDIO public entry: play a recorded contact from `d48_stream_dir`.
## Returns true only when the delivered stream was used. A missing/unloadable stream falls back
## to the existing library cue for that id (never silent) and is counted for checks.
func play_d48_cue(id: StringName, at: Vector3 = Vector3.ZERO, volume_db: float = 0.0,
		pitch: float = 1.0, tag: String = "") -> bool:
	var actor := _player() as FpsPlayer
	if not CONTACTS.has(id) or (actor != null and actor.field_mode) or not _active():
		d48_skipped += 1
		return false
	var stream: AudioStream = _d48_stream(id)
	if stream == null:
		d48_fallbacks += 1
		var fallback: StringName = D48_FALLBACKS.get(id, &"")
		if fallback != &"":
			_play_cue(fallback, at, volume_db, pitch, tag if tag != "" else String(id))
			last_d48_fallback = {"id": String(id), "fallback": String(fallback)}
		else:
			last_d48_fallback = {"id": String(id), "fallback": ""}
		return false
	var positional: bool = at.length_squared() > 0.0001
	if d48_audio_active:
		if positional:
			_start_d48_spatial(stream, at, volume_db, pitch)
		else:
			_start_d48_flat(stream, volume_db, pitch)
	d48_played += 1
	d48_play_counts[id] = int(d48_play_counts.get(id, 0)) + 1
	last_d48_cue = {
		"id": String(id),
		"tag": tag if tag != "" else String(id),
		"pitch": pitch,
		"positional": positional,
	}
	return true


func _d48_stream(id: StringName) -> AudioStream:
	if not CONTACTS.has(id):
		return null
	var path: String = d48_stream_dir.path_join(String(CONTACTS[id]) + ".wav")
	var cached: AudioStream = _d48_cache.get(path) as AudioStream
	if cached != null:
		return cached
	if not ResourceLoader.exists(path):
		return null
	var stream: AudioStream = load(path) as AudioStream
	if stream == null:
		return null
	_d48_cache[path] = stream
	return stream


func _d48_flat_player() -> AudioStreamPlayer:
	for player: AudioStreamPlayer in _d48_flat:
		if is_instance_valid(player) and not player.playing:
			return player
	if _d48_flat.size() < D48_MAX_VOICES:
		var player := AudioStreamPlayer.new()
		player.bus = &"SFX"
		add_child(player)
		_d48_flat.append(player)
		return player
	var oldest: AudioStreamPlayer = _d48_flat[_d48_next_flat % _d48_flat.size()]
	_d48_next_flat += 1
	return oldest


func _start_d48_flat(stream: AudioStream, volume_db: float, pitch: float) -> void:
	var player := _d48_flat_player()
	if player == null:
		return
	player.stream = stream
	player.volume_db = volume_db
	player.pitch_scale = pitch
	player.play()


func _d48_spatial_player() -> AudioStreamPlayer3D:
	for player: AudioStreamPlayer3D in _d48_spatial:
		if is_instance_valid(player) and not player.playing:
			return player
	if _d48_spatial.size() < D48_MAX_VOICES:
		var player := AudioStreamPlayer3D.new()
		player.bus = &"Impacts"
		player.unit_size = 7.0
		player.max_distance = 55.0
		player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		var parent: Node = get_tree().current_scene if get_tree() != null else self
		if parent == null:
			parent = self
		parent.add_child(player)
		_d48_spatial.append(player)
		return player
	var oldest: AudioStreamPlayer3D = _d48_spatial[_d48_next_spatial % _d48_spatial.size()]
	_d48_next_spatial += 1
	return oldest


func _start_d48_spatial(stream: AudioStream, at: Vector3, volume_db: float, pitch: float) -> void:
	var player := _d48_spatial_player()
	if player == null:
		return
	player.stream = stream
	player.global_position = at
	player.volume_db = volume_db
	player.pitch_scale = pitch
	player.play()


func _play_cue(id: StringName, at: Vector3, volume_db: float, pitch: float, tag: String) -> void:
	var audio := get_tree().get_first_node_in_group(&"audio_director")
	if audio != null and audio.has_method(&"play_cue"):
		audio.call(&"play_cue", id, at, volume_db, pitch)
	last_cue = {"id": String(id), "tag": tag, "pitch": pitch}


## One extra layer of the existing GoreFX spray at elite kills and executions. No new textures.
func _extra_gore(enemy: Node3D, info: HitInfo, amount: float) -> void:
	if not extra_gore or not _valid(enemy) or get_tree() == null:
		return
	var director := EffectsDirector.find(self)
	if director == null:
		return
	var gore := director.get_node_or_null("Gore")
	if gore == null or not gore.has_method(&"play_hit"):
		return
	var spray := HitInfo.new()
	spray.target = enemy
	spray.position = info.position if info != null and info.position.length_squared() > 1e-6 else enemy.global_position + Vector3.UP * 1.2
	spray.direction = info.direction if info != null else (spray.position - _player_position()).normalized()
	spray.normal = info.normal if info != null else -spray.direction
	spray.weapon_id = &"chainsword"
	spray.is_melee = true
	spray.tier = HitInfo.TIER_HEAVY
	spray.damage = 0.0
	spray.killed = false
	spray.overkill = false
	# play_hit() is GoreFX's public "one resolved hit" entry; this adds a spray layer on top of
	# the kill/execution gore already played by the CombatEvents handlers.
	gore.call(&"play_hit", spray)
	if gore.has_method(&"blood_splat"):
		gore.call(&"blood_splat", enemy.global_position + Vector3.DOWN * 0.55, Vector3.UP, 0.6 + 0.3 * amount)
	gore_layers += 1


func _feedback() -> Node:
	var root := get_tree().current_scene
	return root.get_node_or_null("GameRoot/FeedbackDirector") if root != null else null


func _is_cinematic(enemy: Node3D) -> bool:
	return _valid(enemy) and enemy.has_method(&"finisher_kind") and StringName(enemy.call(&"finisher_kind")) == &"cinematic"


func _player() -> Node3D:
	var node := get_tree().get_first_node_in_group(&"player")
	return node as Node3D


func _player_position() -> Vector3:
	var node := _player()
	return node.global_position if node != null and is_instance_valid(node) else Vector3.ZERO


func _event_position(enemy: Node3D, info: HitInfo) -> Vector3:
	if info != null and info.position.length_squared() > 1e-6:
		return info.position
	return enemy.global_position if _valid(enemy) else Vector3.ZERO


func _valid(node: Node3D) -> bool:
	return node != null and is_instance_valid(node)
