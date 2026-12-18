class_name Treasure
extends Area3D
## Server data coin / chip / badge. Counts toward the treasure ratio and score on the results.

@export var score: int = 500
@export var spin_speed: float = 2.2
## 0 coins, 1 chip, 2 badge (PICK-TREASURE variants), picked from the cell for variety.
@export var variant: int = -1

var _model: Node3D
var _t: float = 0.0


func _ready() -> void:
	add_to_group(&"treasure")
	body_entered.connect(_on_body_entered)
	_model = get_node_or_null("Model") as Node3D
	if variant < 0:
		variant = absi(int(global_position.x * 7.0 + global_position.z * 13.0)) % 3
	var model_root := get_node_or_null("Model/Model")
	if model_root != null:
		for i in 3:
			var n := model_root.get_node_or_null(["Coins", "Chip", "Badge"][i]) as Node3D
			if n != null:
				n.visible = i == variant


func _process(delta: float) -> void:
	_t += delta
	if _model != null:
		_model.rotation.y += spin_speed * delta
		_model.position.y = 0.6 + sin(_t * 2.4) * 0.06


func _on_body_entered(body: Node) -> void:
	if body is FpsPlayer and (body as FpsPlayer).alive:
		GameState.add_treasure()
		GameState.add_score(score)
		CombatEvents.pickup_collected.emit(&"treasure", 1)
		queue_free()
