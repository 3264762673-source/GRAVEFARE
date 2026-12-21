class_name RiftPortal
extends StaticBody3D
## Solid, ray-interactable two-way portal. It never changes the main objective state.

@export var arena_path: NodePath
@export var return_gate: bool = false
@export var hint_delay: float = 8.0

var arena: ChallengeArena
var _time: float = 0.0
var _spin: Node3D


func _ready() -> void:
	add_to_group(&"interactable")
	add_to_group(&"rift_portal")
	arena = get_node_or_null(arena_path) as ChallengeArena
	_spin = get_node_or_null("Inner") as Node3D


func interact(actor: Node) -> bool:
	if arena == null or not actor is FpsPlayer:
		return false
	if return_gate:
		arena.leave(actor as FpsPlayer)
	else:
		arena.enter(actor as FpsPlayer)
	return true


func interact_prompt() -> String:
	return GameText.text(
			"rift.return" if return_gate else "rift.enter",
			"Return to mission" if return_gate else "Enter optional rift",
			{}
	)


func aim_point() -> Vector3:
	return global_position + Vector3.UP * 1.4


func _process(delta: float) -> void:
	_time += delta
	if _spin != null:
		_spin.rotation.z += delta * 0.65
	if return_gate or arena == null or _time < hint_delay or GameState.has_seen_hint(&"rift"):
		return
	var player := get_tree().get_first_node_in_group(&"player") as FpsPlayer
	if (
			player != null
			and player.global_position.distance_to(global_position) <= 7.0
			and player.camera.is_position_in_frustum(aim_point())
	):
		GameState.mark_hint(&"rift")
		GameState.notify(&"rift.discover", "Optional rift · 3 waves · occult cache", {})
