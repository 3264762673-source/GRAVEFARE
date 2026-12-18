extends RigidBody3D
## Dead Scroller: a physics body carrying the model in a fallen pose, launched by the killing hit.
## Collides with the world only (layer 6 debris), never blocks the player. Freezes once at rest
## and is removed after `lifetime`; at most `max_alive` corpses stay simulated.

@export var lifetime: float = 30.0
@export var max_alive: int = 10
@export var launch_impulse: float = 4.0
@export var overkill_impulse: float = 9.0

static var _alive: Array[RigidBody3D] = []
var _age: float = 0.0
var _rest: float = 0.0


func _ready() -> void:
	_alive.append(self)
	while _alive.size() > max_alive:
		var oldest: RigidBody3D = _alive.pop_front()
		if is_instance_valid(oldest):
			oldest.freeze = true
	var anim := find_child("AnimationPlayer", true, false) as AnimationPlayer
	if anim != null and anim.has_animation(&"hit_front"):
		anim.play(&"hit_front", 0.0, 1.2)


func _exit_tree() -> void:
	_alive.erase(self)


func launch(direction: Vector3, overkill: bool, at: Vector3) -> void:
	var push := Vector3(direction.x, 0.25, direction.z).normalized() * (overkill_impulse if overkill else launch_impulse)
	apply_impulse(push * mass, at - global_position)
	# Topple backwards around the hit direction.
	apply_torque_impulse(Vector3(direction.z, 0, -direction.x).normalized() * -mass * 1.6)


func _physics_process(delta: float) -> void:
	_age += delta
	if not freeze:
		_rest = _rest + delta if linear_velocity.length() < 0.05 and angular_velocity.length() < 0.05 else 0.0
		if _rest > 4.0:
			freeze = true
	if _age >= lifetime:
		queue_free()
