extends Node
## Draw only the lesson's immutable masonry in small cells. The original
## MeshInstance3Ds keep their groups and siblings (colliders, navigation).
## Neither the authored modules nor their shared mesh resources are modified.

const BATCH: PackedScene = preload("res://game/induction/quality/StoneBatch.tscn")
const MODULES: String = "res://game/v2/level/modules/"
const STATIC_SETS: Dictionary = {
	"Ceilings": ["V2Vault.tscn"],
	"Navigation/Floors": ["V2Floor.tscn"],
	"Navigation/Walls": ["V2WallBlind.tscn", "V2WallBlindTall.tscn"],
}

@export var architecture_root: NodePath
@export var pickup_roots: Array[NodePath] = []
@export var enabled: bool = true
## Keep culling bounds small. Each original square is three metres across.
@export_range(2, 3) var tiles_per_side: int = 2

var sources: Array[MeshInstance3D] = []
var batches: Array[MultiMeshInstance3D] = []


func _ready() -> void:
	var architecture: Node = get_node_or_null(architecture_root)
	if not enabled or architecture == null or DisplayServer.get_name() == "headless":
		return
	# A large cell can exhaust the Compatibility per-object light budget.
	# Preserve individual surfaces touched by the blue and red pickup pools,
	# even when their parent is temporarily hidden by the load stager.
	var pools: Array[AABB] = []
	for path: NodePath in pickup_roots:
		var root: Node = get_node_or_null(path)
		if root == null:
			continue
		for light: OmniLight3D in root.find_children("*", "OmniLight3D", true, false):
			var radius: Vector3 = light.omni_range * Vector3.ONE
			pools.append(AABB(light.global_position - radius, radius * 2.0))
	for path: String in STATIC_SETS:
		var container: Node3D = architecture.get_node_or_null(path) as Node3D
		if container != null:
			_collect(container, STATIC_SETS[path], pools)


func _collect(container: Node3D, allowed: Array, pools: Array[AABB]) -> void:
	# The small Web renderer benefits from a 9 m cell. Keep pickup pools,
	# facing, materials and storeys as hard boundaries in either layout.
	var cell_size := 9.0 if OS.has_feature("web") else 3.0 * tiles_per_side
	var cells: Dictionary = {}
	for node: Node in container.get_children():
		var tile: Node3D = node as Node3D
		if tile == null or not tile.visible or tile.top_level or tile.get_script() != null:
			continue
		var path: String = tile.scene_file_path
		if path.get_base_dir() + "/" != MODULES or path.get_file() not in allowed:
			continue
		var source: MeshInstance3D = tile.get_node_or_null("Mesh") as MeshInstance3D
		if not _eligible(source, pools):
			continue
		var pose: Transform3D = tile.transform * source.transform
		# Centre cells on the local grid. A partial cell stays local
		# instead of crossing the aisle to seek another matching tile.
		var cell: Vector3i = Vector3i((pose.origin / cell_size).round())
		# Keep opposing walls and different storeys separate. Wet stone uses a
		# surface override on a one-surface plane, unlike the two-material vaults.
		var key: Array = [
			cell, pose.basis, pose.origin.y, source.mesh, _material(source), source.layers, source.cast_shadow,
		]
		if not cells.has(key):
			cells[key] = []
		cells[key].append(source)
	for group: Array in cells.values():
		if group.size() > 1:
			_emit_batch(container, group)


func _material(source: MeshInstance3D) -> Material:
	return source.get_active_material(0) if source.mesh.get_surface_count() == 1 else source.material_override


func _eligible(source: MeshInstance3D, pools: Array[AABB]) -> bool:
	if source == null or source.mesh == null or not source.visible or source.top_level:
		return false
	if source.get_script() != null or source.material_overlay != null or source.skin != null:
		return false
	if source.visibility_range_begin > 0.0 or source.visibility_range_end > 0.0:
		return false
	var bounds: AABB = source.global_transform * source.get_aabb()
	for pool: AABB in pools:
		if pool.intersects(bounds):
			return false
	if source.mesh.get_surface_count() > 1:
		for index: int in source.get_surface_override_material_count():
			if source.get_surface_override_material(index) != null:
				return false
	return true


func _emit_batch(container: Node3D, group: Array) -> void:
	var first: MeshInstance3D = group.front()
	var mesh: MultiMesh = MultiMesh.new()
	mesh.transform_format = MultiMesh.TRANSFORM_3D
	mesh.mesh = first.mesh
	mesh.instance_count = group.size()
	for i: int in group.size():
		var source: MeshInstance3D = group[i]
		mesh.set_instance_transform(i, source.get_parent_node_3d().transform * source.transform)
		sources.append(source)
		source.hide()
	var batch: MultiMeshInstance3D = BATCH.instantiate() as MultiMeshInstance3D
	batch.layers = first.layers
	batch.cast_shadow = first.cast_shadow
	batch.material_override = _material(first)
	batch.multimesh = mesh
	# Parent alongside the originals so a hidden floor/ceiling stays hidden.
	container.add_child(batch)
	batches.append(batch)
