extends SceneTree
## Recreate the three occupied pools observed in the second chapter. Run with
## the Dummy mixer. Treat engine diagnostics as failures even with a clean marker.
const Check = preload("res://tests/doom/check_util.gd")
const RESULT := "FIELD_THROUGH_AUDIO_RESULT"
const GROUPS: Array[StringName] = [&"flat", &"spatial", &"interface"]

var _director: Node
var _test: Check


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test = Check.new(self)
	if _test.out_dir.is_empty():
		_test.out_dir = ProjectSettings.globalize_path("res://tmp/answer/through/voices")
	DirAccess.make_dir_recursive_absolute(_test.out_dir)
	if AudioServer.get_driver_name() != "Dummy":
		_test.check(false, "Use the Dummy mixer for this saturation test")
		_test.finish(RESULT)
		return
	var scene: PackedScene = load("res://audio/AudioDirector.tscn")
	_director = scene.instantiate()
	_director.allow_dummy_driver = true
	_director.flat_voices = 4
	_director.spatial_voices = 4
	_director.ui_voices = 1
	root.add_child(_director)
	await process_frame
	_director.stop_all()
	# Keep the original game library intact and isolate voice budget from
	# rate limits and natural tail lengths. Everything plays within one frame.
	var occupied: Dictionary = {}
	for category: StringName in GROUPS:
		occupied[category] = []
		for priority: int in [1, 3, 7]:
			var cue: Resource = _director.library.cues[0].duplicate()
			cue.id = StringName("%s_%d" % [category, priority])
			cue.priority = priority
			cue.max_voices = 16
			cue.min_interval_ms = 0
			cue.bus = &"UI" if category == &"interface" else &"SFX"
			cue.positional = category == &"spatial"
			cue.volume_db = -40.0
			_director._cues[cue.id] = cue
		var limit: int = 1 if category == &"interface" else 4
		for i: int in limit:
			var slot: Node = _director.play_cue(StringName("%s_3" % category))
			_test.check(
					slot != null and not occupied[category].has(slot),
					"distinct voice %s %d" % [category, i]
			)
			occupied[category].append(slot)
	# Each saturated scan sees lower priority, incompatible entries too.
	for category: StringName in GROUPS:
		var dropped: Node = _director.play_cue(StringName("%s_1" % category))
		_test.check(dropped == null, "higher priority retained " + String(category))
		var slot: Node = _director.play_cue(StringName("%s_7" % category))
		_test.check(
				slot != null and slot == occupied[category][0],
				"steal oldest in " + String(category)
		)
		for other: StringName in GROUPS:
			if other != category:
				_test.check(
						not occupied[other].has(slot),
						"separate pools %s %s" % [category, other]
				)
		_director.stop_cue(StringName("%s_3" % category))
		_test.check(slot != null and slot.playing, "victim no longer owns the stolen voice")
	_director.stop_all()
	for category: StringName in GROUPS:
		for slot: Node in occupied[category]:
			_test.check(slot != null and not slot.playing, "stop_all releases " + String(category))
	_director.queue_free()
	await process_frame
	_test.finish(RESULT)
