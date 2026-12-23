class_name MusicPlayer
extends Node
## Music component (AUD-02). Plays the chapter's explore / combat / overclock layers, the
## main-menu theme and the victory / death stingers on the `Music` bus.
##
## Presentation only: it listens to the CombatEvents autoload and reads GameState.chapter;
## it never writes gameplay state. Layer rules (docs/execution/AUD-02.md):
## - an enemy reports chase / windup / attack / lunge -> combat layer;
## - no engaged enemy for `calm_delay` seconds (all cleared) -> back to explore;
## - overclock_started -> overclock layer; overclock_ended -> combat layer;
## - level_finished -> victory stinger; player_died -> death stinger.
## V2 (D40-AUDIO): a level whose id starts with "v2_" plays `v2_set` instead of its chapter
## set; the V2 main menu (menus.v2_menu_visible()) plays `v2_menu_track`; while the xeno
## witch fights (her first combat state or witch_* cue) `v2_boss_track` replaces the combat
## layer until she dies (state dead / cue witch_dissolve).
## Explore and combat run in sync on two voices; switches wait for the next bar line of
## the playing layer and crossfade with equal power. Hook-up: instance MusicPlayer.tscn
## under AudioDirector's MusicSlot (or AudioDirector.attach_component(&"music", node)).
## The five voices are child AudioStreamPlayer nodes in MusicPlayer.tscn (bus, playback
## type editable there); their volume_db is driven by the fades, so mix levels live in
## `music_volume_db` and each MusicTrack.volume_db.

signal layer_changed(layer: StringName)
signal stinger_started(stinger: StringName)

enum Layer { NONE, EXPLORE, COMBAT, OVERCLOCK, MENU, STINGER }

const LAYER_NAMES: Dictionary = {
	Layer.NONE: &"none", Layer.EXPLORE: &"explore", Layer.COMBAT: &"combat",
	Layer.OVERCLOCK: &"overclock", Layer.MENU: &"menu", Layer.STINGER: &"stinger",
}
## Enemy presentation states that mean "this enemy is fighting the player".
const ENGAGED_STATES: Array[StringName] = [&"alert", &"chase", &"windup", &"attack", &"lunge"]
## States after which an enemy no longer counts as engaged.
const RELEASED_STATES: Array[StringName] = [&"idle", &"dead", &"executed"]
## Boss states that do not start the boss track (any other state counts as fighting).
const BOSS_IDLE_STATES: Array[StringName] = [&"idle", &"dead", &"dying"]

## Chapter sets, indexed by chapter number - 1 (chapter 1 = index 0).
@export var chapters: Array[MusicSet]
@export var belfry_combat: MusicTrack
var _belfry := false
@export var menu_track: MusicTrack
@export var victory_track: MusicTrack
@export var death_track: MusicTrack
@export_group("V2")
## Layers for every level whose id starts with `v2_level_prefix` (chapter ignored).
@export var v2_set: MusicSet
@export var v2_level_prefix: String = "v2_"
## Main-menu theme while the V2 menu is the open main menu.
@export var v2_menu_track: MusicTrack
## Boss loop that replaces the combat layer while a boss enemy (id `boss_enemy_id`) fights.
@export var v2_boss_track: MusicTrack
@export var boss_enemy_id: StringName = &"xeno_witch"
## Fade-in of the combat voice when the boss loop takes over (or hands back) mid-combat.
@export_range(0.05, 4.0, 0.05) var boss_fade_seconds: float = 1.0
@export_group("")
## Bus for voices the scene does not provide (fallback only; scene voices keep their bus).
@export var bus: StringName = &"Music"
## Level of the music under the effects (design: mix far under combat audio).
@export_range(-40.0, 6.0, 0.5) var music_volume_db: float = -10.0
## Seconds without an engaged enemy before combat falls back to explore.
@export_range(0.0, 20.0, 0.1) var calm_delay: float = 4.0
## Crossfade lengths in beats of the playing layer.
@export_range(0.25, 16.0, 0.25) var explore_combat_fade_beats: float = 2.0
@export_range(0.25, 16.0, 0.25) var overclock_fade_beats: float = 0.5
## Switch on the next bar line (true) or immediately (false).
@export var quantize_to_bar: bool = true
## Overclock enters on the next beat (not bar) so the burst lands quickly.
@export_range(0.25, 4.0, 0.25) var overclock_quantize_beats: float = 1.0
## Longest wait for a bar line before switching anyway, in seconds.
@export_range(0.0, 8.0, 0.1) var max_quantize_wait: float = 2.5
## Engaged enemies farther than this from the listener (camera) are ignored; 0 = no limit.
@export_range(0.0, 200.0, 1.0) var engage_radius: float = 40.0
## Fade the layers out under a stinger, in seconds.
@export_range(0.05, 4.0, 0.05) var stinger_duck_seconds: float = 0.6
## After the victory / death stinger, idle in silence (true) or resume explore (false).
@export var silent_after_stinger: bool = true
## Duck the gameplay music briefly under weapon fire / explosions / executions. The
## first event of a burst sets the depth; repeated fire only extends the hold, so an
## automatic weapon cannot make the music pump.
@export var duck_enabled: bool = false
@export_range(0.0, 12.0, 0.1) var weapon_duck_db: float = 2.0
@export_range(0.0, 18.0, 0.1) var explosion_duck_db: float = 6.0
@export_range(0.0, 18.0, 0.1) var execution_duck_db: float = 5.0
@export_range(0.0, 12.0, 0.1) var overclock_duck_db: float = 3.0
## Smooth attack / release time constants in seconds.
@export_range(0.005, 0.5, 0.005) var duck_attack_seconds: float = 0.025
@export_range(0.05, 2.0, 0.01) var duck_release_seconds: float = 0.35
## Keep the duck at full depth while effects keep arriving, then release smoothly.
@export_range(0.0, 0.5, 0.01) var duck_hold_seconds: float = 0.12
## Minimum gap before the same-depth event can start a new duck envelope.
@export_range(0.0, 0.5, 0.01) var duck_min_interval: float = 0.12
## Play the menu theme whenever GameRoot's main menu is open (detected by polling the
## menus node), so the game root needs no extra wiring.
@export var follow_main_menu: bool = true
@export var menus_path: NodePath = ^"../../../MenuLayer/Menus"
## Keep playing while the scene tree is paused (menus, results, pause screen).
@export var play_while_paused: bool = true
## Start the chapter music in _ready without waiting for level_started (demo scenes).
@export var autostart_chapter: int = 0
## Tests only: run even on the Dummy / headless audio driver.
@export var allow_dummy_driver: bool = false
@export var log_changes: bool = false

