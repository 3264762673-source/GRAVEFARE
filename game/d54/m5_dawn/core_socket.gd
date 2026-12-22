class_name D54CoreSocket
extends StaticBody3D
## D54-M5 cart-rear core cradle: the marine presses E here to load the sacred core into the evac
## cart. Same interaction contract as the shared LeverSwitch (groups `interactable` and
## `proximity_interactable`, interact / interact_prompt / aim_point).
##   signal delivered()      emitted once, when the core is handed over.
##   var used: bool          true after delivery (or mark_used()); a used socket ignores E.
##   reset_socket()          empty again, no signal (fresh run).
##   mark_used()             loaded, no signal (checkpoint restore).
## Visuals: the slot glows cyan while it waits for the core and goes dark once loaded.

signal delivered()

@export var prompt_key: String = "d54.m5.prompt.core"
@export var prompt_default: String = "Load the core"
@export var interact_radius: float = 2.8
@export var waiting_color: Color = Color(0.35, 0.9, 1.0)
@export var done_color: Color = Color(0.08, 0.16, 0.2)

var used: bool = false

@onready var _glow: MeshInstance3D = get_node_or_null("Glow") as MeshInstance3D
@onready var _light: OmniLight3D = get_node_or_null("Light") as OmniLight3D


func _ready() -> void:
	add_to_group(&"interactable")
	add_to_group(&"proximity_interactable")
	_refresh()


func interact(actor: Node) -> bool:
	if used or not actor is FpsPlayer:
		return false
	used = true
	_refresh()
	delivered.emit()
	return true


func interact_prompt() -> String:
	if used:
		return ""
	return GameText.text(prompt_key, prompt_default, {})


func aim_point() -> Vector3:
	return global_position + Vector3(0, 1.1, 0)


func reset_socket() -> void:
	used = false
	_refresh()


func mark_used() -> void:
	used = true
	_refresh()


func _refresh() -> void:
	if not is_node_ready():
		return
	var color := done_color if used else waiting_color
	if _glow != null and _glow.material_override is StandardMaterial3D:
		var mat := _glow.material_override as StandardMaterial3D
		mat.albedo_color = color
		mat.emission = color
	if _light != null:
		_light.visible = not used
