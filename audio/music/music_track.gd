class_name MusicTrack
extends Resource
## One music cue (AUD-02): a stream plus the musical facts the player needs to switch
## layers on bar lines. Loop points live in the stream's import settings (OGG `loop`,
## `loop_offset`); this resource only describes tempo, meter and mix level.

## Stable cue id, e.g. &"c1_explore" (matches audio/music/music_manifest.json).
@export var id: StringName
@export var stream: AudioStream
## Tempo in beats per minute; 0 means "no grid" (stingers, ambient material).
@export var bpm: float = 120.0
@export_range(1, 12) var beats_per_bar: int = 4
## Mix trim for this cue in dB, applied on top of the player's music level.
@export_range(-24.0, 12.0, 0.1) var volume_db: float = 0.0
## Seconds of a bar line used as the grid origin (0 when the file starts on a downbeat).
@export var grid_offset: float = 0.0


func bar_seconds() -> float:
	return 60.0 / bpm * beats_per_bar if bpm > 0.0 else 0.0


func beat_seconds() -> float:
	return 60.0 / bpm if bpm > 0.0 else 0.0
