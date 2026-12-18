extends SceneTree
## AUD-02 music check. Rendered run (the check runner only offers the Dummy audio driver,
## so the player is forced active with allow_dummy_driver; nothing is audible: this
## proves import flags, routing, state rules and timing, not sound).
##   engine-cli check run --project <game> --script <game>/tests/audio/aud02_music_check.gd --label AUD-02
## Prints AUD02_MUSIC_RESULT checks=N failures=M and writes $CHECK_OUT/result.json.

const MANIFEST := "res://audio/music/music_manifest.json"

var _checks: int = 0
var _failures: PackedStringArray = []
var _data: Dictionary = {}
var _player: MusicPlayer
var _events: Node


func _initialize() -> void:
	_run.call_deferred()


func _expect(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(what)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _seconds(t: float) -> void:
	var end: int = Time.get_ticks_msec() + int(t * 1000.0)
	while Time.get_ticks_msec() < end:
		await process_frame


func _emit(signal_name: StringName, args: Array) -> void:
	_events.callv(&"emit_signal", [signal_name] + args)


func _run() -> void:
	_data["audio_driver"] = AudioServer.get_driver_name()
	_events = root.get_node_or_null(^"CombatEvents")
	_expect(_events != null, "CombatEvents autoload present")
	_check_assets()
	_check_engine_wrap()
	_check_director_slot()
	await _check_rules()
	await _check_pause()
	_finish()


## Decodes every imported loop through Godot's own Vorbis playback across the loop point
## (start 0.5 s before the end, mix 1 s) and compares the jump at the wrap with the
## material's typical sample step. This is the engine's actual loop, not the source file.
func _check_engine_wrap() -> void:
	var text: String = FileAccess.get_file_as_string(MANIFEST)
	var manifest: Dictionary = JSON.parse_string(text) if not text.is_empty() else {}
	var wraps: Dictionary = {}
	for cue: String in manifest.get("cues", {}):
		var entry: Dictionary = manifest["cues"][cue]
		if not bool(entry["loop"]):
			continue
		var stream: AudioStreamOggVorbis = load(String(entry["file"])) as AudioStreamOggVorbis
		if stream == null:
			continue
		var length: float = stream.get_length()
		var playback: AudioStreamPlayback = stream.instantiate_playback()
		playback.start(maxf(length - 0.5, 0.0))
		var frames: PackedVector2Array = playback.mix_audio(1.0, 44100)
		playback.stop()
		var wrap_index: int = int(round(0.5 * 44100.0))
		_expect(frames.size() >= wrap_index + 2000, "%s mixed past the loop point (%d frames)" % [cue, frames.size()])
		if frames.size() < wrap_index + 2000:
			continue
		var typical: float = 0.0
		for i in range(1, frames.size()):
			var d: Vector2 = (frames[i] - frames[i - 1]).abs()
			typical += maxf(d.x, d.y)
		typical /= float(frames.size() - 1)
		# Largest step within +-2 samples of the predicted wrap.
		var jump: float = 0.0
		for i in range(wrap_index - 2, wrap_index + 3):
			var d2: Vector2 = (frames[i] - frames[i - 1]).abs()
			jump = maxf(jump, maxf(d2.x, d2.y))
		var ratio: float = jump / maxf(typical, 1e-9)
		# Energy keeps going after the wrap (no silent gap from a wrong length).
		var after: float = 0.0
		for i in range(wrap_index, wrap_index + 2000):
			after += frames[i].length_squared()
		var rms_after: float = sqrt(after / 2000.0)
		wraps[cue] = {"ratio": snappedf(ratio, 0.01), "rms_after": snappedf(rms_after, 0.0001)}
		_expect(ratio <= 3.0, "%s engine wrap step %.2fx typical (<= 3)" % [cue, ratio])
		_expect(rms_after > 0.01, "%s sound continues after the wrap" % cue)
	_data["engine_wrap"] = wraps


## Every cue: file imported as AudioStreamOggVorbis, loop flag matches the manifest,
## duration matches the manifest, the manifest SHA matches the file.
func _check_assets() -> void:
	var text: String = FileAccess.get_file_as_string(MANIFEST)
	var manifest: Dictionary = JSON.parse_string(text) if not text.is_empty() else {}
	_expect(manifest.has("cues"), "manifest readable")
	var cues: Dictionary = manifest.get("cues", {})
	_expect(cues.size() == 9, "manifest has 9 cues (has %d)" % cues.size())
	var assets: Dictionary = {}
	for cue: String in cues:
		var entry: Dictionary = cues[cue]
		var path: String = String(entry["file"])
		var stream: AudioStreamOggVorbis = load(path) as AudioStreamOggVorbis
		_expect(stream != null, "%s loads as AudioStreamOggVorbis" % cue)
		if stream == null:
			continue
		var want_loop: bool = bool(entry["loop"])
		_expect(stream.loop == want_loop, "%s loop=%s (import)" % [cue, want_loop])
		_expect(is_zero_approx(stream.loop_offset), "%s loop_offset 0" % cue)
		var length: float = stream.get_length()
		_expect(absf(length - float(entry["duration_s"])) < 0.01, "%s length %.3f vs manifest %.3f" % [cue, length, float(entry["duration_s"])])
		var sha: String = FileAccess.get_sha256(path)
		_expect(sha == String(entry["sha256"]), "%s sha256 matches manifest" % cue)
		if want_loop:
			var bpm: float = float(entry["bpm"])
			_expect(is_equal_approx(stream.bpm, bpm), "%s import bpm %s" % [cue, bpm])
			var bars: int = int(entry["bars"])
			_expect(stream.beat_count == bars * 4, "%s beat_count %d" % [cue, bars * 4])
			# Whole bars at the delivered tempo.
			var bar_len: float = 240.0 / bpm
			_expect(absf(length / bar_len - roundf(length / bar_len)) < 0.002, "%s is a whole number of bars" % cue)
		else:
			var window: Array = entry.get("duration_window_s", [])
			if window.size() == 2:
				_expect(length >= float(window[0]) - 0.01 and length <= float(window[1]) + 0.01, "%s length in card window" % cue)
		assets[cue] = {"length": snappedf(length, 0.001), "loop": stream.loop, "bpm": stream.bpm}
	# Explore/combat pairs share tempo; overclock is faster than combat.
	for ch: String in ["c1", "c2"]:
		var e: Dictionary = cues.get(ch + "_explore", {})
		var c: Dictionary = cues.get(ch + "_combat", {})
		var o: Dictionary = cues.get(ch + "_overclock", {})
		if not e.is_empty() and not c.is_empty():
			_expect(is_equal_approx(float(e["bpm"]), float(c["bpm"])), "%s explore/combat same tempo" % ch)
		if not o.is_empty() and not c.is_empty():
			_expect(float(o["bpm"]) > float(c["bpm"]), "%s overclock faster than combat" % ch)
	_data["assets"] = assets


## MusicPlayer.tscn sits under AudioDirector's MusicSlot; voices route to Music.
func _check_director_slot() -> void:
	var director_scene: PackedScene = load("res://audio/AudioDirector.tscn") as PackedScene
	var director: Node = director_scene.instantiate()
	var slot: Node = director.get_node_or_null(^"MusicSlot")
	_expect(slot != null, "AudioDirector has MusicSlot")
	var found: Node = null
	if slot != null:
		for child in slot.get_children():
			if child is MusicPlayer:
				found = child
	_expect(found != null, "MusicPlayer instance under AudioDirector/MusicSlot")
	director.free()
	_expect(AudioServer.get_bus_index(&"Music") >= 0, "Music bus exists")


func _make_player() -> MusicPlayer:
	var scene: PackedScene = load("res://audio/music/MusicPlayer.tscn") as PackedScene
	var player: MusicPlayer = scene.instantiate() as MusicPlayer
	player.allow_dummy_driver = true
	player.follow_main_menu = false
	player.calm_delay = 0.6
	player.max_quantize_wait = 3.0
	return player


func _check_rules() -> void:
	var holder := Node3D.new()
	root.add_child(holder)
	var cam := Camera3D.new()
	holder.add_child(cam)
	cam.make_current()
	_player = _make_player()
	holder.add_child(_player)
	await _frames(2)
	for voice: String in ["Explore", "Combat", "Overclock", "Menu", "Stinger"]:
		var v: AudioStreamPlayer = _player.get_node_or_null(NodePath(voice)) as AudioStreamPlayer
		_expect(v != null and v.bus == &"Music", "%s voice on Music bus" % voice)
	# Level start in chapter 2 -> explore of chapter 2.
	_emit(&"level_started", [&"check_c2", 2])
	await _frames(2)
	_expect(_player.current_chapter() == 2, "chapter 2 after level_started(2)")
	_expect(_player.current_layer() == &"explore", "explore after level_started")
	_expect(_player.is_playing_voice(&"explore") and _player.is_playing_voice(&"combat"), "explore+combat pair running")
	await _seconds(0.8)
	var levels: Dictionary = _player.voice_levels()
	_expect(float(levels[&"explore"]) > -40.0 and float(levels[&"combat"]) <= -79.0, "explore audible, combat silent (%s)" % [levels])
	# Enemy engages -> combat waits for a bar line, then crossfades.
	var enemy := Node3D.new()
	holder.add_child(enemy)
	_emit(&"enemy_state_changed", [enemy, &"chase"])
	await _frames(1)
	_expect(_player.engaged_count() == 1, "one engaged enemy")
	var pending: StringName = _player.pending_layer()
	var switched: bool = _player.current_layer() == &"combat"
	_expect(pending == &"combat" or switched, "combat requested (pending %s)" % pending)
	var t0: int = Time.get_ticks_msec()
	var to_bar: float = _player.seconds_to_next_bar()
	while _player.current_layer() != &"combat" and Time.get_ticks_msec() - t0 < 4000:
		await process_frame
	var waited: float = (Time.get_ticks_msec() - t0) / 1000.0
	_expect(_player.current_layer() == &"combat", "combat layer reached")
	_expect(absf(waited - to_bar) < 0.25 or waited < 0.1, "switch on bar line (waited %.2f, bar in %.2f)" % [waited, to_bar])
	_data["bar_wait"] = {"waited": snappedf(waited, 0.01), "predicted": snappedf(to_bar, 0.01)}
	# Bar alignment: explore and combat positions agree modulo the bar.
	var e_voice: AudioStreamPlayer = _player.get_node(^"Explore") as AudioStreamPlayer
	var c_voice: AudioStreamPlayer = _player.get_node(^"Combat") as AudioStreamPlayer
	var bar: float = 240.0 / 105.0
	var e_track: MusicTrack = _player.chapters[1].explore
	var c_track: MusicTrack = _player.chapters[1].combat
	var diff: float = fposmod((e_voice.get_playback_position() - e_track.grid_offset) - (c_voice.get_playback_position() - c_track.grid_offset), bar)
	diff = minf(diff, bar - diff)
	_expect(diff < 0.06, "explore/combat bar phase aligned (%.3f s)" % diff)
	_data["pair_phase_s"] = snappedf(diff, 0.001)
	await _seconds(1.5)
	levels = _player.voice_levels()
	_expect(float(levels[&"combat"]) > -40.0 and float(levels[&"explore"]) <= -79.0, "combat audible, explore silent after fade")
	# Overclock -> overclock on the next beat; end -> back to combat.
	_emit(&"overclock_started", [])
	t0 = Time.get_ticks_msec()
	while _player.current_layer() != &"overclock" and Time.get_ticks_msec() - t0 < 2000:
		await process_frame
	var oc_wait: float = (Time.get_ticks_msec() - t0) / 1000.0
	_expect(_player.current_layer() == &"overclock", "overclock layer reached")
	_expect(oc_wait <= 60.0 / 105.0 + 0.1, "overclock within one beat (%.2f s)" % oc_wait)
	_data["overclock_wait"] = snappedf(oc_wait, 0.01)
	await _seconds(0.6)
	_expect(_player.is_playing_voice(&"overclock") and float(_player.voice_levels()[&"overclock"]) > -40.0, "overclock voice audible")
	_emit(&"overclock_ended", [])
	t0 = Time.get_ticks_msec()
	while _player.current_layer() != &"combat" and Time.get_ticks_msec() - t0 < 4000:
		await process_frame
	_expect(_player.current_layer() == &"combat", "combat after overclock_ended")
	# Enemy dies -> calm delay -> explore.
	_emit(&"enemy_state_changed", [enemy, &"dead"])
	await _frames(1)
	_expect(_player.engaged_count() == 0, "no engaged enemies after death")
	await _seconds(0.3)
	_expect(_player.current_layer() == &"combat", "still combat inside calm delay")
	t0 = Time.get_ticks_msec()
	while _player.current_layer() != &"explore" and Time.get_ticks_msec() - t0 < 5000:
		await process_frame
	_expect(_player.current_layer() == &"explore", "explore after calm delay")
	# Freed enemy is pruned (no stale combat).
	var ghost := Node3D.new()
	holder.add_child(ghost)
	_emit(&"enemy_state_changed", [ghost, &"attack"])
	ghost.free()
	await _frames(1)
	_expect(_player.engaged_count() == 0, "freed enemy pruned")
	# Chapter switch through level_started(1).
	_emit(&"level_started", [&"check_c1", 1])
	await _frames(2)
	_expect(_player.current_chapter() == 1, "chapter 1 after level_started(1)")
	var e1: AudioStreamPlayer = _player.get_node(^"Explore") as AudioStreamPlayer
	_expect(e1.stream == _player.chapters[0].explore.stream, "chapter 1 explore stream loaded")
	# Death -> death stinger, layers fade out.
	_emit(&"player_died", [&"check"])
	await _frames(1)
	_expect(_player.current_layer() == &"stinger" and _player.is_playing_voice(&"stinger"), "death stinger plays")
	var st: AudioStreamPlayer = _player.get_node(^"Stinger") as AudioStreamPlayer
	_expect(st.stream == _player.death_track.stream, "death stinger stream")
	await _seconds(0.9)
	_expect(not _player.is_playing_voice(&"explore"), "layers stopped under stinger")
	# Restart -> explore again; level finished -> victory stinger.
	_emit(&"level_started", [&"check_c1", 1])
	await _frames(2)
	_expect(_player.current_layer() == &"explore" and _player.is_playing_voice(&"explore"), "explore after restart")
	_emit(&"level_finished", [{}])
	await _frames(1)
	_expect((_player.get_node(^"Stinger") as AudioStreamPlayer).stream == _player.victory_track.stream, "victory stinger on level_finished")
	# Menu theme.
	_player.request_layer(&"menu", true)
	await _seconds(1.2)
	_expect(_player.current_layer() == &"menu" and _player.is_playing_voice(&"menu"), "menu theme plays")
	_expect(not _player.is_playing_voice(&"stinger") or float(_player.voice_levels()[&"stinger"]) <= -40.0, "stinger faded under menu")
	enemy.free()


## Music keeps playing while the tree is paused (menus, results) by default.
func _check_pause() -> void:
	_emit(&"level_started", [&"check_c1", 1])
	await _frames(2)
	var voice: AudioStreamPlayer = _player.get_node(^"Explore") as AudioStreamPlayer
	var before: float = voice.get_playback_position()
	paused = true
	await _seconds(0.5)
	var after: float = voice.get_playback_position()
	paused = false
	_expect(_player.process_mode == Node.PROCESS_MODE_ALWAYS, "player processes while paused")
	_expect(voice.playing and not voice.stream_paused, "explore keeps playing while paused")
	_data["pause_advance_s"] = snappedf(after - before, 0.01)
	_player.stop_music()
	await _frames(2)


func _finish() -> void:
	var ok: bool = _failures.is_empty()
	_data["failures"] = _failures
	print("AUD02_MUSIC_RESULT checks=%d failures=%d" % [_checks, _failures.size()])
	for f in _failures:
		print("  FAIL: ", f)
	var out_dir: String = OS.get_environment("CHECK_OUT")
	if not out_dir.is_empty():
		var file := FileAccess.open(out_dir.path_join("result.json"), FileAccess.WRITE)
		if file != null:
			file.store_string(JSON.stringify({"ok": ok, "data": _data}))
			file.close()
	quit(0 if ok else 1)
