class_name EnemyVoices
extends Node
## AUD-03 enemy vocalisation manager (one global node; enemy scenes are not edited).
##
## Subscribes to CombatEvents.enemy_state_changed(enemy, state), enemy_attack(enemy,
## attack_id), enemy_cue(enemy, cue), hit_landed(info) and enemy_killed(enemy, info).
## The enemy type is the prefix of `enemy.data.id`: scroller, keyboard, colossus and the
## V2 xenos (xeno, xeno_brute, xeno_brute_boss, xeno_spitter, xeno_bloater, xeno_winged,
## xeno_witch; D40-AUDIO). Longer prefixes are matched first, so "xeno_witch" is never
## read as "xeno".
## Sounds play from pooled AudioStreamPlayer3D voices on the SFX/Enemies bus, follow
## their enemy while it lives and freeze in place once it dies (or is freed).
##
## Limits: per-family min interval (AmbienceSound.min_interval_ms), per-enemy cooldown,
## a global cap on simultaneous voices and a separate cap on idle chatter.
## Presentation only: reads signal arguments and enemy properties, never writes them.
##
## Glitch bolt flight: `start_bolt_loop(node)` attaches a looping buzz that follows a
## projectile node until it is freed (IMP-03's GlitchBolt can call it, or connect via
## the `projectile_spawned` hook below). Without a projectile node, enemy_attack on a
## keyboard warrior starts a loop that travels along the enemy's aim direction at
## `bolt_speed` for `bolt_max_time` seconds.

signal voice_played(enemy_kind: StringName, family: StringName, position: Vector3)

const GROUP: StringName = &"enemy_voices"
## Kind prefixes in match order: longest (most specific) first.
const KINDS: Array[StringName] = [&"scroller", &"keyboard", &"colossus",
	&"xeno_brute_boss", &"xeno_brute", &"xeno_spitter", &"xeno_bloater", &"xeno_winged",
	&"xeno_witch", &"xeno"]
## Kinds that go straight into chase from spawn (swarm waves) and so never report idle
## first: their first engaged state of a level plays the alert family.
const FIRST_CHASE_ALERT: Array[StringName] = [&"xeno", &"xeno_brute", &"xeno_brute_boss",
	&"xeno_spitter", &"xeno_bloater", &"xeno_winged"]

## Sound families per enemy kind; ids follow "<event>" names used in the tables below.
@export var scroller_sounds: Array[AmbienceSound]
@export var keyboard_sounds: Array[AmbienceSound]
@export var colossus_sounds: Array[AmbienceSound]
@export_group("V2 xenos")
@export var xeno_sounds: Array[AmbienceSound]
## Shared by xeno_brute and xeno_brute_boss (the boss plays them `boss_pitch_semitones` lower).
@export var brute_sounds: Array[AmbienceSound]
@export var spitter_sounds: Array[AmbienceSound]
@export var bloater_sounds: Array[AmbienceSound]
@export var winged_sounds: Array[AmbienceSound]
@export var witch_sounds: Array[AmbienceSound]
## Pitch offset of the brute boss voice relative to the brute (semitones; negative = deeper).
@export_range(-12.0, 12.0, 0.5) var boss_pitch_semitones: float = -3.0
## Simultaneous voices of one family for the small swarm xeno (30 can notice at once).
@export_range(1, 8) var xeno_max_same_family: int = 2
## Brutes emit no step cue: heavy_step plays every this many metres a living brute walks
## (read from its position; 0 turns the steps off). The boss uses `boss_step_distance`.
@export_range(0.0, 8.0, 0.1) var brute_step_distance: float = 2.4
@export_range(0.0, 8.0, 0.1) var boss_step_distance: float = 2.9
## Brute steps only within this distance of the listener (m).
@export var brute_step_radius: float = 30.0
@export_group("")
@export var bolt_loop: AmbienceSound
@export_range(-40.0, 12.0, 0.5) var master_volume_db: float = 0.0
## Simultaneous enemy voices (all kinds).
@export_range(2, 32) var max_voices: int = 10
## Simultaneous idle chatter voices (idle mumble / notifications).
@export_range(0, 8) var max_idle_voices: int = 2
## Simultaneous voices of one family (e.g. several scrollers winding up at once);
## urgent families retrigger their oldest voice beyond this.
@export_range(1, 8) var max_same_family: int = 3
## Minimum gap between two voices of the same enemy (ms); attacks, deaths and cues bypass it.
@export_range(0, 3000) var per_enemy_gap_ms: int = 450
## Idle chatter: random wait between two idle sounds of one enemy (seconds).
@export var idle_interval_min: float = 5.0
@export var idle_interval_max: float = 11.0
## Idle chatter only for enemies within this distance of the listener (m).
@export var idle_radius: float = 22.0
## Enemies spawn in the idle state without an event; the "enemy" group is scanned this
## often (seconds, read only) to start their idle chatter.
@export var idle_scan_interval_s: float = 1.5
@export_group("Bolt flight")
@export var bolt_speed: float = 8.0
@export var bolt_max_time: float = 3.0
@export_group("Debug")
## Tests only: play even on the Dummy/headless audio driver.
@export var allow_dummy_driver: bool = false
@export var log_voices: bool = false

