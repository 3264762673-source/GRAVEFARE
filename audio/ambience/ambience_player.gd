class_name AmbiencePlayer
extends Node
## AUD-03 ambience: one looping bed per chapter on the Ambience bus, plus randomly
## timed positional spot sounds (LED beeps, rack fans, CRT switches, power sparks,
## distant garbled moans) placed around the listener.
##
## Drivers (read only): CombatEvents.level_started(level_id, chapter) and
## GameState.chapter_changed(chapter). Chapter 0 falls back to GameState.chapter.
## Presentation only: it never writes gameplay state.
##
## Mix: the bed files are mastered to about -12.6 / -8.5 LUFS integrated (see
## audio/ambience/amb_manifest.json); `bed_volume_db` (-23) plus each chapter's trim
## (0 / -4) put them near -35.5 LUFS, about 6 dB under the quietest music layer
## (explore, about -29 LUFS after MusicPlayer.music_volume_db). Tune here, not in the
## files.
##
## Pause: the BedA/BedB players are PROCESS_MODE_ALWAYS in the scene, so the bed
## keeps running under menus (a menu over a silent world sounds broken); spot
## sounds pause with the world. Bus, attenuation and pause mode are set on the
## child players in AmbiencePlayer.tscn; this script only falls back to Master when
## the scene's bus does not exist.

signal chapter_started(chapter: int)
signal spot_played(id: StringName, position: Vector3)

const GROUP: StringName = &"ambience_player"

## Overall bed level (dB). Each chapter adds its own trim below.
@export_range(-60.0, 6.0, 0.5) var bed_volume_db: float = -23.0
@export var chapter_beds: Array[AudioStream]
## Per-chapter trim (dB), same order as chapter_beds.
@export var chapter_bed_trim_db: PackedFloat32Array
## Crossfade length when the chapter changes (seconds).
@export_range(0.0, 10.0, 0.1) var crossfade_s: float = 2.5
## Spot families for chapter 1 / chapter 2.
@export var chapter1_spots: Array[AmbienceSound]
@export var chapter2_spots: Array[AmbienceSound]
## Overall spot level (dB) added to each family's own volume.
@export_range(-40.0, 12.0, 0.5) var spot_volume_db: float = -6.0
## Spots playing at once across all families.
@export_range(1, 8) var max_spot_voices: int = 3
## Delay after a chapter starts before the first spot sound (seconds).
@export var first_spot_delay_s: float = 4.0
## The game root shows the main menu over a frozen, preloaded level; the bed is muted
## while that menu is visible (the menu has its own music). Read only.
@export var follow_main_menu: bool = true
@export var menus_path: NodePath = ^"../../../MenuLayer/Menus"
@export var menu_fade_s: float = 0.8
@export_group("Debug")
## Tests only: play even on the Dummy/headless audio driver.
@export var allow_dummy_driver: bool = false
@export var log_spots: bool = false

@onready var _bed_a: AudioStreamPlayer = $BedA
@onready var _bed_b: AudioStreamPlayer = $BedB
@onready var _spot_root: Node3D = $Spots

var chapter: int = 0
var _active_bed: AudioStreamPlayer
var _fade: Tween
var _spot_players: Array[AudioStreamPlayer3D] = []
## family id -> seconds until its next play
var _timers: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _inert: bool = false
var _menu_muted: bool = false
var _menus: Node


func _field_audio() -> bool:
	var director := get_node_or_null("../..") as AudioDirector
	return director != null and director._field_player(false) != null


func _ready() -> void:
	add_to_group(GROUP)
	_rng.randomize()
	_inert = not allow_dummy_driver and (DisplayServer.get_name() == "headless" or AudioServer.get_driver_name() == "Dummy")
	for bed: AudioStreamPlayer in [_bed_a, _bed_b]:
		if AudioServer.get_bus_index(bed.bus) < 0:
			bed.bus = &"Master"
	for child: Node in _spot_root.get_children():
		var p3 := child as AudioStreamPlayer3D
		if p3 != null:
			if AudioServer.get_bus_index(p3.bus) < 0:
				p3.bus = &"Master"
			_spot_players.append(p3)
	_active_bed = _bed_a
	if follow_main_menu:
		_menus = get_node_or_null(menus_path)
	if _menus != null and _menus.has_method(&"main_menu_visible"):
		# The menu check has to run while the tree is paused.
		process_mode = Node.PROCESS_MODE_ALWAYS
		_spot_root.process_mode = Node.PROCESS_MODE_PAUSABLE
	_register_web_samples()
	var events: Node = get_node_or_null(^"/root/CombatEvents")
	if events != null and events.has_signal(&"level_started"):
		events.connect(&"level_started", _on_level_started)
	var state: Node = get_node_or_null(^"/root/GameState")
	if state != null and state.has_signal(&"chapter_changed"):
		state.connect(&"chapter_changed", _on_chapter_changed)


