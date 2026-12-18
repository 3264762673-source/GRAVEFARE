extends Node
## Seven's left glove, the seat and the chest clock share one near-field voice.
## Follow the line pose, including manual advances. No independent timers.

enum Take {
	FAN,
	CURL,
	WEBBING,
	TOUCH,
	CUSHION,
	REST,
	ESCAPEMENT,
}

# Line fraction, take, speed, trim (dB). The metal fan follows the fingers
# 45 ms apart. Let the webbing go once Seven is through speaking.
const CUES: Dictionary[StringName, Array] = {
	&"promise": [Vector4(0.359, Take.FAN, 1.01, 0), Vector4(0.807, Take.WEBBING, 1.08, -2)],
	# Let the fingers creak in the gap after the question. The quiet
	# breastplate tap answers the child after she finishes speaking.
	&"window": [Vector4(0.309, Take.CURL, 0.98, -1), Vector4(0.770, Take.TOUCH, 0.91, -2)],
	&"late": [Vector4(0.126, Take.TOUCH, 1.08, 0), Vector4(0.708, Take.WEBBING, 0.93, -3)],
	&"here": [Vector4(0.595, Take.FAN, 1.10, -2)],
	&"ticket": [Vector4(0.225, Take.CURL, 0.87, -1), Vector4(0.633, Take.TOUCH, 0.94, 0)],
	# Spring contact at 1.27 s. Palm lands at 3.30 s. Shutters meet near
	# 0.79, just before the hold in manual mode. Leave the last second clear.
	&"home": [
		Vector4(0.212, Take.CUSHION, 1.0, 0),
		Vector4(0.607, Take.REST, 1.0, -1),
		Vector4(0.748, Take.ESCAPEMENT, 1.0, 0),
	],
}

@export var takes: Array[AudioStreamWAV] = []
@export_range(-36.0, 0.0, 0.5) var gain_db: float = -12.0
# Orders advances at most 75 ms in one frame, or 0.021 of the shortest line.
@export_range(0.025, 0.1, 0.005) var seek_threshold: float = 0.04
var _line: StringName
var _last: float
var _frozen: bool
@onready var _voice: AudioStreamPlayer = $Foley


func frame(id: StringName, t: float) -> void:
	if _frozen:
		return
	if not is_finite(t) or t < 0.0 or t > 1.0:
		reset()
		return
	var previous: float = _last
	_last = t
	if id != _line or t < previous or t - previous > seek_threshold:
		_line = id
		_voice.stop()
		return
	if t == previous or not CUES.has(id):
		return
	for cue: Vector4 in CUES[id]:
		if previous < cue.x and cue.x <= t:
			var index: int = roundi(cue.y)
			if index < takes.size() and takes[index] != null:
				_voice.stream = takes[index]
				_voice.pitch_scale = cue.z
				_voice.volume_db = gain_db + cue.w
				_voice.play()
			return


func set_frozen(held: bool) -> void:
	_frozen = held
	_voice.stream_paused = held


func reset() -> void:
	_voice.stop()
	set_frozen(false)
	_line = &""
	_last = 0.0
