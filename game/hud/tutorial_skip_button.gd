extends Button
## HUD teaching button: clickable on touch, but never takes focus away from the camera or
## gameplay keys.


func _ready() -> void:
	focus_mode = Control.FOCUS_NONE
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
