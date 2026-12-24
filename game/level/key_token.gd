class_name KeyToken
extends Area3D
## Access token (red / blue key card): floats and spins inside a light column of its colour.
## Collecting it marks the key in GameState (HUD token slot lights up, matching doors unlock).

@export var color_id: StringName = &"red"
@export var spin_speed: float = 1.8
@export var bob_height: float = 0.08
## D40-TEXT wording: &"classic" (access token, classic chapters) or &"v2" (seal sigil, V2 levels;
## set by the V2 level generators).
@export var text_style: StringName = &"classic"

var _model: Node3D
var _t: float = 0.0


func _ready() -> void:
	add_to_group(&"key_token")
	body_entered.connect(_on_body_entered)
	_model = get_node_or_null("Model") as Node3D


func _process(delta: float) -> void:
	_t += delta
	if _model != null:
		_model.rotation.y += spin_speed * delta
		_model.position.y = 1.15 + sin(_t * 2.0) * bob_height


func aim_point() -> Vector3:
	return global_position + Vector3(0, 1.15, 0)


## Use the same colour words in the pickup notice, objective and door prompt.
static func color_label(id: StringName) -> String:
	match id:
		&"red":
			return GameText.text("v2.key.red", "red", {})
		&"blue":
			return GameText.text("v2.key.blue", "blue", {})
	return String(id)


func _on_body_entered(body: Node) -> void:
	if body is FpsPlayer and (body as FpsPlayer).alive:
		collect()


func collect() -> void:
	if GameState.has_key(color_id):
		return
	GameState.give_key(color_id)
	CombatEvents.pickup_collected.emit(StringName("key_%s" % color_id), 1)
	var label: Callable = color_label.bind(color_id)
	if text_style == &"v2":
		GameState.notify(&"v2.key.collected", "Got the {color} sigil", {"color": label})
	else:
		GameState.notify(&"key.collected", "Got the {color} access token", {"color": label})
	queue_free()
