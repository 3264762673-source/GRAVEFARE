extends Node
## Local decorative fixtures only. The two cool fills behind approaching enemies,
## moving mechanisms, emissive navigation, telegraphs and shot lights stay on.

@export var high_only: Array[NodePath] = []
@export var medium_and_up: Array[NodePath] = []
## All tiers share the same cap on simultaneous local lights. Leave the
## authored fade duration intact and move only the far end of scenic pools.
@export var scenery: Array[NodePath] = []
@export var fade_ends: Dictionary[String, float] = {}

const PASSAGE := preload("res://game/induction/quality/PassageOcclusion.tscn")

class Detail:
	var node: MeshInstance3D
	var near: Mesh
	var far: Mesh
	var rack: bool
	var reduced := false

var _high: Array[Node3D] = []
var _medium: Array[Node3D] = []
var _details: Array[Detail] = []
var _tier: StringName
var _passage_view: Viewport
var _old_culling: bool


func _ready() -> void:
	set_process(false)
	_reserve_lights()
	var director: EffectsDirector = EffectsDirector.find(self)
	if director == null:
		return
	_collect(high_only, _high)
	_collect(medium_and_up, _medium)
	director.quality_changed.connect(_apply_tier)
	_apply_tier(director.quality_level, director.budget_scale)


func _reserve_lights() -> void:
	for path: NodePath in scenery:
		var branch: Node = get_node_or_null(path)
		if branch == null:
			continue
		for pattern: String in fade_ends:
			for lamp: OmniLight3D in branch.find_children(pattern, "OmniLight3D", true, false):
				var start: float = fade_ends[pattern] - lamp.distance_fade_length
				if lamp.distance_fade_enabled and start > 0.0 and start < lamp.distance_fade_begin:
					lamp.distance_fade_begin = start


func _collect(paths: Array[NodePath], fixtures: Array[Node3D]) -> void:
	for path: NodePath in paths:
		var fixture: Node3D = get_node_or_null(path) as Node3D
		# Never turn on a fixture that the author disabled in the scene.
		if fixture != null and fixture.visible:
			fixtures.append(fixture)


func _apply_tier(tier: StringName, _budget: float) -> void:
	_tier = tier
	if not _details.is_empty():
		_refresh_detail()
	for fixture: Node3D in _high:
		fixture.visible = tier == &"high"
	for fixture: Node3D in _medium:
		fixture.visible = tier != &"low"


## Bind after the local material and display passes. Only known static meshes
## or rigid fittings qualify. The instance, pivots and overrides stay intact.
func install_mobile_detail(libraries: Array[MeshLibrary]) -> void:
	var passage := get_node_or_null("../Generated/Navigation/SouthPassage")
	if passage != null and not OS.has_feature("web"):
		_passage_view = get_viewport()
		_old_culling = _passage_view.use_occlusion_culling
		passage.add_child(PASSAGE.instantiate())
		_passage_view.use_occlusion_culling = true
	var shapes: Dictionary[String, Mesh] = {}
	for library in libraries:
		for id in library.get_item_list():
			shapes[library.get_item_name(id)] = library.get_item_mesh(id)
	for item: MeshInstance3D in get_parent().find_children("*", "MeshInstance3D", true, false):
		if item.mesh == null or item.skin != null or item.material_override == null:
			continue
		var path := item.mesh.resource_path
		if not shapes.has(path):
			continue
		var pair := Detail.new()
		pair.node = item
		pair.near = item.mesh
		pair.far = shapes[path]
		pair.rack = path.ends_with("/Rack.tres")
		_details.append(pair)
	set_process(not _details.is_empty())
	_refresh_detail()


func _exit_tree() -> void:
	if is_instance_valid(_passage_view):
		_passage_view.use_occlusion_culling = _old_culling


func _process(_delta: float) -> void:
	_refresh_detail()


func _refresh_detail() -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var eye := camera.global_position
	for pair in _details:
		if not is_instance_valid(pair.node):
			continue
		var bounds: AABB = pair.node.global_transform * pair.near.get_aabb()
		var closest := eye.clamp(bounds.position, bounds.end)
		# Use the nearest surface so long platforms retain their silhouette
		# when the player walks alongside. Leave a dead band at each edge.
		var radius := 15.0 if _tier == &"low" else 21.0
		if pair.rack:
			radius -= 4.0
		if pair.reduced:
			radius -= 4.0
		var far := _tier != &"high" and eye.distance_squared_to(closest) > radius * radius
		if pair.reduced != far:
			pair.node.mesh = pair.far if far else pair.near
			pair.reduced = far
