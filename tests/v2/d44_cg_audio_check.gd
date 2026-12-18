extends SceneTree
## D-44 cutscene audio (docs/execution/D44-CG-AUDIO.md): the two GameStudio-generated beds,
## intro/boss selection by clip kind, the 0.4 s fade-in, the 0.3 s fade-out, the immediate stop
## on skip and the silent fallback when a bed is missing. The video/OGV path is unchanged.
##   engine-cli check run --project <game> --script <game>/tests/v2/d44_cg_audio_check.gd \
##       --resolution 1280x720 --realtime --timeout 120 --label D44-CG-AUDIO
## Prints D44_CG_AUDIO_RESULT checks=N failures=M and writes $CHECK_OUT/result.json.

const Util = preload("res://tests/doom/check_util.gd")
const PLAYER_SCENE := "res://game/v2/cutscene/CutscenePlayer.tscn"
const INTRO_CG := "res://assets/video/intro_cg_v2.ogv"
const BOSS_CG := "res://assets/video/boss_cg_v2.ogv"
const INTRO_BED := "res://audio/cutscene/intro_cg_bed.wav"
const BOSS_BED := "res://audio/cutscene/boss_cg_bed.wav"
const MISSING_BED := "res://audio/cutscene/d44_missing_bed.wav"
const MISSING_CG := "res://assets/video/d44_missing_clip.ogv"