var _layer: int = Layer.NONE
var _pending: int = Layer.NONE
var _pending_since: float = 0.0
var _pending_beats: float = 4.0
var _chapter: int = 1
var _set: MusicSet
var _engaged: Dictionary = {}
var _calm_left: float = -1.0
var _overclock: bool = false
var _level_active: bool = false
var _inert: bool = false
var _connected: bool = false
var _menu_open: bool = false
var _menus: Node
var _v2_level: bool = false
var _boss: WeakRef = null
var _boss_done: bool = false
var _active_menu: MusicTrack
var _time: float = 0.0
var _recheck_left: float = 0.0
var _duck_db: float = 0.0
var _duck_target_db: float = 0.0
var _duck_hold_left: float = 0.0
var _duck_cooldown_left: float = 0.0
var _film_owner: int = 0
var _film_gain_db: float = 0.0
var _film_target_db: float = 0.0

## Voices: explore and combat play in sync; overclock, menu and stinger are separate.
var _explore: AudioStreamPlayer
var _combat: AudioStreamPlayer
var _overclock_voice: AudioStreamPlayer
var _menu_voice: AudioStreamPlayer
var _stinger: AudioStreamPlayer
## Per-voice fade state: voice -> {from, to, time, length}.
var _fades: Dictionary = {}
var _gains: Dictionary = {}


func _ready() -> void:
	if play_while_paused:
		process_mode = Node.PROCESS_MODE_ALWAYS
	_inert = not allow_dummy_driver and (DisplayServer.get_name() == "headless" or AudioServer.get_driver_name() == "Dummy")
	_explore = _voice_node(&"Explore")
	_combat = _voice_node(&"Combat")
	_overclock_voice = _voice_node(&"Overclock")
	_menu_voice = _voice_node(&"Menu")
	_stinger = _voice_node(&"Stinger")
	_connect_events()
	if follow_main_menu and not menus_path.is_empty():
		_menus = get_node_or_null(menus_path)
	if autostart_chapter > 0:
		set_chapter(autostart_chapter)
		_level_active = true
		_switch_now(Layer.EXPLORE)


func _exit_tree() -> void:
	_disconnect_events()


# ------------------------------------------------------------------ public API

## Current layer name: &"none", &"explore", &"combat", &"overclock", &"menu", &"stinger".
func current_layer() -> StringName:
	return LAYER_NAMES[_layer]


## Layer waiting for its bar line (&"none" when nothing is pending).
func pending_layer() -> StringName:
	return LAYER_NAMES[_pending]


func current_chapter() -> int:
	return _chapter


## Id of the playing music set: &"v2" for the V2 set, else &"c<chapter>".
func current_set_id() -> StringName:
	if _set != null and _set == v2_set:
		return &"v2"
	return StringName("c%d" % _chapter)


## Id of the track on the combat voice (&"" when none), e.g. &"v2_witch_boss".
func combat_track_id() -> StringName:
	var track: MusicTrack = _track_for(Layer.COMBAT)
	return track.id if track != null else &""


## Id of the menu track currently selected (&"" when none).
func menu_track_id() -> StringName:
	return _active_menu.id if _active_menu != null else &""


## True while the boss track replaces the combat layer.
func boss_music_active() -> bool:
	return _boss_active()


## Loads the layers of a chapter (1 or 2). Playing layers restart from the new set.
func set_chapter(chapter: int) -> void:
	var index: int = clampi(chapter, 1, maxi(chapters.size(), 1)) - 1
	var next: MusicSet = chapters[index] if index < chapters.size() else null
	_chapter = chapter
	_apply_set(next)


