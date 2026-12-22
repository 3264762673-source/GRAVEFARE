class_name RiftCache
extends StaticBody3D
## One-shot reward container. ChallengeArena owns the actual reward rules.

var _arena: ChallengeArena
var _opened: bool = false


func _ready() -> void:
	add_to_group(&"interactable")
	_arena = get_parent() as ChallengeArena
	set_available(false)


func set_available(value: bool) -> void:
	visible = value
	collision_layer = 1 if value and not _opened else 0


func interact(actor: Node) -> bool:
	if _arena == null or not actor is FpsPlayer:
		return false
	return _arena.claim_reward(actor as FpsPlayer)


func interact_prompt() -> String:
	return GameText.text("rift.open_cache", "Open occult cache", {})


func mark_opened() -> void:
	_opened = true
	collision_layer = 0
	var lid := get_node_or_null("Lid") as Node3D
	if lid != null:
		lid.rotation.x = -0.85
