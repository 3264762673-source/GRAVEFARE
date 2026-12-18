class_name FeedbackTiers
extends Resource
## Hit feedback per tier (research.md §4.2). Index 0 is unused; tiers 1..5.
## Live values in game/data/feedback_tiers.tres.

## Seconds the hit target alone freezes (tier 1-2; others use global hit-stop).
@export var target_freeze: PackedFloat32Array
## Seconds of global hit-stop for a tier (whole game frozen except presentation that ignores time
## scale). FEEL-02 keeps every entry at 0: hits never freeze the simulation; the overclock start
## uses overclock_freeze once instead.
@export var global_freeze: PackedFloat32Array
## Seconds the overclock start freezes the whole game (once per activation, never per hit).
@export var overclock_freeze: float = 0.3
## Directional camera push strength (degrees of pitch/yaw kick).
@export var camera_kick: PackedFloat32Array
## Camera shake amplitude (degrees) and duration (seconds).
@export var shake_amplitude: PackedFloat32Array
@export var shake_time: PackedFloat32Array
## Global slow motion: duration (seconds) and time scale while active.
@export var slowmo_time: PackedFloat32Array
@export var slowmo_scale: float = 0.3
## Camera punch-in (field of view reduction in degrees) for executions.
@export var fov_punch: PackedFloat32Array


func value(list: PackedFloat32Array, tier: int) -> float:
	if tier < 0 or tier >= list.size():
		return 0.0
	return list[tier]
