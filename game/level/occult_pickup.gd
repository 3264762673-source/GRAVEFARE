extends Area3D
## Walk-over occult weapon pad. Collection and upgrades belong to OccultSystem.

@export var occult_id: StringName = &"garlic_aura"
@export var spin_speed: float = 0.85

var _relic: Node3D
var _time: float = 0.0


func _ready() -> void:
	add_to_group(&"occult_pickup")
	body_entered.connect(_on_body_entered)
	for child in get_node("Relics").get_children():
		child.visible = child.name == String(occult_id)
		if child.visible:
			_relic = child as Node3D


func _process(delta: float) -> void:
	_time += delta
	if _relic != null:
		_relic.rotation.y += spin_speed * delta
		_relic.position.y = 0.92 + sin(_time * 2.1) * 0.09


func aim_point() -> Vector3:
	return global_position + Vector3.UP


func _on_body_entered(body: Node) -> void:
	if body is FpsPlayer:
		try_collect(body as FpsPlayer)


func try_collect(player: FpsPlayer) -> bool:
	var system := player.get_node_or_null("Occult") as OccultSystem
	if system == null or system.level_of(occult_id) >= 3:
		return false
	var result := system.collect(occult_id)
	if result <= 0:
		return false
	queue_free()
	return true
