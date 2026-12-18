extends Node3D
## One-metre XY dial with its back at local Z = 0. The level owns power state.
## No per-frame polling or material mutation, including on checkpoint restore.


func set_powered(on: bool) -> void:
	$Split.visible = not on
	$Joined.visible = on
