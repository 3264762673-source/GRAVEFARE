extends PlayerControlsConfig

## Wider third-person starting view for the optional equipment demonstration.
func _init() -> void:
	distance = 16.0
	min_distance = 6.0
	max_distance = 28.0
	target_height = 3.5
	pitch_degrees = 25.0
	min_pitch_degrees = -15.0
	max_pitch_degrees = 70.0
	allow_first_person = false
