class_name SquadMusicPlayer
extends Node
## Squad-mode music (SQ-AUD). Presentation only: it is driven by SquadAudioDirector, which
## listens to SquadEvents / CombatEvents and never writes gameplay state.
##
## Voices (child AudioStreamPlayer nodes in SquadAudioDirector.tscn, bus Music):
##   Explore + Combat  base pair, started together and kept in sync; equal-power crossfade on
##                     the next bar line of the playing layer;
##   Charge            add-layer while the teleporter charges (same grid, started in sync);
##   Overclock         add-layer while any hero is overclocked (enters on the next beat);
##   Boss              guardian / final boss loop, replaces the map layers (its own overclock
##                     add-layer uses the Overclock voice with the boss set's stream);
##   Menu / Stinger    menu theme; ending and fail cues.
## Ducking under weapon fire and explosions follows MusicPlayer (AUD-05): the first event of
## a burst sets the depth, repeats only extend the hold.

signal state_changed(state: StringName)

enum Mode { NONE, MENU, MAP, BOSS, STINGER }

const MODE_NAMES: Dictionary = {Mode.NONE: &"none", Mode.MENU: &"menu", Mode.MAP: &"map",
	Mode.BOSS: &"boss", Mode.STINGER: &"stinger"}

## Map sets, indexed by map number - 1.
@export var maps: Array[SquadMusicSet]
@export var menu_track: MusicTrack
@export var guardian_track: MusicTrack
@export var guardian_overclock: MusicTrack
@export var final_track: MusicTrack
@export var final_overclock: MusicTrack
@export var ending_track: MusicTrack
@export var fail_track: MusicTrack
@export_range(-40.0, 6.0, 0.5) var music_volume_db: float = -10.0
@export_range(0.25, 16.0, 0.25) var base_fade_beats: float = 2.0
@export_range(0.25, 16.0, 0.25) var add_layer_fade_beats: float = 1.0
@export_range(0.05, 6.0, 0.05) var boss_fade_seconds: float = 1.2
@export var quantize_to_bar: bool = true
@export_range(0.0, 8.0, 0.1) var max_quantize_wait: float = 2.5
@export var duck_enabled: bool = false
@export_range(0.0, 12.0, 0.1) var weapon_duck_db: float = 2.0
@export_range(0.0, 18.0, 0.1) var explosion_duck_db: float = 6.0
@export_range(0.005, 0.5, 0.005) var duck_attack_seconds: float = 0.025
@export_range(0.05, 2.0, 0.01) var duck_release_seconds: float = 0.35
@export_range(0.0, 0.5, 0.01) var duck_hold_seconds: float = 0.12
@export_range(0.0, 0.5, 0.01) var duck_min_interval: float = 0.12
@export var play_while_paused: bool = true
## Tests only: run on the Dummy / headless driver.
@export var allow_dummy_driver: bool = false

var _mode: int = Mode.NONE
var _map: SquadMusicSet
var _map_index: int = 0
var _combat: bool = false
var _charge: bool = false
var _overclock: bool = false
var _boss_final: bool = false
var _pending_combat: int = -1
var _pending_since: float = 0.0
var _time: float = 0.0
var _inert: bool = false
var _fades: Dictionary = {}
var _gains: Dictionary = {}
var _duck_db: float = 0.0
var _duck_target_db: float = 0.0
var _duck_hold_left: float = 0.0
var _duck_cooldown_left: float = 0.0

@onready var _explore: AudioStreamPlayer = $Explore
@onready var _combat_voice: AudioStreamPlayer = $Combat
@onready var _charge_voice: AudioStreamPlayer = $Charge
@onready var _overclock_voice: AudioStreamPlayer = $Overclock
@onready var _boss: AudioStreamPlayer = $Boss
@onready var _menu: AudioStreamPlayer = $Menu
@onready var _stinger: AudioStreamPlayer = $Stinger


func _ready() -> void:
	if play_while_paused:
		process_mode = Node.PROCESS_MODE_ALWAYS
	_inert = not allow_dummy_driver and (DisplayServer.get_name() == "headless" or AudioServer.get_driver_name() == "Dummy")
	for v: AudioStreamPlayer in _voices():
		_set_gain(v, -80.0)


