class_name SquadAudioDirector
extends Node
## Squad-mode sound dispatcher (SQ-AUD). Subscribes to the SquadEvents and CombatEvents
## autoloads and plays cues from an SfxLibrary (audio/squad/SquadSfxLibrary.tres) through
## pooled players on the project buses (Master > Music, SFX[Weapons, Impacts, Enemies, UI],
## Ambience, Voice). Music and ambience are child components (SquadMusicPlayer,
## SquadAmbiencePlayer) driven from here.
##
## Presentation only: it reads signal arguments, HitInfo fields and public node properties
## (hero_id, def.id, size_class, kit.spin) and never writes gameplay state.
##
## Spatial: hero skills of every hero (player and AI teammates) play from the hero's
## position, so teammates' skills are heard with direction; world events play where they
## happen. Player-facing feedback (coins, chest reward, level up, threat tier) is flat.
## Pause: world voices are pausable; UI cues and music keep playing while paused.
## Hook-up: instance SquadAudioDirector.tscn under SquadRoot's Audio node.

signal cue_played(cue_id: StringName, position: Vector3, positional: bool)

const GROUP: StringName = &"squad_audio_director"
## Enemy id -> {spawn, windup, hurt, death} cue ids. Attack cues come from ATTACK_CUES.
const ENEMY_CUES: Dictionary = {
	&"imp": {&"spawn": &"imp_spawn", &"windup": &"imp_windup", &"hurt": &"small_hurt", &"death": &"small_death"},
	&"flyer": {&"spawn": &"flyer_spawn", &"windup": &"flyer_windup", &"hurt": &"small_hurt", &"death": &"small_death"},
	&"keyboard": {&"spawn": &"keyboard_spawn", &"windup": &"keyboard_windup", &"hurt": &"keyboard_hurt", &"death": &"medium_death"},
	&"admin": {&"spawn": &"admin_spawn", &"windup": &"keyboard_windup", &"hurt": &"admin_hurt", &"death": &"medium_death"},
	&"colossus": {&"spawn": &"colossus_spawn", &"windup": &"colossus_windup", &"hurt": &"colossus_hurt", &"death": &"large_death"},
	&"trending": {&"spawn": &"boss_roar_trending", &"windup": &"boss_windup", &"hurt": &"boss_hurt", &"death": &"boss_death"},
	&"algorithm": {&"spawn": &"boss_roar_algorithm", &"windup": &"boss_windup", &"hurt": &"boss_hurt", &"death": &"boss_death"},
}
## Telegraph kind (attack id) -> cue played when the windup starts, if different from the
## enemy's generic windup cue.
const TELEGRAPH_CUES: Dictionary = {
	&"admin_link": &"admin_link",
	&"algorithm_tiles": &"tile_alarm",
	&"trending_landing": &"falling_whistle",
	&"boss_phase": &"",
}
## Attack id (CombatEvents.enemy_attack, at the end of the windup) -> cue.
const ATTACK_CUES: Dictionary = {
	&"imp_bite": &"imp_bite",
	&"flyer_orb": &"flyer_shot",
	&"keyboard_laser": &"keyboard_laser",
	&"keyboard_slam": &"keyboard_slam",
	&"admin_bolt": &"admin_bolt",
	&"admin_link": &"",
	&"colossus_slam": &"colossus_slam",
	&"colossus_charge": &"colossus_charge",
	&"trending_landing": &"boss_slam",
	&"trending_slam": &"boss_slam",
	&"trending_missiles": &"boss_missiles",
	&"trending_summon": &"boss_summon",
	&"trending_sweep": &"boss_laser",
	&"trending_rings": &"boss_slam",
	&"algorithm_ring_laser": &"boss_laser",
	&"algorithm_blocks": &"falling_whistle",
	&"algorithm_tentacles": &"boss_tentacle",
	&"algorithm_tiles": &"boss_slam",
	&"algorithm_summon": &"boss_summon",
}
## Push-forward pickup kind (SquadEvents.pickup_taken, D-36) -> cue reused from the library:
## 修复芯 uses the revive chime, 超频芯 the upgrade sting. Played only when something was credited.
const PICKUP_CUES: Dictionary = {
	&"health": &"hero_revived",
	&"burst": &"upgrade_gained",
}
## Skill id (SquadEvents.skill_used) -> cue for skills whose sound is not a weapon shot.
## Primary attacks that fire projectiles are voiced from CombatEvents.weapon_fired instead.
const SKILL_CUES: Dictionary = {
	&"root_charge": &"root_charge",
	&"root_firewall": &"root_firewall",
	&"root_slam": &"root_slam_rise",
	&"sudo_kunai": &"",
	&"sudo_blink": &"sudo_blink",
	&"sudo_trap": &"sudo_trap",
	&"sudo_mark": &"sudo_mark",
	&"daemon_rocket": &"",
	&"daemon_turret": &"daemon_turret_deploy",
	&"daemon_wall": &"daemon_wall",
	&"daemon_orbital": &"daemon_orbital_call",
	&"patch_judgment": &"patch_judgment_mark",
	&"patch_leap": &"patch_leap",
	&"patch_form": &"",
	&"patch_descent": &"patch_descent",
}
## weapon_fired weapon id -> cue (projectile / hitscan shots).
const SHOT_CUES: Dictionary = {
	&"sudo_bolt": &"sudo_bolt",
	&"sudo_bolt_charged": &"sudo_bolt_charged",
	&"sudo_kunai": &"sudo_kunai",
	&"sudo_mark": &"sudo_mark_volley",
	&"daemon_minigun": &"daemon_minigun_shot",
	&"daemon_rocket": &"daemon_rocket",
	&"daemon_turret": &"daemon_turret_shot",
	&"root_cannon": &"root_cannon",
	&"patch_bolt": &"patch_bolt",
}
## Explosion / area skill id -> impact cue at the blast (CombatEvents.explosion carries no id,
## so area impacts are voiced from the first hit_landed of that skill in a frame).
const AREA_IMPACT_CUES: Dictionary = {
	&"root_slam": &"root_slam_impact",
	&"patch_judgment": &"patch_judgment_strike",
	&"daemon_orbital": &"boss_slam",
	&"daemon_rocket": &"rocket_blast",
}