## Loads the V2 layers (all V2 levels share one set).
func set_v2() -> void:
	_apply_set(v2_set)


func _apply_set(next: MusicSet) -> void:
	if next == _set:
		return
	_set = next
	if _set == null:
		push_warning("MusicPlayer: no MusicSet for chapter %d" % _chapter)
		return
	_explore.stream = _set.explore.stream if _set.explore != null else null
	_combat.stream = _combat_stream()
	_overclock_voice.stream = _set.overclock.stream if _set.overclock != null else null
	if _layer in [Layer.EXPLORE, Layer.COMBAT, Layer.OVERCLOCK]:
		var keep: int = _layer
		_stop_all_voices()
		_layer = Layer.NONE
		_switch_now(keep)


## Requests a layer by name (&"explore", &"combat", &"overclock", &"menu"); the change
## waits for a bar line unless `immediate`. Used by the demo scene and checks.
func request_layer(layer_name: StringName, immediate: bool = false) -> void:
	var target: int = LAYER_NAMES.find_key(layer_name) if LAYER_NAMES.values().has(layer_name) else Layer.NONE
	if target == Layer.NONE or target == Layer.STINGER:
		return
	if immediate:
		_switch_now(target)
	else:
		_request(target)


## Plays &"victory" or &"death" over a fade-out of the layers.
func play_stinger(stinger_name: StringName) -> void:
	var track: MusicTrack = victory_track if stinger_name == &"victory" else death_track if stinger_name == &"death" else null
	if track == null or track.stream == null:
		return
	for voice: AudioStreamPlayer in [_explore, _combat, _overclock_voice, _menu_voice]:
		_fade(voice, -80.0, stinger_duck_seconds)
	_pending = Layer.NONE
	_layer = Layer.STINGER
	_stinger.stream = track.stream
	_set_gain(_stinger, _track_db(track))
	if not _inert:
		_stinger.play()
	stinger_started.emit(stinger_name)
	layer_changed.emit(LAYER_NAMES[_layer])
	_log("stinger %s" % stinger_name)


## Stops all music immediately.
func stop_music() -> void:
	_stop_all_voices()
	_stinger.stop()
	_layer = Layer.NONE
	_pending = Layer.NONE


## Tests only: start real playback objects even on the Dummy/headless driver (call
## stop_music() before quitting). Same effect as allow_dummy_driver set before _ready.
func set_active_for_tests() -> void:
	allow_dummy_driver = true
	if not _inert:
		return
	_inert = false
	# Re-apply the current state so its voices actually start.
	var keep: int = _layer
	_layer = Layer.NONE
	_menu_open = false
	if keep in [Layer.EXPLORE, Layer.COMBAT, Layer.OVERCLOCK]:
		_switch_now(keep)


## Engaged enemies within `engage_radius` of the camera (presentation-side estimate).
func engaged_count() -> int:
	_prune_engaged()
	var count: int = 0
	for key: int in _engaged:
		var enemy: Node3D = (_engaged[key] as WeakRef).get_ref() as Node3D
		if enemy != null and _within_radius(enemy):
			count += 1
	return count


## Seconds until the next bar line of the playing layer (0 with no grid).
func seconds_to_next_bar() -> float:
	return seconds_to_next_grid(0.0)


## Seconds until the next grid line of the playing layer, `beats` long (0 = one bar).
func seconds_to_next_grid(beats: float) -> float:
	var track: MusicTrack = _track_for(_layer)
	var voice: AudioStreamPlayer = _voice_for(_layer)
	if track == null or voice == null or track.bar_seconds() <= 0.0 or not voice.playing:
		return 0.0
	var unit: float = track.bar_seconds() if beats <= 0.0 else track.beat_seconds() * beats
	var pos: float = _position(voice) - track.grid_offset
	return unit - fposmod(pos, unit)


## Effective volume of each voice in dB (for checks and the demo HUD).
func voice_levels() -> Dictionary:
	return {
		&"explore": _explore.volume_db, &"combat": _combat.volume_db,
		&"overclock": _overclock_voice.volume_db, &"menu": _menu_voice.volume_db,
		&"stinger": _stinger.volume_db,
	}


func is_playing_voice(voice_name: StringName) -> bool:
	var voice: AudioStreamPlayer = {&"explore": _explore, &"combat": _combat, &"overclock": _overclock_voice,
		&"menu": _menu_voice, &"stinger": _stinger}.get(voice_name, null)
	return voice != null and voice.playing


## Current automatic duck depth in dB (negative while the music is held down).
func duck_depth_db() -> float:
	return _duck_db


## A scored film can temporarily lower the running exploration and combat
## loops. Preserve their bar position, fades, weapon duck and user bus gain.
## A late release from an outgoing level cannot affect the new one's film.
func set_film_gain(source: Node, gain_db: float, immediate: bool = false) -> void:
	var id: int = source.get_instance_id()
	if gain_db >= 0.0 and _film_owner != id:
		return
	_film_owner = id
	_film_target_db = clampf(gain_db, -80.0, 0.0)
	if immediate or gain_db == 0.0 and _film_gain_db == 0.0:
		_update_film_gain(_film_target_db)