# ------------------------------------------------------------------ public API

## Starts (or keeps) the bed and spot set of `chapter_index` (1-based).
func set_chapter(chapter_index: int, force: bool = false) -> void:
	if _field_audio():
		stop_all()
		return
	if chapter_index <= 0:
		chapter_index = _state_chapter()
	if chapter_index == chapter and not force and _active_bed.playing:
		return
	chapter = chapter_index
	_crossfade_to(_bed_for(chapter_index), _trim_for(chapter_index))
	_timers.clear()
	for family: AmbienceSound in spots_for(chapter_index):
		if family != null:
			_timers[family.id] = first_spot_delay_s + _rng.randf_range(0.0, family.interval_max)
	chapter_started.emit(chapter_index)


## Stops beds and spots (e.g. before quitting a test).
func stop_all() -> void:
	if _fade != null and _fade.is_valid():
		_fade.kill()
	for bed: AudioStreamPlayer in [_bed_a, _bed_b]:
		bed.stop()
		bed.volume_db = -80.0
	for p3: AudioStreamPlayer3D in _spot_players:
		p3.stop()
	_timers.clear()
	chapter = 0


func spots_for(chapter_index: int) -> Array[AmbienceSound]:
	return chapter2_spots if chapter_index == 2 or chapter_index == 4 else chapter1_spots


## Plays one spot of `family_id` now (demo/tests); returns the placed position.
func play_spot(family_id: StringName) -> Vector3:
	for family: AmbienceSound in spots_for(chapter if chapter > 0 else 1):
		if family != null and family.id == family_id:
			return _play_spot(family)
	return Vector3.INF


func current_bed() -> AudioStream:
	return _active_bed.stream if _active_bed != null else null


func bed_target_db(chapter_index: int) -> float:
	return bed_volume_db + _trim_for(chapter_index)


# ------------------------------------------------------------------ events

func _on_level_started(_level_id: StringName, chapter_index: int) -> void:
	set_chapter(chapter_index if chapter_index > 0 else _state_chapter(), true)


func _on_chapter_changed(chapter_index: int) -> void:
	set_chapter(chapter_index)


# ------------------------------------------------------------------ frame logic

func _process(delta: float) -> void:
	if _menus != null and is_instance_valid(_menus) and _menus.has_method(&"main_menu_visible"):
		var muted: bool = bool(_menus.call(&"main_menu_visible"))
		if muted != _menu_muted:
			_menu_muted = muted
			_apply_menu_mute()
	if get_tree().paused:
		return
	if chapter <= 0 or _timers.is_empty():
		return
	for family: AmbienceSound in spots_for(chapter):
		if family == null or not _timers.has(family.id):
			continue
		var left: float = float(_timers[family.id]) - delta
		if left <= 0.0:
			_play_spot(family)
			left = _rng.randf_range(family.interval_min, maxf(family.interval_min, family.interval_max))
		_timers[family.id] = left


func _apply_menu_mute() -> void:
	if _fade != null and _fade.is_valid():
		_fade.kill()
	var target: float = -80.0 if _menu_muted else bed_target_db(maxi(1, chapter))
	_fade = create_tween()
	_fade.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_fade.tween_property(_active_bed, ^"volume_db", target, menu_fade_s).set_trans(Tween.TRANS_SINE)
	var other: AudioStreamPlayer = _bed_b if _active_bed == _bed_a else _bed_a
	other.stop()
	other.volume_db = -80.0


func _play_spot(family: AmbienceSound) -> Vector3:
	if _menu_muted or _field_audio():
		return Vector3.INF
	var stream: AudioStream = family.pick(_rng)
	if stream == null:
		return Vector3.INF
	var listener: Transform3D = _listener_transform()
	var at: Vector3 = Vector3.INF
	if family.anchor_group != &"":
		at = _anchor_point(family, listener.origin)
		if at == Vector3.INF and family.anchor_required:
			return Vector3.INF
	if at == Vector3.INF:
		var angle: float = _rng.randf_range(0.0, TAU)
		var distance: float = _rng.randf_range(family.distance_min, family.distance_max)
		at = listener.origin + Vector3(cos(angle) * distance, _rng.randf_range(0.4, 2.6), sin(angle) * distance)
	spot_played.emit(family.id, at)
	if log_spots:
		print("[AmbiencePlayer] spot %s at %s" % [family.id, at])
	if _inert:
		return at
	var player: AudioStreamPlayer3D = _free_spot_player()
	if player == null:
		return at
	player.global_position = at
	player.stream = stream
	player.volume_db = family.volume_db + spot_volume_db
	player.max_db = family.volume_db + spot_volume_db
	player.pitch_scale = family.random_pitch(_rng)
	player.play()
	return at


