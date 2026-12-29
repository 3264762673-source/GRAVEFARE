extends SceneTree
## Check both default launch and a language handoff during playback or review.
## The private test input follows tests/localization_test.gd. Game code only
## observes the SDK's public language and its change signal.

const Story = preload("res://game/induction/last_train_story.gd")
const BOOK := "res://localization/messages.json"
var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, what: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		printerr("VOICE_CHECK ", what)


func _run() -> void:
	var story := Story.new()
	story.sequences.merge(preload("res://game/greyline/through/mail_run.gd").new().sequences)
	var database: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(BOOK))
	var messages: Dictionary = database["messages"]
	var ids: Dictionary[String, bool] = {}
	var player := AudioStreamPlayer.new()
	root.add_child(player)
	_check(i18n.language().is_empty(), "run without a forced language")
	_check(database.source_language == "en", "English source")
	_check(GameText.text("rail.oath", "GREY LINE") == "GREY LINE", "route below title")
	_check(i18n.text("rail.edition", "LAST TRAIN OUT") == "LAST TRAIN OUT", "title")
	_check(i18n.text("rail.window_title", "Last Train Out") == "Last Train Out", "window")
	for order: int in story.sequences:
		for beat: Story.Beat in story.sequences[order]:
			_check(not ids.has(beat.id), beat.id)
			ids[beat.id] = true
			var key: String = "train.line." + beat.id
			var labels: Dictionary = messages[key].translations
			_check(beat.line == labels.en and not labels.zh.is_empty(), key + " default")
			for locale: String in ["en", "zh", "en"]:
				i18n._receive_language(locale)
				_check(i18n.text(key, beat.line) == labels[locale], key + " caption")
				_check(beat.stream != null, key + " voiced campaign dialogue")
				if beat.stream == null:
					continue
				var folder := "rail_english/prologue" if order == 0 else "rail_english"
				_check(
						beat.stream.resource_path.ends_with(folder + "/" + beat.id + ".wav"),
						key + locale
				)
				var sample_rate := 44100 if order == 0 else 24000
				_check(beat.stream.mix_rate == sample_rate and not beat.stream.stereo, key + " format")
				_check(i18n.text(key, beat.line) == labels[locale], key + " caption")
				var delay: float = Story.FINN_DELAY if beat.id == "vitals" else 0.11
				if order != 0 and order != 53:
					delay = 0.49 if beat.id in ["alone", "terminus"] else 0.29
				# The South Bank mix reserves at least 130 ms before each cut.
				var tail: float = 0.13 if order == 0 else 0.22
				_check(beat.stream.get_length() + delay + tail < beat.duration, key + " tail")
			if beat.stream == null:
				_check(beat.id not in ["count","correction","here","rear","two","fortyeight","spring"], "preserve approved takes")
				continue
			player.stream = beat.stream
			player.play(0.25)
			player.stream_paused = true
			i18n._receive_language("zh")
			await process_frame
			_check(player.stream == beat.stream and player.stream_paused, key + " pause")
			_check(absf(player.get_playback_position() - 0.25) < 0.06, key + " position")
			player.stream_paused = false
			player.stop()
			i18n._receive_language("en")
			await process_frame
			_check(not player.playing, key + " no repeat")
	_check(ids.size() == 52, "52 localized lines")
	player.queue_free()
	await preload("res://tests/induction/film_audio.gd").release_mix(self)
	print("SPANWATCH_VOICE_RESULT checks=%d failures=%d" % [checks, failures])
	var output := OS.get_environment("CHECK_OUT")
	if not output.is_empty():
		var result := FileAccess.open(output.path_join("result.json"), FileAccess.WRITE)
		var data := {"checks": checks, "failures": failures}
		result.store_string(JSON.stringify({"ok": failures == 0, "data": data}))
		result.close()
	quit(1 if failures else 0)
