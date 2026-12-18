extends Node3D
## The normal and open-hand meshes share torso UVs. Each keeps its original
## finish, using a local material copy for the existing opaque pass.

@export var enabled: bool = true:
	set(value):
		enabled = value
		if not value:
			reset()
@export var enamel: ShaderMaterial
@export var basecoat: ShaderMaterial
@export_node_path(
		"MeshInstance3D"
) var body_path: NodePath = ^"../Stage/Marine/Model/Armature/Skeleton3D/char1"

# Orders supplies the current take before frame(). Commute keeps zero.
var reflected_light: float = 0.0
var _applied_light: float = 0.0
var _finishes: Dictionary[Mesh, ShaderMaterial] = {}
var _installed: ShaderMaterial
var _mesh: Mesh

@onready var _body: MeshInstance3D = get_node(body_path)


func frame(id: StringName, t: float) -> void:
	if not enabled or id.is_empty() or not is_finite(t) or enamel == null:
		reset()
		return
	if _mesh == _body.mesh and _installed != null:
		if reflected_light != _applied_light:
			_apply_light()
		return
	reset()
	if _body.mesh == null or _body.mesh.get_surface_count() == 0:
		return
	if _body.material_override != null or _body.get_surface_override_material(0) != basecoat:
		return
	var source: StandardMaterial3D = _body.mesh.surface_get_material(0) as StandardMaterial3D
	if source == null or source.ao_enabled:
		return
	_mesh = _body.mesh
	if not _finishes.has(_mesh):
		var finish: ShaderMaterial = enamel.duplicate() as ShaderMaterial
		finish.set_shader_parameter(&"paint", source.albedo_texture)
		finish.set_shader_parameter(
				&"metal",
				Vector3(source.metallic, source.roughness, source.metallic_specular)
		)
		finish.set_shader_parameter(&"edge", Vector2(source.rim, source.rim_tint))
		_finishes[_mesh] = finish
	_installed = _finishes[_mesh]
	_apply_light()
	_body.set_surface_override_material(0, _installed)


func _apply_light() -> void:
	# Each hand pose has its own cached material. Apply the current take on
	# every pose change, including a return to a previously used material.
	_applied_light = reflected_light
	_installed.set_shader_parameter(&"reflected_light", reflected_light)


func reset() -> void:
	if _installed == null:
		return
	if (
			is_instance_valid(_body)
			and _body.mesh != null
			and _body.get_surface_override_material(0) == _installed
	):
		_body.set_surface_override_material(0, basecoat)
	_installed = null
	_mesh = null


func _exit_tree() -> void:
	reset()