## Which family plays for each state, per kind. Missing entries are silent on purpose.
## "alert" is also used for the first chase after idle (enemies notice the player by
## going straight from idle to chase).
const STATE_FAMILY: Dictionary = {
	&"scroller": {&"alert": &"alert", &"windup": &"windup", &"lunge": &"windup", &"stagger": &"hurt", &"executable": &"hurt", &"stunned": &"hurt"},
	&"keyboard": {&"alert": &"angry", &"windup": &"windup", &"stagger": &"hurt", &"executable": &"angry", &"stunned": &"hurt"},
	&"colossus": {&"alert": &"roar", &"windup": &"charge_windup", &"stagger": &"hurt", &"executable": &"roar", &"stunned": &"hurt"},
	&"xeno": {&"alert": &"alert", &"windup": &"windup", &"lunge": &"windup", &"stagger": &"hurt", &"executable": &"hurt", &"stunned": &"hurt"},
	&"xeno_brute": {&"alert": &"roar", &"charge": &"roar", &"combo": &"windup", &"sweep": &"windup",
		&"charge_windup": &"windup", &"slam": &"windup", &"stagger": &"hurt", &"executable": &"roar", &"stunned": &"hurt"},
	&"xeno_brute_boss": {&"alert": &"roar", &"charge": &"roar", &"combo": &"windup", &"sweep": &"windup",
		&"charge_windup": &"windup", &"slam": &"windup", &"stagger": &"hurt", &"executable": &"roar", &"stunned": &"hurt"},
	&"xeno_spitter": {&"alert": &"windup", &"windup": &"windup", &"stagger": &"hurt", &"executable": &"hurt", &"stunned": &"hurt"},
	&"xeno_bloater": {&"stagger": &"hurt", &"executable": &"hurt", &"stunned": &"hurt"},
	&"xeno_winged": {&"alert": &"alert", &"windup": &"dive", &"lunge": &"dive", &"executable": &"grounded", &"stunned": &"grounded"},
	&"xeno_witch": {&"volley": &"cast", &"spear": &"cast", &"summon": &"cast", &"stagger": &"hurt"},
}
## enemy_cue -> family per kind.
const CUE_FAMILY: Dictionary = {
	&"scroller": {},
	&"keyboard": {&"keyboard_broken": &"keyboard_broken"},
	&"colossus": {&"heavy_step": &"heavy_step", &"wall_impact": &"wall_impact", &"pack_broken": &"pack_broken"},
	&"xeno": {},
	&"xeno_brute": {&"heavy_step": &"heavy_step"},
	&"xeno_brute_boss": {&"heavy_step": &"heavy_step"},
	&"xeno_spitter": {},
	&"xeno_bloater": {&"bloater_swell": &"swell"},
	&"xeno_winged": {&"winged_grounded": &"grounded"},
	&"xeno_witch": {&"witch_scream": &"scream", &"witch_nova": &"nova", &"witch_teleport_warn": &"teleport",
		&"witch_teleport_in": &"teleport", &"witch_kneel": &"kneel", &"witch_dissolve": &"dissolve"},
}
## Families that ignore the per-enemy gap (they mark important moments).
const URGENT: Array[StringName] = [&"windup", &"charge_windup", &"death", &"wall_impact", &"pack_broken",
	&"keyboard_broken", &"bolt_fire", &"heavy_step", &"roar", &"swell", &"dive", &"grounded",
	&"cast", &"scream", &"nova", &"teleport", &"kneel", &"dissolve"]