## A random member of the family's anchor group within distance_max of the listener
## (e.g. power boxes for sparks); Vector3.INF when none is in range.
func _anchor_point(family: AmbienceSound, listener: Vector3) -> Vector3:
	if not is_inside_tree():
		return Vector3.INF
	var candidates: Array[Vector3] = []
	for node: Node in get_tree().get_nodes_in_group(family.anchor_group):
		var anchor := node as Node3D
		if anchor != null and anchor.is_visible_in_tree() and anchor.global_position.distance_to(listener) <= family.distance_max:
			candidates.append(anchor.global_position + Vector3.UP * 0.8)
	if candidates.is_empty():
		return Vector3.INF
	return candidates[_rng.randi_range(0, candidates.size() - 1)]


func _free_spot_player() -> AudioStreamPlayer3D:
	var busy: int = 0
	for p3: AudioStreamPlayer3D in _spot_players:
		if p3.playing:
			busy += 1
	if busy >= max_spot_voices:
		return null
	for p3: AudioStreamPlayer3D in _spot_players:
		if not p3.playing:
			return p3
	return null


func _crossfade_to(stream: AudioStream, trim_db: float) -> void:
	if stream == null:
		return
	var target_db: float = bed_volume_db + trim_db
	if _menu_muted:
		target_db = -80.0
	# Same bed already active (chapter_changed and level_started both arrive on a level
	# load): keep its fade running instead of restarting or cutting it.
	if _active_bed.stream == stream and _active_bed.playing:
		if _fade == null or not _fade.is_valid():
			_active_bed.volume_db = target_db
		return
	if _fade != null and _fade.is_valid():
		_fade.kill()
	var outgoing: AudioStreamPlayer = _active_bed
	var incoming: AudioStreamPlayer = _bed_b if _active_bed == _bed_a else _bed_a
	incoming.stop()
	incoming.stream = stream
	incoming.volume_db = -60.0 if crossfade_s > 0.0 else target_db
	if not _inert:
		incoming.play()
	_active_bed = incoming
	if crossfade_s <= 0.0 or not outgoing.playing:
		outgoing.stop()
		outgoing.volume_db = -80.0
		incoming.volume_db = target_db
		return
	_fade = create_tween()
	var always: bool = incoming.process_mode == Node.PROCESS_MODE_ALWAYS
	_fade.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS if always else Tween.TWEEN_PAUSE_BOUND)
	_fade.set_parallel(true)
	_fade.tween_property(incoming, ^"volume_db", target_db, crossfade_s).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_fade.tween_property(outgoing, ^"volume_db", -60.0, crossfade_s).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	_fade.chain().tween_callback(outgoing.stop)


func _bed_for(chapter_index: int) -> AudioStream:
	if chapter_beds.is_empty():
		return null
	return chapter_beds[clampi(chapter_index - 1, 0, chapter_beds.size() - 1)]


func _trim_for(chapter_index: int) -> float:
	var index: int = chapter_index - 1
	if index >= 0 and index < chapter_bed_trim_db.size():
		return chapter_bed_trim_db[index]
	return 0.0


func _state_chapter() -> int:
	var state: Node = get_node_or_null(^"/root/GameState")
	if state != null and "chapter" in state:
		return maxi(1, int(state.get("chapter")))
	return 1


func _listener_transform() -> Transform3D:
	var viewport: Viewport = get_viewport()
	var camera: Camera3D = viewport.get_camera_3d() if viewport != null else null
	return camera.global_transform if camera != null else Transform3D.IDENTITY


## Web export plays through Web Audio samples; registering up front avoids a
## first-play stall (same approach as AudioDirector).
func _register_web_samples() -> void:
	if _inert or not OS.has_feature("web"):
		return
	for family: AmbienceSound in chapter1_spots + chapter2_spots:
		if family == null:
			continue
		for stream: AudioStream in family.streams:
			if stream != null and stream.can_be_sampled() and not AudioServer.is_stream_registered_as_sample(stream):
				AudioServer.register_stream_as_sample(stream)