@export var library: SfxLibrary
@export_range(4, 64) var flat_voices: int = 16
@export_range(4, 96) var spatial_voices: int = 40
@export_range(1, 16) var ui_voices: int = 4
@export_group("3D attenuation")
@export var unit_size: float = 9.0
@export var max_distance: float = 70.0
## Boss / colossus / explosion-sized cues carry farther.
@export var big_unit_size: float = 16.0
@export var big_max_distance: float = 120.0
@export var close_boost_db: float = 1.0
@export_group("Orbital")
## Seconds before each shell lands when its incoming whistle starts.
@export var orbital_whistle_lead_s: float = 0.25
## Whistles per orbital strike (the strike has 12 shells over 3 s; a few whistles read better).
@export_range(1, 12) var orbital_whistles: int = 4
@export_group("Minigun")
## Seconds without a minigun shot before the spin loop stops and spins down.
@export var minigun_release_s: float = 0.18
@export_group("Coins")
## Pickups closer together than this form a chain whose pitch rises.
@export var coin_chain_window_s: float = 0.6
@export_range(0.0, 2.0, 0.05) var coin_chain_step_semitones: float = 0.5
@export_range(0, 24) var coin_chain_max_steps: int = 12
@export_group("Telegraph")
## Windup cues are sped up / slowed down so they end when the attack lands (telegraph
## duration), within this playback-rate range.
@export var windup_rate_min: float = 0.75
@export var windup_rate_max: float = 1.5
@export_group("Menu")
## Play the menu theme when the director enters the tree (SquadRoot opens on hero select)
## until the run starts. Other menus call music.play_menu().
@export var menu_on_ready: bool = true
@export_group("Upgrades")
## Script with a static rarity(id) -> 0 white / 1 green / 2 red (SQ-RUN UpgradeCatalog).
@export_file("*.gd") var upgrade_catalog_path: String = "res://game/squad/run/upgrade_catalog.gd"
@export_group("Debug")
@export var log_cues: bool = false
## Tests only: route and start voices on the Dummy / headless driver.
@export var allow_dummy_driver: bool = false

var _cues: Dictionary = {}
## Untyped on purpose: voice stealing searches them with has() across player types.
var _flat: Array = []
var _spatial: Array = []
var _ui: Array = []
var _active: Dictionary = {}
var _last_start: Dictionary = {}
var _last_variant: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _inert: bool = false
var _connected: Array[Array] = []
## hero instance id -> {loop: AudioStreamPlayer3D, last: float}
var _minigun: Dictionary = {}
var _coin_chain: int = 0
var _coin_last: float = -100.0
var _time: float = 0.0
var _area_frame: Dictionary = {}
var _overclocked: Dictionary = {}
var _engaged: Dictionary = {}
var _calm_left: float = -1.0
var _threat_tier: int = 0
var _boss: Node3D
## Pending one-shots: [time, cue id, position].
var _scheduled: Array[Array] = []
## Last playback rate per cue (checks).
var last_pitch: Dictionary = {}

