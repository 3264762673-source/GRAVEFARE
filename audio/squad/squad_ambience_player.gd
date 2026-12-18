class_name SquadAmbiencePlayer
extends Node
## One looping ambience bed per map (SQ-AUD) on the Ambience bus, with optional sparse spot
## sounds (AmbienceSound resources) played around the listener. Presentation only; driven by
## SquadAudioDirector on map_started.

## Beds indexed by map number - 1.
@export var beds: Array[AudioStream]
## Mix level per bed (dB), same order as `beds`.
@export var bed_volume_db: PackedFloat32Array
@export_range(-60.0, 6.0, 0.5) var ambience_volume_db: float = 0.0
@export_range(0.1, 10.0, 0.1) var crossfade_seconds: float = 2.0
## Spot sounds per map: map number -> Array of AmbienceSound (scheduled at random intervals).
@export var spots_map1: Array[AmbienceSound]
@export var spots_map2: Array[AmbienceSound]
@export var spots_map3: Array[AmbienceSound]
@export var spots_map4: Array[AmbienceSound]
@export var allow_dummy_driver: bool = false

signal spot_played(id: StringName, position: Vector3)

var _map: int = 0
var _active: AudioStreamPlayer
var _fade_t: float = -1.0
var _spot_left: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _inert: bool = false

@onready var _a: AudioStreamPlayer = $BedA
@onready var _b: AudioStreamPlayer = $BedB
@onready var _spot: AudioStreamPlayer3D = $Spot


func _ready() -> void:
	_rng.randomize()
	_inert = not allow_dummy_driver and (DisplayServer.get_name() == "headless" or AudioServer.get_driver_name() == "Dummy")
	_a.volume_db = -80.0
	_b.volume_db = -80.0


func current_map() -> int:
	return _map


func current_stream() -> AudioStream:
	return _active.stream if _active != null else null


func bed_target_db(index: int) -> float:
	var i: int = index - 1
	var trim: float = bed_volume_db[i] if i >= 0 and i < bed_volume_db.size() else 0.0
	return trim + ambience_volume_db


func set_active_for_tests() -> void:
	allow_dummy_driver = true
	_inert = false


## Crossfades to the bed of map `index` (1..4); 0 stops the ambience.
func play_map(index: int) -> void:
	if index == _map and _active != null:
		return
	_map = index
	_spot_left.clear()
	var stream: AudioStream = beds[index - 1] if index >= 1 and index <= beds.size() else null
	var next: AudioStreamPlayer = _b if _active == _a else _a
	next.stream = stream
	next.volume_db = -80.0
	if stream != null and not _inert:
		next.play(_rng.randf_range(0.0, maxf(stream.get_length() - 1.0, 0.0)))
	_active = next if stream != null else null
	_fade_t = 0.0


func stop() -> void:
	_map = 0
	_a.stop()
	_b.stop()
	_active = null


func spots_for(index: int) -> Array[AmbienceSound]:
	match index:
		1:
			return spots_map1
		2:
			return spots_map2
		3:
			return spots_map3
		4:
			return spots_map4
	return []


func _process(delta: float) -> void:
	if _fade_t >= 0.0:
		_fade_t += delta
		var t: float = clampf(_fade_t / crossfade_seconds, 0.0, 1.0)
		var target: float = bed_target_db(_map)
		for p: AudioStreamPlayer in [_a, _b]:
			if p == _active:
				p.volume_db = linear_to_db(maxf(sin(t * PI * 0.5), 0.0001)) + target
			elif p.playing:
				p.volume_db = linear_to_db(maxf(cos(t * PI * 0.5), 0.0001)) + target
		if t >= 1.0:
			_fade_t = -1.0
			for p: AudioStreamPlayer in [_a, _b]:
				if p != _active:
					p.stop()
	_tick_spots(delta)


func _tick_spots(delta: float) -> void:
	if _map <= 0:
		return
	for sound: AmbienceSound in spots_for(_map):
		if sound == null or sound.streams.is_empty():
			continue
		var left: float = float(_spot_left.get(sound.id, _rng.randf_range(sound.interval_min, sound.interval_max)))
		left -= delta
		if left <= 0.0:
			left = _rng.randf_range(sound.interval_min, sound.interval_max)
			_play_spot(sound)
		_spot_left[sound.id] = left


func _play_spot(sound: AmbienceSound) -> void:
	var viewport: Viewport = get_viewport()
	var camera: Camera3D = viewport.get_camera_3d() if viewport != null else null
	var center: Vector3 = camera.global_position if camera != null else Vector3.ZERO
	var angle: float = _rng.randf_range(0.0, TAU)
	var dist: float = _rng.randf_range(sound.distance_min, sound.distance_max)
	var at: Vector3 = center + Vector3(cos(angle), _rng.randf_range(0.0, 3.0), sin(angle)) * dist
	spot_played.emit(sound.id, at)
	if _inert:
		return
	_spot.global_position = at
	_spot.stream = sound.streams[_rng.randi_range(0, sound.streams.size() - 1)]
	_spot.volume_db = sound.volume_db + ambience_volume_db
	_spot.pitch_scale = pow(2.0, _rng.randf_range(-sound.pitch_semitones, sound.pitch_semitones) / 12.0)
	_spot.play()
