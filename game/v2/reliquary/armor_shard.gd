extends Area3D
## M2 secret reward (docs/design_v2.md §15.3): a bundle of crimson armour plates that restores
## `amount` armour. Trigger pickup like game/level/pickup.gd; stays when the armour is already full.

@export var amount: float = 25.0
@export var spin_speed: float = 1.4

var _model: Node3D
var _t: float = 0.0


func _ready() -> void:
	add_to_group(&"pickup")
	add_to_group(&"armor_shard")
	body_entered.connect(_on_body_entered)
	_model = get_node_or_null("Model") as Node3D


func _process(delta: float) -> void:
	_t += delta
	if _model != null:
		_model.rotation.y += spin_speed * delta
		_model.position.y = 0.55 + sin(_t * 2.0) * 0.06


func _on_body_entered(body: Node) -> void:
	if body is FpsPlayer:
		try_collect(body as FpsPlayer)


## Apply the shard; returns true when it was consumed.
func try_collect(player: FpsPlayer) -> bool:
	if not player.alive:
		return false
	var gained: float = player.add_armor(amount)
	if gained <= 0.0:
		return false
	CombatEvents.pickup_collected.emit(&"armor", int(gained))
	GameState.notify(&"v2.m2.armor_shard", "Armour shard +{amount}", { "amount": int(gained) })
	queue_free()
	return true
