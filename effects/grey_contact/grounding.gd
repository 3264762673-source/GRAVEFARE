extends MeshInstance3D
## The sole's front and rear contact patches straddle the ankle joint.
## Store the pads in each rig's bind coordinates so both follow the final
## animated pose, including toe roll. The deck comes from the depth buffer.

@export_range(0.6, 1.8, 0.05) var breadth: float = 1.0
@export var toe_pad: Vector3 = Vector3(0.0, 13.35, -5.02)
@export var heel_pad: Vector3 = Vector3(-3.9, 19.57, 3.09)
@export_range(1.0, 18.0) var detailed_distance: float = 13.0

@onready var _bones: Skeleton3D = $"../Model/Model/Armature/Skeleton3D"
@onready var _mat: ShaderMaterial = material_override as ShaderMaterial
var _left: int
var _right: int
var _left_ankle: int
var _right_ankle: int
var _spine: int
var _last: Vector4
var _last_torso: Vector3
var _last_lift: Vector2
var _last_heels: Vector4
var _last_roll: Vector2
var _reach_sq: float


func _ready() -> void:
	_left = _bones.find_bone(&"LeftToeBase")
	_right = _bones.find_bone(&"RightToeBase")
	_left_ankle = _bones.find_bone(&"LeftFoot")
	_right_ankle = _bones.find_bone(&"RightFoot")
	_spine = _bones.find_bone(&"Spine01")
	_reach_sq = detailed_distance * detailed_distance
	_mat.set_shader_parameter(&"width", breadth)
	_mat.set_shader_parameter(&"contact_range", detailed_distance)
	_bones.skeleton_updated.connect(_pose)


func _exit_tree() -> void:
	if is_instance_valid(_bones) and _bones.skeleton_updated.is_connected(_pose):
		_bones.skeleton_updated.disconnect(_pose)


func _pose() -> void:
	if not is_inside_tree() or not _bones.is_inside_tree() or not is_visible_in_tree():
		return
	var camera: Camera3D = get_viewport().get_camera_3d()
	if not camera or global_position.distance_squared_to(camera.global_position) > _reach_sq:
		return
	var rig: Transform3D = _bones.global_transform
	rig.origin -= global_position
	var mirror := Vector3(-1.0, 1.0, 1.0)
	var l: Vector3 = rig * (_bones.get_bone_global_pose(_left) * toe_pad)
	var r: Vector3 = rig * (_bones.get_bone_global_pose(_right) * (toe_pad * mirror))
	var a: Vector3 = rig * (_bones.get_bone_global_pose(_left_ankle) * heel_pad)
	var b: Vector3 = rig * (_bones.get_bone_global_pose(_right_ankle) * (heel_pad * mirror))
	var torso: Vector3 = rig * _bones.get_bone_global_pose(_spine).origin
	var pair := Vector4(l.x, l.z, r.x, r.z)
	var lift := Vector2(l.y, r.y)
	var heels := Vector4(a.x, a.z, b.x, b.z)
	var roll := Vector2(a.y, b.y)
	if pair.distance_squared_to(_last) + lift.distance_squared_to(_last_lift) > 0.000012:
		_mat.set_shader_parameter(&"feet", pair)
		_mat.set_shader_parameter(&"height", lift)
		_last = pair
		_last_lift = lift
	if heels.distance_squared_to(_last_heels) + roll.distance_squared_to(_last_roll) > 0.000012:
		_mat.set_shader_parameter(&"heels", heels)
		_mat.set_shader_parameter(&"heel_height", roll)
		_last_heels = heels
		_last_roll = roll
	if torso.distance_squared_to(_last_torso) > 0.000025:
		_mat.set_shader_parameter(&"torso", torso)
		_last_torso = torso