var u: Util
var player: Node
var finished_events: Array[bool] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)

	# ---- Assets: both generated beds ship next to the existing audio, as Godot WAV resources.
	u.check(FileAccess.file_exists(INTRO_BED) and FileAccess.file_exists(BOSS_BED), "both cutscene beds exist")
	u.check(_file_size(INTRO_BED) > 65536 and _file_size(BOSS_BED) > 65536, "both beds are non-trivial files")
	u.check(ResourceLoader.exists(INTRO_BED) and ResourceLoader.exists(BOSS_BED), "both beds are loadable by Godot")
	var intro_stream := load(INTRO_BED) as AudioStream
	var boss_stream := load(BOSS_BED) as AudioStream
	u.check(intro_stream != null and boss_stream != null, "both beds load as AudioStream resources")
	if intro_stream == null or boss_stream == null:
		_finish()
		return
	var intro_len := intro_stream.get_length()
	var boss_len := boss_stream.get_length()
	u.data["intro_bed_len"] = snappedf(intro_len, 0.01)
	u.data["boss_bed_len"] = snappedf(boss_len, 0.01)
	u.check(intro_len >= 8.0 and intro_len <= 10.0, "intro bed duration is 8-10 s (%.2f)" % intro_len)
	u.check(boss_len >= 8.0 and boss_len <= 10.0, "boss bed duration is 8-10 s (%.2f)" % boss_len)
	var intro_wav := intro_stream as AudioStreamWAV
	var boss_wav := boss_stream as AudioStreamWAV
	u.check(intro_wav != null and boss_wav != null, "both beds are WAV streams")
	if intro_wav != null:
		u.data["bed_mix_rate"] = intro_wav.mix_rate
		u.check(intro_wav.mix_rate == 44100, "the intro bed is 44.1 kHz")
		u.check(intro_wav.loop_mode == AudioStreamWAV.LOOP_DISABLED, "the intro bed is a one-shot, not a loop")
	u.check(boss_wav != null and boss_wav.loop_mode == AudioStreamWAV.LOOP_DISABLED, "the boss bed is a one-shot")
	u.check(intro_stream.resource_path != boss_stream.resource_path, "intro and boss use distinct beds")

	# ---- Player wiring: intro/boss selection, fade-in to the Music-bus bed level.
	player = (load(PLAYER_SCENE) as PackedScene).instantiate()
	root.add_child(player)
	await process_frame
	var audio: AudioStreamPlayer = player.get_node_or_null("Audio") as AudioStreamPlayer
	u.check(audio != null, "CutscenePlayer owns an AudioStreamPlayer")
	if audio == null:
		_finish()
		return
	u.check(audio.bus == &"Music", "the bed plays on the Music bus")
	u.check(is_equal_approx(float(player.get(&"audio_fade_in_time")), 0.4), "fade-in is 0.4 s")
	u.check(is_equal_approx(float(player.get(&"audio_fade_out_time")), 0.3), "fade-out is 0.3 s")
	u.check(String(player.call(&"audio_path_for", INTRO_CG)).ends_with("intro_cg_bed.wav"), "intro CG selects the intro bed")
	u.check(String(player.call(&"audio_path_for", BOSS_CG)).ends_with("boss_cg_bed.wav"), "boss CG selects the boss bed")
	u.check(String(player.call(&"audio_path_for", "res://assets/video/other.ogv")).is_empty(), "unknown clips stay silent")
	player.connect(&"finished", func(skipped: bool) -> void: finished_events.append(skipped))

	var intro_ok := bool(player.call(&"play", INTRO_CG))
	await process_frame
	u.check(intro_ok and bool(player.get(&"active")), "the intro CG still plays")
	u.check(audio.playing, "the intro bed starts with the CG")
	u.check(String(player.get(&"audio_path")).ends_with("intro_cg_bed.wav"), "the intro bed is the loaded stream")
	u.check(audio.stream == intro_stream, "the intro bed bytes are the generated intro WAV")
	u.check(is_equal_approx(float(player.call(&"audio_duration")), intro_len), "the player reports the bed length")
	var base_db := float(player.get(&"audio_volume_db"))
	u.check(audio.volume_db < base_db - 20.0, "the bed starts near silent for the fade-in")
	await create_timer(0.55).timeout
	u.check(audio.playing, "the intro bed is still playing after the fade-in")
	u.check(absf(audio.volume_db - base_db) < 0.5, "the fade-in reaches the designed bed level (%.1f dB)" % audio.volume_db)

	# ---- Skip: the bed stops in the same call, not after a fade.
	player.call(&"skip")
	await process_frame
	u.check(not bool(player.get(&"active")), "skip still ends the CG")
	u.check(not audio.playing, "skip stops the bed immediately")
	u.check(not finished_events.is_empty() and finished_events[-1], "skip reports finished(skipped=true)")

	# ---- Boss clip: the boss bed is selected and the natural-end fade-out is 0.3 s.
	var boss_ok := bool(player.call(&"play", BOSS_CG))
	await process_frame
	u.check(boss_ok and audio.playing, "the boss CG starts the boss bed")
	u.check(String(player.get(&"audio_path")).ends_with("boss_cg_bed.wav"), "the boss bed is selected for the boss CG")
	u.check(audio.stream == boss_stream, "the boss bed bytes are the generated boss WAV")
	await create_timer(0.5).timeout
	u.check(absf(audio.volume_db - base_db) < 0.5, "the boss bed faded in before the natural end")
	player.get_node("Video").finished.emit()
	await create_timer(0.1).timeout
	u.check(audio.playing, "the bed is still audible at the start of the natural-end fade")
	u.check(audio.volume_db < base_db - 1.0, "the natural-end fade-out has begun (%.1f dB)" % audio.volume_db)
	await create_timer(0.4).timeout
	u.check(not audio.playing, "the bed stops after the 0.3 s fade-out")
	u.check(not bool(player.get(&"active")), "the player completes after the fade")
	u.check(not finished_events.is_empty() and not finished_events[-1], "natural end reports finished(skipped=false)")

	# ---- Missing bed: the video still plays, the audio player stays silent.
	player.set(&"intro_audio_path", MISSING_BED)
	var fallback_ok := bool(player.call(&"play", INTRO_CG))
	await process_frame
	u.check(fallback_ok and bool(player.get(&"active")), "a missing bed does not block the CG")
	u.check(audio.stream == null and not audio.playing, "a missing bed falls back to silence")
	u.check(String(player.get(&"audio_path")).is_empty(), "no bed path is reported when the file is missing")
	u.check(bool(player.get(&"visible")), "the CG layer stays visible without a bed")
	player.call(&"skip")
	u.check(not audio.playing, "skip stays silent when there was no bed")

	# ---- Missing video: refusal is unchanged and never starts audio.
	player.set(&"intro_audio_path", INTRO_BED)
	var missing_ok := bool(player.call(&"play", MISSING_CG))
	u.check(not missing_ok and not bool(player.get(&"active")), "CutscenePlayer still refuses a missing clip")
	u.check(not audio.playing and audio.stream == null, "a missing clip starts no audio")

	# ---- Owner stop: also immediate.
	player.call(&"play", INTRO_CG)
	await process_frame
	u.check(audio.playing, "the bed is playing before an owner stop")
	player.call(&"stop")
	await process_frame
	u.check(not audio.playing, "owner stop() immediately stops the bed")
	u.check(not bool(player.get(&"active")), "owner stop() still hides the player")

	u.data["intro_bed"] = INTRO_BED
	u.data["boss_bed"] = BOSS_BED
	u.data["audio_bus"] = String(audio.bus)
	_finish()


func _file_size(path: String) -> int:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return 0
	var size := file.get_length()
	file.close()
	return size


func _finish() -> void:
	u.finish("D44_CG_AUDIO_RESULT")