@onready var music: SquadMusicPlayer = get_node_or_null(^"Music") as SquadMusicPlayer
@onready var ambience: SquadAmbiencePlayer = get_node_or_null(^"Ambience") as SquadAmbiencePlayer

@export_group("Music state")
## Seconds without an engaged enemy before combat music falls back to explore.
@export_range(0.0, 20.0, 0.1) var calm_delay: float = 5.0
## Engaged enemies farther than this from the listener are ignored.
@export_range(0.0, 200.0, 1.0) var engage_radius: float = 45.0
@export_range(0.0, 12.0, 0.1) var weapon_duck_db: float = 2.0
@export_range(0.0, 18.0, 0.1) var explosion_duck_db: float = 6.0


func _ready() -> void:
	add_to_group(GROUP)
	_inert = not allow_dummy_driver and (DisplayServer.get_name() == "headless" or AudioServer.get_driver_name() == "Dummy")
	_rng.randomize()
	if library != null:
		_cues = library.build_index()
	_build_pools()
	_register_web_samples()
	_connect_events()
	if menu_on_ready and music != null:
		music.play_menu.call_deferred()


func _exit_tree() -> void:
	for entry: Array in _connected:
		var sig: Signal = entry[0]
		if sig.is_connected(entry[1]):
			sig.disconnect(entry[1])
	_connected.clear()


# ------------------------------------------------------------------ public API

func has_cue(id: StringName) -> bool:
	return _cues.has(id)


func cue(id: StringName) -> SfxCue:
	return _cues.get(id) as SfxCue


## Plays a UI cue: &"move", &"confirm", &"back" (or a full cue id).
func play_ui(cue_name: StringName) -> void:
	play_cue(cue_name if _cues.has(cue_name) else StringName("ui_" + String(cue_name)))


## Plays a cue; positional cues use `at`. Returns the player or null when dropped.
func play_cue(id: StringName, at: Vector3 = Vector3.ZERO, volume_offset_db: float = 0.0,
		pitch_scale: float = 1.0) -> Node:
	if id == &"":
		return null
	var c: SfxCue = _cues.get(id) as SfxCue
	if c == null:
		push_warning("SquadAudioDirector: unknown cue %s" % id)
		return null
	if c.streams.is_empty():
		return null
	var now: int = Time.get_ticks_msec()
	if c.min_interval_ms > 0 and _last_start.has(id) and now - int(_last_start[id]) < c.min_interval_ms:
		return null
	_last_start[id] = now
	last_pitch[id] = pitch_scale
	cue_played.emit(id, at, c.positional)
	if log_cues:
		print("[SquadAudio] %s at %s" % [id, at])
	if _inert:
		return null
	var player: Node = _claim_voice(id, c)
	if player == null:
		return null
	var stream: AudioStream = _pick_variant(id, c)
	var pitch: float = pitch_scale * pow(2.0, _rng.randf_range(-c.pitch_semitones, c.pitch_semitones) / 12.0)
	if player is AudioStreamPlayer3D:
		var p3: AudioStreamPlayer3D = player
		var big: bool = c.priority >= 8
		p3.global_position = at
		p3.stream = stream
		p3.volume_db = c.volume_db + volume_offset_db
		p3.max_db = c.volume_db + volume_offset_db + close_boost_db
		p3.unit_size = big_unit_size if big else unit_size
		p3.max_distance = big_max_distance if big else max_distance
		p3.pitch_scale = pitch
		p3.bus = _bus_or_master(c.bus)
		p3.play()
	else:
		var p2: AudioStreamPlayer = player
		p2.stream = stream
		p2.volume_db = c.volume_db + volume_offset_db
		p2.pitch_scale = pitch
		p2.bus = _bus_or_master(c.bus)
		p2.play()
	return player


func stop_cue(id: StringName) -> void:
	for entry: Array in _active.get(id, []):
		var player: Node = entry[0]
		if is_instance_valid(player) and player.has_method(&"stop"):
			player.call(&"stop")
	_active.erase(id)


func stop_all() -> void:
	_scheduled.clear()
	for id: StringName in _active.keys():
		stop_cue(id)
	for key: int in _minigun.keys():
		_stop_minigun(key, false)


## Clears per-run presentation state (called on run_started / map_started).
func reset_state() -> void:
	stop_all()
	_coin_chain = 0
	_overclocked.clear()
	_engaged.clear()
	_calm_left = -1.0
	_boss = null


## Number of minigun spin loops currently running (checks).
func minigun_loops() -> int:
	return _minigun.size()


## Current coin-chain step (checks).
func coin_chain_step() -> int:
	return _coin_chain


func engaged_count() -> int:
	_prune_engaged()
	return _engaged.size()


