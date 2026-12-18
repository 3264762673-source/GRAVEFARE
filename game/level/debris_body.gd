extends RigidBody3D
## Short-lived physical debris: freeze in place after it has come to rest. The owner caps the
## total count (design.md 同屏预算: 60 physics debris bodies, layer 6, world collision only).

@export var rest_linear: float = 0.35
@export var rest_angular: float = 0.8
@export var rest_hold_s: float = 1.2

var _resting: float = 0.0


func _physics_process(delta: float) -> void:
	if freeze:
		return
	if linear_velocity.length() <= rest_linear and angular_velocity.length() <= rest_angular:
		_resting += delta
		if _resting >= rest_hold_s:
			freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
			freeze = true
	else:
		_resting = 0.0
