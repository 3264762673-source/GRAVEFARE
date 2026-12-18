extends Node3D
## D-41 protagonist armour rig. D-45-MARINE retired it from V2-MARINE.tscn when the
## creator replaced the authored shell with the original Meshy GLB; kept for history, not instantiated. The V2-MARINE GLB keeps its 24-bone Meshy skeleton and its
## animation library; this node replaces the visible low-detail skin with the authored
## armour shell (`V2-MARINE-armor.tscn`) and hides the GLB mesh. Every armour piece carries
## `bone` metadata and a transform authored in the skeleton's rest space (centimetres, +Z
## forward). At runtime the pieces are reparented under BoneAttachment3D nodes so they follow
## the idle / walk / stance / finisher clips. Presentation only; no gameplay state.
##
## The GLB skeleton is scaled 0.01 (centimetres on import), so authored centimetre transforms
## need no extra conversion: BoneAttachment3D inherits the skeleton transform.

@export var armor_scene: PackedScene
## Hide the original GLB skin (the armour shell covers the body).
@export var hide_original_skin: bool = true

var _bound: bool = false


func _ready() -> void:
	bind_armor.call_deferred()


## Find the skeleton, attach every armour piece to its bone, hide the original skin.
func bind_armor() -> void:
	if _bound or armor_scene == null:
		return
	var skeleton := find_child("Skeleton3D", true, false) as Skeleton3D
	if skeleton == null:
		return
	var armor := armor_scene.instantiate() as Node3D
	if armor == null:
		return
	if hide_original_skin:
		var model := get_node_or_null(^"Model")
		if model != null:
			for mesh in model.find_children("*", "MeshInstance3D", true, false):
				(mesh as MeshInstance3D).visible = false
	add_child(armor)
	var pieces: Array[Node] = armor.get_children()
	var rest: Dictionary = {}
	for piece in pieces:
		if not piece is Node3D:
			continue
		var bone_name: StringName = piece.get_meta(&"bone", &"")
		if bone_name == &"":
			continue
		var bone_idx := skeleton.find_bone(bone_name)
		if bone_idx < 0:
			push_warning("MarineArmor: missing bone %s for %s" % [bone_name, piece.name])
			continue
		if not rest.has(bone_name):
			rest[bone_name] = skeleton.get_bone_global_rest(bone_idx)
			var attach := BoneAttachment3D.new()
			attach.name = "ArmorBone_" + String(bone_name)
			attach.bone_name = bone_name
			skeleton.add_child(attach)
		var attach := skeleton.get_node_or_null("ArmorBone_" + String(bone_name)) as BoneAttachment3D
		if attach == null:
			continue
		var authored: Transform3D = (piece as Node3D).transform
		armor.remove_child(piece)
		attach.add_child(piece)
		(piece as Node3D).transform = (rest[bone_name] as Transform3D).affine_inverse() * authored
	armor.queue_free()
	_bound = true
	print("D41_ARMOR_BOUND pieces=%d" % pieces.size())
