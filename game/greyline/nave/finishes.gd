extends Node3D
## Only retarget the installed stonework in this level. All instances of the
## same masonry module share one local mesh so opaque batching stays possible.

signal window_changed(active: bool)

@export var window_enabled: bool = true:
	set(value):
		if value == window_enabled:
			return
		window_enabled = value
		if is_node_ready():
			_apply_window()
			window_changed.emit(value)
@export var paving: Material
@export var masonry: Material
@export var carved_trim: Material
@export var vault_stone: Material
@export var service_lane: Material
@export var side_pane: Material
@export var stand_enamel: Material
@export_range(0.0, 1.0) var stand_specular: float = 0.12
var _runners: Array[MeshInstance3D] = []


func _enter_tree() -> void:
	var hall: Node = get_parent().get_node("Generated/Navigation")
	for slab: Node in hall.get_node("Floors").get_children():
		if slab.scene_file_path.ends_with("V2Floor.tscn"):
			slab.get_node("Mesh").set_surface_override_material(0, paving)
	var castings: Dictionary[Mesh, Mesh] = {}
	var modules := hall.get_node("Walls").get_children()
	modules.append_array(hall.get_node("../Ceilings").get_children())
	for pier: Node in modules:
		var mesh: MeshInstance3D = pier.get_node_or_null("Mesh") as MeshInstance3D
		if mesh == null or mesh.mesh == null:
			continue
		if mesh.mesh not in castings:
			var local: Mesh = mesh.mesh
			for i: int in local.get_surface_count():
				var old: Material = local.surface_get_material(i)
				if old == null:
					continue
				var finish: Material
				match old.resource_path.get_file():
					"v2_ashlar_wall.tres":
						finish = masonry
					"v2_stone_trim.tres":
						finish = carved_trim
					"v2_vault_stone.tres":
						finish = vault_stone
					"v2_glass.tres":
						finish = side_pane
					_:
						continue
				if local == mesh.mesh:
					local = mesh.mesh.duplicate() as Mesh
				local.surface_set_material(i, finish)
			castings[mesh.mesh] = local
		mesh.mesh = castings[mesh.mesh]
	_runners.clear()
	for path: String in ["Props/Carpet", "Props/CarpetNorth"]:
		var runner: MeshInstance3D = hall.get_node(path)
		runner.material_override = service_lane
		_runners.append(runner)
	# The platform already has a 6 cm lip. Keep its existing height, body
	# and navigation while giving the tread and riser a common finish.
	hall.get_node("Props/Dais").material_override = paving


func _ready() -> void:
	_apply_window()
	# FieldRelics has mounted its discs by this point. Retain the moving
	# projection and reveal light on each display.
	for stand: Node in get_parent().get_node("Arsenal").get_children():
		var disc := stand.get_node_or_null("Pad/Meridian") as MeshInstance3D
		if disc != null:
			disc.material_override = stand_enamel
			var lamp := stand.get_node_or_null("Pad/Glow") as OmniLight3D
			if lamp != null:
				lamp.light_specular = stand_specular


func set_window_enabled(active: bool) -> void:
	window_enabled = active


## A deck ray stops at the paving. The two thin runners above it have
## no collision. Seat a flat reflection just above the visible weave,
## only where the mesh would cut through the light's footprint.
func deck_light_height(patch: AABB) -> float:
	for runner: MeshInstance3D in _runners:
		if not is_instance_valid(runner) or not runner.is_visible_in_tree():
			continue
		var cloth: AABB = runner.global_transform * runner.get_aabb()
		if cloth.intersects(patch):
			return cloth.end.y + 0.004
	return patch.position.y


func _apply_window() -> void:
	# These materials are local to this hall. Visibility still belongs to
	# FieldQuality, so a key toggle cannot wake the shaft on a low device.
	var glass: ShaderMaterial = $Roof.material_override
	var shaft: ShaderMaterial = $Lightwell.material_override
	for receiver: ShaderMaterial in [paving, masonry, service_lane, glass, shaft]:
		receiver.set_shader_parameter(&"relay_window", window_enabled)
