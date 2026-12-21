class_name D55M7Interactable
extends StaticBody3D
## One-shot mission interaction used by the relay, key, central access panel and secret cache.

signal activated(action: StringName, actor: Node3D)

@export var action: StringName = &""
@export var prompt_key: String = ""
@export var prompt_default: String = "使用"
@export var locked_prompt_key: String = ""
@export var locked_prompt_default: String = ""
@export var interact_radius: float = 2.8
@export var enabled: bool = true
@export var one_shot: bool = true

var used: bool = false

@onready var _indicator: MeshInstance3D = get_node_or_null("Indicator") as MeshInstance3D
@onready var _physical_item: Node3D = get_node_or_null("PhysicalItem") as Node3D


func _ready() -> void:
	add_to_group(&"interactable")
	add_to_group(&"proximity_interactable")
	_refresh()


func interact(actor: Node) -> bool:
	if not enabled or (one_shot and used) or not actor is Node3D or not actor.is_in_group(&"player"):
		return false
	used = true
	_refresh()
	activated.emit(action, actor as Node3D)
	return true


func interact_prompt() -> String:
	if one_shot and used:
		return ""
	if not enabled:
		if locked_prompt_default.is_empty():
			return ""
		return GameText.text(locked_prompt_key, locked_prompt_default, {})
	return GameText.text(prompt_key, prompt_default, {})


func aim_point() -> Vector3:
	return global_position + Vector3.UP * 1.2


func set_enabled(value: bool) -> void:
	enabled = value
	_refresh()


func set_used(value: bool) -> void:
	used = value
	_refresh()


func _refresh() -> void:
	if not is_node_ready():
		return
	if _physical_item != null:
		_physical_item.visible = not used
	if _indicator != null:
		_indicator.visible = true
		var material := _indicator.material_override as StandardMaterial3D
		if material != null:
			var color := Color(0.25, 0.86, 0.42) if used else Color(1.0, 0.45, 0.13)
			if not enabled and not used:
				color = Color(0.28, 0.31, 0.36)
			material.albedo_color = color
			material.emission = color
			material.emission_energy_multiplier = 1.2