# ------------------------------------------------------------------ queries (checks, HUD)

func state() -> StringName:
	return MODE_NAMES[_mode]


func map_index() -> int:
	return _map_index


func is_combat() -> bool:
	return _combat


func is_charge_layer_on() -> bool:
	return _charge


func is_overclock_layer_on() -> bool:
	return _overclock


## Stream currently assigned to a voice (&"explore", &"combat", &"charge", &"overclock",
## &"boss", &"menu", &"stinger").
func voice_stream(voice_name: StringName) -> AudioStream:
	var v: AudioStreamPlayer = _voice_named(voice_name)
	return v.stream if v != null else null


## Target gain of a voice in dB (-80 = silent), ignoring fades still in progress.
func voice_target_db(voice_name: StringName) -> float:
	var v: AudioStreamPlayer = _voice_named(voice_name)
	if v == null:
		return -80.0
	var fade: Dictionary = _fades.get(v, {})
	return float(fade.get("to", _gains.get(v, -80.0)))


func voice_playing(voice_name: StringName) -> bool:
	var v: AudioStreamPlayer = _voice_named(voice_name)
	return v != null and v.playing


func duck_depth_db() -> float:
	return _duck_db


# ------------------------------------------------------------------ control (director)

func play_menu() -> void:
	_mode = Mode.MENU
	_combat = false
	_charge = false
	_overclock = false
	_pending_combat = -1
	_start(_menu, menu_track, 0.0)
	_fade(_menu, _track_db(menu_track), 1.0)
	for v: AudioStreamPlayer in [_explore, _combat_voice, _charge_voice, _overclock_voice, _boss, _stinger]:
		_fade(v, -80.0, 0.6)
	state_changed.emit(state())


## Map music, explore layer first (map number 1..4).
func play_map(index: int) -> void:
	var set_index: int = clampi(index, 1, maxi(maps.size(), 1)) - 1
	_map = maps[set_index] if set_index < maps.size() else null
	_map_index = index
	_mode = Mode.MAP
	_combat = false
	_charge = false
	_overclock = false
	_pending_combat = -1
	_boss_final = false
	if _map == null:
		push_warning("SquadMusicPlayer: no music set for map %d" % index)
		return
	for v: AudioStreamPlayer in [_menu, _boss, _stinger]:
		_fade(v, -80.0, 0.8)
	var stagger: float = 0.0
	_assign(_explore, _map.explore)
	_assign(_combat_voice, _map.combat)
	_assign(_charge_voice, _map.charge)
	_assign(_overclock_voice, _map.overclock)
	for v: AudioStreamPlayer in [_explore, _combat_voice, _charge_voice, _overclock_voice]:
		_set_gain(v, -80.0)
		_fades.erase(v)
		if not _inert and v.stream != null:
			v.play(stagger)
	_fade(_explore, _track_db(_map.explore), 1.5)
	state_changed.emit(state())


## Explore <-> combat on the next bar line of the base pair.
func set_combat(on: bool) -> void:
	if _mode != Mode.MAP or on == _combat:
		_pending_combat = -1 if on == _combat else _pending_combat
		return
	_pending_combat = 1 if on else 0
	_pending_since = _time
	if not quantize_to_bar:
		_apply_combat()


## Charge add-layer (teleporter charging), on the next beat.
func set_charge(on: bool) -> void:
	if on == _charge:
		return
	_charge = on
	if _mode == Mode.MAP and _map != null:
		_fade(_charge_voice, _track_db(_map.charge) if on else -80.0, _beats(add_layer_fade_beats))
	state_changed.emit(state())


## Overclock add-layer (any hero overclocked).
func set_overclock(on: bool) -> void:
	if on == _overclock:
		return
	_overclock = on
	var track: MusicTrack = null
	if _mode == Mode.MAP and _map != null:
		track = _map.overclock
	elif _mode == Mode.BOSS:
		track = final_overclock if _boss_final else guardian_overclock
	if track != null:
		_fade(_overclock_voice, _track_db(track) if on else -80.0, _beats(0.5) if on else _beats(add_layer_fade_beats))
	state_changed.emit(state())


