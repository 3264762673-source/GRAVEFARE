extends Area3D
## Jump pad: launches a body that touches it on a ballistic arc that lands `target_offset` away
## (local space, editable per instance in the map). Bodies with `apply_launch(velocity)` receive the
## velocity through it (heroes keep the arc until they land); other bodies get their velocity set.
## Bodies with their own `gravity` property (SquadHero) get an arc computed for that gravity.

## Landing point relative to the pad (local space, metres).
@export var target_offset: Vector3 = Vector3(0, 8, -10)
## Height of the arc's apex above the target point (m).
@export var apex_height: float = 3.0
## Seconds before the same body can be launched again.
@export var cooldown: float = 0.6

var _recent: Dictionary = {}


func _ready() -> void:
	body_entered.connect(_on_body_entered)


func target_point() -> Vector3:
	return global_transform * target_offset


## Launch velocity from `from` to the target under `gravity` (<= 0: the project gravity).
func launch_velocity(from: Vector3, gravity: float = -1.0) -> Vector3:
	var g: float = gravity if gravity > 0.0 else float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
	var goal: Vector3 = target_point()
	var apex: float = maxf(goal.y, from.y) + apex_height
	var vy: float = sqrt(2.0 * g * (apex - from.y))
	var t_total: float = vy / g + sqrt(2.0 * (apex - goal.y) / g)
	var flat := Vector3(goal.x - from.x, 0.0, goal.z - from.z)
	return flat / t_total + Vector3.UP * vy


func _on_body_entered(body: Node3D) -> void:
	var now: float = Time.get_ticks_msec() / 1000.0
	var id: int = body.get_instance_id()
	if now - float(_recent.get(id, -100.0)) < cooldown:
		return
	_recent[id] = now
	var own_gravity: Variant = body.get(&"gravity")
	var g: float = float(own_gravity) if own_gravity is float or own_gravity is int else -1.0
	var velocity: Vector3 = launch_velocity(body.global_position, g)
	if body.has_method(&"apply_launch"):
		body.call(&"apply_launch", velocity)
	elif body is CharacterBody3D:
		(body as CharacterBody3D).velocity = velocity
	elif body is RigidBody3D:
		(body as RigidBody3D).linear_velocity = velocity
