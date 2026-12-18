extends SceneTree
## AUD-05 music check: key/BPM/loop contracts, plugin loop results, scene mix trims, and
## the new smooth music duck under weapon fire / explosion / execution / overclock.
## Rendered or headless check run with the Dummy audio driver; state and timing only.
##   engine-cli check run --project <game> --script <game>/tests/audio/aud05_music_check.gd --label AUD-05
## Prints AUD05_MUSIC_RESULT checks=N failures=M and writes $CHECK_OUT/result.json.

const MANIFEST := "res://audio/music/music_manifest.json"
const CHECK := "res://docs/execution/AUD-05/check_loops.json"

var _checks: int = 0
var _failures: PackedStringArray = []
var _data: Dictionary = {}
var _events: Node
var _player: MusicPlayer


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
	_events = root.get_node_or_null(^"CombatEvents")
	_expect(_events != null, "CombatEvents autoload present")
	var manifest: Dictionary = _read_json(MANIFEST)
	_check_contract(manifest)
	_check_plugin_check()
	_check_scene(manifest)
	await _check_ducking()
	_finish()


func _read_json(path: String) -> Dictionary:
	var text: String = FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(text) if not text.is_empty() else null
	return parsed as Dictionary if parsed is Dictionary else {}


func _check_contract(manifest: Dictionary) -> void:
	var cues: Dictionary = manifest.get("cues", {})
	_expect(cues.size() == 9, "manifest has 9 cues")
	var changed: Array[String] = ["c1_explore", "c1_combat", "c1_overclock", "c2_combat", "c2_overclock"]
	for cue: String in changed:
		var entry: Dictionary = cues.get(cue, {})
		_expect(not entry.is_empty(), "%s manifest entry" % cue)
		if entry.is_empty():
			continue
		var stream: AudioStreamOggVorbis = load(String(entry["file"])) as AudioStreamOggVorbis
		_expect(stream != null, "%s loads as OGG" % cue)
		if stream == null:
			continue
		var length: float = stream.get_length()
		_expect(stream.loop, "%s import loop=true" % cue)
		_expect(is_zero_approx(stream.loop_offset), "%s loop_offset=0" % cue)
		_expect(absf(length - float(entry["duration_s"])) < 0.01, "%s length %.3f" % [cue, length])
		_expect(FileAccess.get_sha256(String(entry["file"])) == String(entry["sha256"]),
			"%s sha256 matches manifest" % cue)
		var bpm: float = float(entry["bpm"])
		var bar_len: float = 240.0 / bpm
		_expect(absf(length / bar_len - roundf(length / bar_len)) < 0.002,
			"%s whole bars" % cue)
		_expect(absf(float(entry["bpm_measured_in_source"]) - bpm) < 0.35,
			"%s measured BPM %.2f vs %.2f" % [cue, float(entry["bpm_measured_in_source"]), bpm])
		_expect(stream.bpm == bpm and stream.beat_count == int(entry["bars"]) * 4,
			"%s import grid matches manifest" % cue)
	# Chapter 1 explore and combat share key and tempo; chapter 2 stays A minor.
	var c1e: Dictionary = cues.get("c1_explore", {})
	var c1c: Dictionary = cues.get("c1_combat", {})
	var c1o: Dictionary = cues.get("c1_overclock", {})
	_expect(String(c1e.get("key_measured", {}).get("key", "")) == "D minor", "c1 explore measured D minor")
	_expect(String(c1c.get("key_measured", {}).get("key", "")) == "D minor", "c1 combat measured D minor")
	_expect(String(c1e.get("key_measured", {}).get("key", "")) == String(c1c.get("key_measured", {}).get("key", "")),
		"c1 explore/combat same measured key")
	_expect(String(c1o.get("key_measured", {}).get("key", "")) == "D minor", "c1 overclock measured D minor")
	_expect(is_equal_approx(float(c1e.get("bpm", 0.0)), float(c1c.get("bpm", 0.0))),
		"c1 explore/combat same BPM")
	_expect(float(c1e.get("duration_s", 0.0)) >= 60.0, "c1 explore 60-90 s")
	for cue: String in ["c2_explore", "c2_combat", "c2_overclock"]:
		_expect(String(cues.get(cue, {}).get("key_measured", {}).get("key", "")) == "A minor",
			"%s measured A minor" % cue)
	_expect(float(c1o.get("bpm", 0.0)) > float(c1c.get("bpm", 0.0)), "c1 overclock faster")
	_expect(float(cues.get("c2_overclock", {}).get("bpm", 0.0)) > float(cues.get("c2_combat", {}).get("bpm", 0.0)),
		"c2 overclock faster")
	_data["keys"] = {
		"c1_explore": c1e.get("key_measured"), "c1_combat": c1c.get("key_measured"),
		"c1_overclock": c1o.get("key_measured"),
		"c2_explore": cues.get("c2_explore", {}).get("key_measured"),
		"c2_combat": cues.get("c2_combat", {}).get("key_measured"),
		"c2_overclock": cues.get("c2_overclock", {}).get("key_measured"),
	}