## Death families stay where the enemy died (witch dissolve fades with her body).
const STAYS_IN_PLACE: Array[StringName] = [&"death", &"dissolve"]

var _families: Dictionary = {}
var _players: Array[AudioStreamPlayer3D] = []
## player -> {"enemy": WeakRef, "family": StringName, "start": int, "idle": bool}
var _owner_of: Dictionary = {}
## enemy instance id -> last voice msec
var _enemy_last: Dictionary = {}
## enemy instance id -> seconds until next idle chatter
var _idle_timers: Dictionary = {}
## enemy instance id -> WeakRef (enemies seen in idle/chase states)
var _idle_enemies: Dictionary = {}
var _family_last: Dictionary = {}
## enemy instance id -> msec of its death sound (enemy_state_changed(dead) and
## enemy_killed both arrive for one death).
var _death_played: Dictionary = {}
## enemy instance id -> true once its first-chase alert played (FIRST_CHASE_ALERT kinds).
var _alerted: Dictionary = {}
## enemy instance id -> {"enemy": WeakRef, "kind": StringName, "last": Vector3, "walked": float}
var _steppers: Dictionary = {}
var _bolts: Array[Dictionary] = []
var _scan_left: float = 0.0
var _rng := RandomNumberGenerator.new()
var _inert: bool = false
var _connected: bool = false


func _field_audio() -> bool:
	var director := get_node_or_null("../..") as AudioDirector
	return director != null and director._field_player(false) != null


func _ready() -> void:
	add_to_group(GROUP)
	_rng.randomize()
	_inert = not allow_dummy_driver and (DisplayServer.get_name() == "headless" or AudioServer.get_driver_name() == "Dummy")
	for kind: StringName in KINDS:
		var table: Dictionary = {}
		for family: AmbienceSound in _sounds_for_kind(kind):
			if family != null:
				table[family.id] = family
		_families[kind] = table
	# Bus (SFX/Enemies), attenuation and doppler are set on the pooled Voice children in
	# EnemyVoices.tscn; fall back to Master only when that bus is missing.
	for child: Node in get_children():
		var p3 := child as AudioStreamPlayer3D
		if p3 != null:
			if AudioServer.get_bus_index(p3.bus) < 0:
				p3.bus = &"Master"
			_players.append(p3)
	_register_web_samples()
	_connect_events()


func _exit_tree() -> void:
	_disconnect_events()


# ------------------------------------------------------------------ public API

## Enemy kind from `enemy.data.id` ("scroller_c2" -> &"scroller"); &"" when unknown.
static func kind_of(enemy: Object) -> StringName:
	if enemy == null or not is_instance_valid(enemy):
		return &""
	var data: Variant = enemy.get(&"data") if &"data" in enemy else null
	var id: String = ""
	if data is Object and &"id" in data:
		id = String(data.get(&"id"))
	elif &"enemy_kind" in enemy:
		id = String(enemy.get(&"enemy_kind"))
	for kind: StringName in KINDS:
		if id.begins_with(String(kind)):
			return kind
	return &""


