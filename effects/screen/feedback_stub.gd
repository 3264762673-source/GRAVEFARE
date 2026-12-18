extends Node
## Demo-only stand-in for game/feedback FeedbackDirector: exposes camera_strength in the
## "feedback_director" group so the screen effects can be tested outside GameRoot.

@export_range(0.0, 1.0) var camera_strength: float = 1.0


func _ready() -> void:
	add_to_group(&"feedback_director")
