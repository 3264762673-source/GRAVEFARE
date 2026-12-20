extends Node3D
## One seated performance. The camera approaches with the moving carriage.
## A shift in the cabin light carries the final glance through the window.

@onready var _pose: AnimationPlayer = $Marine/AnimationPlayer
@onready var _acting: SkeletonModifier3D = $Marine/Model/Armature/Skeleton3D/Acting
@onready var _ride: SkeletonModifier3D = $Marine/Model/Armature/Skeleton3D/Ride
@onready var _pennant: Node3D = $Marine/Model/Armature/Skeleton3D/Plate/Pennant
@onready var _signal: Node3D = $Marine/Model/Armature/Skeleton3D/Answer
@onready var _fingers: Node3D = $Marine/Model/Armature/Skeleton3D/HandAct
@onready var _key: OmniLight3D = $Key
@onready var _rim: OmniLight3D = $Rim


func _ready() -> void:
	_pose.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL


func begin() -> void:
	reset()
	_pose.play(&"idle_look")
	_pose.advance(0.0)
	show()


func reset() -> void:
	hide()
	_pose.stop()
	_ride.pose(false, 0.0)
	_fingers.reset()
	_signal.reset()


func sample(camera: Camera3D, coach: Node3D, seconds: float, progress: float) -> void:
	var sit := clampf(seconds / 6.0, 0.0, 1.0)
	_pose.seek(lerpf(3.5, 3.97, sit), true)
	_acting.sample_passenger(seconds, progress)
	_pennant.seek(seconds)
	_ride.pose(true, sit)
	_fingers.frame(&"home", sit)
	_signal.frame(&"home", sit)
	coach.pass_fare(_fingers, &"home", sit)
	var narrow := 1.0 - smoothstep(1.20, 1.88, camera.get_viewport().get_visible_rect().size.aspect())
	camera.rotate_object_local(Vector3.UP, -0.124 * narrow)
	camera.fov += 4.0 * narrow
	global_position = coach.to_global(Vector3(0.33, 0.0, 0.35))
	scale = Vector3.ONE * 0.83
	rotation.y = deg_to_rad(168.0)
	var lean := smoothstep(0.0, 0.32, sit)
	var light := smoothstep(0.615, 0.909, progress)
	_key.light_color = Color("d8e6eb").lerp(Color("ffdab0"), light)
	_key.light_energy = (1.36 + 0.7 * lean) * lerpf(0.72, 1.09, light)
	_rim.light_color = Color("adbfd6").lerp(Color("ffc377"), light)
	_rim.light_energy = (3.7 + 2.6 * lean) * lerpf(0.62, 1.16, light)