## Tests only: start real voices on the Dummy driver for this node and its components.
func set_active_for_tests() -> void:
	allow_dummy_driver = true
	_inert = false
	if music != null:
		music.set_active_for_tests()
	if ambience != null:
		ambience.set_active_for_tests()


# ------------------------------------------------------------------ events

func _connect_events() -> void:
	var squad: Node = get_node_or_null(^"/root/SquadEvents")
	var combat: Node = get_node_or_null(^"/root/CombatEvents")
	if squad == null or combat == null:
		push_warning("SquadAudioDirector: SquadEvents / CombatEvents autoload missing; no squad sounds")
	var table: Array = [
		[squad, &"run_started", _on_run_started], [squad, &"map_started", _on_map_started],
		[squad, &"run_failed", _on_run_failed], [squad, &"run_won", _on_run_won],
		[squad, &"threat_changed", _on_threat_changed], [squad, &"coins_changed", _on_coins_changed],
		[squad, &"chest_opened", _on_chest_opened], [squad, &"upgrade_gained", _on_upgrade_gained],
		[squad, &"level_up", _on_level_up], [squad, &"teleporter_activated", _on_teleporter_activated],
		[squad, &"teleporter_charged", _on_teleporter_charged], [squad, &"boss_spawned", _on_boss_spawned],
		[squad, &"boss_phase", _on_boss_phase], [squad, &"boss_defeated", _on_boss_defeated],
		[squad, &"hero_downed", _on_hero_downed], [squad, &"hero_revived", _on_hero_revived],
		[squad, &"skill_used", _on_skill_used], [squad, &"burst_started", _on_burst_started],
		[squad, &"burst_ended", _on_burst_ended], [squad, &"form_changed", _on_form_changed],
		[squad, &"telegraph", _on_telegraph], [squad, &"enemy_spawned", _on_enemy_spawned],
		[squad, &"pickup_taken", _on_pickup_taken],
		[combat, &"weapon_fired", _on_weapon_fired], [combat, &"hit_landed", _on_hit_landed],
		[combat, &"enemy_killed", _on_enemy_killed], [combat, &"enemy_attack", _on_enemy_attack],
		[combat, &"enemy_state_changed", _on_enemy_state_changed], [combat, &"explosion", _on_explosion],
		[combat, &"enemy_cue", _on_enemy_cue], [combat, &"reload_started", _on_reload_started],
		[combat, &"reload_finished", _on_reload_finished],
	]
	for row: Array in table:
		var source: Node = row[0]
		if source == null or not source.has_signal(row[1]):
			continue
		var sig: Signal = Signal(source, row[1])
		if not sig.is_connected(row[2]):
			sig.connect(row[2])
			_connected.append([sig, row[2]])


func _on_run_started(_hero_ids: Array[StringName], _difficulty: StringName) -> void:
	reset_state()
	play_cue(&"drop_in")


func _on_map_started(index: int, _map_id: StringName) -> void:
	reset_state()
	if music != null:
		music.play_map(index)
	if ambience != null:
		ambience.play_map(index)
	play_cue(&"drop_in")


func _on_run_failed(_stats: Dictionary) -> void:
	stop_all()
	if music != null:
		music.play_stinger(&"fail")


func _on_run_won(_stats: Dictionary) -> void:
	stop_all()
	if music != null:
		music.play_stinger(&"ending")


func _on_threat_changed(tier: int, _coeff: float) -> void:
	if tier > _threat_tier and tier > 0:
		play_cue(&"threat_up")
	_threat_tier = tier


func _on_coins_changed(_total: int, delta: int) -> void:
	if delta <= 0:
		return
	if _time - _coin_last <= coin_chain_window_s:
		_coin_chain = mini(_coin_chain + 1, coin_chain_max_steps)
	else:
		_coin_chain = 0
	_coin_last = _time
	play_cue(&"coin", Vector3.ZERO, 0.0, pow(2.0, _coin_chain * coin_chain_step_semitones / 12.0))


func _on_chest_opened(chest: Node3D, upgrade_id: StringName) -> void:
	var at: Vector3 = chest.global_position if is_instance_valid(chest) else _listener_position()
	play_cue(&"chest_lid", at)
	var rarity: int = _upgrade_rarity(upgrade_id)
	play_cue([&"chest_white", &"chest_green", &"chest_red"][clampi(rarity, 0, 2)])


func _on_upgrade_gained(_upgrade_id: StringName, _stacks: int) -> void:
	play_cue(&"upgrade_gained")


func _on_level_up(_level: int) -> void:
	play_cue(&"level_up")


func _on_teleporter_activated(tp: Node3D) -> void:
	play_cue(&"teleporter_activate", tp.global_position if is_instance_valid(tp) else Vector3.ZERO)
	_start_charge_loop(tp)
	if music != null:
		music.set_charge(true)


