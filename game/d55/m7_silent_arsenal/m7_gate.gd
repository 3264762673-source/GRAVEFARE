class_name D55M7Gate
extends AnimatableBody3D
## A visible sliding bulkhead whose collider follows the mission state.

@export var travel_height: float = 5.8
@export var travel_seconds: float = 0.7

var opened: bool = false
var _closed_position: Vector3
var _tween: Tween

@onready var _collider: CollisionShape3D = get_node_or_null("CollisionShape3D") as CollisionShape3D


func _ready() -> void:
	_closed_position = position
	if _collider != null:
		_collider.disabled = false


func set_opened(value: bool, instant: bool = false) -> void:
	opened = value
	if _tween != null and _tween.is_running():
		_tween.kill()
	var target := _closed_position + Vector3.UP * (travel_height if opened else 0.0)
	if _collider != null:
		_collider.set_deferred(&"disabled", opened)
	if instant or not is_inside_tree():
		position = target
		return
	_tween = create_tween()
	_tween.set_trans(Tween.TRANS_CUBIC)
	_tween.set_ease(Tween.EASE_IN_OUT)
	_tween.tween_property(self, ^"position", target, maxf(travel_seconds, 0.05))
