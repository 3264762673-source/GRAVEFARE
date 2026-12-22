class_name D54RelicCore
extends StaticBody3D
## D54-M4 relic core on its plinth at the shaft bottom. E starts the extraction (the mission runs the
## hold and calls `mark_taken()` when it completes). Group `interactable` (aimed ray) and
## `proximity_interactable` (standing within `interact_radius`, roughly facing it).
##   signal engaged()          emitted once when E starts the extraction.
##   var extracting: bool      true from E until taken or reset; E then does nothing.
##   var taken_flag: bool      true after the take (or `mark_taken()`); E then does nothing.
##   reset_core() / mark_taken()  checkpoint helpers, no signal.

signal engaged()

@export var prompt_key: String = "d54.m4.prompt.core"
@export var prompt_default: String = "Take the core"
@export var interact_radius: float = 2.8
@export var spin_speed: float = 0.8

var taken_flag: bool = false
var extracting: bool = false
var _t: float = 0.0

@onready var _crystal: Node3D = get_node_or_null("Crystal") as Node3D
@onready var _glow: OmniLight3D = get_node_or_null("Glow") as OmniLight3D


func _ready() -> void:
	add_to_group(&"interactable")
	add_to_group(&"proximity_interactable")
	_refresh()


func interact(actor: Node) -> bool:
	if taken_flag or extracting or not actor is FpsPlayer:
		return false
	extracting = true
	engaged.emit()
	return true


func interact_prompt() -> String:
	if taken_flag or extracting:
		return ""
	return GameText.text(prompt_key, prompt_default, {})


func aim_point() -> Vector3:
	return global_position + Vector3(0, 1.7, 0)


func reset_core() -> void:
	taken_flag = false
	extracting = false
	_refresh()


func mark_taken() -> void:
	taken_flag = true
	extracting = false
	_refresh()


func _process(delta: float) -> void:
	if _crystal == null or taken_flag:
		return
	_t += delta
	_crystal.rotation.y = _t * spin_speed * (4.0 if extracting else 1.0)
	_crystal.position.y = 1.7 + sin(_t * 1.6) * 0.08


func _refresh() -> void:
	if not is_node_ready():
		return
	if _crystal != null:
		_crystal.visible = not taken_flag
	if _glow != null:
		_glow.light_energy = 0.6 if taken_flag else 3.0