func _check_plugin_check() -> void:
	var data: Dictionary = _read_json(CHECK)
	_expect(bool(data.get("ok", false)), "plugin loop check ok")
	var clips: Dictionary = data.get("clips", {})
	for cue: String in ["c1_explore", "c1_combat", "c1_overclock", "c2_combat", "c2_overclock"]:
		var item: Dictionary = clips.get(cue, {})
		_expect(bool(item.get("ok", false)), "%s plugin loop check" % cue)
		_expect(float(item.get("presence_db", -120.0)) >= -24.0, "%s presence >= -24 dBFS" % cue)
		_expect(float(item.get("peak", 1.0)) <= 0.892, "%s plugin peak <= -1 dBFS" % cue)


func _check_scene(manifest: Dictionary) -> void:
	var scene: PackedScene = load("res://audio/music/MusicPlayer.tscn") as PackedScene
	var player: MusicPlayer = scene.instantiate() as MusicPlayer
	_expect(player != null, "MusicPlayer scene instantiates")
	if player == null:
		return
	_expect(player.chapters.size() == 4, "four chapter sets")
	var cues: Dictionary = manifest.get("cues", {})
	for chapter: int in [1, 2]:
		var set: MusicSet = player.chapters[chapter - 1]
		for layer: String in ["explore", "combat", "overclock"]:
			var cue: String = "c%d_%s" % [chapter, layer]
			var track: MusicTrack = set.get(layer) as MusicTrack
			var entry: Dictionary = cues.get(cue, {})
			_expect(track != null, "%s track exists" % cue)
			if track == null:
				continue
			_expect(is_equal_approx(track.volume_db, float(entry["suggested_volume_db"])),
				"%s scene volume matches manifest" % cue)
			_expect(is_equal_approx(track.grid_offset, float(entry["loop_points"]["grid_offset_s"])),
				"%s scene grid_offset matches manifest" % cue)
			_expect(is_equal_approx(track.bpm, float(entry["bpm"])), "%s scene BPM" % cue)
	# INT-01: chapters 3 and 4 reuse the chapter 1 / 2 streams under their own cue ids.
	var aliases: Dictionary = manifest.get("chapter_aliases", {})
	for chapter: int in [3, 4]:
		var alias: Dictionary = aliases.get(str(chapter), {})
		var source_chapter: int = int(alias.get("source_chapter", 0))
		_expect(source_chapter == (1 if chapter == 3 else 2), "chapter %d alias names its source" % chapter)
		var set: MusicSet = player.chapters[chapter - 1]
		var source: MusicSet = player.chapters[source_chapter - 1]
		for layer: String in ["explore", "combat", "overclock"]:
			var cue: String = "c%d_%s" % [chapter, layer]
			var track: MusicTrack = set.get(layer) as MusicTrack
			var source_track: MusicTrack = source.get(layer) as MusicTrack
			_expect(track != null and StringName(track.id) == StringName(cue), "%s track has its own id" % cue)
			_expect(track != null and source_track != null and track.stream == source_track.stream,
				"%s stream aliases chapter %d" % [cue, source_chapter])
	player.free()


func _make_player() -> MusicPlayer:
	var scene: PackedScene = load("res://audio/music/MusicPlayer.tscn") as PackedScene
	var player: MusicPlayer = scene.instantiate() as MusicPlayer
	player.allow_dummy_driver = true
	player.follow_main_menu = false
	player.max_quantize_wait = 2.0
	return player


