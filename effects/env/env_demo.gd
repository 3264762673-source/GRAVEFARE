extends Node3D
## FX-03 environment material showcase. C = switch chapter 1 / 2, arrows = turn the camera,
## W = look at the observation window close up.

@export var c1_background: Color = Color(0.0196, 0.047, 0.078)
@export var c2_background: Color = Color(0.03, 0.028, 0.012)

@onready var _c1: Node3D = $Chapter1
@onready var _c2: Node3D = $Chapter2
@onready var _env: WorldEnvironment = $WorldEnvironment
@onready var _cam: Camera3D = $Camera


func show_chapter(chapter: int) -> void:
	_c1.visible = chapter == 1
	_c2.visible = chapter == 2
	_env.environment.background_color = c2_background if chapter == 2 else c1_background


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match (event as InputEventKey).keycode:
			KEY_C: show_chapter(1 if _c2.visible else 2)
			KEY_LEFT: _cam.rotation.y += 0.2
			KEY_RIGHT: _cam.rotation.y -= 0.2
			KEY_W: _cam.position = Vector3(0.0, 1.8, -1.6)