func _on_teleporter_charged(tp: Node3D) -> void:
	stop_cue(&"teleporter_charge_loop")
	play_cue(&"teleporter_charged", tp.global_position if is_instance_valid(tp) else Vector3.ZERO)
	if music != null:
		music.set_charge(false)


func _on_boss_spawned(boss: Node3D) -> void:
	_boss = boss
	if music != null:
		music.play_boss(_enemy_id(boss) == &"algorithm")


func _on_boss_phase(boss: Node3D, _phase: int) -> void:
	var id: StringName = _enemy_id(boss)
	play_cue(&"boss_roar_algorithm" if id == &"algorithm" else &"boss_roar_trending", _pos(boss))


func _on_boss_defeated(boss: Node3D) -> void:
	if boss == _boss:
		_boss = null
	if music != null and _enemy_id(boss) != &"algorithm":
		music.end_boss()


func _on_hero_downed(hero: Node3D) -> void:
	play_cue(&"hero_downed", _pos(hero))
	_stop_minigun(hero.get_instance_id() if hero != null else 0, true)


func _on_hero_revived(hero: Node3D, _by: Node3D) -> void:
	play_cue(&"hero_revived", _pos(hero))


func _on_pickup_taken(_pickup_id: StringName, kind: StringName, hero: Node3D, credited: float, _mode: StringName) -> void:
	if credited > 0.0 and PICKUP_CUES.has(kind):
		play_cue(PICKUP_CUES[kind], _pos(hero))


func _on_skill_used(hero: Node3D, slot: StringName, skill_id: StringName) -> void:
	var at: Vector3 = _pos(hero)
	if slot == &"primary":
		_on_primary(hero, skill_id, at)
		return
	if SKILL_CUES.has(skill_id):
		play_cue(SKILL_CUES[skill_id], at)
	if skill_id == &"daemon_orbital":
		_schedule_orbital(hero)


## The orbital strike lands shells over burst_duration around the hero's aim point; a few
## incoming whistles are scheduled over that window at the target area (presentation only).
func _schedule_orbital(hero: Node3D) -> void:
	if hero == null or not is_instance_valid(hero):
		return
	var center: Vector3 = hero.get(&"aim_point") if hero.get(&"aim_point") is Vector3 else _pos(hero)
	var data: Resource = hero.get(&"data") as Resource
	var duration: float = float(data.get(&"burst_duration")) if data != null and data.get(&"burst_duration") != null else 3.0
	var delay: float = float(_kit_value(hero, &"orbital_delay", 0.25))
	for i in orbital_whistles:
		var land: float = delay + duration * float(i) / float(orbital_whistles)
		_scheduled.append([_time + maxf(land - orbital_whistle_lead_s, 0.0), &"daemon_orbital_incoming", center + Vector3.UP * 6.0])


## Melee primaries (swings) are voiced here; ranged primaries via weapon_fired.
func _on_primary(hero: Node3D, skill_id: StringName, at: Vector3) -> void:
	var step: int = int(_kit_value(hero, &"combo_step", 1))
	# combo_step already advanced: 0 means the third (heavy) swing just played.
	var heavy: bool = step == 0
	match skill_id:
		&"root_slash":
			play_cue(&"root_slash_heavy" if heavy else &"root_slash", at)
		&"patch_hammer":
			play_cue(&"patch_hammer_heavy" if heavy else &"patch_hammer", at)
		&"daemon_minigun":
			_minigun_tick(hero, at)


func _on_burst_started(hero: Node3D) -> void:
	var first: bool = _overclocked.is_empty()
	_overclocked[hero.get_instance_id() if hero != null else 0] = true
	play_cue(&"overclock_start", _pos(hero))
	if first and music != null:
		music.set_overclock(true)


func _on_burst_ended(hero: Node3D) -> void:
	_overclocked.erase(hero.get_instance_id() if hero != null else 0)
	play_cue(&"overclock_end", _pos(hero))
	if _overclocked.is_empty() and music != null:
		music.set_overclock(false)


func _on_form_changed(hero: Node3D, form: StringName) -> void:
	play_cue(&"patch_form_hammer" if form == &"hammer" else &"patch_form_spell", _pos(hero))


func _on_telegraph(enemy: Node3D, kind: StringName, position: Vector3, _radius: float, duration: float) -> void:
	if kind == &"boss_phase":
		return  # boss_phase signal voices the phase change
	var at: Vector3 = _pos(enemy) if is_instance_valid(enemy) else position
	if TELEGRAPH_CUES.has(kind):
		var special: StringName = TELEGRAPH_CUES[kind]
		play_cue(special, position if kind in [&"algorithm_tiles", &"trending_landing"] else at)
		return
	var table: Dictionary = ENEMY_CUES.get(_enemy_id(enemy), {})
	var windup: StringName = table.get(&"windup", &"boss_windup")
	play_cue(windup, at, 0.0, _windup_rate(windup, duration))


