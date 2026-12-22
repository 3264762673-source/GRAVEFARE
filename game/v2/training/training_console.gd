extends StaticBody3D
## Exit gate console in the training room (D-38 step 6). Group `interactable` (+ proximity, like the
## V2 relay) so the shared HUD prompt shows "[E] 打开闸门" and the player's E key calls interact().
## Only answers while `armed` (the controller arms it at step 6); fires `activated` once.

signal activated()

@export var interact_radius: float = 2.8
@export var idle_color: Color = Color(0.35, 0.36, 0.4)
@export var armed_color: Color = Color(1.0, 0.62, 0.18)
@export var done_color: Color = Color(0.85, 1.0, 1.0)

var armed: bool = false
var used: bool = false
var _t: float = 0.0

@onready var _screen: MeshInstance3D = get_node_or_null("Screen") as MeshInstance3D
@onready var _light: OmniLight3D = get_node_or_null("Glow") as OmniLight3D


func _ready() -> void:
	add_to_group(&"interactable")
	add_to_group(&"proximity_interactable")


## True when `player` stands where E opens the gate (same flat-distance rule as the relay).
func in_reach(player: Node3D) -> bool:
	var to := global_position - player.global_position
	to.y = 0.0
	return to.length() <= interact_radius


func interact(actor: Node) -> bool:
	if not armed or used or not actor is FpsPlayer:
		return false
	used = true
	activated.emit()
	return true


func interact_prompt() -> String:
	if not armed or used:
		return ""
	return GameText.text("v2.train.prompt.gate", "Open the gate", {})


func aim_point() -> Vector3:
	return global_position + Vector3(0, 1.5, 0)


func _process(delta: float) -> void:
	_t += delta
	var color := idle_color
	if used:
		color = done_color
	elif armed:
		color = armed_color.lerp(Color.WHITE, 0.35 + 0.35 * sin(_t * 6.0))
	if _screen != null:
		var mat := _screen.get_surface_override_material(0) as StandardMaterial3D
		if mat != null:
			mat.albedo_color = color
			mat.emission = color
	if _light != null:
		_light.light_color = color
		_light.light_energy = 1.8 if armed or used else 0.3
