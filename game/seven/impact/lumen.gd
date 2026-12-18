extends CharacterBody3D
## The scene owns one pooled scanner. It only queries the existing world layer.
## This is independent of equipped items and never invokes combat damage.
signal bounced(
		location: Vector3,
		normal: Vector3,
		surface: StringName,
		weight: float,
		other: Object
)
signal lit(location: Vector3)

const Surface = preload("res://game/induction/impact_surface.gd")
@export_range(0.7, 2.0, 0.05) var cycle_time: float = 1.27
@export_range(1.0, 9.0, 0.25) var reveal_radius: float = 5.5
var airborne: bool = false
var landed: bool = false
var rebounds: int = 0
var _since_release: float
var _last_sound: float

@onready var shell: MeshInstance3D = $Body
@onready var _spill: MeshInstance3D = $Spill


func _ready() -> void:
	clear()


func _physics_process(delta: float) -> void:
	if not airborne:
		return
	_since_release += delta
	if not landed:
		_flight(delta)
	else:
		var target := Basis(Vector3.RIGHT, -PI * 0.5)
		shell.basis = shell.basis.slerp(target, 1.0 - exp(-delta * 12.0))
	_spill.advance(_since_release)
	if _since_release >= cycle_time:
		clear()
		lit.emit(global_position)


func clear() -> void:
	_spill.retire()
	airborne = false
	velocity = Vector3.ZERO
	hide()
	set_physics_process(false)


func release(pose: Transform3D, eye: Vector3, facing: Vector3, strength: float = 1.0) -> void:
	if airborne:
		return
	# Sweep the socket displacement as well so a nearby pillar cannot be skipped.
	global_position = eye
	move_and_collide(pose.origin - eye)
	shell.global_basis = pose.basis.orthonormalized()
	velocity = facing.normalized() * 7.8 + Vector3.UP * 1.45
	_since_release = 0.0
	_last_sound = -1.0
	rebounds = 0
	landed = false
	airborne = true
	_spill.begin(strength)
	set_physics_process(true)
	show()


func reduce_signal(strength: float) -> void:
	_spill.reduce(strength)


func _flight(delta: float) -> void:
	velocity.y -= 14.4 * delta
	shell.rotate_object_local(Vector3.RIGHT, delta * 8.4)
	shell.rotate_object_local(Vector3.UP, delta * 4.5)
	var hit: KinematicCollision3D = move_and_collide(velocity * delta)
	if hit == null:
		return
	var normal: Vector3 = hit.get_normal()
	var speed: float = absf(velocity.dot(normal))
	if speed > 0.75 and _since_release - _last_sound > 0.05:
		rebounds += 1
		var other: Object = hit.get_collider()
		var weight: float = clampf(speed / 6.0, 0.14, 1.0) * pow(0.65, rebounds - 1)
		bounced.emit(hit.get_position(), normal, Surface.read(other), weight, other)
		_last_sound = _since_release
	velocity = velocity.bounce(normal) * 0.43
	if normal.y > 0.54 and (velocity.y < 0.83 or rebounds >= 3):
		velocity = Vector3.ZERO
		landed = true
		_spill.settle(hit)