## Playback rate that makes the cue's mean length match the telegraph duration.
func _windup_rate(id: StringName, duration: float) -> float:
	var c: SfxCue = _cues.get(id) as SfxCue
	if c == null or c.streams.is_empty() or duration <= 0.05:
		return 1.0
	var total: float = 0.0
	for s: AudioStream in c.streams:
		total += s.get_length() if s != null else 0.0
	var mean: float = total / float(c.streams.size())
	return clampf(mean / duration, windup_rate_min, windup_rate_max) if mean > 0.0 else 1.0


func _on_enemy_spawned(enemy: Node3D) -> void:
	var table: Dictionary = ENEMY_CUES.get(_enemy_id(enemy), {})
	if table.is_empty():
		return
	# Guardian spawn roars from its landing (telegraph covers the fall); bosses too.
	play_cue(table[&"spawn"], _pos(enemy))


func _on_enemy_attack(enemy: Node3D, attack_id: StringName) -> void:
	var id: StringName = ATTACK_CUES.get(attack_id, &"")
	if id == &"":
		return
	play_cue(id, _pos(enemy))


func _on_enemy_state_changed(enemy: Node3D, state: StringName) -> void:
	if enemy == null or not enemy.is_in_group(&"squad_enemy"):
		return
	var key: int = enemy.get_instance_id()
	if state in [&"chase", &"windup", &"attack", &"recover", &"stagger"]:
		_engaged[key] = weakref(enemy)
	elif state in [&"idle", &"dead"]:
		_engaged.erase(key)
	_update_combat()


func _on_enemy_cue(enemy: Node3D, cue_name: StringName) -> void:
	if cue_name == &"trapped":
		play_cue(&"sudo_trap_snap", _pos(enemy))


func _on_weapon_fired(weapon_id: StringName, muzzle: Transform3D) -> void:
	var id: StringName = SHOT_CUES.get(weapon_id, &"")
	if id == &"":
		return
	if weapon_id == &"sudo_bolt_charged":
		play_cue(&"sudo_charge", muzzle.origin, -6.0)
	play_cue(id, muzzle.origin)
	if music != null:
		music.request_duck(weapon_duck_db)


func _on_hit_landed(info: HitInfo) -> void:
	if info == null or info.target == null or not info.target.is_in_group(&"squad_enemy"):
		return
	var pos: Vector3 = info.position
	var frame: int = Engine.get_physics_frames()
	if AREA_IMPACT_CUES.has(info.weapon_id):
		if int(_area_frame.get(info.weapon_id, -1)) != frame:
			_area_frame[info.weapon_id] = frame
			play_cue(AREA_IMPACT_CUES[info.weapon_id], pos)
	match info.weapon_id:
		&"root_slash":
			play_cue(&"root_slash_hit", pos)
		&"root_charge":
			play_cue(&"root_charge_hit", pos)
		&"patch_hammer":
			play_cue(&"patch_hammer_hit", pos)
		_:
			if not AREA_IMPACT_CUES.has(info.weapon_id):
				play_cue(&"hit_bullet", pos, -2.0 if info.weapon_id in [&"daemon_minigun", &"daemon_turret"] else 0.0)
	if info.is_weakpoint:
		play_cue(&"hit_weakpoint", pos)
	if not info.killed:
		var table: Dictionary = ENEMY_CUES.get(_enemy_id(info.target), {})
		play_cue(table.get(&"hurt", &""), pos)


func _on_enemy_killed(enemy: Node3D, info: HitInfo) -> void:
	if enemy == null or not enemy.is_in_group(&"squad_enemy") and not _is_squad_enemy(enemy):
		return
	var pos: Vector3 = info.position if info != null else _pos(enemy)
	var table: Dictionary = ENEMY_CUES.get(_enemy_id(enemy), {})
	play_cue(table.get(&"death", &"small_death"), pos)
	play_cue(&"kill_confirm", Vector3.ZERO, -4.0)
	_engaged.erase(enemy.get_instance_id())
	_update_combat()


func _on_explosion(position: Vector3, radius: float) -> void:
	if music != null:
		music.request_duck(explosion_duck_db)


func _on_reload_started(weapon_id: StringName, _empty: bool) -> void:
	match weapon_id:
		&"sudo_bolt":
			play_cue(&"sudo_reload", _listener_position())
		&"daemon_minigun":
			play_cue(&"daemon_reload", _listener_position())


