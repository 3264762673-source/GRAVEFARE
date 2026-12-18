extends Node3D
## Distant explosion in the burning city for the M3 gun set piece: a fireball that swells and
## fades with a strong orange light, then frees itself. Pure presentation.

@export var max_scale: float = 16.0
@export var grow_seconds: float = 0.45
@export var life_seconds: float = 2.4
@export var light_energy: float = 10.0

@onready var _ball: MeshInstance3D = $Fireball
@onready var _light: OmniLight3D = $Light


func _ready() -> void:
	_ball.scale = Vector3.ONE * 0.5
	_light.light_energy = light_energy
	var tween := create_tween().set_parallel(true)
	(
			tween
			.tween_property(_ball, "scale", Vector3.ONE * max_scale, grow_seconds)
			.set_ease(Tween.EASE_OUT)
			.set_trans(Tween.TRANS_EXPO)
	)
	tween.tween_property(
			_ball,
			"transparency",
			1.0,
			life_seconds - grow_seconds
	).set_delay(grow_seconds)
	tween.tween_property(_light, "light_energy", 0.0, life_seconds).set_ease(Tween.EASE_IN)
	tween.chain().tween_callback(queue_free)
