extends Node3D
## Reuse Seven's keyed finger rig, the original field sleeve and their suit paint.
## The wrist socket, including its current motion, is the launch transform.

const Pose = preload("res://game/seven/harness/hand_act.gd")
@export_range(0.06, 0.2, 0.01) var lift_time: float = 0.12
@export_range(0.1, 0.3, 0.01) var return_time: float = 0.18
## Initial fraction of the rise. The wrist rejoins its original path before release.
@export_range(0.0, 0.38, 0.01) var preview_lift: float = 0.38
## Move the palm out of the lamp's path in camera space.
@export var palm_clearance: Vector2 = Vector2(0.047, 0.063)

var user: Node
var holding: bool = false
var lifted: float = 0.0
var signal_strength: float = 1.0
var _follow: float = 1.0
var _elapsed: float = 0.0
var _cancelled: bool = false
var _motion: Node

@onready var palm: Skeleton3D = $Wrist/Palm
@onready var lamp: MeshInstance3D = $Wrist/Lamp
@onready var wrist: Node3D = $Wrist


func _ready() -> void:
	$Wrist/Palm/Glove.layers = 2
	process_priority = 50


func _process(delta: float) -> void:
	if not visible:
		return
	var dt: float = delta / maxf(Engine.time_scale, 0.001)
	if holding:
		_elapsed += dt
	else:
		_follow = minf(1.0, _follow + dt / return_time)
		if _follow >= 1.0:
			clear()
			return
	_pose()


func grip(actor: Node, abort: bool, strength: float = 1.0) -> void:
	if not holding:
		signal_strength = strength
		user = actor
		_elapsed = 0.0
		_follow = 0.0
		holding = true
		_motion = actor.view_model.hands.get_node_or_null("Model/Skeleton3D/Performance")
		lamp.show()
		show()
	_cancelled = abort
	_pose()


func reduce_signal(strength: float) -> void:
	if holding and strength < signal_strength:
		signal_strength = strength
		_update_glass(smoothstep(0.0, lift_time, _elapsed))


func _update_glass(up: float) -> void:
	var mat: ShaderMaterial = lamp.material_override
	var glow: float = up * signal_strength * (1.0 + 0.09 * sin(_elapsed * 8.5))
	mat.set_shader_parameter(&"signal_energy", 0.16 if _cancelled else 0.48 + 0.69 * glow)


func let_go() -> Transform3D:
	# A press and release can share one physics tick. Start the throw at
	# the lower edge of the screen even if the raise had no visible frame.
	_elapsed = maxf(_elapsed, lift_time * 0.59)
	holding = false
	_follow = 0.0
	_pose()
	lamp.hide()
	return lamp.global_transform


func clear() -> void:
	holding = false
	_follow = 1.0
	_adjust_support(0.0)
	hide()


func _adjust_support(amount: float) -> void:
	lifted = amount
	if is_instance_valid(_motion) and _motion.has_method(&"set_relay_lift"):
		_motion.set_relay_lift(lifted)


func _pose() -> void:
	var up: float = smoothstep(0.0, lift_time, _elapsed)
	# The first visible rim clears the bottom edge, even on a fast display.
	# Only the preview gets this offset. Keep the launch socket unchanged.
	var reach: float = up
	if holding:
		reach += preview_lift * (1.0 - smoothstep(0.0, 0.63, up))
	var follow: float = smoothstep(0.0, 0.61, _follow)
	var sink: float = smoothstep(0.27, 1.0, _follow)
	var separate: float = smoothstep(0.0, 0.18, _follow)
	_adjust_support(minf(1.0, reach * 1.75) * (1.0 - sink))
	var camera: Camera3D = user.camera
	var lens: float = clampf(tan(deg_to_rad(camera.fov * 0.5)) / 0.6128, 0.28, 1.45)
	var pose := Vector3(-0.294, -0.156, -0.494)
	pose += Vector3(-0.085, -0.33, 0.06) * (1.0 - reach)
	pose += Vector3(0.085, 0.019, -0.163) * follow
	pose -= Vector3(palm_clearance.x, palm_clearance.y, 0.0) * separate
	pose += Vector3(-0.12, -0.54, 0.04) * sink
	pose.y += 0.0045 * sin(_elapsed * 4.2)
	pose.x *= lens
	pose.y *= lens
	(
			global_transform
	) = camera.global_transform * Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * lens), pose)
	var x_axis := Vector3(0.68, 0.36, -0.64)
	var y_axis := Vector3(-0.72, 0.14, -0.66)
	var rest := Basis(x_axis, y_axis, x_axis.cross(y_axis)).orthonormalized()
	var twist: float = -0.38 * (1.0 - reach) - 0.17 * follow
	wrist.basis = rest.rotated(Vector3.UP, twist).rotated(Vector3.RIGHT, 0.22 * follow)
	_update_glass(up)
	# Release tension on the transfer tick, then fan the fingers in sequence.
	var opening: float = 0.0 if holding else _follow + 0.125
	for digit: int in 4:
		var extended: float = smoothstep(0.026 * digit, 0.39 + 0.026 * digit, opening)
		var bend: Vector3 = Pose.CLOSED[digit].lerp(Pose.OPEN[digit], extended)
		var joint: int = 1 + digit * 3
		var spread := Quaternion(Vector3.UP, deg_to_rad(Pose.SPREAD[digit] * extended))
		palm.set_bone_pose_rotation(joint, spread * _curl(bend.x))
		palm.set_bone_pose_rotation(joint + 1, _curl(bend.y))
		palm.set_bone_pose_rotation(joint + 2, _curl(bend.z))
	var thumb: float = smoothstep(0.0, 0.28, opening)
	var turn := Quaternion(Vector3.UP, deg_to_rad(lerpf(-44.0, -59.0, thumb)))
	var roll := Quaternion(Vector3.RIGHT, deg_to_rad(lerpf(71.0, 43.0, thumb)))
	palm.set_bone_pose_rotation(13, turn * _curl(9.0) * roll)
	palm.set_bone_pose_rotation(14, _curl(lerpf(27.0, 9.0, thumb)))
	palm.set_bone_pose_rotation(15, _curl(lerpf(22.0, 7.0, thumb)))


func _curl(degrees: float) -> Quaternion:
	return Quaternion(Vector3.BACK, deg_to_rad(-degrees))
