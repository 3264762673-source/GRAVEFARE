extends StaticBody3D
## A shootable objective, not an enemy. Only the exposed socket conducts player damage.

signal broken

@export var capacity: float = 32.0
var exposed: bool = false
var spent: bool = false
var health: float


func is_hittable() -> bool:
	return exposed and not spent


func aim_point() -> Vector3:
	return global_position


func configure(active: bool, destroyed: bool) -> void:
	if not exposed and active:
		health = capacity
	exposed = active
	spent = destroyed
	if destroyed:
		health = 0.0
	visible = not spent
	collision_layer = 1 if not spent else 0
	$Pulse.visible = exposed
	$Light.visible = exposed


func receive_hit(info: HitInfo) -> void:
	if not exposed or spent or not info.attacker is FpsPlayer or info.damage <= 0:
		return
	health = maxf(0.0, health - info.damage)
	if health == 0.0:
		configure(false, true)
		broken.emit()