func film_gain_db() -> float:
	return _film_gain_db


# ------------------------------------------------------------------ events

func _connect_events() -> void:
	var events: Node = get_node_or_null(^"/root/CombatEvents")
	if events == null:
		push_warning("MusicPlayer: CombatEvents autoload not found; music follows requests only")
		return
	var table: Array = [
		[&"level_started", _on_level_started], [&"level_finished", _on_level_finished],
		[&"enemy_state_changed", _on_enemy_state_changed], [&"enemy_killed", _on_enemy_killed],
		[&"overclock_started", _on_overclock_started], [&"overclock_ended", _on_overclock_ended],
		[&"weapon_fired", _on_weapon_fired], [&"explosion", _on_explosion],
		[&"execution_started", _on_execution_started],
		[&"player_died", _on_player_died],
		[&"enemy_cue", _on_enemy_cue],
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


func _on_level_started(_level_id: StringName, chapter: int) -> void:
	_belfry = _level_id == &"field_belfry" and belfry_combat != null
	_engaged.clear()
	_calm_left = -1.0
	_overclock = false
	_level_active = true
	_menu_open = false
	_boss = null
	_boss_done = false
	_v2_level = v2_set != null and not v2_level_prefix.is_empty() and String(_level_id).begins_with(v2_level_prefix)
	if _stinger.playing:
		_fade(_stinger, -80.0, 0.3)
	var was_set: MusicSet = _set
	var was_chapter: int = _chapter
	var next_chapter: int = chapter if chapter > 0 else _game_state_chapter()
	var next_set: MusicSet = v2_set if _v2_level else _chapter_set(next_chapter)
	if _belfry:
		# The film owns the opening. Do not start a silent legacy pair.
		stop_music()
		set_chapter(next_chapter)
		_refresh_combat_stream()
		_film_target_db = 0.0
		_update_film_gain(0.0)
		return
	if _layer == Layer.EXPLORE and was_chapter == next_chapter and was_set == next_set and _explore.playing:
		_refresh_combat_stream()
		return
	if _layer in [Layer.STINGER, Layer.NONE]:
		# Silent after a stinger: restart the pair from the top of the loop.
		for voice: AudioStreamPlayer in [_explore, _combat, _overclock_voice]:
			voice.stop()
			_set_gain(voice, -80.0)
			_fades.erase(voice)
	if _v2_level:
		_chapter = next_chapter
		set_v2()
	else:
		set_chapter(next_chapter)
	_refresh_combat_stream()
	_switch_now(Layer.EXPLORE)


func start_belfry_song(from_checkpoint: bool = false) -> void:
	if not _belfry or _menu_open or (not _level_active and not from_checkpoint):
		return
	_level_active = true
	if _stinger.playing:
		_fade(_stinger, -80.0, 0.3)
	_switch_now(Layer.COMBAT)


## The last camera track ends directly in results. Retire the gameplay pair
## once instead of playing it under the finale and raising it again on exit.
func enter_final_score() -> void:
	_level_active = false
	_calm_left = -1.0
	_pending = Layer.NONE
	_layer = Layer.NONE
	for voice: AudioStreamPlayer in [_explore, _combat, _overclock_voice]:
		_fade(voice, -80.0, 0.35)


func _on_level_finished(_stats: Dictionary) -> void:
	_level_active = false
	_engaged.clear()
	_end_boss()
	play_stinger(&"victory")


func _on_player_died(_killer_id: StringName) -> void:
	_level_active = false
	_engaged.clear()
	_end_boss()
	play_stinger(&"death")


func _on_enemy_state_changed(enemy: Node3D, state: StringName) -> void:
	if enemy == null:
		return
	# D40-WEBFIX: offscreen first-use prewarm copies (monster_prewarm.gd freezes them with
	# PROCESS_MODE_DISABLED) still report their _ready state; they are not in the fight.
	if _is_frozen(enemy):
		return
	if _is_boss_enemy(enemy):
		if state == &"dead" or state == &"dying":
			_engaged.erase(enemy.get_instance_id())
			_on_boss_defeated(enemy)
			_update_combat_state()
			return
		if not BOSS_IDLE_STATES.has(state):
			_on_boss_engaged(enemy)
		if _boss_active() and _boss.get_ref() == enemy:
			# Her floats, teleports and phase executions all keep the fight engaged.
			_engaged[enemy.get_instance_id()] = weakref(enemy)
			_update_combat_state()
			return
	var key: int = enemy.get_instance_id()
	# Track every engaged enemy; distance is applied when counting, so an enemy that
	# started chasing far away counts once it comes near.
	if ENGAGED_STATES.has(state):
		_engaged[key] = weakref(enemy)
	elif RELEASED_STATES.has(state):
		_engaged.erase(key)
	_update_combat_state()


func _on_enemy_killed(enemy: Node3D, _info: Object) -> void:
	if enemy != null:
		_engaged.erase(enemy.get_instance_id())
		if _is_boss_enemy(enemy):
			_on_boss_defeated(enemy)
	_update_combat_state()


func _on_enemy_cue(enemy: Node3D, cue: StringName) -> void:
	if enemy == null or _is_frozen(enemy) or not _is_boss_enemy(enemy):
		return
	if cue == &"witch_dissolve":
		_on_boss_defeated(enemy)
	elif String(cue).begins_with("witch_"):
		_on_boss_engaged(enemy)


# ------------------------------------------------------------------ V2 boss music

func _is_boss_enemy(enemy: Node3D) -> bool:
	if boss_enemy_id == &"" or not is_instance_valid(enemy):
		return false
	var data: Variant = enemy.get(&"data") if &"data" in enemy else null
	return data is Object and &"id" in data and StringName(str(data.get(&"id"))) == boss_enemy_id


## True for a node whose processing is switched off by itself or an inheriting ancestor (the
## frozen prewarm copies). A paused tree does not count: pausing is not PROCESS_MODE_DISABLED.
static func _is_frozen(node: Node) -> bool:
	var n: Node = node
	while n != null and is_instance_valid(n):
		if n.process_mode == Node.PROCESS_MODE_DISABLED:
			return true
		if n.process_mode != Node.PROCESS_MODE_INHERIT:
			return false
		n = n.get_parent()
	return false


## The boss joins the fight: the combat voice switches to the boss loop (once per level).
func _on_boss_engaged(enemy: Node3D) -> void:
	if _belfry:
		return
	if v2_boss_track == null or v2_boss_track.stream == null or not _level_active:
		return
	if _boss_done or _boss_active():
		return
	_boss = weakref(enemy)
	_engaged[enemy.get_instance_id()] = weakref(enemy)
	var was_combat: bool = _layer == Layer.COMBAT
	_refresh_combat_stream()
	_log("boss music on")
	if was_combat and not _inert:
		# Already in combat: the boss loop takes over the combat voice with a short fade-in.
		_start_voice(_combat, v2_boss_track, 0.0)
		_fade(_combat, _target_db(Layer.COMBAT), boss_fade_seconds)
	elif not _overclock:
		_calm_left = -1.0
		_request(Layer.COMBAT)


## The boss died: the normal combat layer comes back (the calm timer then returns explore).
func _on_boss_defeated(enemy: Node3D) -> void:
	if _boss == null or _boss.get_ref() != enemy:
		return
	_engaged.erase(enemy.get_instance_id())
	_end_boss()
	_log("boss music off")
	_update_combat_state()


func _end_boss() -> void:
	if _boss == null:
		return
	_boss = null
	_boss_done = true
	var was_playing: bool = _combat.playing
	_refresh_combat_stream()
	if was_playing and not _inert and _layer in [Layer.EXPLORE, Layer.COMBAT, Layer.OVERCLOCK]:
		# Back on the set's combat loop, aligned to the explore loop's bar grid.
		var explore_track: MusicTrack = _set.explore if _set != null else null
		var pos: float = 0.0
		if _explore.playing and _explore.stream != null:
			pos = _position(_explore) - _grid_offset(explore_track)
		_start_voice(_combat, _set.combat if _set != null else null, pos)
		if _layer == Layer.COMBAT:
			_fade(_combat, _target_db(Layer.COMBAT), boss_fade_seconds)


func _boss_active() -> bool:
	if _boss == null:
		return false
	var enemy: Node = _boss.get_ref() as Node
	return enemy != null and is_instance_valid(enemy)


## Puts the right stream on the combat voice (boss loop while the boss fights).
func _refresh_combat_stream() -> void:
	var stream: AudioStream = _combat_stream()
	if _combat.stream != stream:
		_combat.stream = stream


func _combat_stream() -> AudioStream:
	var track := _track_for(Layer.COMBAT)
	return track.stream if track != null else null


func _chapter_set(chapter: int) -> MusicSet:
	var index: int = clampi(chapter, 1, maxi(chapters.size(), 1)) - 1
	return chapters[index] if index < chapters.size() else null


func _on_overclock_started() -> void:
	if _belfry:
		return
	_overclock = true
	_request_duck(overclock_duck_db)
	if _level_active:
		_request(Layer.OVERCLOCK)


func _on_overclock_ended() -> void:
	if _belfry:
		return
	_overclock = false
	_request_duck(overclock_duck_db * 0.5)
	if _level_active:
		# Back to combat; if nobody is engaged the calm timer brings explore back later.
		_request(Layer.COMBAT)
		if engaged_count() == 0:
			_calm_left = calm_delay


func _on_weapon_fired(_weapon_id: StringName, _muzzle: Transform3D) -> void:
	_request_duck(weapon_duck_db)


func _on_explosion(_position: Vector3, _radius: float) -> void:
	_request_duck(explosion_duck_db)


func _on_execution_started(_enemy: Node3D) -> void:
	_request_duck(execution_duck_db)


func _update_combat_state() -> void:
	if _belfry:
		return
	if not _level_active or _overclock:
		return
	if engaged_count() > 0:
		_calm_left = -1.0
		if _layer != Layer.COMBAT or _pending == Layer.EXPLORE:
			_request(Layer.COMBAT)
	elif _layer == Layer.COMBAT or _pending == Layer.COMBAT:
		if _calm_left < 0.0:
			_calm_left = calm_delay


# ------------------------------------------------------------------ frame logic

func _process(delta: float) -> void:
	var step: float = delta / maxf(Engine.time_scale, 0.0001)  # real time, ignores hit-stop
	_time += step
	_poll_menu()
	_recheck_left -= step
	if _recheck_left <= 0.0:
		_recheck_left = 0.25
		_update_combat_state()
	if _calm_left >= 0.0 and not _overclock:
		if engaged_count() > 0:
			_calm_left = -1.0
		else:
			_calm_left -= step
			if _calm_left < 0.0 and _level_active:
				_request(Layer.EXPLORE)
	if _pending != Layer.NONE:
		var wait: float = _time - _pending_since
		if not quantize_to_bar or wait >= max_quantize_wait or _at_grid_line(step, _pending_beats):
			_switch_now(_pending)
	_advance_fades(step)
	_advance_duck(step)
	if _layer == Layer.STINGER and not _stinger.playing and not silent_after_stinger and _level_active:
		_switch_now(Layer.EXPLORE)


func _poll_menu() -> void:
	if _menus == null or not is_instance_valid(_menus) or not _menus.has_method(&"main_menu_visible"):
		return
	var open: bool = bool(_menus.call(&"main_menu_visible"))
	if open == _menu_open:
		if open and _layer == Layer.MENU and _menu_choice() != _active_menu:
			# Classic and V2 menus swapped while a menu stayed open: change the theme.
			_layer = Layer.NONE
			_switch_now(Layer.MENU)
		return
	_menu_open = open
	if open:
		_level_active = false
		_engaged.clear()
		_switch_now(Layer.MENU)
	elif _layer == Layer.MENU:
		_fade(_menu_voice, -80.0, 0.5)
		_layer = Layer.NONE


func _at_grid_line(step: float, beats: float) -> bool:
	var to_line: float = seconds_to_next_grid(beats)
	if to_line <= 0.0:
		return true
	return to_line <= step * 1.5


func _request(target: int) -> void:
	if target == _layer and _pending == Layer.NONE:
		return
	if target == _layer:
		_pending = Layer.NONE
		return
	if _pending != target:
		_pending = target
		_pending_since = _time
		# Into overclock: next beat; everything else: next bar line (0 = one bar).
		_pending_beats = overclock_quantize_beats if target == Layer.OVERCLOCK else 0.0


func _switch_now(target: int) -> void:
	_pending = Layer.NONE
	if target == _layer:
		return
	var previous: int = _layer
	_layer = target
	match target:
		Layer.EXPLORE, Layer.COMBAT:
			_ensure_sync_pair(previous)
			var beats: float = explore_combat_fade_beats
			if previous == Layer.OVERCLOCK:
				beats = overclock_fade_beats
			var fade: float = _beats_to_seconds(beats)
			_fade(_explore, _target_db(Layer.EXPLORE) if target == Layer.EXPLORE else -80.0, fade)
			_fade(_combat, _target_db(Layer.COMBAT) if target == Layer.COMBAT else -80.0, fade)
			_fade(_overclock_voice, -80.0, fade)
			_fade(_menu_voice, -80.0, fade)
		Layer.OVERCLOCK:
			if _overclock_voice.stream != null:
				_set_gain(_overclock_voice, -80.0)
				if not _inert:
					_overclock_voice.play(0.0)
			var fast: float = _beats_to_seconds(overclock_fade_beats)
			_fade(_overclock_voice, _target_db(Layer.OVERCLOCK), fast * 0.5)
			_fade(_explore, -80.0, fast)
			_fade(_combat, -80.0, fast)
		Layer.MENU:
			if _stinger.playing:
				_fade(_stinger, -80.0, 0.3)
			_active_menu = _menu_choice()
			if _active_menu != null and _active_menu.stream != null:
				if _menu_voice.stream != _active_menu.stream:
					_menu_voice.stream = _active_menu.stream
				if not _menu_voice.playing:
					_set_gain(_menu_voice, -80.0)
					if not _inert:
						_menu_voice.play(0.0)
			_fade(_menu_voice, _target_db(Layer.MENU), 1.0)
			for voice: AudioStreamPlayer in [_explore, _combat, _overclock_voice]:
				_fade(voice, -80.0, 0.6)
	layer_changed.emit(LAYER_NAMES[_layer])
	_log("layer %s -> %s" % [LAYER_NAMES[previous], LAYER_NAMES[_layer]])


## Explore and combat share a bar grid: start both together, or align a stopped one to
## the playing one so the crossfade stays on the beat.
func _ensure_sync_pair(previous: int) -> void:
	if _inert:
		return
	var explore_on: bool = _explore.playing and _explore.stream != null
	var combat_on: bool = _combat.playing and _combat.stream != null
	if explore_on and combat_on:
		return
	var explore_track: MusicTrack = _set.explore if _set != null else null
	var combat_track: MusicTrack = _track_for(Layer.COMBAT)
	# The standalone belfry song has no common grid with exploration.
	# Keep its first bar for combat instead of running through the opening film.
	if _belfry and combat_track == belfry_combat:
		if _layer == Layer.COMBAT and not combat_on:
			_start_voice(_combat, combat_track, 0.0)
		return
	if explore_on and not combat_on and _boss_active():
		# The boss loop has its own tempo: start it from the top instead of following.
		_start_voice(_combat, combat_track, 0.0)
		return
	if explore_on or combat_on:
		# Start the silent partner at the same musical position (bar lines coincide;
		# each file's grid_offset marks where its bar lines sit).
		var lead: AudioStreamPlayer = _explore if explore_on else _combat
		var lead_track: MusicTrack = explore_track if explore_on else combat_track
		var follow: AudioStreamPlayer = _combat if explore_on else _explore
		var follow_track: MusicTrack = combat_track if explore_on else explore_track
		_start_voice(follow, follow_track, _position(lead) - _grid_offset(lead_track))
		return
	_start_voice(_explore, explore_track, 0.0)
	_start_voice(_combat, combat_track, 0.0)


## Starts a loop voice silently at a musical position (seconds after its first bar line).
func _start_voice(voice: AudioStreamPlayer, track: MusicTrack, musical_pos: float) -> void:
	if voice.stream == null:
		return
	var length: float = voice.stream.get_length()
	var pos: float = musical_pos + _grid_offset(track)
	if length > 0.0:
		pos = fposmod(pos, length)
	_set_gain(voice, -80.0)
	voice.play(pos)


func _grid_offset(track: MusicTrack) -> float:
	return track.grid_offset if track != null else 0.0


# ------------------------------------------------------------------ voices and fades

## Voice from the scene (child AudioStreamPlayer of that name), or a fallback voice.
func _voice_node(voice_name: StringName) -> AudioStreamPlayer:
	var voice: AudioStreamPlayer = get_node_or_null(NodePath(String(voice_name))) as AudioStreamPlayer
	if voice == null:
		voice = AudioStreamPlayer.new()
		voice.name = voice_name
		voice.bus = bus
		voice.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
		add_child(voice, false, Node.INTERNAL_MODE_BACK)
	if AudioServer.get_bus_index(voice.bus) < 0:
		push_warning("MusicPlayer: bus %s missing, %s plays on Master" % [voice.bus, voice_name])
		voice.bus = &"Master"
	voice.volume_db = -80.0
	_gains[voice] = -80.0
	return voice


func _stop_all_voices() -> void:
	for voice: AudioStreamPlayer in [_explore, _combat, _overclock_voice, _menu_voice]:
		voice.stop()
		_set_gain(voice, -80.0)
	_fades.clear()


func _fade(voice: AudioStreamPlayer, to_db: float, seconds: float) -> void:
	var from_db: float = _gains.get(voice, voice.volume_db)
	if is_equal_approx(from_db, to_db) and not _fades.has(voice):
		if to_db <= -79.0 and voice.playing and not _keeps_running(voice):
			voice.stop()
		return
	_fades[voice] = {"from": from_db, "to": to_db, "time": 0.0, "length": maxf(seconds, 0.001)}


## Explore/combat keep running silently during play so the pair stays in sync; under the
## menu or a stinger (or when stopped) they stop like the other voices.
func _keeps_running(voice: AudioStreamPlayer) -> bool:
	return (voice == _explore or voice == _combat) \
		and _layer in [Layer.EXPLORE, Layer.COMBAT, Layer.OVERCLOCK]


## Equal-power crossfade: interpolate amplitude along a sine/cosine quarter.
func _advance_fades(step: float) -> void:
	for voice: AudioStreamPlayer in _fades.keys():
		var f: Dictionary = _fades[voice]
		f["time"] = float(f["time"]) + step
		var k: float = clampf(float(f["time"]) / float(f["length"]), 0.0, 1.0)
		var a_from: float = db_to_linear(float(f["from"])) if float(f["from"]) > -79.0 else 0.0
		var a_to: float = db_to_linear(float(f["to"])) if float(f["to"]) > -79.0 else 0.0
		var amp: float = a_from * cos(k * PI * 0.5) + a_to * sin(k * PI * 0.5)
		_set_gain(voice, linear_to_db(amp) if amp > 0.0001 else -80.0)
		if k >= 1.0:
			_fades.erase(voice)
			_set_gain(voice, float(f["to"]))
			if float(f["to"]) <= -79.0 and not _keeps_running(voice):
				voice.stop()


func _set_gain(voice: AudioStreamPlayer, value_db: float) -> void:
	_gains[voice] = value_db
	_apply_duck(voice)


## Requests a temporary music hold. A deeper event (explosion during gunfire) may
## interrupt the cooldown; repeated same-depth fire keeps the hold but never re-attacks.
func _request_duck(depth_db: float) -> void:
	if not duck_enabled or depth_db <= 0.0:
		return
	if _layer not in [Layer.EXPLORE, Layer.COMBAT, Layer.OVERCLOCK]:
		return
	var active_depth: float = absf(_duck_target_db)
	if depth_db + 0.05 < active_depth:
		return
	var deeper: bool = depth_db > active_depth + 0.05
	if _duck_cooldown_left > 0.0 and not deeper:
		if active_depth > 0.0:
			_duck_hold_left = maxf(_duck_hold_left, duck_hold_seconds)
		return
	_duck_target_db = -depth_db
	_duck_hold_left = maxf(_duck_hold_left, duck_hold_seconds)
	_duck_cooldown_left = duck_min_interval


func _advance_duck(step: float) -> void:
	if _film_gain_db != _film_target_db:
		var seconds: float = 0.12 if _film_target_db < _film_gain_db else 0.26
		if _layer in [Layer.STINGER, Layer.MENU]:
			# Let the outgoing music fade out before lifting the film trim.
			seconds = maxf(stinger_duck_seconds, 0.6) + 0.15
		_update_film_gain(move_toward(_film_gain_db, _film_target_db, 30.0 * step / seconds))
	_duck_cooldown_left = maxf(_duck_cooldown_left - step, 0.0)
	if _duck_hold_left > 0.0:
		_duck_hold_left = maxf(_duck_hold_left - step, 0.0)
	elif _duck_target_db < 0.0:
		_duck_target_db = 0.0
	var tau: float = duck_attack_seconds if _duck_target_db < _duck_db else duck_release_seconds
	var alpha: float = 1.0 - exp(-step / maxf(tau, 0.001))
	var next_db: float = lerpf(_duck_db, _duck_target_db, alpha)
	if absf(next_db - _duck_target_db) < 0.005:
		next_db = _duck_target_db
	if is_equal_approx(next_db, _duck_db):
		return
	_duck_db = next_db
	for voice: AudioStreamPlayer in [_explore, _combat, _overclock_voice, _menu_voice, _stinger]:
		_apply_duck(voice)


func _update_film_gain(gain_db: float) -> void:
	_film_gain_db = gain_db
	if gain_db == 0.0:
		_film_owner = 0
	for voice: AudioStreamPlayer in [_explore, _combat, _overclock_voice]:
		_apply_duck(voice)


func _apply_duck(voice: AudioStreamPlayer) -> void:
	var base_db: float = float(_gains.get(voice, -80.0))
	if base_db <= -79.0:
		voice.volume_db = -80.0
	else:
		var film: float = 0.0 if voice == _menu_voice or voice == _stinger else _film_gain_db
		# The supplied combat master already leaves space for gunfire.
		var dip := 0.0 if _belfry and voice == _combat else _duck_db
		voice.volume_db = clampf(base_db + dip + film, -80.0, 12.0)


func _target_db(layer: int) -> float:
	return _track_db(_track_for(layer))


func _track_db(track: MusicTrack) -> float:
	return music_volume_db + (track.volume_db if track != null else 0.0)


func _track_for(layer: int) -> MusicTrack:
	match layer:
		Layer.EXPLORE:
			return _set.explore if _set != null else null
		Layer.COMBAT:
			if _boss_active() and v2_boss_track != null:
				return v2_boss_track
			if _belfry:
				return belfry_combat
			return _set.combat if _set != null else null
		Layer.OVERCLOCK:
			return _set.overclock if _set != null else null
		Layer.MENU:
			return _active_menu if _active_menu != null else menu_track
	return null


## Menu theme for the open main menu: the V2 theme while the V2 menu shows.
func _menu_choice() -> MusicTrack:
	if v2_menu_track != null and _menus != null and is_instance_valid(_menus) \
			and _menus.has_method(&"v2_menu_visible") and bool(_menus.call(&"v2_menu_visible")):
		return v2_menu_track
	return menu_track


func _voice_for(layer: int) -> AudioStreamPlayer:
	match layer:
		Layer.EXPLORE:
			return _explore
		Layer.COMBAT:
			return _combat
		Layer.OVERCLOCK:
			return _overclock_voice
		Layer.MENU:
			return _menu_voice
	return null


func _beats_to_seconds(beats: float) -> float:
	var track: MusicTrack = _track_for(_layer)
	var beat: float = track.beat_seconds() if track != null else 0.5
	return beats * (beat if beat > 0.0 else 0.5)


func _position(voice: AudioStreamPlayer) -> float:
	if not voice.playing:
		return 0.0
	return voice.get_playback_position() + AudioServer.get_time_since_last_mix()


func _prune_engaged() -> void:
	for key: int in _engaged.keys():
		var ref: WeakRef = _engaged[key]
		var enemy: Node = ref.get_ref() as Node
		if enemy == null or not is_instance_valid(enemy) or not enemy.is_inside_tree():
			_engaged.erase(key)


func _within_radius(enemy: Node3D) -> bool:
	if engage_radius <= 0.0 or not enemy.is_inside_tree():
		return true
	var camera: Camera3D = get_viewport().get_camera_3d() if get_viewport() != null else null
	if camera == null:
		return true
	return camera.global_position.distance_to(enemy.global_position) <= engage_radius


func _game_state_chapter() -> int:
	var state: Node = get_node_or_null(^"/root/GameState")
	return int(state.get(&"chapter")) if state != null else 1


func _log(text: String) -> void:
	if log_changes:
		print("MusicPlayer: ", text)
