extends Node3D
## One-shot visual pulse; gameplay damage has already resolved when configure() is called.

@export var duration: float = 0.42
var _left: float = 0.0
var _radius: float = 1.0


func configure(radius: float, color: Color) -> void:
	_radius = radius
	_left = duration
	var ring := get_node_or_null("Ring") as MeshInstance3D
	if ring != null:
		ring.set_instance_shader_parameter(&"tint", color)
		ring.set_instance_shader_parameter(&"progress", 0.0)


func _process(delta: float) -> void:
	_left -= delta
	var ratio := clampf(1.0 - _left / maxf(duration, 0.01), 0.0, 1.0)
	var ring := get_node_or_null("Ring") as MeshInstance3D
	if ring != null:
		ring.scale = Vector3.ONE * _radius * lerpf(0.2, 1.0, ratio)
		ring.set_instance_shader_parameter(&"progress", ratio)
	if _left <= 0.0:
		queue_free()
