extends MeshInstance3D
## One pooled, instance-local receiver. It never edits a source material or
## takes an overlay owned by a finisher. No transform depends on the camera.

const JOINTS: Dictionary[StringName, StringName] = {
	&"arm_l": &"LeftArm",
	&"arm_r": &"RightArm",
	&"leg_l": &"LeftUpLeg",
	&"leg_r": &"RightUpLeg",
	&"head": &"Head",
	&"backpack": &"Spine",
}
const RIDGE: NodePath = ^"Model/MantleAnchor/Mantle"
const SHELL: NodePath = ^"Model/CoreBone/RibCage"

@export var temper: ShaderMaterial
var event: int = 0
var issued: int = -1
var actor_id: int = 0
var age: float
var span: float
var metal: bool
var stamp: Vector3
var _level: float
var _bone: int = -1
var _carriers: Array[MeshInstance3D] = []
var _actor: Node3D
var _rig: Skeleton3D
var _local: Transform3D
var _frame: Transform3D
var _released: bool
var _enamel: bool
@onready var chips: ShaderMaterial = material_override


func seat(
		info: HitInfo,
		hard: bool,
		flash: float,
		mask: bool,
		spin: float
) -> void:
	clear()
	_actor = info.target
	actor_id = _actor.get_instance_id()
	event = info.get_instance_id()
	issued = Engine.get_process_frames()
	_released = info.killed
	stamp = info.position
	metal = hard
	_level = flash
	age = 0.0
	span = 0.138 if hard else 0.098
	var face: Vector3 = info.normal.normalized()
	if face.is_zero_approx() and info.direction.is_finite():
		face = -info.direction.normalized()
	if face.is_zero_approx():
		face = Vector3.BACK
	var up := Vector3.UP if absf(face.y) < 0.98 else Vector3.RIGHT
	var surface: Basis = Basis.looking_at(-face, up)
	# Tangential travel carries a shallow hit along the plate. Preserve the
	# old deterministic variation for direct contacts and missing vectors.
	var slide: Vector3 = info.direction.slide(face)
	if slide.is_finite() and slide.length_squared() > 0.0025:
		var edge: Vector3 = slide.normalized()
		surface = Basis(edge, face.cross(edge), face)
		spin *= 0.34
	surface = surface.rotated(face, spin)
	_frame = Transform3D(surface, stamp)
	# Only the dent stays on the bone. The ejected metal keeps its contact
	# frame while the guard turns, falls or recoils.
	_enamel = info.is_weakpoint
	chips.set_shader_parameter(&"contact", stamp)
	chips.set_shader_parameter(&"ejection", surface)
	chips.set_shader_parameter(&"enamel", _enamel)
	chips.set_shader_parameter(&"breakaway", _released)
	temper.set_shader_parameter(&"mask_only", mask)
	if not _released:
		_rig = _actor.get_node_or_null(^"Model/Model/Armature/Skeleton3D")
		if _rig != null:
			var joint: StringName = JOINTS.get(info.region, &"Spine01")
			_bone = _rig.find_bone(joint)
			_bind_skin(info.region)
			if _bone >= 0:
				_rig.skeleton_updated.connect(_pose)
		_local = _pose_frame().affine_inverse() * _frame
		_actor.visibility_changed.connect(_visibility)
	_actor.tree_exiting.connect(clear)
	_place()
	_draw_age()


func _bind_skin(region: StringName) -> void:
	_receive(_rig.get_node_or_null(^"char1"))
	if region == &"head":
		_receive(_actor.get_node_or_null(^"Model/PressureMask/Valve"))
	elif region in [&"torso", &"backpack"]:
		if _actor.has_node(RIDGE):
			_receive(_actor.get_node(RIDGE))
			_receive(_actor.get_node(^"Model/MantleAnchor/Mantle/Breakwater"))
		elif _actor.has_node(SHELL):
			_receive(_actor.get_node(SHELL))
			_receive(_actor.get_node(^"Model/CoreBone/RibCage/Operculum"))


func _receive(body: MeshInstance3D) -> void:
	if body != null and body.mesh != null and body.material_overlay == null:
		body.material_overlay = temper
		_carriers.append(body)


func advance(dt: float, limit: float = 1.0) -> void:
	if event == 0:
		return
	_level = minf(_level, limit)
	age += dt
	if age >= span or not is_instance_valid(_actor) or not _actor.is_inside_tree():
		clear()
		return
	if not _released:
		if not _actor.is_visible_in_tree():
			clear()
			return
		_pose()
	else:
		_place()
	_draw_age()


func _visibility() -> void:
	if not _actor.is_visible_in_tree():
		clear()


func _pose_frame() -> Transform3D:
	if _bone < 0 or not is_instance_valid(_rig):
		return _actor.global_transform
	return _rig.global_transform * _rig.get_bone_global_pose(_bone)


func _pose() -> void:
	if event == 0 or _released:
		return
	_frame = _pose_frame() * _local
	_frame.basis = _frame.basis.orthonormalized()
	_place()


func _place() -> void:
	temper.set_shader_parameter(&"anchor", _frame.origin)
	temper.set_shader_parameter(&"face", _frame.basis.z)
	temper.set_shader_parameter(&"tangent", _frame.basis.x)
	var size_gain: float = lerpf(0.54, 1.0, _level) * (1.0 if metal else 0.58)
	global_transform = Transform3D(
			_frame.basis.scaled(Vector3.ONE * size_gain),
			_frame.origin + _frame.basis.z * (0.036 + 0.15 * age)
	)


func _draw_age() -> void:
	var t: float = clampf(age / span, 0.0, 1.0)
	var tail: float = 1.0 - smoothstep(0.06, 1.0, t)
	var radius: float = (0.278 if metal else 0.214) * lerpf(0.60, 1.0, _level)
	var weight: float = tail * lerpf(0.17, 0.85, _level)
	var hard: float = 1.0 if metal else 0.0
	temper.set_shader_parameter(&"pulse", Vector4(t, radius, weight, hard))
	chips.set_shader_parameter(&"timing", Vector3(t, weight * 1.28, hard))
	# At zero retain the subtle surface response on surviving armour,
	# without a luminous pin on detached fragments or airborne filings.
	visible = _level > 0.0 and (metal or _enamel or t < 0.50)


func clear() -> void:
	if is_instance_valid(_actor):
		if _actor.tree_exiting.is_connected(clear):
			_actor.tree_exiting.disconnect(clear)
		if _actor.visibility_changed.is_connected(_visibility):
			_actor.visibility_changed.disconnect(_visibility)
	if is_instance_valid(_rig) and _rig.skeleton_updated.is_connected(_pose):
		_rig.skeleton_updated.disconnect(_pose)
	for body: MeshInstance3D in _carriers:
		if is_instance_valid(body) and body.material_overlay == temper:
			body.material_overlay = null
	_carriers.clear()
	_rig = null
	_actor = null
	_bone = -1
	actor_id = 0
	event = 0
	hide()
	temper.set_shader_parameter(&"pulse", Vector4.ZERO)
	chips.set_shader_parameter(&"timing", Vector3.ZERO)