## Guardian (final = false) or final boss music; replaces the map layers.
func play_boss(final: bool) -> void:
	var track: MusicTrack = final_track if final else guardian_track
	if track == null:
		return
	_mode = Mode.BOSS
	_boss_final = final
	_pending_combat = -1
	_start(_boss, track, 0.0)
	_fade(_boss, _track_db(track), boss_fade_seconds)
	var oc: MusicTrack = final_overclock if final else guardian_overclock
	_assign(_overclock_voice, oc)
	_set_gain(_overclock_voice, -80.0)
	_fades.erase(_overclock_voice)
	if not _inert and oc != null:
		_overclock_voice.play(0.0)
	if _overclock and oc != null:
		_fade(_overclock_voice, _track_db(oc), _beats(0.5))
	for v: AudioStreamPlayer in [_explore, _combat_voice, _charge_voice, _menu, _stinger]:
		_fade(v, -80.0, boss_fade_seconds)
	state_changed.emit(state())


## Back from boss music to the current map's layers (guardian defeated).
func end_boss() -> void:
	if _mode != Mode.BOSS:
		return
	_fade(_boss, -80.0, boss_fade_seconds)
	_fade(_overclock_voice, -80.0, boss_fade_seconds * 0.5)
	if _map_index > 0:
		var keep_combat: bool = _combat
		play_map(_map_index)
		if keep_combat:
			set_combat(true)


## &"ending" or &"fail" over a fade-out of everything else.
func play_stinger(stinger_name: StringName) -> void:
	var track: MusicTrack = ending_track if stinger_name == &"ending" else fail_track if stinger_name == &"fail" else null
	if track == null:
		return
	_mode = Mode.STINGER
	_pending_combat = -1
	for v: AudioStreamPlayer in [_explore, _combat_voice, _charge_voice, _overclock_voice, _boss, _menu]:
		_fade(v, -80.0, 0.6)
	_start(_stinger, track, 0.0)
	_set_gain(_stinger, _track_db(track))
	state_changed.emit(state())


func stop_music() -> void:
	for v: AudioStreamPlayer in _voices():
		v.stop()
		_set_gain(v, -80.0)
	_fades.clear()
	_mode = Mode.NONE
	_combat = false
	_charge = false
	_overclock = false
	_pending_combat = -1
	state_changed.emit(state())


func request_duck(depth_db: float) -> void:
	if not duck_enabled or depth_db <= 0.0 or _mode in [Mode.MENU, Mode.STINGER, Mode.NONE]:
		return
	if -depth_db < _duck_target_db - 0.01:
		_duck_target_db = -depth_db
		_duck_cooldown_left = duck_min_interval
	elif _duck_cooldown_left > 0.0 and -depth_db > _duck_target_db + 0.01:
		return
	_duck_hold_left = duck_hold_seconds


## Tests only: start real voices on the Dummy driver.
func set_active_for_tests() -> void:
	allow_dummy_driver = true
	_inert = false


## Seconds to the next grid line (`beats` long; 0 = one bar) of the playing base layer.
func seconds_to_next_grid(beats: float) -> float:
	var track: MusicTrack = _base_track()
	var voice: AudioStreamPlayer = _combat_voice if _combat else _explore
	if track == null or track.bar_seconds() <= 0.0 or voice == null or not voice.playing:
		return 0.0
	var unit: float = track.bar_seconds() if beats <= 0.0 else track.beat_seconds() * beats
	var pos: float = voice.get_playback_position() + AudioServer.get_time_since_last_mix() - track.grid_offset
	return unit - fposmod(pos, unit)


# ------------------------------------------------------------------ frame logic

