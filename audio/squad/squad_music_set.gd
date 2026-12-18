class_name SquadMusicSet
extends Resource
## One map's music (SQ-AUD): four layers cut from one source so they share key, tempo and
## length exactly. Explore and combat crossfade on bar lines; charge (node charging) and
## overclock are add-layers that fade in on top of whichever base layer plays.

@export var map_index: int = 1
@export var map_id: StringName = &""
@export var explore: MusicTrack
@export var combat: MusicTrack
@export var charge: MusicTrack
@export var overclock: MusicTrack