## Plays `family` of `kind` at the enemy (follows it while alive). Returns the voice or null.
func play_for(enemy: Node3D, kind: StringName, family_id: StringName, urgent: bool = false) -> AudioStreamPlayer3D:
	if _field_audio() and family_id != &"heavy_step":
		return null
	var family: AmbienceSound = (_families.get(kind, {}) as Dictionary).get(family_id) as AmbienceSound
	if family == null or enemy == null or not is_instance_valid(enemy):
		return null
	var now: int = Time.get_ticks_msec()
	var key: String = "%s/%s" % [kind, family_id]
	if family.min_interval_ms > 0 and _family_last.has(key) and now - int(_family_last[key]) < family.min_interval_ms:
		return null
	var eid: int = enemy.get_instance_id()
	var is_urgent: bool = urgent or family_id in URGENT
	if not is_urgent and _enemy_last.has(eid) and now - int(_enemy_last[eid]) < per_enemy_gap_ms:
		return null
	var idle: bool = family_id == &"idle"
	if idle and _count_idle() >= max_idle_voices:
		return null
	var same: Array[AudioStreamPlayer3D] = _family_voices(kind, family_id)
	var family_cap: int = xeno_max_same_family if kind == &"xeno" else max_same_family
	if same.size() >= family_cap and not is_urgent:
		return null
	var at: Vector3 = _voice_point(enemy, kind)
	_family_last[key] = now
	_enemy_last[eid] = now
	voice_played.emit(kind, family_id, at)
	if log_voices:
		print("[EnemyVoices] %s %s at %s" % [kind, family_id, at])
	if _inert:
		return null
	var player: AudioStreamPlayer3D = null
	if same.size() >= family_cap:
		player = same[0] # oldest voice of this family is retriggered
		player.stop()
		_owner_of.erase(player)
	else:
		player = _claim(is_urgent, idle)
	if player == null:
		return null
	# A new voice from the same enemy replaces its idle chatter.
	_stop_enemy_idle(eid, player)
	player.global_position = at
	player.stream = preload("res://audio/field_takes/ground.wav") if _field_audio() else family.pick(_rng)
	player.volume_db = family.volume_db + master_volume_db
	player.max_db = family.volume_db + master_volume_db + 1.0
	player.pitch_scale = family.random_pitch(_rng)
	if kind == &"xeno_brute_boss":
		player.pitch_scale *= pow(2.0, boss_pitch_semitones / 12.0)
	player.play()
	_owner_of[player] = {"enemy": weakref(enemy), "family": family_id, "kind": kind, "start": now, "idle": idle, "eid": eid}
	return player


## Looping flight buzz that follows `projectile` until it is freed or `max_time` passes.
func start_bolt_loop(projectile: Node3D, max_time: float = 6.0) -> void:
	if _field_audio():
		return
	if projectile == null or bolt_loop == null:
		return
	_add_bolt({"node": weakref(projectile), "pos": projectile.global_position, "vel": Vector3.ZERO, "left": max_time})


func stop_all() -> void:
	for p3: AudioStreamPlayer3D in _players:
		p3.stop()
	_owner_of.clear()
	_bolts.clear()


func family_ids(kind: StringName) -> Array:
	return (_families.get(kind, {}) as Dictionary).keys()


# ------------------------------------------------------------------ events

func _connect_events() -> void:
	var events: Node = get_node_or_null(^"/root/CombatEvents")
	if events == null:
		push_warning("EnemyVoices: CombatEvents autoload not found; enemies stay silent")
		return
	var table: Array = [
		[&"enemy_state_changed", _on_enemy_state_changed], [&"enemy_attack", _on_enemy_attack],
		[&"enemy_cue", _on_enemy_cue], [&"enemy_killed", _on_enemy_killed], [&"level_started", _on_level_started],
	]
	for pair: Array in table:
		var signal_name: StringName = pair[0]
		var handler: Callable = pair[1]
		if events.has_signal(signal_name) and not events.is_connected(signal_name, handler):
			events.connect(signal_name, handler)
	_connected = true