func _process(delta: float) -> void:
	var step: float = delta / maxf(Engine.time_scale, 0.0001)
	_time += step
	if _pending_combat >= 0:
		var wait: float = _time - _pending_since
		var to_line: float = seconds_to_next_grid(0.0)
		if wait >= max_quantize_wait or to_line <= 0.0 or to_line <= step * 1.5:
			_apply_combat()
	_advance_fades(step)
	_advance_duck(step)


func _apply_combat() -> void:
	if _pending_combat < 0 or _map == null:
		_pending_combat = -1
		return
	_combat = _pending_combat == 1
	_pending_combat = -1
	var fade: float = _beats(base_fade_beats)
	_fade(_explore, -80.0 if _combat else _track_db(_map.explore), fade)
	_fade(_combat_voice, _track_db(_map.combat) if _combat else -80.0, fade)
	state_changed.emit(state())


func _advance_fades(step: float) -> void:
	for v: AudioStreamPlayer in _fades.keys():
		var f: Dictionary = _fades[v]
		f["time"] = float(f["time"]) + step
		var t: float = clampf(float(f["time"]) / maxf(float(f["length"]), 0.0001), 0.0, 1.0)
		# Equal-power in the linear domain.
		var from_lin: float = db_to_linear(float(f["from"]))
		var to_lin: float = db_to_linear(float(f["to"]))
		var a: float = cos(t * PI * 0.5)
		var b: float = sin(t * PI * 0.5)
		var lin: float = sqrt(maxf(from_lin * from_lin * a * a + to_lin * to_lin * b * b, 0.0))
		_set_gain(v, linear_to_db(maxf(lin, 0.0001)))
		if t >= 1.0:
			_set_gain(v, float(f["to"]))
			_fades.erase(v)


func _advance_duck(step: float) -> void:
	_duck_cooldown_left = maxf(_duck_cooldown_left - step, 0.0)
	if _duck_hold_left > 0.0:
		_duck_hold_left -= step
	else:
		_duck_target_db = 0.0
	var tau: float = duck_attack_seconds if _duck_target_db < _duck_db else duck_release_seconds
	_duck_db += (_duck_target_db - _duck_db) * (1.0 - exp(-step / maxf(tau, 0.001)))
	for v: AudioStreamPlayer in _voices():
		v.volume_db = float(_gains.get(v, -80.0)) + music_volume_db + _duck_db


# ------------------------------------------------------------------ helpers

func _voices() -> Array[AudioStreamPlayer]:
	return [_explore, _combat_voice, _charge_voice, _overclock_voice, _boss, _menu, _stinger]


func _voice_named(voice_name: StringName) -> AudioStreamPlayer:
	return {&"explore": _explore, &"combat": _combat_voice, &"charge": _charge_voice, &"overclock": _overclock_voice,
		&"boss": _boss, &"menu": _menu, &"stinger": _stinger}.get(voice_name, null)


func _base_track() -> MusicTrack:
	if _map == null:
		return null
	return _map.combat if _combat else _map.explore


func _assign(v: AudioStreamPlayer, track: MusicTrack) -> void:
	v.stream = track.stream if track != null else null


func _start(v: AudioStreamPlayer, track: MusicTrack, from: float) -> void:
	if track == null or track.stream == null:
		return
	if v.stream != track.stream or not v.playing:
		v.stream = track.stream
		_set_gain(v, -80.0)
		_fades.erase(v)
		if not _inert:
			v.play(from)


func _fade(v: AudioStreamPlayer, to_db: float, seconds: float) -> void:
	var current: float = float(_gains.get(v, -80.0))
	if seconds <= 0.0:
		_set_gain(v, to_db)
		_fades.erase(v)
		return
	_fades[v] = {"from": current, "to": to_db, "time": 0.0, "length": seconds}


func _set_gain(v: AudioStreamPlayer, db: float) -> void:
	_gains[v] = db
	v.volume_db = db + music_volume_db + _duck_db


func _track_db(track: MusicTrack) -> float:
	return track.volume_db if track != null else -80.0


func _beats(beats: float) -> float:
	var track: MusicTrack = _base_track()
	if track == null or track.bpm <= 0.0:
		return beats * 0.5
	return track.beat_seconds() * beats