func _on_reload_finished(weapon_id: StringName) -> void:
	match weapon_id:
		&"sudo_bolt":
			play_cue(&"sudo_reload_done", _listener_position())
		&"daemon_minigun":
			play_cue(&"daemon_reload_done", _listener_position())


# ------------------------------------------------------------------ minigun / charge loops

func _minigun_tick(hero: Node3D, at: Vector3) -> void:
	var key: int = hero.get_instance_id() if hero != null else 0
	var entry: Dictionary = _minigun.get(key, {})
	if entry.is_empty():
		play_cue(&"daemon_spin_up", at)
		var loop: AudioStreamPlayer3D = _make_loop_player(&"daemon_spin_loop")
		entry = {"loop": loop, "hero": weakref(hero), "last": _time}
		_minigun[key] = entry
		cue_played.emit(&"daemon_spin_loop", at, true)
		if loop != null:
			loop.global_position = at
			if not _inert:
				loop.play()
	entry["last"] = _time


func _stop_minigun(key: int, spin_down: bool) -> void:
	var entry: Dictionary = _minigun.get(key, {})
	if entry.is_empty():
		return
	var loop: AudioStreamPlayer3D = entry.get("loop") as AudioStreamPlayer3D
	var at: Vector3 = loop.global_position if loop != null else Vector3.ZERO
	if loop != null:
		loop.queue_free()
	_minigun.erase(key)
	if spin_down:
		play_cue(&"daemon_spin_down", at)


func _start_charge_loop(tp: Node3D) -> void:
	var c: SfxCue = _cues.get(&"teleporter_charge_loop") as SfxCue
	if c == null:
		return
	cue_played.emit(&"teleporter_charge_loop", _pos(tp), true)
	if _inert:
		return
	var p: AudioStreamPlayer3D = _make_loop_player(&"teleporter_charge_loop")
	if p == null:
		return
	p.global_position = _pos(tp)
	p.play()
	_active[&"teleporter_charge_loop"] = [[p, Time.get_ticks_msec()]]
	p.finished.connect(p.queue_free)
	# stop_cue() calls stop(); free the node afterwards.
	p.tree_exiting.connect(func() -> void: _active.erase(&"teleporter_charge_loop"))


func _make_loop_player(id: StringName) -> AudioStreamPlayer3D:
	var c: SfxCue = _cues.get(id) as SfxCue
	if c == null or c.streams.is_empty():
		return null
	var p := AudioStreamPlayer3D.new()
	p.name = String(id)
	p.stream = c.streams[0]
	p.volume_db = c.volume_db
	p.unit_size = big_unit_size if c.priority >= 8 else unit_size
	p.max_distance = big_max_distance if c.priority >= 8 else max_distance
	p.bus = _bus_or_master(c.bus)
	p.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
	add_child(p, false, Node.INTERNAL_MODE_BACK)
	return p


# ------------------------------------------------------------------ frame logic

func _process(delta: float) -> void:
	_time += delta
	if not _scheduled.is_empty():
		var keep: Array[Array] = []
		for entry: Array in _scheduled:
			if _time >= float(entry[0]):
				play_cue(entry[1], entry[2])
			else:
				keep.append(entry)
		_scheduled = keep
	for key: int in _minigun.keys():
		var entry: Dictionary = _minigun[key]
		var hero: Node3D = (entry["hero"] as WeakRef).get_ref() as Node3D
		var loop: AudioStreamPlayer3D = entry.get("loop") as AudioStreamPlayer3D
		if hero != null and loop != null:
			loop.global_position = hero.global_position + Vector3.UP
		if hero == null or _time - float(entry["last"]) > minigun_release_s:
			_stop_minigun(key, true)
	if _calm_left >= 0.0:
		_calm_left -= delta
		if _calm_left < 0.0 and music != null and engaged_count() == 0:
			music.set_combat(false)


func _update_combat() -> void:
	if music == null:
		return
	if engaged_count() > 0:
		_calm_left = -1.0
		music.set_combat(true)
	elif music.is_combat() and _calm_left < 0.0:
		_calm_left = calm_delay


func _prune_engaged() -> void:
	var listener: Vector3 = _listener_position()
	for key: int in _engaged.keys():
		var e: Node3D = (_engaged[key] as WeakRef).get_ref() as Node3D
		if e == null or not is_instance_valid(e) or not e.is_inside_tree():
			_engaged.erase(key)
		elif engage_radius > 0.0 and e.global_position.distance_to(listener) > engage_radius:
			_engaged.erase(key)


# ------------------------------------------------------------------ helpers

