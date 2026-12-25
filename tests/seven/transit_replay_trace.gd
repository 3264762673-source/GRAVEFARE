extends RefCounted
## Passive observation of the embedded player. Sample after drawing, never
## seek or change its clock. Use verify_clock only with --realtime --language=en.

const EDGES_MS := [
	0,
	3433,
	3800,
	6333,
	6380,
	8200,
	8990,
	10790,
	10900,
	12200,
	12790,
	15580,
	15750,
	17580,
	18290,
	19760,
	19890,
	21920,
	22300,
	25180,
	26480,
	28300,
]
const SHOTS := { "hold": 18.60, "glance": 20.10 }

var _previous: int = -2
var _captions: Array[int] = []
var _edges: Array[Array] = []
var _pictures := {}
var _legible := true
var _max_lag: int = 0
var _last: int
var _max_delta: int = 0
var _timed := true
var _messages: Dictionary


func _init() -> void:
	var catalog := FileAccess.get_file_as_string("res://localization/messages.json")
	_messages = JSON.parse_string(catalog).messages


func observe(screen: Control, elapsed_ms: int, window: Window, stills: Dictionary) -> void:
	var seconds: float = screen._last_time
	var at := floori(seconds * 1000.0)
	var cue: int = screen._cue
	_max_delta = maxi(_max_delta, absi(elapsed_ms - at))
	_last = at
	if cue != _previous:
		_edges.append([cue + 1, at, elapsed_ms])
		var edge := cue * 2 if cue >= 0 else _previous * 2 + 1
		if edge < 0 or edge >= EDGES_MS.size():
			_timed = false
		else:
			var lag: int = at - EDGES_MS[edge]
			_timed = _timed and lag >= 0 and lag < 150
			_max_lag = maxi(_max_lag, lag)
		var label: Label = screen._caption
		if cue >= 0:
			_captions.append(cue + 1)
			var expected: String = _messages["after.line.%02d" % (cue + 1)].translations.en
			_legible = _legible and label.is_visible_in_tree() and label.text == expected
		else:
			_legible = _legible and label.text.is_empty()
		_previous = cue
	for key: String in SHOTS:
		if not _pictures.has(key) and seconds >= SHOTS[key]:
			_pictures[key] = [cue + 1, at, elapsed_ms]
			stills[key] = window.get_texture().get_image()


func verify(u: RefCounted, realtime: bool) -> void:
	var data := {
		"clock_required": realtime,
		"edges": _edges,
		"b09": _pictures,
		"last_ms": _last,
		"max_lag_ms": _max_lag,
		"peak_clock_gap_ms": _max_delta,
		"text_matches": _legible,
	}
	u.data["captions"] = data
	print("JOURNEY_CAPTIONS ", JSON.stringify(data))
	if not realtime:
		return
	u.check(_captions == range(1, 12) and _legible, "all eleven English labels in sequence")
	u.check(_timed and _edges.size() >= 20, "caption changes within 150 ms of source edges")
	u.check(_last >= 28000 and _last < 30300, "normal replay clock through the tail")
	for key: String in SHOTS:
		var sample: Array = _pictures.get(key, [])
		var expected := 8 if key == "hold" else 9
		u.check(
				not sample.is_empty() and sample[0] == expected and sample[1] < 22300,
				"B09 " + key
		)
