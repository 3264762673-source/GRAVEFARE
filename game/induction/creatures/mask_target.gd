extends Area3D
## The visor is the weak point. Keep the damage area owned by the fighter,
## on its original collision layer. Its centre follows the
## stamped insert after the animation and the final head modifier have run.

## Only a swelling creature also changes its model scale on physics ticks.
@export var pulsing: bool = false

@onready var _actor: CharacterBody3D = get_parent() as CharacterBody3D
@onready var _torso: Area3D = $"../TorsoHitbox"
@onready var _rest: Vector3 = _torso.position
@onready var _half_height: float = ($"../TorsoHitbox/Shape".shape as BoxShape3D).size.y * 0.5
@onready var _rig: Skeleton3D = $"../Model/Model/Armature/Skeleton3D"
@onready var _visor: MeshInstance3D = $"../Model/PressureMask/Valve"
@onready var _spine: int = _rig.find_bone(&"Spine")
@onready var _centre: Vector3 = _visor.get_aabb().get_center()


func _ready() -> void:
	set_physics_process(pulsing)
	_rig.skeleton_updated.connect(_align)
	_align()


func _physics_process(_delta: float) -> void:
	if _actor.swelling and collision_layer != 0:
		global_position = _visor.to_global(_centre)


func _align() -> void:
	if collision_layer == 0 or not is_inside_tree():
		return
	global_position = _visor.to_global(_centre)
	if _spine < 0:
		return
	# The ribcage tucks under the neck during a windup. Follow its lean
	# partway so that the lower body still covers the planted stance.
	var joint: Vector3 = _rig.get_bone_global_pose(_spine).origin
	var chest: Vector3 = _actor.to_local(_rig.to_global(joint))
	var centre: Vector3 = _rest.lerp(chest, 0.5)
	centre.z = lerpf(_rest.z, chest.z, 0.25)
	centre.y = clampf(chest.y + 0.05 - _half_height, _half_height, _rest.y)
	_torso.position = centre
