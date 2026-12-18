class_name SquadToonFx
extends RefCounted
## Per-instance toon feedback (effects/squad/toon/toon_fx.gdshaderinc) for every MeshInstance3D
## under a node: hit flash, death dissolve and wind-up glow. Meshes that do not use a toon shader
## from effects/squad/toon/ are skipped, so callers can use it on any enemy or hero.
## D-35 contract: SQ-LOOK applies the toon materials; SQ-VFX2 drives these parameters.

const TOON_DIR := "res://effects/squad/toon/"
## Static toon shader for props: toon lighting without the per-instance feedback uniforms
## (Web / mobile Compatibility caps the instance-uniform buffer at 1024 items).
const STATIC_SHADER := "res://effects/squad/toon/toon_static.gdshader"
const PARAM_FLASH := &"hit_flash"
const PARAM_FLASH_COLOR := &"flash_color"
const PARAM_DISSOLVE := &"dissolve"
const PARAM_DISSOLVE_EDGE := &"dissolve_edge_color"
const PARAM_WINDUP := &"windup_glow"
const PARAM_WINDUP_COLOR := &"windup_color"
## D36-READ: camera see-through dither (0 = opaque, 1 = fully dropped).
const PARAM_CAMERA_FADE := &"camera_fade"


## True when the mesh renders with a toon shader (override, surface override or mesh material).
static func uses_toon(mesh: MeshInstance3D) -> bool:
	if mesh == null or mesh.mesh == null:
		return false
	var mat: Material = mesh.material_override
	if mat == null and mesh.get_surface_override_material_count() > 0:
		mat = mesh.get_surface_override_material(0)
	if mat == null:
		mat = mesh.mesh.surface_get_material(0)
	var shader_mat: ShaderMaterial = mat as ShaderMaterial
	return shader_mat != null and shader_mat.shader != null \
			and shader_mat.shader.resource_path.begins_with(TOON_DIR)


## True when the mesh's toon shader carries the instance feedback uniforms (not toon_static).
static func has_feedback(mesh: MeshInstance3D) -> bool:
	if not uses_toon(mesh):
		return false
	var mat: Material = mesh.material_override
	if mat == null and mesh.get_surface_override_material_count() > 0:
		mat = mesh.get_surface_override_material(0)
	if mat == null:
		mat = mesh.mesh.surface_get_material(0)
	return (mat as ShaderMaterial).shader.resource_path != STATIC_SHADER


## Toon meshes under `root` (the root itself included).
static func toon_meshes(root: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if root == null:
		return out
	if root is MeshInstance3D and uses_toon(root as MeshInstance3D):
		out.append(root as MeshInstance3D)
	for node: Node in root.find_children("*", "MeshInstance3D", true, false):
		var mesh: MeshInstance3D = node as MeshInstance3D
		if uses_toon(mesh):
			out.append(mesh)
	return out


## Set one instance parameter on the given meshes. Returns how many meshes took it. Meshes on the
## static prop shader (no instance uniforms) are skipped.
static func set_param_on(meshes: Array[MeshInstance3D], param: StringName, value: Variant) -> int:
	var count: int = 0
	for mesh: MeshInstance3D in meshes:
		if mesh != null and is_instance_valid(mesh) and has_feedback(mesh):
			mesh.set_instance_shader_parameter(param, value)
			count += 1
	return count


## Set one instance parameter on every toon mesh under `root`. Returns how many meshes took it.
static func set_param(root: Node, param: StringName, value: Variant) -> int:
	return set_param_on(toon_meshes(root), param, value)
