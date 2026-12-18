extends Node
## The player can keep the same hands through a level change. Bind those
## hands to the new hall on the level signal. Vertices carry the actual
## moving sample points, so none of this work runs on a per-frame timer.

@export var recipients: Array[NodePath] = []
## Replace only imported base finishes. Leave this empty for animated shells
## and masks so their hinge, finish and wind-up state stay intact.
@export var replacements: Array[ShaderMaterial] = []
@export var enabled: bool = true
@export_range(0, 9, 1) var preview: int = 0
var region: int = 0
var window_active: bool = true
var _hall: Node
var _meshes: Array[MeshInstance3D] = []
var _stock: Array[Material] = []
var _surfaces: Array[ShaderMaterial] = []


func _ready() -> void:
	if not replacements.is_empty() and replacements.size() != recipients.size():
		push_error("Missing alloy finish on %s" % get_path())
		return
	for i in recipients.size():
		var mesh: MeshInstance3D = get_node(recipients[i]) as MeshInstance3D
		var source: ShaderMaterial = mesh.material_override as ShaderMaterial
		if not replacements.is_empty():
			source = replacements[i]
		if source == null or not source.resource_local_to_scene:
			push_error("Expected a scene-local finish on %s" % mesh.get_path())
			return
		_meshes.append(mesh)
		_stock.append(mesh.material_override)
		_surfaces.append(source)
	var parent: Node = get_parent()
	while parent != null and not parent.has_signal(&"level_loaded"):
		parent = parent.get_parent()
	if parent != null:
		parent.connect(&"level_loaded", bind_level)
		var stage: Node = parent.get(&"level") as Node
		if is_instance_valid(stage) and stage.is_inside_tree():
			bind_level(stage)


func bind_level(stage: Node) -> void:
	if is_instance_valid(_hall) and _hall.is_connected(&"window_changed", set_window_enabled):
		_hall.disconnect(&"window_changed", set_window_enabled)
	_hall = stage.get_node_or_null(^"GlassHall") if is_instance_valid(stage) else null
	region = 0
	window_active = true
	if _hall != null:
		region = 1
		if _hall.has_signal(&"window_changed"):
			window_active = bool(_hall.get(&"window_enabled"))
			_hall.connect(&"window_changed", set_window_enabled)
	elif is_instance_valid(stage) and stage.has_node(^"PressureHall"):
		region = 2
	_apply()


func set_enabled(active: bool) -> void:
	enabled = active
	_apply()


func set_window_enabled(active: bool) -> void:
	window_active = active
	_apply()


func show_mask(mode: int) -> void:
	preview = clampi(mode, 0, 9)
	_apply()


func _apply() -> void:
	var active: bool = enabled and region != 0
	for i in _surfaces.size():
		var surface: ShaderMaterial = _surfaces[i]
		surface.set_shader_parameter(&"alloy_region", region if active else 0)
		surface.set_shader_parameter(&"relay_window", window_active)
		surface.set_shader_parameter(&"alloy_preview", preview if active else 0)
		if not replacements.is_empty():
			_meshes[i].material_override = surface if active else _stock[i]
