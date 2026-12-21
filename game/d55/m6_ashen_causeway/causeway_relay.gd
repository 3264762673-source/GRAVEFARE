class_name D55CausewayRelay
extends StaticBody3D
## Tower relay interaction used by D55-M6.

signal activated

@export var prompt_key: String = ""
@export var prompt_default: String = "关闭塔台中继"
@export var interact_radius: float = 2.8

var active: bool = true

@onready var _beam: MeshInstance3D = get_node_or_null("Visual/Beam") as MeshInstance3D
@onready var _light: SpotLight3D = get_node_or_null("Visual/Light") as SpotLight3D


func _ready() -> void:
	add_to_group(&"interactable")
	add_to_group(&"proximity_interactable")
	_refresh()


func interact(actor: Node) -> bool:
	if not active or not actor is FpsPlayer:
		return false
	active = false
	_refresh()
	activated.emit()
	return true


func interact_prompt() -> String:
	if not active:
		return ""
	return GameText.text(prompt_key, prompt_default, {})


func aim_point() -> Vector3:
	return global_position + Vector3(0.0, 1.0, 0.0)


func reset_relay() -> void:
	active = true
	_refresh()


func mark_active() -> void:
	active = false
	_refresh()


func _refresh() -> void:
	if not is_node_ready():
		return
	if _beam != null:
		_beam.visible = active
	if _light != null:
		_light.visible = active
