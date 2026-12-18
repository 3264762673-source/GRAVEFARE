class_name FoundryLift
extends AnimatableBody3D
## M4 core lift (docs/design_v2.md §18.1): the platform in the central furnace shaft. The mission
## drives its height (`set_height`): it rises out of the molten pit to the cloister floor once the
## three valves are open, then climbs to the exit gallery during the hold. `rider_on` tells whether
## the marine stands on the deck. The origin is the deck centre at deck level.

@export var deck_size: Vector2 = Vector2(8.8, 8.8)

@onready var _rider_zone: Area3D = $RiderZone
@onready var _lamps: Node3D = $Lamps


func _ready() -> void:
	add_to_group(&"v2f_lift")
	pass


func set_height(y: float) -> void:
	position.y = y


func height() -> float:
	return position.y


func set_lamps(on: bool) -> void:
	_lamps.visible = on


func rider_on(body: Node3D) -> bool:
	if body == null:
		return false
	# Geometry only: the RiderZone overlap list lags a physics step behind teleports (checkpoints).
	var local := to_local(body.global_position)
	return (
			absf(local.x) <= deck_size.x * 0.5
			and absf(local.z) <= deck_size.y * 0.5
			and local.y > -0.3
			and local.y < 2.5
	)


func aim_point() -> Vector3:
	return global_position + Vector3(0, 1.2, 0)