func _disconnect_events() -> void:
	if not _connected:
		return
	var events: Node = get_node_or_null(^"/root/CombatEvents")
	if events == null:
		return
	for connection: Dictionary in get_incoming_connections():
		var sig: Signal = connection["signal"]
		if sig.get_object() == events:
			events.disconnect(sig.get_name(), connection["callable"])
	_connected = false


func _on_enemy_state_changed(enemy: Node3D, state: StringName) -> void:
	var kind: StringName = kind_of(enemy)
	if kind == &"":
		return
	var eid: int = enemy.get_instance_id()
	if kind == &"xeno_brute" or kind == &"xeno_brute_boss":
		_track_steps(enemy, kind, state)
	# Swarm xenos spawn straight into chase without reporting idle: their first engaged
	# state of the level is the "spotted" moment.
	if kind in FIRST_CHASE_ALERT and not _alerted.has(eid) and state in [&"chase", &"close_in", &"attack"]:
		_alerted[eid] = true
		_idle_enemies.erase(eid)
		_idle_timers.erase(eid)
		var alert_family: StringName = _family_for_state(kind, &"alert")
		if alert_family != &"":
			play_for(enemy, kind, alert_family)
		return
	match state:
		&"idle":
			_register_idle(enemy)
			return
		&"executed":
			_forget(eid)
			_stop_enemy_voices(eid)
			return
		&"dead":
			_play_death(enemy, kind)
			return
		&"chase", &"attack":
			# First chase after idle reads as "spotted"; later chases stay quiet.
			if _idle_enemies.has(eid) and state == &"chase":
				_idle_enemies.erase(eid)
				_idle_timers.erase(eid)
				play_for(enemy, kind, _family_for_state(kind, &"alert"))
			return
	if kind in FIRST_CHASE_ALERT:
		_alerted[eid] = true
	_idle_enemies.erase(eid)
	_idle_timers.erase(eid)
	var family_id: StringName = _family_for_state(kind, state)
	if family_id != &"":
		play_for(enemy, kind, family_id)


func _on_enemy_attack(enemy: Node3D, _attack_id: StringName) -> void:
	var kind: StringName = kind_of(enemy)
	if kind == &"keyboard":
		var state: Variant = enemy.get(&"state") if &"state" in enemy else &""
		# Ranged shots fire a glitch bolt; melee smashes after the keyboard broke do not.
		if String(_attack_id) != "smash" and StringName(str(state)) != &"executed":
			play_for(enemy, kind, &"bolt_fire", true)
			if bolt_loop != null:
				var from: Vector3 = _voice_point(enemy, kind)
				var direction: Vector3 = -enemy.global_basis.z
				var target: Variant = enemy.get(&"target") if &"target" in enemy else null
				if target is Node3D and is_instance_valid(target):
					var aim: Vector3 = (target as Node3D).global_position + Vector3.UP * 1.5
					if aim.distance_to(from) > 0.5:
						direction = aim - from
				_add_bolt({"node": null, "pos": from, "vel": direction.normalized() * bolt_speed, "left": bolt_max_time})


func _on_enemy_cue(enemy: Node3D, cue: StringName) -> void:
	var kind: StringName = kind_of(enemy)
	var family_id: StringName = (CUE_FAMILY.get(kind, {}) as Dictionary).get(cue, &"")
	if family_id != &"":
		play_for(enemy, kind, family_id, true)


func _on_enemy_killed(enemy: Node3D, _info: HitInfo) -> void:
	var kind: StringName = kind_of(enemy)
	if kind == &"":
		return
	_play_death(enemy, kind)


