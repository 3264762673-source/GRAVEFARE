class_name MusicSet
extends Resource
## The three layers of one chapter (explore / combat / overclock). Explore and combat
## share key and tempo and run in sync so the player can crossfade between them on a
## bar line; overclock is faster and replaces combat while OVERCLOCK lasts.

@export var chapter: int = 1
@export var explore: MusicTrack
@export var combat: MusicTrack
@export var overclock: MusicTrack
