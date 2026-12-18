extends RefCounted
## SQ-MAT: tags the visible meshes of a map scene for the scene-surface gate (game-3d-development
## 0.31.9 check_scene_surfaces.gd: every visible mesh >= 25 m2 must be scene_ground / scene_surface or
## scene_surface_exempt with a reason). Rules, by effective material of every slot:
##   - textured stylised ShaderMaterial (surface_texture set) / textured StandardMaterial3D -> scene_surface
##   - light-emitting pieces (unshaded neon strips, emissive-only trims), animated data rain, sea,
##     nebula/halo backdrops -> scene_surface_exempt, reason in metadata `surface_exempt_reason`
## Only nodes owned by `root` are tagged (instanced sub-scenes are tagged in their own files).
## Called by build_squad_maps.gd::_save_scene so rebuilds keep the tags, and by convert_stylized.gd.

const REASON_EMISSIVE := "light-emitting neon/trim strip: colour is the emission, no material surface"
const REASON_RAIN := "animated data-rain / effect shader (transparent scrolling glyphs), not a solid surface"
const REASON_SEA := "custom water surface (own wave normal + shoreline shader), verified by SQ-MAP2"


static func classify(mi: MeshInstance3D) -> String:
	if mi.mesh == null or mi.mesh.get_surface_count() == 0:
		return ""
	var textured: bool = true
	var reason: String = ""
	for slot in mi.mesh.get_surface_count():
		var m: Material = mi.material_override
		if m == null:
			m = mi.get_surface_override_material(slot)
		if m == null:
			m = mi.mesh.surface_get_material(slot)
		if m is ShaderMaterial:
			var sm: ShaderMaterial = m
			if sm.get_shader_parameter("surface_texture") is Texture2D:
				continue
			textured = false
			var sp: String = sm.shader.resource_path if sm.shader != null else ""
			reason = REASON_SEA if sp.contains("water") or sp.contains("sea") or sm.get_shader_parameter("wave_normal") != null else REASON_RAIN
		elif m is BaseMaterial3D:
			var bm: BaseMaterial3D = m
			if bm.albedo_texture != null:
				continue
			textured = false
			if bm.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED or bm.emission_enabled \
					or bm.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
				reason = REASON_EMISSIVE
			else:
				return "untextured"
		else:
			return "untextured"
	if textured:
		return "surface"
	return reason


## Returns {"surface": n, "exempt": n, "untextured": [paths]}.
static func tag_scene(root: Node) -> Dictionary:
	var out: Dictionary = {"surface": 0, "exempt": 0, "untextured": []}
	for node: Node in root.find_children("*", "MeshInstance3D", true, false):
		if node != root and node.owner != root:
			continue
		if node.is_in_group(&"scene_ground"):
			continue
		var mi: MeshInstance3D = node as MeshInstance3D
		var c: String = classify(mi)
		if c == "surface":
			if mi.is_in_group(&"scene_surface_exempt"):
				mi.remove_from_group(&"scene_surface_exempt")
				mi.remove_meta(&"surface_exempt_reason")
			mi.add_to_group(&"scene_surface", true)
			out["surface"] = int(out["surface"]) + 1
		elif c == "untextured":
			(out["untextured"] as Array).append(str(root.get_path_to(mi)))
		elif not c.is_empty():
			if mi.is_in_group(&"scene_surface"):
				mi.remove_from_group(&"scene_surface")
			mi.add_to_group(&"scene_surface_exempt", true)
			mi.set_meta(&"surface_exempt_reason", c)
			out["exempt"] = int(out["exempt"]) + 1
	return out
