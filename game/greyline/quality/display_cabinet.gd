extends Node
## Presentation inserts below the original moving pivots. FieldRelics still
## owns the opening hall's dials and glass. No frame loop or global cache.

const CASE := "res://assets/models/PICK-AMMO-9/PICK-AMMO-9.glb"
const VESSEL := "res://assets/models/PICK-HEALTH/PICK-HEALTH.glb"
const PLATES := "res://game/v2/reliquary/V2RArmorShard.tscn"

@export var enabled: bool = true
@export var stands: NodePath
@export var pickups: NodePath
@export var meridian: PackedScene
@export var votive: PackedScene
@export var case_scene: PackedScene
@export var ward: PackedScene
@export var die: ArrayMesh
@export var projection: ShaderMaterial

var _cuts: Dictionary[Vector4, ArrayMesh] = {}
var _template: Array = []


func _ready() -> void:
	if not enabled or DisplayServer.get_name() == "headless":
		return
	var hall: Node = get_node_or_null(stands)
	if hall != null:
		for item: Node in hall.get_children():
			_glass(item, false)
	var aisle: Node = get_node_or_null(pickups)
	if aisle != null:
		for item: Node in aisle.get_children():
			if item.has_node("Pad/WeaponAnchor"):
				_glass(item, true)
			else:
				_supply(item)
	_cuts.clear()
	_template.clear()


func _supply(item: Node) -> void:
	var holder: Node3D = item.get_node_or_null("Model") as Node3D
	if holder == null:
		return
	if item.scene_file_path == PLATES and ward != null:
		for part: NodePath in [^"PlateA", ^"PlateB", ^"PlateC"]:
			if not holder.has_node(part):
				return
		for part: NodePath in [^"PlateA", ^"PlateB", ^"PlateC"]:
			holder.get_node(part).hide()
		holder.add_child(ward.instantiate())
		return
	var model: Node3D = holder.get_node_or_null("Model") as Node3D
	if model == null or not model.visible:
		return
	var display: PackedScene
	match model.scene_file_path:
		CASE:
			display = case_scene
		VESSEL:
			display = votive
	if display != null:
		model.hide()
		holder.add_child(display.instantiate())


func _glass(item: Node, signal_base: bool) -> void:
	var anchor: Node3D = item.get_node_or_null("Pad/WeaponAnchor") as Node3D
	if anchor == null or anchor.get_child_count() == 0:
		return
	if signal_base and meridian != null:
		var old: Node3D = item.get_node_or_null("Pad/Model") as Node3D
		if old != null and old.visible:
			old.hide()
			old.get_parent().add_child(meridian.instantiate())
	for part: MeshInstance3D in anchor.find_children("*", "MeshInstance3D", true, false):
		# Already baked in the armory. Keep the enamel and the signalling
		# rim in all halls, including after the low quality pass.
		if part.has_meta(&"railway_exhibit"):
			continue
		var box: BoxMesh = part.mesh as BoxMesh
		if box != null and die != null:
			part.mesh = _casting(box.size, part.get_active_material(0) as StandardMaterial3D)
		if signal_base and projection != null:
			part.material_override = projection
			part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _casting(size: Vector3, paint: StandardMaterial3D) -> ArrayMesh:
	# Retain the dark, brushed and emissive bands in one projection material.
	var tone: float = 0.42
	if paint != null:
		tone = 1.0 if paint.emission_enabled else clampf(paint.albedo_color.v * 1.6, 0.08, 0.78)
	var key := Vector4(size.x, size.y, size.z, tone)
	if _cuts.has(key):
		return _cuts[key]
	# Resize a 44-triangle convex die without stretching the bevel on long
	# faces. A uniform cut preserves its normals and the original box bounds.
	# Fetch the die only once per hall. Share the unchanged index, normal
	# and tangent buffers and keep private position and finish arrays.
	if _template.is_empty():
		_template = die.surface_get_arrays(0)
	var arrays: Array = _template.duplicate()
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX].duplicate()
	var finish: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV].duplicate()
	var width: float = minf(0.078, size[size.min_axis_index()])
	var extension: Vector3 = (size - Vector3.ONE * width) * 0.5
	for i: int in vertices.size():
		vertices[i] = vertices[i] * width + vertices[i].sign() * extension
		finish[i] = Vector2(finish[i].x, tone)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = finish
	var fitted := ArrayMesh.new()
	fitted.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_cuts[key] = fitted
	return fitted
