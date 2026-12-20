extends Node3D
## A drawing passes from the mail tray to Seven's glove. The recorder and
## the carriage pane share the two short taps and the longer final reply.
## Pose against the cut clock so a skip, replay or paused frame never drifts.

const RECORD_KNOCK := Vector3(2.66, 2.90, 3.20)
const REPLY_KNOCK := Vector3(2.62, 2.86, 3.16)

@export var reply_at := Vector3(-0.255, 1.879, -1.193)
@export var stamp_offset := Vector3(-0.116, 0.035, -0.219)

@onready var _letter: MeshInstance3D = $Palm/Letter
@onready var _ink: ShaderMaterial = _letter.material_override
@onready var _press: Node3D = $Recorder
@onready var _sleeve: Node3D = $Recorder/Sleeve
@onready var _window: Node3D = $Window
@onready var _glass: ShaderMaterial = $Window/Glass.material_override
@onready var _rig: Skeleton3D = $"../Marine/Model/Armature/Skeleton3D"
@onready var _palm: Node3D = _rig.get_node(^"HandAct")
@onready var _fingers: Skeleton3D = _rig.get_node(^"HandAct/Wrist/Fingers")
@onready var _badge: MeshInstance3D = _rig.get_node(^"Plate/Belltower")


func _ready() -> void:
	_rig.skeleton_updated.connect(_buckle)


func _buckle() -> void:
	if _press.visible:
		var brass: Vector3 = _badge.to_global(_badge.get_aabb().get_center())
		_press.position = to_local(brass) + stamp_offset


func sample(take: StringName, seconds: float, light: float) -> void:
	_letter.hide()
	if take in [&"points", &"below", &"spring"]:
		take = &""
	_press.visible = take in [&"code", &"latch", &"takeit"]
	_window.visible = take == &"answerme"
	var lift: float = -1.0
	var grip: float = 1.0
	match take:
		&"mail":
			grip = smoothstep(3.24, 3.60, seconds)
			lift = smoothstep(3.61, 4.33, seconds)
		&"crayon", &"promiseback":
			lift = 1.0
		&"points":
			grip = 1.0 - smoothstep(1.17, 1.56, seconds)
			lift = 1.0 - smoothstep(0.25, 1.15, seconds)
		&"address":
			grip = smoothstep(0.0, 0.20, seconds)
			lift = smoothstep(0.20, 1.27, seconds)
		&"below", &"boarding":
			grip = 1.0 - smoothstep(1.14, 1.63, seconds)
			lift = 1.0 - smoothstep(0.15, 1.14, seconds)
		&"paint":
			grip = smoothstep(0.0, 0.192, seconds)
			lift = smoothstep(0.19, 1.21, seconds)
		&"spring":
			grip = smoothstep(0.04, 0.44, seconds)
			lift = smoothstep(0.44, 1.49, seconds)
	if lift >= 0.0 and grip > 0.0:
		_palm.hold_drawing(grip)
	if lift > 0.001 and _palm.visible:
		_drawing(take, seconds, lift)
	if _press.visible:
		_buckle()
		var elapsed: Vector3 = Vector3.ONE * seconds - RECORD_KNOCK
		var knock: float = 0.0
		if take == &"code":
			knock = _ring(elapsed.x, 0.17) + _ring(elapsed.y, 0.17) + _ring(elapsed.z, 0.32)
		var turn: float = 0.0
		if take == &"code":
			turn = 0.38 * smoothstep(2.48, 3.69, seconds)
		elif take == &"latch":
			turn = 0.38 + 0.22 * smoothstep(0.0, 4.5, seconds)
		else:
			turn = 0.6
		_sleeve.rotation.y = turn + 0.065 * knock
		_sleeve.position.z = -0.009 * knock
	if _window.visible:
		var time: Vector3 = Vector3.ONE * seconds - REPLY_KNOCK
		var front: Vector3 = _window.transform.affine_inverse() * reply_at
		_glass.set_shader_parameter(&"timecode", Vector4(time.x, time.y, time.z, light))
		_glass.set_shader_parameter(&"point", Vector3(front.x, front.y, seconds))


func _ring(age: float, span: float) -> float:
	if age < 0.0 or age >= span:
		return 0.0
	var t: float = age / span
	return cos(8.8 * t) * (1.0 - t) * (1.0 - t)


func _drawing(take: StringName, seconds: float, lift: float) -> void:
	var thumb: Vector3 = _fingers.get_bone_global_pose(15) * Vector3(1.95, 0.0, 0.0)
	var index: Vector3 = _fingers.get_bone_global_pose(3) * Vector3(1.78, 0.0, 0.0)
	var up := Vector3(0.71, 0.69, 0.12).normalized()
	var outward := Vector3(-0.280769, 0.437476, -0.854274).normalized()
	var across: Vector3 = up.cross(outward).normalized()
	var frame := Basis(across, up, across.cross(up))
	# Fold in the wrist plane, keeping the corner in the pinch. There is
	# no change in paper size and the camera never drives the card.
	var flutter: float = sin(seconds * 4.10) * 0.26 + sin(seconds * 7.16) * 0.10
	var corner: Vector3 = thumb.lerp(index, 0.568)
	var offset: Vector3 = corner + frame * Vector3(-9.779, 4.704, 0.0)
	_letter.transform = _fingers.transform * Transform3D(frame, offset)
	var warmth: float = smoothstep(0.25, 3.4, seconds) if take == &"spring" else 0.22
	_ink.set_shader_parameter(&"page", Vector3(1.0 - lift, flutter, warmth))
	_letter.show()
