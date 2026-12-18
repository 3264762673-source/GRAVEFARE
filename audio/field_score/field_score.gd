extends AudioStreamPlayer
## One non-looping score per dialogue sequence. The title and portrait hold
## suspend this voice, while the underlying game's beat clock keeps running.

signal contact_played(key: StringName, seconds: float)

@export var opening: AudioStream
@export var relay: AudioStream
@export var ending: AudioStream
@export var exchanges: Dictionary[int, AudioStream] = {}
## One ordered list of [local second, mono sample] pairs per performed line.
## A null sample marks a tap already included in the preceding phrase.
@export var contacts: Dictionary[StringName, Array] = {}
@export_range(-60.0, 0.0, 0.5) var gameplay_trim_db: float = -30.0
@export_range(0.16, 0.5, 0.01) var resync_seconds: float = 0.16
@export var director_path: NodePath

var _heard: int = -1
var _clock: float = 0.0
var _next_check: float = 0.0
var _seeking: bool = false
var _resting_db: float = 0.0
var _cursor: float = 0.0
var _recovering: bool = false
var _deadline: float = 0.0

@onready var _orders: Node = $"../Orders"
@onready var _film: Control = $"../Orders/HudLayer/Film"
@onready var _turn: Control = $"../Orders/HudLayer/Turn"
@onready var _layers: MusicPlayer = get_node_or_null(director_path) as MusicPlayer
@onready var _foley: AudioStreamPlayer = $Foley


func _ready() -> void:
	_film.visibility_changed.connect(_on_cut)
	_turn.visibility_changed.connect(_on_rotation)
	_orders.opening_ready.connect(_on_rotation)
	_orders.dialogue_hold_changed.connect(_on_rotation)
	if _layers != null:
		_layers.layer_changed.connect(_on_layer)
	_on_cut()


func _process(_delta: float) -> void:
	# An immediate replay can replace a visible film without a hide/show.
	if _heard != _orders.index or _orders.elapsed < _clock:
		_on_cut()
		return
	if _heard >= 30 and _orders.elapsed > _clock:
		_follow_contact(_orders.elapsed)
	_clock = _orders.elapsed
	# A long frame or a suspended audio device can separate the two clocks.
	# Never move the performance, adjust pitch or seek on normal mixer jitter.
	if _seeking:
		# Several rendered frames can share a single mixer block. Wait until
		# the mixer has actually processed the trim, on both sides of a seek.
		if _clock < _deadline and get_playback_position() < _cursor + 0.012:
			return
		if not _recovering and playing and not stream_paused:
			seek(_clock)
			_recovering = true
			_cursor = _clock
			_deadline = _clock + 0.09
			return
		_restore_trim()
		_next_check = _clock + 0.45
		return
	if _clock < _next_check or stream_paused or not playing:
		return
	# Leave time for one mixer block of gain reduction before a seek.
	# Only the score follows the cut clock. Dialogue keeps its original cue.
	_next_check = _clock + 0.05
	if stream is AudioStreamOggVorbis and _clock < stream.get_length() - 0.15:
		if absf(get_playback_position() - _clock) > resync_seconds:
			# Ramp this voice down for one buffer before changing the Vorbis
			# cursor. A seek at full gain can leave a transient in the mix.
			_seeking = true
			_cursor = get_playback_position()
			_deadline = _clock + 0.09
			_resting_db = volume_db
			volume_db = maxf(-80.0, _resting_db - 12.0)


func _restore_trim() -> void:
	if _seeking:
		volume_db = _resting_db
		_seeking = false
		_recovering = false


func cue_for(index: int) -> AudioStream:
	match index:
		0:
			return opening
		8:
			return relay
		12:
			return ending
		_:
			return exchanges.get(index) as AudioStream


## The performer can anticipate a contact without starting its sound.
func contact_times(key: StringName) -> PackedFloat32Array:
	var result: PackedFloat32Array = PackedFloat32Array()
	if contacts.has(key):
		for entry: Array in contacts[key]:
			result.append(entry[0])
	return result


func _follow_contact(now: float) -> void:
	# Orders advances at most 75 ms per frame. A manual advance leaves
	# at least 220 ms behind. Drop both the old ring and all skipped taps.
	if now - _clock > 0.1:
		_foley.stop()
		return
	if _foley.stream_paused or _orders._beat == null:
		return
	var key: StringName = StringName(_orders._beat.id)
	if not contacts.has(key):
		return
	var start: float = _orders._line_end - _orders._beat.duration
	for entry: Array in contacts[key]:
		var at: float = start + entry[0]
		if _clock < at and now >= at:
			if entry[1] != null:
				_foley.stream = entry[1] as AudioStream
				_foley.play()
			elif not _foley.playing:
				return
			contact_played.emit(key, entry[0])
			break


func _on_cut() -> void:
	if not _film.is_visible_in_tree():
		_clear()
		return
	_heard = _orders.index
	_clock = _orders.elapsed
	_next_check = _clock + resync_seconds
	stop()
	_foley.stop()
	_foley.stream_paused = false
	_restore_trim()
	stream_paused = false
	stream = cue_for(_heard)
	if _layers != null:
		_layers.set_film_gain(self, gameplay_trim_db if stream != null else 0.0)
	if stream != null:
		play(_clock)
		_on_rotation()
	set_process(true)


func _on_rotation() -> void:
	_restore_trim()
	stream_paused = _heard >= 0 and stream != null and (_turn.visible or _orders.preparing or _orders.dialogue_held())
	_foley.stream_paused = stream_paused


func _on_layer(layer: StringName) -> void:
	if layer == &"menu" or layer == &"stinger":
		_clear()


func _clear(immediate: bool = false) -> void:
	set_process(false)
	_heard = -1
	stop()
	_foley.stop()
	_foley.stream_paused = false
	_restore_trim()
	stream_paused = false
	if is_instance_valid(_layers) and _layers.is_inside_tree():
		_layers.set_film_gain(self, 0.0, immediate)


func _exit_tree() -> void:
	_clear(true)
