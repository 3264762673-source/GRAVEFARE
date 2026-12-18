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
	var database: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(BOOK))
	var messages: Dictionary = database["messages"]
	var ids: Dictionary[String, bool] = {}
	var player := AudioStreamPlayer.new()
	root.add_child(player)
	_check(i18n.language().is_empty(), "run without a forced language")
	_check(database.source_language == "en", "English source")
	_check(
			i18n.text("rail.oath", "LAST TRAIN   /   GREY LINE") == "LAST TRAIN   /   GREY LINE",
			"banner"
	)
	_check(i18n.text("rail.edition", "GRAVEFARE") == "GRAVEFARE", "title")
	_check(i18n.text("rail.window_title", "GRAVEFARE · Last Train") == "GRAVEFARE · Last Train", "window")
	for order: int in story.sequences:
		for beat: Story.Beat in story.sequences[order]:
			_check(not ids.has(beat.id), beat.id)
			ids[beat.id] = true
			var key: String = "train.line." + beat.id
			var labels: Dictionary = messages[key].translations
			_check(beat.line == labels.en and beat.stream.resource_path.begins_with("res://audio/rail_english/"), key + " default")
			for locale: String in ["en", "zh", "en"]:
				i18n._receive_language(locale)
				var folder: String = "rail_english"
				_check(
						beat.stream.resource_path.ends_with(folder + "/" + beat.id + ".wav"),
						key + locale
				)
				_check(beat.stream.mix_rate == 24000 and not beat.stream.stereo, key + " format")
				_check(i18n.text(key, beat.line) == labels[locale], key + " caption")
				var delay: float = { "listen": 0.8, "escape": 0.5 }.get(beat.id, 0.11)
				var tail: float = { "home": 1.12, "terminus": 0.62 }.get(beat.id, 0.22)
				_check(beat.stream.get_length() + delay + tail < beat.duration, key + " tail")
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
	_check(ids.size() == 32, "32 English takes")
	player.queue_free()
	await process_frame
	print("SPANWATCH_VOICE_RESULT checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)
