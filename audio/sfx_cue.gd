class_name SfxCue
extends Resource
## One playable sound cue: a pool of variant streams plus mix settings.
## Edited in audio/sfx/SfxLibrary.tres; AudioDirector plays cues by id.

@export var id: StringName = &""
## Variants; one is chosen at random per play (never the same one twice in a row).
@export var streams: Array[AudioStream]
## Target bus name (see default_bus_layout.tres). Falls back to Master if missing.
@export var bus: StringName = &"SFX"
@export_range(-40.0, 12.0, 0.5) var volume_db: float = 0.0
## Random pitch spread, +/- semitones.
@export_range(0.0, 6.0, 0.1) var pitch_semitones: float = 0.5
## True: played from a pooled AudioStreamPlayer3D at the event position.
@export var positional: bool = false
## Concurrent voices of this cue; beyond it the oldest voice is reused.
@export_range(1, 16) var max_voices: int = 2
## Minimum time between two starts of this cue; faster requests are dropped.
@export_range(0, 2000) var min_interval_ms: int = 0
## Higher wins when the global voice budget is exhausted.
@export_range(0, 10) var priority: int = 5
## Human-readable trigger description (documentation only).
@export_multiline var note: String = ""
