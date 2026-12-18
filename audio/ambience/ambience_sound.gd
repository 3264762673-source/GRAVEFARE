class_name AmbienceSound
extends Resource
## One AUD-03 sound family: variant streams plus mix and timing settings. Used for
## spot ambience (AmbiencePlayer), enemy voices (EnemyVoices) and protagonist
## vocals (VoicePlayer). Edit values in the owning scene's inspector.

@export var id: StringName = &""
## Variants; one is picked at random per play (never the same twice in a row).
@export var streams: Array[AudioStream]
@export_range(-40.0, 12.0, 0.5) var volume_db: float = 0.0
## Random pitch spread, +/- semitones.
@export_range(0.0, 6.0, 0.1) var pitch_semitones: float = 0.3
## Spot ambience only: random wait between two plays of this family (seconds).
@export var interval_min: float = 6.0
@export var interval_max: float = 14.0
## Spot ambience only: distance range from the listener where a spot is placed.
@export var distance_min: float = 4.0
@export var distance_max: float = 14.0
## Spot ambience only: play at a member of this node group instead of a random point
## (e.g. &"power_box" for sparks), when one is within distance_max of the listener.
@export var anchor_group: StringName = &""
## With an anchor group: skip the play when no anchor is in range (no sound from nowhere).
@export var anchor_required: bool = false
## Minimum time between two starts of this family (ms); faster requests are dropped.
@export_range(0, 10000) var min_interval_ms: int = 0
## Human-readable trigger description (documentation only).
@export_multiline var note: String = ""

var _last_index: int = -1


## Picks a variant, avoiding an immediate repeat. Returns null when there are none.
func pick(rng: RandomNumberGenerator) -> AudioStream:
	var count: int = streams.size()
	if count == 0:
		return null
	if count == 1:
		return streams[0]
	var index: int = rng.randi_range(0, count - 1)
	if index == _last_index:
		index = (index + 1 + rng.randi_range(0, count - 2)) % count
	_last_index = index
	return streams[index]


## Random pitch scale inside the configured spread.
func random_pitch(rng: RandomNumberGenerator) -> float:
	return pow(2.0, rng.randf_range(-pitch_semitones, pitch_semitones) / 12.0)
