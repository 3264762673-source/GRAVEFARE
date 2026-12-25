extends Node
## One local draw per opaque material on small static displays. Keep the
## animated holder, trigger, light pool and level's load stages independent.
## Build once on low or the medium Web seating layout. No work on subsequent frames.

const DISPLAY: PackedScene = preload("res://game/greyline/quality/DisplayBatch.tscn")
const PEW := "res://game/v2/level/modules/V2Pew.tscn"
const CASE := "res://assets/models/PICK-AMMO-9/PICK-AMMO-9.glb"
const VALVE := "res://game/v2/foundry/FoundryValve.tscn"

@export var enabled: bool = true
@export var racks: NodePath
@export var fittings: NodePath
@export var seats: NodePath
@export var supplies: NodePath
@export var cabinet: NodePath
@export var valves: Array[NodePath] = []

var sources: Array[MeshInstance3D] = []
var batches: Array[MeshInstance3D] = []
## Single draws already welded in the asset. They stay visible on every
## tier and must never participate in the source/batch visibility swap.
var baked_displays: int = 0
var _built: bool = false


func _ready() -> void:
	if enabled and DisplayServer.get_name() != "headless":
		# FieldRelics is a later sibling. Read its final projection material.
		_bind.call_deferred()


func _bind() -> void:
	var director: EffectsDirector = EffectsDirector.find(self)
	if director != null:
		director.quality_changed.connect(_apply_tier)
		_apply_tier(director.quality_level, director.budget_scale)


func _apply_tier(tier: StringName, _budget: float) -> void:
	var web_seats := OS.has_feature("web") and tier == &"medium" and not seats.is_empty()
	var active: bool = enabled and (tier == &"low" or web_seats)
	if active and not _built:
		_build()
		_built = true
	# A pickup frees both meshes on collection, including during a tier change.
	for source: MeshInstance3D in sources:
		if is_instance_valid(source):
			source.visible = not active
	for batch: MeshInstance3D in batches:
		if is_instance_valid(batch):
			batch.visible = active


func _build() -> void:
	var aisle: Node = get_node_or_null(seats)
	if aisle != null:
		for seat: Node in aisle.get_children():
			if seat.scene_file_path == PEW:
				_merge(seat as Node3D)
	var props: Node = get_node_or_null(supplies)
	if props != null:
		var fittings_node: Node = get_node_or_null(cabinet)
		for prop: Node in props.get_children():
			var case_root: Node3D = prop.get_node_or_null("Model/SignalCase") as Node3D
			if case_root != null:
				var casting: MeshInstance3D = case_root.get_node("Casting") as MeshInstance3D
				_merge(case_root, casting.material_override)
				continue
			var anchor: Node3D = prop.get_node_or_null("Pad/WeaponAnchor") as Node3D
			if anchor != null and anchor.get_child_count() == 1 and fittings_node != null:
				_merge(anchor.get_child(0) as Node3D, fittings_node.projection)
				continue
			var model: Node3D = prop.get_node_or_null("Model/Model") as Node3D
			if model != null and model.scene_file_path == CASE:
				_merge(model)
	for path: NodePath in valves:
		var valve: Node3D = get_node_or_null(path) as Node3D
		if valve == null or valve.scene_file_path != VALVE:
			continue
		# The wheel and its fixed support have separate pivots. The gauge,
		# steam, collision and valve script stay on the original assembly.
		_merge(valve.get_node_or_null("Wheel") as Node3D)
	var stands: Node = get_node_or_null(racks)
	var dress: Node = get_node_or_null(fittings)
	if stands != null and dress != null and dress.projection != null:
		for item: Node in stands.get_children():
			var holder: Node3D = item.get_node_or_null("Pad/WeaponAnchor") as Node3D
			if holder != null and holder.get_child_count() == 1:
				_merge(holder.get_child(0) as Node3D, dress.projection)


func _merge(holder: Node3D, projection: Material = null) -> void:
	# The load stager can hide the holder itself. A batch placed underneath
	# inherits that visibility and comes back in the same reveal frame.
	if holder == null:
		return
	var parts: Array[Node] = holder.find_children("*", "MeshInstance3D", true, false)
	if parts.size() == 1:
		var display := parts.front() as MeshInstance3D
		if display.has_meta(&"railway_exhibit") and display.mesh != null and display.mesh.get_surface_count() == 1:
			baked_displays += 1
		return
	if parts.size() < 2 or not holder.find_children("*", "AnimationPlayer", true, false).is_empty():
		return
	var first: MeshInstance3D = parts.front()
	var materials: Dictionary[Material, SurfaceTool] = {}
	var surfaces: int = 0
	for part: MeshInstance3D in parts:
		if not _eligible(part, first, holder):
			return
		# Use authored local transforms. A world round trip loses precision
		# on small trims that sit flush with the surrounding machine.
		var pose: Transform3D = part.transform
		var pivot: Node3D = part.get_parent_node_3d()
		while pivot != holder:
			pose = pivot.transform * pose
			pivot = pivot.get_parent_node_3d()
		for index: int in part.mesh.get_surface_count():
			var mat: Material = part.get_active_material(index)
			if not _supported(mat, projection):
				return
			if not materials.has(mat):
				var surface := SurfaceTool.new()
				surface.begin(Mesh.PRIMITIVE_TRIANGLES)
				materials[mat] = surface
			materials[mat].append_from(part.mesh, index, pose)
			surfaces += 1
	if materials.size() >= surfaces:
		return
	var mesh := ArrayMesh.new()
	for mat: Material in materials:
		materials[mat].set_material(mat)
		materials[mat].commit(mesh)
	if mesh.get_surface_count() != materials.size():
		return
	var batch: MeshInstance3D = DISPLAY.instantiate() as MeshInstance3D
	batch.mesh = mesh
	batch.cast_shadow = first.cast_shadow
	batch.layers = first.layers
	holder.add_child(batch)
	batches.append(batch)
	sources.append_array(parts)


func _eligible(part: MeshInstance3D, first: MeshInstance3D, holder: Node3D) -> bool:
	var pivot: Node3D = part
	while pivot != holder:
		if pivot == null or pivot.top_level or not pivot.visible or pivot.get_script() != null:
			return false
		pivot = pivot.get_parent_node_3d()
	return (
			part.mesh != null
			and part.skin == null
			and part.material_overlay == null
			and part.get_blend_shape_count() == 0
			and part.layers == first.layers
			and part.cast_shadow == first.cast_shadow
			and part.visibility_range_begin == 0.0
			and part.visibility_range_end == 0.0
	)


func _supported(mat: Material, projection: Material) -> bool:
	if projection != null:
		return mat == projection
	return mat is StandardMaterial3D and mat.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED
