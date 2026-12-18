extends MeshInstance3D
## Project the live feet onto the lesson's flat stage. A moving sole gets a
## diffuse shadow. Landing after a lifted pose is the only source of step Foley.

@onready var _rig: Skeleton3D = $"../Marine/Model/Armature/Skeleton3D"
@onready var _surface: ShaderMaterial = material_override as ShaderMaterial
@onready var _sound: Array[AudioStreamPlayer] = [$Left, $Right]
var _toe: Array[int] = []
var _heel: Array[int] = []
var _raised: Array[bool] = [false, false]
var _active: bool
var _last_step: float
var _take: int
var _clock: float
var _last_time: float
var steps: int
var updates: int


func _ready() -> void:
	for side: String in ["Left", "Right"]:
		_toe.append(_rig.find_bone(side + "ToeBase"))
		_heel.append(_rig.find_bone(side + "Foot"))
	_rig.skeleton_updated.connect(_after_pose)
	visibility_changed.connect(_visibility)


func _exit_tree() -> void:
	if is_instance_valid(_rig) and _rig.skeleton_updated.is_connected(_after_pose):
		_rig.skeleton_updated.disconnect(_after_pose)


func _visibility() -> void:
	if not is_visible_in_tree():
		_silence()


func _silence() -> void:
	for stream: AudioStreamPlayer in _sound:
		stream.stop()


func cue(index: int, walking: bool, seconds: float) -> void:
	# Foundry cuts from a static insert to a walk within the same order.
	# Both continuous playback and a manual advance can miss local time zero.
	var seek: bool = seconds < _clock or seconds - _clock > 0.20
	if seconds == 0.0 or index != _take or walking != _active or seek:
		_silence()
		_active = walking
		_raised.fill(false)
		_last_step = -1.0
		_last_time = -1.0
		_take = index
		steps = 0
	_clock = seconds


func _after_pose() -> void:
	# The last animation callback can arrive between removal and queue_free
	# when the lesson returns to the original campaign in the same frame.
	if not is_inside_tree() or not _rig.is_inside_tree() or not is_visible_in_tree() or _clock == _last_time:
		return
	_last_time = _clock
	updates += 1
	var stage: Transform3D = get_parent_node_3d().global_transform.affine_inverse() * _rig.global_transform
	var center := Vector2.ZERO
	for i in 2:
		var toe: Vector3 = stage * _rig.get_bone_global_pose(_toe[i]).origin
		var heel: Vector3 = stage * _rig.get_bone_global_pose(_heel[i]).origin
		var sole: Vector3 = heel.lerp(toe, 0.38)
		sole.y = maxf(0.0, minf(toe.y - 0.014, heel.y - 0.224))
		center += Vector2(sole.x, sole.z) * 0.5
		_surface.set_shader_parameter(&"left_sole" if i == 0 else &"right_sole", sole)
		if _active:
			_contact(i, sole.y)
	_surface.set_shader_parameter(&"center", center)


func _contact(side: int, height: float) -> void:
	if height > 0.073:
		_raised[side] = true
	elif _raised[side] and height < 0.041:
		_raised[side] = false
		if _clock - _last_step > 0.20:
			_sound[side].pitch_scale = 0.81 + 0.025 * ((_take + side + steps) % 5)
			_sound[side].play()
			_last_step = _clock
			steps += 1