func _on_level_started(_level_id: StringName, _chapter: int) -> void:
	stop_all()
	_enemy_last.clear()
	_idle_timers.clear()
	_idle_enemies.clear()
	_family_last.clear()
	_death_played.clear()
	_alerted.clear()
	_steppers.clear()
	_scan_left = 0.2


# ------------------------------------------------------------------ frame logic

func _process(delta: float) -> void:
	# Voices follow their living enemy; freed or dead enemies leave the voice in place.
	for player: AudioStreamPlayer3D in _owner_of.keys():
		if not player.playing:
			_owner_of.erase(player)
			continue
		var ref: WeakRef = _owner_of[player].get("enemy") as WeakRef
		var enemy: Node3D = ref.get_ref() as Node3D if ref != null else null
		if enemy != null and enemy.is_inside_tree() and _is_alive(enemy):
			player.global_position = _voice_point(enemy, kind_of(enemy))
		else:
			_owner_of[player]["enemy"] = null
	_scan_left -= delta
	if _scan_left <= 0.0:
		_scan_left = idle_scan_interval_s
		_scan_idle_enemies()
	_tick_idle(delta)
	_tick_steps()
	_tick_bolts(delta)


func _tick_idle(delta: float) -> void:
	if _idle_timers.is_empty():
		return
	var listener: Vector3 = _listener_position()
	for eid: int in _idle_timers.keys():
		var left: float = float(_idle_timers[eid]) - delta
		if left > 0.0:
			_idle_timers[eid] = left
			continue
		_idle_timers[eid] = _rng.randf_range(idle_interval_min, maxf(idle_interval_min, idle_interval_max))
		var ref: WeakRef = _idle_enemies.get(eid) as WeakRef
		var enemy: Node3D = ref.get_ref() as Node3D if ref != null else null
		if enemy == null or not enemy.is_inside_tree() or not _is_alive(enemy):
			_forget(eid)
			continue
		if enemy.global_position.distance_to(listener) > idle_radius:
			continue
		play_for(enemy, kind_of(enemy), &"idle")


func _tick_bolts(delta: float) -> void:
	if _bolts.is_empty():
		return
	var kept: Array[Dictionary] = []
	for bolt: Dictionary in _bolts:
		var player: AudioStreamPlayer3D = bolt.get("player") as AudioStreamPlayer3D
		var left: float = float(bolt["left"]) - delta
		var node_ref: WeakRef = bolt.get("node") as WeakRef
		var alive: bool = left > 0.0
		if node_ref != null:
			var node: Node3D = node_ref.get_ref() as Node3D
			alive = alive and node != null and node.is_inside_tree()
			if alive:
				bolt["pos"] = node.global_position
		else:
			bolt["pos"] = (bolt["pos"] as Vector3) + (bolt["vel"] as Vector3) * delta
		bolt["left"] = left
		if player != null and is_instance_valid(player):
			if alive:
				player.global_position = bolt["pos"]
			else:
				player.stop()
		if alive:
			kept.append(bolt)
	_bolts = kept


# ------------------------------------------------------------------ helpers

func _play_death(enemy: Node3D, kind: StringName) -> void:
	var eid: int = enemy.get_instance_id()
	_forget(eid)
	_steppers.erase(eid)
	var now: int = Time.get_ticks_msec()
	if _death_played.has(eid) and now - int(_death_played[eid]) < 1500:
		return
	_death_played[eid] = now
	_stop_enemy_voices(eid)
	var voice: AudioStreamPlayer3D = play_for(enemy, kind, &"death", true)
	# The death scream stays where the enemy died.
	if voice != null and _owner_of.has(voice):
		_owner_of[voice]["enemy"] = null


func _register_idle(enemy: Node3D) -> void:
	var eid: int = enemy.get_instance_id()
	if _idle_enemies.has(eid):
		return
	_idle_enemies[eid] = weakref(enemy)
	_idle_timers[eid] = _rng.randf_range(1.0, idle_interval_max)


