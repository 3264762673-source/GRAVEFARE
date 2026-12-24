extends AudioStreamPlayer
## One non-looping score per dialogue sequence. The title and portrait hold
## suspend this voice without changing the gain or pitch.

signal contact_played(key: StringName, seconds: float)

@export var opening: AudioStream
## One ordered list of [local second, mono sample] pairs per performed line.
## A null sample marks a tap already included in the preceding phrase.
@export var contacts: Dictionary[StringName, Array] = {}

var _heard: int = -1
var _clock: float = 0.0

@onready var _orders: Node = $"../Orders"
@onready var _film: Control = $"../Orders/HudLayer/Film"
@onready var _turn: Control = $"../Orders/HudLayer/Turn"
@onready var _song := get_node_or_null("CombatSong") as AudioStreamPlayer
@onready var _menus := get_node_or_null("../../../MenuLayer/Menus")
@onready var _foley: AudioStreamPlayer = $Foley


func _ready() -> void:
	_film.visibility_changed.connect(_on_cut)
	_turn.visibility_changed.connect(_on_rotation)
	_orders.opening_ready.connect(_on_rotation)
	_orders.dialogue_hold_changed.connect(_on_rotation)
	if _song != null:
		_orders.finished.connect(_start_song)
		_orders.checkpoint_restored.connect(_start_song)
		CombatEvents.level_finished.connect(stop_score)
		CombatEvents.player_died.connect(stop_score)
	_on_cut()


func _start_song() -> void:
	if _song.playing or (_menus != null and _menus.main_menu_visible()):
		return
	_song.start_layers()


func stop_score(_event: Variant = null) -> void:
	if _song != null:
		_song.stop_layers()
	_clear()


func _process(_delta: float) -> void:
	if _heard < 0:
		return
	# An immediate replay can replace a visible film without a hide/show.
	if _heard != _orders.index or _orders.elapsed < _clock:
		_on_cut()
		return
	if _heard >= 30 and _orders.elapsed > _clock:
		_follow_contact(_orders.elapsed)
	# Slow motion belongs to the camera. Let the original take run across
	# both speed changes. Only an explicit timeline jump needs a seek.
	if playing and _orders.elapsed - _clock > 0.1:
		seek(_score_time(_orders.elapsed))
	_clock = _orders.elapsed


# Invert Front.advance for a scrub without changing the pitch of the song.
func _score_time(at: float) -> float:
	if _heard != 0:
		return at
	const Front = preload("res://game/induction/front_line.gd")
	var cover := clampf(at - Front.COVER_START, 0.0, Front.COVER_END - Front.COVER_START)
	var dark := clampf(at - Front.DARK, 0.0, Front.WAKE - Front.DARK)
	return at + cover + dark * (1.0 / Front.DARK_RATE - 1.0)


func cue_for(index: int) -> AudioStream:
	return opening if index == 0 else null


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
	stop()
	_foley.stop()
	_foley.stream_paused = false
	stream_paused = false
	stream = cue_for(_heard)
	if stream != null:
		if _song != null:
			_song.stop_layers()
		play(_score_time(_clock))
	_on_rotation()
	set_process(true)


func _on_rotation() -> void:
	stream_paused = _heard >= 0 and (_turn.visible or _orders.preparing or _orders.dialogue_held())
	_foley.stream_paused = stream_paused


func _clear() -> void:
	set_process(false)
	_heard = -1
	stop()
	_foley.stop()
	_foley.stream_paused = false
	stream_paused = false
