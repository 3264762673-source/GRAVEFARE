extends "res://tests/seven/mass_mix.gd"
## Keep the existing touch sequence, real-time captures, gain and seed.
## Observe the field's dry and director requests after each complete take.
## Use fresh CHECK_OUT, HOME=$CHECK_OUT/home, Dummy and --max-fps 60.
## Pass film_audio=on chapter=1 or 2, lite=on to disable detail accents.

var _requests: Array[StringName] = []
var _returns: Array[StringName] = []
var _takes: Dictionary = {}
var _labels: Array[String] = []
var _work: Node
var _dry: AudioStreamPlayer
var _director: Node
var _lite: bool


func _run() -> void:
	var home: String = OS.get_environment("HOME")
	var out: String = OS.get_environment("CHECK_OUT")
	if (
		not out.is_absolute_path()
		or home != out.path_join("home")
		or not OS.get_user_data_dir().begins_with(home + "/")
		or FileAccess.file_exists(out.path_join("result.json"))
		or Engine.max_fps <= 0
		or "--write-movie" in OS.get_cmdline_args()
	):
		push_error("Use fresh CHECK_OUT, isolated HOME, Dummy, --max-fps 60 and film_audio=on.")
		quit(2)
		return
	_lite = _arg("lite", "off") == "on"
	await super._run()


func _enter_phone() -> void:
	await super._enter_phone()
	game.settings.can_save = false
	game.settings.set_value(&"impact_detail", not _lite)
	game.settings.set_value(&"flash_strength", 0.0)
	_director = game.get_node("AudioDirector")
	_work = level.get_node("FieldSound/Handwork")
	_dry = _work.get_node("Mechanism")
	u.check(_dry.bus == &"Weapons", "mechanism on weapons bus")
	_work.accent.connect(_listen_hand)
	_director.cue_played.connect(_listen_director)
	u.data["voice_db"] = AudioServer.get_bus_volume_db(AudioServer.get_bus_index(&"Voice"))
	u.data["rendered"] = DisplayServer.get_name() != "headless"
	u.data["lite"] = _lite
	u.data["chapter"] = int(_arg("chapter", "1"))
	u.data["events"] = _takes


func _listen_director(id: StringName, _at: Vector3, _positional: bool) -> void:
	_requests.append(id)


func _listen_hand(kind: StringName, _at: Vector3) -> void:
	if kind in [&"first", &"snap", &"load", &"seat"]:
		_returns.append(kind)
		if _dry.stream != null:
			_labels.append(_dry.stream.resource_path.get_file())


func _store(clip: String) -> void:
	super._store(clip)
	if clip in ["single", "burst", "overlap"]:
		u.check(_requests.count(&"dbs_shot") == _count, "primary core per accepted shot " + clip)
		u.check(_requests.count(&"ak_tail") == 1, "leading tail " + clip)
		u.check(_returns.count(&"first") == int(not _lite), "one mechanism lead " + clip)
		u.check(_returns.count(&"snap") == int(not _lite), "one return " + clip)
		u.check(_labels.count("sear.wav") == int(not _lite), "primary lead source " + clip)
		u.check(_labels.count("cab_return.wav") == int(not _lite), "primary dry source " + clip)
	if clip == "rail":
		u.check(_requests.count(&"rail_shot") == 1, "scoped report unchanged")
		u.check(_requests.count(&"mp133_tail") == 1, "scoped corridor unchanged")
		u.check(_labels.count("hand_return.wav") == int(not _lite), "scoped settle unchanged")
	if clip == "heavy":
		u.check(_requests.count(&"chaingun_shot") == _count, "rotary cores")
		u.check(_requests.count(&"chaingun_spin_up") == 1, "rotary rise")
		u.check(_requests.count(&"chaingun_spin_down") == 0, "rotary stop")
		u.check(_returns.count(&"load") == int(not _lite), "one rotary leading edge")
		u.check(_returns.count(&"seat") == int(not _lite), "one rotary return")
		u.check(_labels.count("hand_return.wav") == int(not _lite), "rotary glove retained")
		var voice: int = AudioServer.get_bus_index(&"Voice")
		u.check(AudioServer.get_bus_volume_db(voice) == u.data["voice_db"], "unchanged voice gain")
		u.check(_dry.max_polyphony == 1 and _dry.volume_db == -9.0, "free hand slot restored")
		u.check(not _dry.playing and _dry.stream == null, "mechanism released")
	_takes[clip] = {
		"accepted": _count,
		"director": _requests.duplicate(),
		"actions": _returns.duplicate(),
		"streams": _labels.duplicate(),
	}
	print("RETURN_TAKE ", clip, " ", JSON.stringify(_takes[clip]))
	_requests.clear()
	_returns.clear()
	_labels.clear()