## Brute footsteps: registers a walking brute (any state event) and drops it when it stops.
func _track_steps(enemy: Node3D, kind: StringName, state: StringName) -> void:
	var eid: int = enemy.get_instance_id()
	if state in [&"dead", &"executed", &"dying"]:
		_steppers.erase(eid)
		return
	if not _steppers.has(eid):
		_steppers[eid] = {"enemy": weakref(enemy), "kind": kind, "last": enemy.global_position, "walked": 0.0}


func _tick_steps() -> void:
	if _steppers.is_empty():
		return
	var listener: Vector3 = _listener_position()
	for eid: int in _steppers.keys():
		var entry: Dictionary = _steppers[eid]
		var enemy: Node3D = (entry["enemy"] as WeakRef).get_ref() as Node3D
		if enemy == null or not enemy.is_inside_tree() or not _is_alive(enemy):
			_steppers.erase(eid)
			continue
		var kind: StringName = entry["kind"]
		var stride: float = boss_step_distance if kind == &"xeno_brute_boss" else brute_step_distance
		var here: Vector3 = enemy.global_position
		var last: Vector3 = entry["last"]
		entry["last"] = here
		if stride <= 0.0:
			continue
		var walked: float = float(entry["walked"]) + Vector2(here.x - last.x, here.z - last.z).length()
		if walked >= stride:
			walked = fmod(walked, stride)
			if here.distance_to(listener) <= brute_step_radius:
				var voice: AudioStreamPlayer3D = play_for(enemy, kind, &"heavy_step", true)
				if voice != null:
					voice.global_position = here
					_owner_of[voice]["enemy"] = null
		entry["walked"] = walked


## Read-only scan of the "enemy" group: enemies that sit in the idle state (they spawn
## that way without an event) get idle chatter timers.
func _scan_idle_enemies() -> void:
	if not is_inside_tree():
		return
	for node: Node in get_tree().get_nodes_in_group(&"enemy"):
		var enemy := node as Node3D
		if enemy == null or not &"state" in enemy or kind_of(enemy) == &"":
			continue
		if StringName(str(enemy.get(&"state"))) == &"idle" and _is_alive(enemy):
			_register_idle(enemy)


func _family_voices(kind: StringName, family_id: StringName) -> Array[AudioStreamPlayer3D]:
	var found: Array[AudioStreamPlayer3D] = []
	var starts: Array[int] = []
	for player: AudioStreamPlayer3D in _owner_of.keys():
		var entry: Dictionary = _owner_of[player]
		if player.playing and StringName(entry.get("kind", &"")) == kind and StringName(entry.get("family", &"")) == family_id:
			# Keep the list ordered oldest first.
			var at: int = 0
			while at < starts.size() and starts[at] <= int(entry["start"]):
				at += 1
			found.insert(at, player)
			starts.insert(at, int(entry["start"]))
	return found


func _add_bolt(bolt: Dictionary) -> void:
	if _inert or bolt_loop == null:
		return
	var player: AudioStreamPlayer3D = _claim(true, false)
	if player == null:
		return
	player.global_position = bolt["pos"]
	player.stream = bolt_loop.pick(_rng)
	player.volume_db = bolt_loop.volume_db + master_volume_db
	player.max_db = bolt_loop.volume_db + master_volume_db
	player.pitch_scale = bolt_loop.random_pitch(_rng)
	player.play()
	bolt["player"] = player
	_owner_of.erase(player)
	_bolts.append(bolt)


func _family_for_state(kind: StringName, state: StringName) -> StringName:
	return (STATE_FAMILY.get(kind, {}) as Dictionary).get(state, &"")