func _enemy_id(enemy: Node) -> StringName:
	if enemy == null or not is_instance_valid(enemy):
		return &""
	var d: Variant = enemy.get(&"def")
	if d is Resource and (d as Resource).get(&"id") != null:
		return StringName(str((d as Resource).get(&"id")))
	return &""


func _is_squad_enemy(enemy: Node) -> bool:
	return _enemy_id(enemy) != &""


func _kit_value(hero: Node, property: StringName, fallback: Variant) -> Variant:
	if hero == null or not is_instance_valid(hero):
		return fallback
	var kit: Variant = hero.get(&"kit")
	if kit is Object and (kit as Object).get(property) != null:
		return (kit as Object).get(property)
	return fallback


func _upgrade_rarity(upgrade_id: StringName) -> int:
	if upgrade_id == &"" or upgrade_catalog_path == "" or not ResourceLoader.exists(upgrade_catalog_path):
		return 0
	var catalog: Script = load(upgrade_catalog_path) as Script
	if catalog == null:
		return 0
	return int(catalog.call(&"rarity", upgrade_id))


func _pos(node: Node) -> Vector3:
	if node is Node3D and is_instance_valid(node) and (node as Node3D).is_inside_tree():
		return (node as Node3D).global_position + Vector3.UP
	return _listener_position()


func _listener_position() -> Vector3:
	var viewport: Viewport = get_viewport()
	var camera: Camera3D = viewport.get_camera_3d() if viewport != null else null
	return camera.global_position if camera != null else Vector3.ZERO


func _build_pools() -> void:
	for i: int in flat_voices:
		var p := AudioStreamPlayer.new()
		p.name = "Flat%02d" % i
		add_child(p, false, Node.INTERNAL_MODE_BACK)
		_flat.append(p)
	for i: int in ui_voices:
		var pu := AudioStreamPlayer.new()
		pu.name = "Ui%02d" % i
		pu.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(pu, false, Node.INTERNAL_MODE_BACK)
		_ui.append(pu)
	for i: int in spatial_voices:
		var p3 := AudioStreamPlayer3D.new()
		p3.name = "Spatial%02d" % i
		p3.unit_size = unit_size
		p3.max_distance = max_distance
		p3.attenuation_filter_cutoff_hz = 9000.0
		p3.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
		add_child(p3, false, Node.INTERNAL_MODE_BACK)
		_spatial.append(p3)


func _register_web_samples() -> void:
	if _inert or not OS.has_feature("web"):
		return
	for c: SfxCue in _cues.values():
		for stream: AudioStream in c.streams:
			if stream != null and stream.can_be_sampled() and not AudioServer.is_stream_registered_as_sample(stream):
				AudioServer.register_stream_as_sample(stream)


func _claim_voice(id: StringName, c: SfxCue) -> Node:
	var now: int = Time.get_ticks_msec()
	var alive: Array = []
	for entry: Array in _active.get(id, []):
		var pl: Node = entry[0]
		if is_instance_valid(pl) and bool(pl.get(&"playing")):
			alive.append(entry)
	if alive.size() >= maxi(1, c.max_voices):
		var oldest: Array = alive.pop_front()
		alive.append([oldest[0], now])
		_active[id] = alive
		return oldest[0]
	var player: Node = _free_player(c)
	if player == null:
		_active[id] = alive
		return null
	for cue_id: StringName in _active.keys():
		var kept: Array = []
		for entry: Array in _active[cue_id]:
			if entry[0] != player:
				kept.append(entry)
		_active[cue_id] = kept
	alive.append([player, now])
	_active[id] = alive
	return player


func _free_player(c: SfxCue) -> Node:
	var pool: Array = _spatial if c.positional else (_ui if c.bus == &"UI" else _flat)
	for candidate: Node in pool:
		if not bool(candidate.get(&"playing")):
			return candidate
	var victim: Node = null
	var victim_time: int = 1 << 62
	for cue_id: StringName in _active.keys():
		var other: SfxCue = _cues.get(cue_id) as SfxCue
		if other == null or other.priority > c.priority:
			continue
		for entry: Array in _active[cue_id]:
			if pool.has(entry[0]) and int(entry[1]) < victim_time:
				victim_time = int(entry[1])
				victim = entry[0]
	return victim


func _pick_variant(id: StringName, c: SfxCue) -> AudioStream:
	var count: int = c.streams.size()
	if count == 1:
		return c.streams[0]
	var last: int = int(_last_variant.get(id, -1))
	var index: int = _rng.randi_range(0, count - 1)
	if index == last:
		index = (index + 1 + _rng.randi_range(0, count - 2)) % count
	_last_variant[id] = index
	return c.streams[index]


func _bus_or_master(bus_name: StringName) -> StringName:
	return bus_name if AudioServer.get_bus_index(bus_name) >= 0 else &"Master"