func _check_ducking() -> void:
	var holder := Node3D.new()
	root.add_child(holder)
	var camera := Camera3D.new()
	holder.add_child(camera)
	camera.make_current()
	_player = _make_player()
	holder.add_child(_player)
	await _frames(2)
	_expect(_player.duck_depth_db() == 0.0, "music starts unducked")
	_emit(&"level_started", [&"aud05_check", 1])
	await _seconds(1.2)
	var levels: Dictionary = _player.voice_levels()
	var baseline: float = float(levels[&"explore"])
	_expect(_player.current_layer() == &"explore", "chapter 1 explore starts")
	_expect(baseline > -40.0, "explore voice audible (%.1f dB)" % baseline)

	# One shot: smooth short duck, then recovery.
	_emit(&"weapon_fired", [&"ak", Transform3D.IDENTITY])
	await _seconds(0.12)
	var after_shot: float = float(_player.voice_levels()[&"explore"])
	_expect(_player.duck_depth_db() < -1.2, "weapon_fired ducks ~2 dB (%.2f)" % _player.duck_depth_db())
	_expect(after_shot < baseline - 1.0, "shot lowers explore voice")
	await _seconds(1.8)
	_expect(absf(_player.duck_depth_db()) < 0.05, "music recovers after shot (%.3f)" % _player.duck_depth_db())
	_expect(absf(float(_player.voice_levels()[&"explore"]) - baseline) < 0.35, "voice level restored")

	# Automatic fire: the hold stays constant, no pump envelope.
	var samples: PackedFloat32Array = []
	for i in 20:
		_emit(&"weapon_fired", [&"ak", Transform3D.IDENTITY])
		await _seconds(0.05)
		if i >= 5:
			samples.append(float(_player.voice_levels()[&"explore"]))
	var lo: float = samples[0]
	var hi: float = samples[0]
	for value: float in samples:
		lo = minf(lo, value)
		hi = maxf(hi, value)
	_expect(lo < baseline - 1.0, "automatic fire holds music down")
	_expect(hi - lo < 0.45, "automatic fire does not pump (range %.2f dB)" % (hi - lo))
	_data["automatic_fire_range_db"] = snappedf(hi - lo, 0.01)
	await _seconds(2.0)

	# Explosion wins over the gunshot cooldown and ducks deeper.
	_emit(&"weapon_fired", [&"ak", Transform3D.IDENTITY])
	await _seconds(0.06)
	_emit(&"explosion", [camera.global_position, 4.0])
	await _seconds(0.18)
	var explosion_depth: float = _player.duck_depth_db()
	_expect(explosion_depth < -4.5, "explosion ducks deeper than fire (%.2f)" % explosion_depth)
	_data["explosion_depth_db"] = snappedf(explosion_depth, 0.01)
	await _seconds(2.0)

	# Execution is a strong duck too.
	var enemy := Node3D.new()
	holder.add_child(enemy)
	_emit(&"execution_started", [enemy])
	await _seconds(0.18)
	_expect(_player.duck_depth_db() < -3.8, "execution ducks music (%.2f)" % _player.duck_depth_db())
	enemy.free()
	await _seconds(2.0)

	# Overclock start has a short impact duck, then the faster layer keeps playing.
	_emit(&"overclock_started", [])
	await _seconds(0.08)
	_expect(_player.duck_depth_db() < -1.0, "overclock entry ducks music")
	var t0: int = Time.get_ticks_msec()
	while _player.current_layer() != &"overclock" and Time.get_ticks_msec() - t0 < 2500:
		await process_frame
	_expect(_player.current_layer() == &"overclock", "overclock layer reached")
	await _seconds(2.0)
	_expect(float(_player.voice_levels()[&"overclock"]) > -40.0, "overclock voice audible")
	_emit(&"overclock_ended", [])
	while _player.current_layer() != &"combat" and Time.get_ticks_msec() - t0 < 5000:
		await process_frame
	_expect(_player.current_layer() == &"combat", "combat after overclock_ended")

	# Menu/stinger layers are not treated as gameplay music for ducking.
	_player.request_layer(&"menu", true)
	await _seconds(2.2)
	var before_menu_duck: float = _player.duck_depth_db()
	_emit(&"explosion", [camera.global_position, 4.0])
	await _seconds(0.12)
	_expect(absf(_player.duck_depth_db() - before_menu_duck) < 0.05, "menu music ignores explosion duck")

	_player.stop_music()
	await _frames(2)
	holder.free()


func _finish() -> void:
	var ok: bool = _failures.is_empty()
	_data["failures"] = _failures
	print("AUD05_MUSIC_RESULT checks=%d failures=%d" % [_checks, _failures.size()])
	for failure: String in _failures:
		print("  FAIL: ", failure)
	var out_dir: String = OS.get_environment("CHECK_OUT")
	if not out_dir.is_empty():
		var file := FileAccess.open(out_dir.path_join("result.json"), FileAccess.WRITE)
		if file != null:
			file.store_string(JSON.stringify({"ok": ok, "data": _data}))
			file.close()
	quit(0 if ok else 1)