func _sounds_for_kind(kind: StringName) -> Array[AmbienceSound]:
	match kind:
		&"keyboard":
			return keyboard_sounds
		&"colossus":
			return colossus_sounds
		&"xeno":
			return xeno_sounds
		&"xeno_brute", &"xeno_brute_boss":
			return brute_sounds
		&"xeno_spitter":
			return spitter_sounds
		&"xeno_bloater":
			return bloater_sounds
		&"xeno_winged":
			return winged_sounds
		&"xeno_witch":
			return witch_sounds
	return scroller_sounds


func _claim(urgent: bool, idle: bool) -> AudioStreamPlayer3D:
	var busy: int = 0
	for p3: AudioStreamPlayer3D in _players:
		if p3.playing:
			busy += 1
	if busy < max_voices:
		for p3: AudioStreamPlayer3D in _players:
			if not p3.playing and not _is_bolt_player(p3):
				return p3
	if idle or not urgent:
		return null
	# Budget exhausted: an urgent sound steals the oldest idle voice, then the oldest voice.
	var victim: AudioStreamPlayer3D = null
	var victim_start: int = 1 << 62
	for pass_idle: bool in [true, false]:
		for player: AudioStreamPlayer3D in _owner_of.keys():
			var entry: Dictionary = _owner_of[player]
			if pass_idle and not bool(entry.get("idle", false)):
				continue
			if int(entry["start"]) < victim_start:
				victim_start = int(entry["start"])
				victim = player
		if victim != null:
			break
	if victim != null:
		victim.stop()
		_owner_of.erase(victim)
	return victim


func _is_bolt_player(player: AudioStreamPlayer3D) -> bool:
	for bolt: Dictionary in _bolts:
		if bolt.get("player") == player:
			return true
	return false


func _count_idle() -> int:
	var count: int = 0
	for player: AudioStreamPlayer3D in _owner_of.keys():
		if player.playing and bool(_owner_of[player].get("idle", false)):
			count += 1
	return count


func _stop_enemy_idle(eid: int, keep: AudioStreamPlayer3D) -> void:
	for player: AudioStreamPlayer3D in _owner_of.keys():
		var entry: Dictionary = _owner_of[player]
		if player != keep and int(entry.get("eid", 0)) == eid and bool(entry.get("idle", false)):
			player.stop()
			_owner_of.erase(player)


func _stop_enemy_voices(eid: int) -> void:
	for player: AudioStreamPlayer3D in _owner_of.keys():
		var entry: Dictionary = _owner_of[player]
		if int(entry.get("eid", 0)) == eid and not StringName(entry.get("family", &"")) in STAYS_IN_PLACE:
			player.stop()
			_owner_of.erase(player)


func _forget(eid: int) -> void:
	_idle_timers.erase(eid)
	_idle_enemies.erase(eid)


func _is_alive(enemy: Node3D) -> bool:
	if enemy.has_method(&"is_alive"):
		return bool(enemy.call(&"is_alive"))
	return true


func _voice_point(enemy: Node3D, kind: StringName) -> Vector3:
	if enemy.has_method(&"aim_point"):
		return enemy.call(&"aim_point")
	var height: float = 2.6 if kind == &"colossus" else 1.6
	return enemy.global_position + Vector3.UP * height


func _listener_position() -> Vector3:
	var viewport: Viewport = get_viewport()
	var camera: Camera3D = viewport.get_camera_3d() if viewport != null else null
	return camera.global_position if camera != null else Vector3.ZERO


func _register_web_samples() -> void:
	if _inert or not OS.has_feature("web"):
		return
	var all: Array[AmbienceSound] = scroller_sounds + keyboard_sounds + colossus_sounds + xeno_sounds \
		+ brute_sounds + spitter_sounds + bloater_sounds + winged_sounds + witch_sounds
	if bolt_loop != null:
		all.append(bolt_loop)
	for family: AmbienceSound in all:
		if family == null:
			continue
		for stream: AudioStream in family.streams:
			if stream != null and stream.can_be_sampled() and not AudioServer.is_stream_registered_as_sample(stream):
				AudioServer.register_stream_as_sample(stream)
