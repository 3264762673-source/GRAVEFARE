extends AudioStreamPlayer
## Normalized time on the same clip as Acting, sample index, playback rate.
## The bearing settles 0.28 s after it starts. The air pass leads the braking
## pose by 0.24 s. Leave the physical bell and the final cadence their space.

enum Take { BEARING, CLASP, ARC, DRUM, RELAY, VENT }

const BEATS: Array = [
	[Vector3(0.375, Take.VENT, 1.04)],
	[Vector3(0.226, Take.BEARING, 1.07), Vector3(0.424, Take.CLASP, 1.06)],
	[Vector3(0.161, Take.CLASP, 0.88), Vector3(0.292, Take.ARC, 0.95)],
	[Vector3(0.193, Take.BEARING, 0.92), Vector3(0.477, Take.CLASP, 1.14)],
	[Vector3(0.325, Take.VENT, 0.91)],
	[Vector3(0.151, Take.CLASP, 0.79), Vector3(0.618, Take.DRUM, 1.02)],
	[Vector3(0.388, Take.BEARING, 1.16)],
	[Vector3(0.377, Take.CLASP, 1.20), Vector3(0.646, Take.RELAY, 0.93)],
	[Vector3(0.355, Take.CLASP, 0.94), Vector3(0.619, Take.CLASP, 0.83)],
	[],
	[Vector3(0.165, Take.ARC, 1.07), Vector3(0.658, Take.BEARING, 0.86)],
	[Vector3(0.254, Take.VENT, 1.16)],
	[Vector3(0.484, Take.VENT, 0.87)],
]

@export var takes: Array[AudioStream] = []
@export_range(0.08, 0.3, 0.01) var seek_threshold: float = 0.15
var _shot: int = -1
var _last: float = 0.0


func begin(index: int) -> void:
	stop()
	stream_paused = false
	_shot = index
	_last = 0.0


func sample(t: float) -> void:
	if _shot < 0 or _shot >= BEATS.size() or stream_paused:
		return
	var previous: float = _last
	_last = t
	# Scrubbing to a new pose must not flush a backlog of metallic hits.
	if t < previous or t - previous > seek_threshold:
		stop()
		return
	for cue: Vector3 in BEATS[_shot]:
		if t >= cue.x and previous < cue.x:
			var take: int = int(cue.y)
			if take < takes.size() and takes[take] != null:
				stream = takes[take]
				pitch_scale = cue.z
				play()
			return
