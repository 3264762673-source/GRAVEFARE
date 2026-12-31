extends RefCounted

## Internal shader warmup discovery, deduplication, lightweight texture-free
## proxy material cloning, and `user://` plan serialization.

const _CapabilityLaunch := preload("res://addons/gamewave_sdk/platform/contracts/common/capability_launch.gd")

const CACHE_SCHEMA_VERSION := 1
const MAX_CACHE_FILES := 8
const MAX_NEXT_PASS_DEPTH := 4
const MAX_DEPENDENCY_DEPTH := 3
const MAX_TRACKED_LIGHTS := 32
const SCAN_SLICE_USEC := 3000

## Internal diagnostic counter incremented on each full scene-tree scan (tests assert 0 on cache hit).
static var _test_scene_scan_count := 0
## Internal diagnostic counter incremented on each dependency lookup (tests assert 0 on cache hit).
static var _test_dependency_scan_count := 0
## Internal diagnostic counter incremented each time a BaseMaterial3D is cloned texture-free.
static var _test_base_material_clone_count := 0
static var _test_scan_slice_usec := -1
static var _watched_trees: Dictionary = {}
static var _watched_root_epochs: Dictionary = {}
static var _cached_fingerprint_root_epochs: Dictionary = {}


static func _reset_test_counters() -> void:
	_test_scene_scan_count = 0
	_test_dependency_scan_count = 0
	_test_base_material_clone_count = 0
	_test_scan_slice_usec = -1
	_watched_root_epochs.clear()
	_cached_fingerprint_root_epochs.clear()


static func _ensure_light_watcher(owner: Node, roots: Array[Node]) -> void:
	for root: Node in roots:
		if is_instance_valid(root):
			var rid := root.get_instance_id()
			if not _watched_root_epochs.has(rid):
				_watched_root_epochs[rid] = 0
	if not is_instance_valid(owner) or not owner.is_inside_tree():
		return
	var tree := owner.get_tree()
	if tree == null:
		return
	var tid := tree.get_instance_id()
	if _watched_trees.has(tid):
		return
	_watched_trees[tid] = true
	tree.node_added.connect(_on_tree_node_added)


static func _on_tree_node_added(node: Node) -> void:
	if not (node is DirectionalLight3D or node is OmniLight3D):
		return
	if node.has_meta("_gw_warmup_internal"):
		return
	var cur: Node = node
	while is_instance_valid(cur):
		var cid := cur.get_instance_id()
		if _watched_root_epochs.has(cid):
			_watched_root_epochs[cid] = int(_watched_root_epochs[cid]) + 1
		cur = cur.get_parent()


static func _snapshot_root_epochs(roots: Array) -> Dictionary:
	var snap: Dictionary = {}
	for raw_root: Variant in roots:
		if is_instance_valid(raw_root) and raw_root is Node:
			var rid := (raw_root as Node).get_instance_id()
			snap[rid] = int(_watched_root_epochs.get(rid, 0))
	return snap


static func _root_child_counts(roots: Array) -> Array[int]:
	var counts: Array[int] = []
	for raw_root: Variant in roots:
		if is_instance_valid(raw_root) and raw_root is Node:
			counts.append((raw_root as Node).get_child_count())
	return counts


class ProxySpec extends RefCounted:
	var key := ""
	var kind := "base" # "base" | "shader" | "default"
	var shader_path := ""
	var shader_ref: Shader = null
	var material_ref: Material = null
	var base_fields: Dictionary = {}
	var instanced := false
	var skinned := false
	var use_colors := false
	var use_custom_data := false
	var cast_shadow := GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var shadow_sensitive := true
	var with_omni := false

	func is_serializable() -> bool:
		if kind == "shader":
			return shader_path.begins_with("res://")
		return kind == "base" or kind == "default"

	func to_dict() -> Dictionary:
		var out: Dictionary = {
			"key": key,
			"kind": kind,
			"instanced": instanced,
			"skinned": skinned,
			"use_colors": use_colors,
			"use_custom_data": use_custom_data,
			"cast_shadow": cast_shadow,
			"shadow_sensitive": shadow_sensitive,
			"with_omni": with_omni,
		}
		if kind == "shader":
			out["shader_path"] = shader_path
		elif kind == "base":
			out["base_fields"] = base_fields.duplicate(true)
		return out

	static func _is_integral(val: Variant) -> bool:
		if val is int:
			return true
		if val is float:
			var f: float = val
			return is_finite(f) and f == floor(f)
		return false

	static func _in_int_range(val: Variant, min_val: int, max_val: int) -> bool:
		if not _is_integral(val):
			return false
		var iv := int(val)
		return iv >= min_val and iv <= max_val

	static func _valid_base_fields(fields: Dictionary, _rd_backend: bool) -> bool:
		var bool_keys := [
			"is_orm",
			"dont_receive_shadows",
			"grow",
			"proximity_fade_enabled",
			"heightmap_deep_parallax",
		]
		var int_ranges: Dictionary = {
			"blend_mode": [0, int(BaseMaterial3D.BLEND_MODE_PREMULT_ALPHA)],
			"depth_draw_mode": [0, int(BaseMaterial3D.DEPTH_DRAW_DISABLED)],
			"depth_test": [0, int(BaseMaterial3D.DEPTH_TEST_INVERTED)],
			"cull_mode": [0, int(BaseMaterial3D.CULL_DISABLED)],
			"transparency": [0, int(BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS)],
			"shading_mode": [0, int(BaseMaterial3D.SHADING_MODE_PER_VERTEX)],
			"billboard_mode": [0, int(BaseMaterial3D.BILLBOARD_PARTICLES)],
			"alpha_antialiasing_mode": [0, int(BaseMaterial3D.ALPHA_ANTIALIASING_ALPHA_TO_COVERAGE_AND_TO_ONE)],
			"stencil_mode": [0, int(BaseMaterial3D.STENCIL_MODE_CUSTOM)],
			"stencil_flags": [0, 7],
			"stencil_compare": [0, int(BaseMaterial3D.STENCIL_COMPARE_GREATER_OR_EQUAL)],
			"stencil_reference": [0, 255],
			"texture_filter": [0, int(BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC)],
			"roughness_texture_channel": [0, int(BaseMaterial3D.TEXTURE_CHANNEL_GRAYSCALE)],
			"detail_uv_layer": [0, int(BaseMaterial3D.DETAIL_UV_2)],
			"detail_blend_mode": [0, int(BaseMaterial3D.BLEND_MODE_PREMULT_ALPHA)],
			"diffuse_mode": [0, int(BaseMaterial3D.DIFFUSE_TOON)],
			"specular_mode": [0, int(BaseMaterial3D.SPECULAR_DISABLED)],
			"distance_fade_mode": [0, int(BaseMaterial3D.DISTANCE_FADE_OBJECT_DITHER)],
			"emission_operator": [0, int(BaseMaterial3D.EMISSION_OP_MULTIPLY)],
			"feature_mask": [0, (1 << BaseMaterial3D.FEATURE_MAX) - 1],
			"flag_mask": [0, (1 << BaseMaterial3D.FLAG_MAX) - 1],
		}
		if fields.size() != bool_keys.size() + int_ranges.size():
			return false
		for bk: String in bool_keys:
			if not fields.has(bk) or typeof(fields[bk]) != TYPE_BOOL:
				return false
		for ik: String in int_ranges.keys():
			var bounds: Array = int_ranges[ik]
			if not fields.has(ik) or not _in_int_range(fields[ik], int(bounds[0]), int(bounds[1])):
				return false
		var has_flag := (int(fields["flag_mask"]) & (1 << BaseMaterial3D.FLAG_DONT_RECEIVE_SHADOWS)) != 0
		if bool(fields["dont_receive_shadows"]) != has_flag:
			return false
		return true


static func proxy_spec_from_dict(raw: Variant, rd_backend: bool, shadows_enabled: bool) -> ProxySpec:
	if not raw is Dictionary:
		return null
	var data: Dictionary = raw
	var required_keys := [
		"key", "kind", "instanced", "skinned", "use_colors",
		"use_custom_data", "cast_shadow", "shadow_sensitive", "with_omni",
	]
	for req: String in required_keys:
		if not data.has(req):
			return null
	if typeof(data["key"]) != TYPE_STRING or typeof(data["kind"]) != TYPE_STRING:
		return null
	var spec_key: String = data["key"]
	var spec_kind: String = data["kind"]
	if spec_key.is_empty() or (spec_kind != "base" and spec_kind != "shader" and spec_kind != "default"):
		return null
	for bkey: String in ["instanced", "skinned", "use_colors", "use_custom_data", "shadow_sensitive", "with_omni"]:
		if typeof(data[bkey]) != TYPE_BOOL:
			return null
	if not ProxySpec._in_int_range(data["cast_shadow"], 0, int(GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY)):
		return null
	if rd_backend and bool(data["with_omni"]):
		return null
	var spec := ProxySpec.new()
	spec.key = spec_key
	spec.kind = spec_kind
	spec.instanced = data["instanced"]
	spec.skinned = data["skinned"]
	spec.use_colors = data["use_colors"]
	spec.use_custom_data = data["use_custom_data"]
	spec.cast_shadow = int(data["cast_shadow"])
	spec.shadow_sensitive = data["shadow_sensitive"]
	spec.with_omni = data["with_omni"]
	if spec_kind == "shader":
		if data.has("base_fields") or not data.has("shader_path") or typeof(data["shader_path"]) != TYPE_STRING:
			return null
		var path: String = data["shader_path"]
		if not path.begins_with("res://") or not ResourceLoader.exists(path):
			return null
		var loaded: Resource = load(path)
		if not loaded is Shader:
			return null
		spec.shader_path = path
		spec.shader_ref = loaded as Shader
		var sm := ShaderMaterial.new()
		sm.shader = spec.shader_ref
		if material_is_shadow_sensitive(sm) != spec.shadow_sensitive:
			return null
		var expected_key := build_proxy_key(
				material_signature(sm, rd_backend),
				rd_backend,
				spec.instanced,
				spec.skinned,
				spec.cast_shadow,
				spec.shadow_sensitive,
				shadows_enabled,
				spec.with_omni,
		)
		if expected_key != spec.key:
			return null
		spec.material_ref = sm
	elif spec_kind == "base":
		if data.has("shader_path") or not data.has("base_fields") or not data["base_fields"] is Dictionary:
			return null
		var fields: Dictionary = data["base_fields"]
		if not ProxySpec._valid_base_fields(fields, rd_backend):
			return null
		spec.base_fields = fields.duplicate(true)
		var bm := build_base_material_from_fields(spec.base_fields, rd_backend)
		if material_is_shadow_sensitive(bm) != spec.shadow_sensitive:
			return null
		var expected_key := build_proxy_key(
				material_signature(bm, rd_backend),
				rd_backend,
				spec.instanced,
				spec.skinned,
				spec.cast_shadow,
				spec.shadow_sensitive,
				shadows_enabled,
				spec.with_omni,
		)
		if expected_key != spec.key:
			return null
		spec.material_ref = bm
	else:
		if data.has("base_fields") or data.has("shader_path") or not spec.shadow_sensitive:
			return null
		var expected_default_key := build_proxy_key(
				"MAT_DEFAULT",
				rd_backend,
				spec.instanced,
				spec.skinned,
				spec.cast_shadow,
				spec.shadow_sensitive,
				shadows_enabled,
				spec.with_omni,
		)
		if expected_default_key != spec.key:
			return null
	return spec


class Plan extends RefCounted:
	var fingerprint := ""
	var backend := "gles3"
	var shadows_enabled := false
	var omni_enabled := false
	var msaa_3d := 0
	var cache_hit := false
	var must_warm: Array[ProxySpec] = []
	var deferred: Array[ProxySpec] = []
	var scanned_geometry_count := 0
	var in_frustum_geometry_count := 0
	var out_of_frustum_geometry_count := 0
	var plan_build_ms := 0.0
	var max_slice_ms := 0.0
	var tracked_dir_lights: Array[Dictionary] = []
	var tracked_omni_lights: Array[Dictionary] = []
	var root_child_counts: Array[int] = []


static func _extract_release_from_dict(source: Variant) -> String:
	if not source is Dictionary:
		return ""
	var dict: Dictionary = source
	for field: String in ["client_release_id", "release_id", "_resolved_client_release_id"]:
		var val: Variant = dict.get(field)
		if val is String:
			var cleaned: String = (val as String).strip_edges()
			if not cleaned.is_empty():
				return cleaned
	return ""


static func _read_host_launch_release() -> String:
	if _CapabilityLaunch.is_configured():
		var from_cap := _extract_release_from_dict(_CapabilityLaunch.context())
		if not from_cap.is_empty():
			return from_cap
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null and tree.root != null:
		var platform := tree.root.get_node_or_null("Platform")
		if is_instance_valid(platform):
			var from_launch := _extract_release_from_dict(platform.get("launch_context"))
			if not from_launch.is_empty():
				return from_launch
			var game_obj: Variant = platform.get("game")
			if game_obj is Object and is_instance_valid(game_obj):
				var from_game := _extract_release_from_dict((game_obj as Object).get("_config"))
				if not from_game.is_empty():
					return from_game
	var app_script := load("res://addons/gamewave_sdk/platform/adapters/godot/application.gd") as Script
	if app_script != null:
		var ctx: Variant = app_script.call("read_web_host_context") if OS.has_feature("web") else app_script.call("read_native_context")
		var from_app := _extract_release_from_dict(ctx)
		if not from_app.is_empty():
			return from_app
	return ""


static func resolve_version_fingerprint(explicit_version: String) -> String:
	var trimmed := explicit_version.strip_edges()
	if not trimmed.is_empty():
		return trimmed
	var from_host := _read_host_launch_release()
	if not from_host.is_empty():
		return from_host
	var setting_rel: String = str(ProjectSettings.get_setting("platform_sdk/release_id", "")).strip_edges()
	if not setting_rel.is_empty():
		return setting_rel
	var app_ver: String = str(ProjectSettings.get_setting("application/config/version", "")).strip_edges()
	if not app_ver.is_empty():
		return app_ver
	return ""


static func is_valid_cache_dir(cache_dir: String) -> bool:
	var trimmed := cache_dir.strip_edges()
	if not trimmed.begins_with("user://"):
		return false
	if trimmed.contains("..") or trimmed.contains("\\"):
		return false
	return true


static func _node_is_effectively_visible(node: Node, root: Node) -> bool:
	var cur: Node = node
	while is_instance_valid(cur):
		if cur is Node3D and not (cur as Node3D).visible:
			return false
		if cur == root:
			break
		cur = cur.get_parent()
	return true


static func _resolve_tracked_lights(
		roots: Array[Node],
		tracked_dir: Array[Dictionary],
		tracked_omni: Array[Dictionary],
		rd_backend: bool,
		shadows_override: int,
		omni_override: int,
) -> Dictionary:
	# Validate O(1) tracked light paths on cache load without scanning the tree.
	var valid := true
	var observed_shadows := false
	if shadows_override == 0:
		observed_shadows = false
	elif shadows_override == 1:
		observed_shadows = true
	else:
		for entry: Dictionary in tracked_dir:
			var ridx: int = int(entry.get("r", -1))
			var path_str: String = str(entry.get("p", ""))
			if ridx < 0 or ridx >= roots.size() or not is_instance_valid(roots[ridx]):
				valid = false
				break
			var node: Node = roots[ridx] if path_str == "." else roots[ridx].get_node_or_null(NodePath(path_str))
			if not node is DirectionalLight3D:
				valid = false
				break
			var light := node as DirectionalLight3D
			if _node_is_effectively_visible(light, roots[ridx]) and light.shadow_enabled:
				observed_shadows = true

	var observed_omni := false
	if rd_backend or omni_override == 0:
		observed_omni = false
	elif omni_override == 1:
		observed_omni = true
	elif valid:
		for entry: Dictionary in tracked_omni:
			var ridx: int = int(entry.get("r", -1))
			var path_str: String = str(entry.get("p", ""))
			if ridx < 0 or ridx >= roots.size() or not is_instance_valid(roots[ridx]):
				valid = false
				break
			var node: Node = roots[ridx] if path_str == "." else roots[ridx].get_node_or_null(NodePath(path_str))
			if not node is OmniLight3D:
				valid = false
				break
			if _node_is_effectively_visible(node, roots[ridx]):
				observed_omni = true

	return {
		"valid": valid,
		"shadows_enabled": observed_shadows,
		"omni_enabled": observed_omni,
	}


static func _verify_unwatched_lights(
		roots: Array[Node],
		tracked_dir: Array[Dictionary],
		tracked_omni: Array[Dictionary],
		rd_backend: bool,
		shadows_override: int,
		omni_override: int,
) -> bool:
	# On the first cache load in a fresh process, verify via native C++ lookup
	# that no untracked lights exist under roots before trusting the watcher.
	if shadows_override == -1:
		var tracked_dir_ids: Dictionary = {}
		for entry: Dictionary in tracked_dir:
			var ridx: int = int(entry.get("r", -1))
			var path_str: String = str(entry.get("p", ""))
			if ridx < 0 or ridx >= roots.size() or not is_instance_valid(roots[ridx]):
				return false
			var node: Node = roots[ridx] if path_str == "." else roots[ridx].get_node_or_null(NodePath(path_str))
			if not node is DirectionalLight3D:
				return false
			tracked_dir_ids[node.get_instance_id()] = true
		for root: Node in roots:
			if not is_instance_valid(root):
				continue
			if root is DirectionalLight3D and not root.has_meta("_gw_warmup_internal"):
				if not tracked_dir_ids.has(root.get_instance_id()):
					return false
			for found: Node in root.find_children("*", "DirectionalLight3D", true, false):
				if found.has_meta("_gw_warmup_internal"):
					continue
				if not tracked_dir_ids.has(found.get_instance_id()):
					return false
	if not rd_backend and omni_override == -1:
		var tracked_omni_ids: Dictionary = {}
		for entry: Dictionary in tracked_omni:
			var ridx: int = int(entry.get("r", -1))
			var path_str: String = str(entry.get("p", ""))
			if ridx < 0 or ridx >= roots.size() or not is_instance_valid(roots[ridx]):
				return false
			var node: Node = roots[ridx] if path_str == "." else roots[ridx].get_node_or_null(NodePath(path_str))
			if not node is OmniLight3D:
				return false
			tracked_omni_ids[node.get_instance_id()] = true
		for root: Node in roots:
			if not is_instance_valid(root):
				continue
			if root is OmniLight3D and not root.has_meta("_gw_warmup_internal"):
				if not tracked_omni_ids.has(root.get_instance_id()):
					return false
			for found: Node in root.find_children("*", "OmniLight3D", true, false):
				if found.has_meta("_gw_warmup_internal"):
					continue
				if not tracked_omni_ids.has(found.get_instance_id()):
					return false
	return true


static func _scan_roots_once(
		roots: Array[Node],
		rd_backend: bool,
		shadows_override: int,
		omni_override: int,
) -> Dictionary:
	_test_scene_scan_count += 1
	var geometry: Array[GeometryInstance3D] = []
	var seen_ids: Dictionary = {}
	var shadows_enabled := shadows_override == 1
	var omni_enabled := (not rd_backend) and omni_override == 1
	var tracked_dir: Array[Dictionary] = []
	var tracked_omni: Array[Dictionary] = []
	var track_dir_overflow := false
	var track_omni_overflow := false

	for root_idx: int in range(roots.size()):
		var root: Node = roots[root_idx]
		if not is_instance_valid(root):
			continue
		var pending: Array[Dictionary] = [{"node": root, "visible": true}]
		while not pending.is_empty():
			var item: Dictionary = pending.pop_back()
			var node: Node = item["node"]
			var parent_vis: bool = bool(item["visible"])
			var node_vis := parent_vis and (node == root or not node is Node3D or (node as Node3D).visible)
			if node is DirectionalLight3D:
				var dlight := node as DirectionalLight3D
				if shadows_override == -1 and node_vis and dlight.shadow_enabled:
					shadows_enabled = true
				if tracked_dir.size() < MAX_TRACKED_LIGHTS:
					var rel := "." if node == root else str(root.get_path_to(node))
					tracked_dir.append({"r": root_idx, "p": rel})
				else:
					track_dir_overflow = true
			elif node is OmniLight3D and not rd_backend:
				if omni_override == -1 and node_vis:
					omni_enabled = true
				if tracked_omni.size() < MAX_TRACKED_LIGHTS:
					var rel := "." if node == root else str(root.get_path_to(node))
					tracked_omni.append({"r": root_idx, "p": rel})
				else:
					track_omni_overflow = true
			if node_vis and node is GeometryInstance3D:
				var gid := node.get_instance_id()
				if not seen_ids.has(gid):
					seen_ids[gid] = true
					geometry.append(node as GeometryInstance3D)
			for child: Node in node.get_children():
				pending.append({"node": child, "visible": node_vis})

	if shadows_override == 0:
		shadows_enabled = false
	if rd_backend or omni_override == 0:
		omni_enabled = false

	return {
		"geometry": geometry,
		"shadows_enabled": shadows_enabled,
		"omni_enabled": omni_enabled,
		"tracked_dir": tracked_dir,
		"tracked_omni": tracked_omni,
		"lights_cacheable": not track_dir_overflow and not track_omni_overflow,
	}


static func _camera_fingerprint(cam: Camera3D) -> Dictionary:
	var xf := cam.global_transform if cam.is_inside_tree() else cam.transform
	var planes: Array[Plane] = cam.get_frustum()
	var plane_sig: Array[String] = []
	for p: Plane in planes:
		plane_sig.append("%.4f,%.4f,%.4f,%.3f" % [p.normal.x, p.normal.y, p.normal.z, p.d])
	var entry: Dictionary = {
		"mask": cam.cull_mask,
		"proj": cam.projection,
		"fov": snappedf(cam.fov, 0.01),
		"size": snappedf(cam.size, 0.01),
		"near": snappedf(cam.near, 0.001),
		"far": snappedf(cam.far, 0.01),
		"keep": cam.keep_aspect,
		"off": [snappedf(cam.frustum_offset.x, 0.001), snappedf(cam.frustum_offset.y, 0.001)],
		"pos": [snappedf(xf.origin.x, 0.01), snappedf(xf.origin.y, 0.01), snappedf(xf.origin.z, 0.01)],
		"bx": [snappedf(xf.basis.x.x, 0.001), snappedf(xf.basis.x.y, 0.001), snappedf(xf.basis.x.z, 0.001)],
		"by": [snappedf(xf.basis.y.x, 0.001), snappedf(xf.basis.y.y, 0.001), snappedf(xf.basis.y.z, 0.001)],
		"bz": [snappedf(xf.basis.z.x, 0.001), snappedf(xf.basis.z.y, 0.001), snappedf(xf.basis.z.z, 0.001)],
		"planes": plane_sig,
	}
	return entry


static func build_fingerprint(
		version_key: String,
		cache_key: String,
		quality_tier: String,
		backend: String,
		rendering_method: String,
		shadows_override: int,
		omni_override: int,
		msaa_3d: int,
		roots: Array[Node],
		cameras: Array[Camera3D],
		path_extra_scenes: Array[PackedScene],
) -> String:
	var root_tags: Array[String] = []
	for root: Node in roots:
		if not is_instance_valid(root):
			continue
		var tag := root.scene_file_path if not root.scene_file_path.is_empty() else str(root.name)
		root_tags.append(tag)
	var cam_tags: Array[Dictionary] = []
	for cam: Camera3D in cameras:
		if is_instance_valid(cam):
			cam_tags.append(_camera_fingerprint(cam))
	var scene_tags: Array[String] = []
	for packed: PackedScene in path_extra_scenes:
		if packed != null and packed.resource_path.begins_with("res://"):
			scene_tags.append(packed.resource_path)
	var parts: Dictionary = {
		"v": CACHE_SCHEMA_VERSION,
		"ver": version_key,
		"key": cache_key,
		"tier": quality_tier,
		"backend": backend,
		"method": rendering_method,
		"shd_ov": shadows_override,
		"omni_ov": omni_override,
		"msaa": msaa_3d,
		"roots": root_tags,
		"cams": cam_tags,
		"scenes": scene_tags,
	}
	return JSON.stringify(parts)


static func cache_file_path(cache_dir: String, fingerprint: String) -> String:
	var dir_clean := cache_dir.strip_edges().trim_suffix("/")
	var digest := fingerprint.sha256_text().substr(0, 16)
	return "%s/plan_%s.json" % [dir_clean, digest]


static func _parse_tracked_lights(raw: Variant) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not raw is Array:
		return out
	for item: Variant in raw:
		if not item is Dictionary:
			return []
		var entry: Dictionary = item
		if not entry.has("r") or not entry.has("p"):
			return []
		if not ProxySpec._is_integral(entry["r"]) or typeof(entry["p"]) != TYPE_STRING:
			return []
		out.append({"r": int(entry["r"]), "p": str(entry["p"])})
	return out


static func load_cached_plan(
		cache_dir: String,
		fingerprint: String,
		roots: Array[Node],
		rd_backend: bool,
		shadows_override: int,
		omni_override: int,
) -> Plan:
	if not is_valid_cache_dir(cache_dir) or fingerprint.is_empty():
		return null
	var path := cache_file_path(cache_dir, fingerprint)
	if not FileAccess.file_exists(path):
		return null
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return null
	var text := file.get_as_text()
	file.close()
	var json := JSON.new()
	if json.parse(text) != OK:
		return null
	var parsed: Variant = json.data
	if not parsed is Dictionary:
		return null
	var root: Dictionary = parsed
	var required_top := [
		"schema_version", "fingerprint", "backend", "shadows_enabled",
		"omni_enabled", "msaa_3d", "must_warm", "deferred",
		"tracked_dir_lights", "tracked_omni_lights", "root_child_counts",
	]
	for req: String in required_top:
		if not root.has(req):
			return null
	if not ProxySpec._is_integral(root["schema_version"]) or int(root["schema_version"]) != CACHE_SCHEMA_VERSION:
		return null
	if typeof(root["fingerprint"]) != TYPE_STRING or str(root["fingerprint"]) != fingerprint:
		return null
	if typeof(root["backend"]) != TYPE_STRING or (str(root["backend"]) != "rd" and str(root["backend"]) != "gles3"):
		return null
	if str(root["backend"]) != ("rd" if rd_backend else "gles3"):
		return null
	if typeof(root["shadows_enabled"]) != TYPE_BOOL or typeof(root["omni_enabled"]) != TYPE_BOOL:
		return null
	if not ProxySpec._is_integral(root["msaa_3d"]):
		return null
	var must_raw: Variant = root["must_warm"]
	var deferred_raw: Variant = root["deferred"]
	var dir_raw: Variant = root["tracked_dir_lights"]
	var omni_raw: Variant = root["tracked_omni_lights"]
	var counts_raw: Variant = root["root_child_counts"]
	if not must_raw is Array or not deferred_raw is Array or not dir_raw is Array or not omni_raw is Array or not counts_raw is Array:
		return null
	var cached_counts: Array[int] = []
	for c_item: Variant in counts_raw:
		if not ProxySpec._is_integral(c_item):
			return null
		cached_counts.append(int(c_item))
	var tracked_dir := _parse_tracked_lights(dir_raw)
	if tracked_dir.size() != (dir_raw as Array).size():
		return null
	var tracked_omni := _parse_tracked_lights(omni_raw)
	if tracked_omni.size() != (omni_raw as Array).size():
		return null

	var cached_shadows: bool = root["shadows_enabled"]
	var cached_omni: bool = root["omni_enabled"]
	var needs_auto_lights := shadows_override == -1 or (not rd_backend and omni_override == -1)
	if needs_auto_lights:
		if cached_counts != _root_child_counts(roots):
			return null
		if _cached_fingerprint_root_epochs.has(fingerprint):
			var expected_epochs: Dictionary = _cached_fingerprint_root_epochs[fingerprint]
			for root_node: Node in roots:
				if not is_instance_valid(root_node):
					continue
				var rid := root_node.get_instance_id()
				if not expected_epochs.has(rid) or int(_watched_root_epochs.get(rid, 0)) != int(expected_epochs[rid]):
					return null
		elif not _verify_unwatched_lights(roots, tracked_dir, tracked_omni, rd_backend, shadows_override, omni_override):
			return null
	var light_check := _resolve_tracked_lights(roots, tracked_dir, tracked_omni, rd_backend, shadows_override, omni_override)
	if not bool(light_check["valid"]):
		return null
	if bool(light_check["shadows_enabled"]) != cached_shadows or bool(light_check["omni_enabled"]) != cached_omni:
		return null

	var plan := Plan.new()
	plan.fingerprint = fingerprint
	plan.backend = str(root["backend"])
	plan.shadows_enabled = cached_shadows
	plan.omni_enabled = cached_omni
	plan.msaa_3d = int(root["msaa_3d"])
	plan.cache_hit = true
	plan.tracked_dir_lights = tracked_dir
	plan.tracked_omni_lights = tracked_omni
	plan.root_child_counts = cached_counts
	plan.scanned_geometry_count = int(root.get("scanned_geometry_count", 0)) if ProxySpec._is_integral(root.get("scanned_geometry_count", 0)) else 0
	plan.in_frustum_geometry_count = int(root.get("in_frustum_geometry_count", 0)) if ProxySpec._is_integral(root.get("in_frustum_geometry_count", 0)) else 0
	plan.out_of_frustum_geometry_count = int(root.get("out_of_frustum_geometry_count", 0)) if ProxySpec._is_integral(root.get("out_of_frustum_geometry_count", 0)) else 0
	for item: Variant in must_raw:
		var spec := proxy_spec_from_dict(item, rd_backend, cached_shadows)
		if spec == null:
			return null
		plan.must_warm.append(spec)
	for item: Variant in deferred_raw:
		var spec := proxy_spec_from_dict(item, rd_backend, cached_shadows)
		if spec == null:
			return null
		plan.deferred.append(spec)
	return plan


static func save_cached_plan(cache_dir: String, plan: Plan) -> bool:
	if plan == null or not is_valid_cache_dir(cache_dir) or plan.fingerprint.is_empty():
		return false
	var dir_clean := cache_dir.strip_edges().trim_suffix("/")
	var mk_err := DirAccess.make_dir_recursive_absolute(dir_clean)
	if mk_err != OK and mk_err != ERR_ALREADY_EXISTS:
		return false
	var must_out: Array[Dictionary] = []
	for spec: ProxySpec in plan.must_warm:
		if spec.is_serializable():
			must_out.append(spec.to_dict())
	var deferred_out: Array[Dictionary] = []
	for spec: ProxySpec in plan.deferred:
		if spec.is_serializable():
			deferred_out.append(spec.to_dict())
	var payload: Dictionary = {
		"schema_version": CACHE_SCHEMA_VERSION,
		"saved_unix": int(Time.get_unix_time_from_system()),
		"fingerprint": plan.fingerprint,
		"backend": plan.backend,
		"shadows_enabled": plan.shadows_enabled,
		"omni_enabled": plan.omni_enabled,
		"msaa_3d": plan.msaa_3d,
		"tracked_dir_lights": plan.tracked_dir_lights,
		"tracked_omni_lights": plan.tracked_omni_lights,
		"root_child_counts": plan.root_child_counts,
		"scanned_geometry_count": plan.scanned_geometry_count,
		"in_frustum_geometry_count": plan.in_frustum_geometry_count,
		"out_of_frustum_geometry_count": plan.out_of_frustum_geometry_count,
		"must_warm": must_out,
		"deferred": deferred_out,
	}
	var path := cache_file_path(dir_clean, plan.fingerprint)
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(payload))
	file.flush()
	file.close()
	_prune_cache_dir(dir_clean, path.get_file())
	return true


static func clear_cache_dir(cache_dir: String) -> void:
	if not is_valid_cache_dir(cache_dir):
		return
	var dir_clean := cache_dir.strip_edges().trim_suffix("/")
	var dir := DirAccess.open(dir_clean)
	if dir == null:
		return
	dir.list_dir_begin()
	var fname := dir.get_next()
	while not fname.is_empty():
		if not dir.current_is_dir() and fname.begins_with("plan_") and fname.ends_with(".json"):
			dir.remove(fname)
		fname = dir.get_next()
	dir.list_dir_end()


static func _prune_cache_dir(dir_clean: String, keep_name: String) -> void:
	var dir := DirAccess.open(dir_clean)
	if dir == null:
		return
	var entries: Array[Dictionary] = []
	dir.list_dir_begin()
	var fname := dir.get_next()
	while not fname.is_empty():
		if not dir.current_is_dir() and fname.begins_with("plan_") and fname.ends_with(".json"):
			var full := "%s/%s" % [dir_clean, fname]
			var mtime := FileAccess.get_modified_time(full)
			entries.append({"name": fname, "mtime": mtime})
		fname = dir.get_next()
	dir.list_dir_end()
	if entries.size() <= MAX_CACHE_FILES:
		return
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var a_keep := str(a["name"]) == keep_name
		var b_keep := str(b["name"]) == keep_name
		if a_keep != b_keep:
			return a_keep
		return int(a["mtime"]) > int(b["mtime"])
	)
	for i: int in range(MAX_CACHE_FILES, entries.size()):
		var victim: String = str(entries[i]["name"])
		dir.remove(victim)


static func in_frustum(box: AABB, planes: Array[Plane]) -> bool:
	if planes.is_empty():
		return true
	var center := box.get_center()
	var half := box.size * 0.5
	for plane: Plane in planes:
		if plane.distance_to(center) > plane.normal.abs().dot(half):
			return false
	return true


static func _extract_camera_views(cameras: Array[Camera3D]) -> Array[Dictionary]:
	var views: Array[Dictionary] = []
	for cam: Camera3D in cameras:
		if not is_instance_valid(cam):
			continue
		var planes: Array[Plane] = cam.get_frustum()
		if planes.is_empty():
			continue
		views.append({"mask": cam.cull_mask, "planes": planes})
	return views


static func _node_in_views(node: GeometryInstance3D, views: Array[Dictionary]) -> bool:
	if views.is_empty():
		return true
	var local_aabb := node.get_aabb()
	var world_box := node.global_transform * local_aabb if node.is_inside_tree() else node.transform * local_aabb
	for view: Dictionary in views:
		var mask: int = int(view["mask"])
		var planes: Array[Plane] = view["planes"]
		if (node.layers & mask) != 0 and in_frustum(world_box, planes):
			return true
	return false


static func material_is_shadow_sensitive(mat: Material) -> bool:
	if mat == null:
		return true
	if mat is BaseMaterial3D:
		var bm := mat as BaseMaterial3D
		if bm.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED:
			return false
		if bm.get_flag(BaseMaterial3D.FLAG_DONT_RECEIVE_SHADOWS):
			return false
		return true
	if mat is ShaderMaterial:
		var sh := (mat as ShaderMaterial).shader
		if sh == null:
			return false
		var code := sh.code
		if code.contains("unshaded") or code.contains("shadows_disabled"):
			return false
		return true
	return true


static func _extract_base_fields(bm: BaseMaterial3D, _rd_backend: bool) -> Dictionary:
	# BaseMaterial3D::_update_shader() hashes the full MaterialKey on both RD and GLES3
	# to allocate distinct Shader RIDs, so both backends preserve all MaterialKey fields.
	var fmask := 0
	for i: int in range(BaseMaterial3D.FEATURE_MAX):
		if bm.get_feature(i):
			fmask |= (1 << i)
	var flmask := 0
	for i: int in range(BaseMaterial3D.FLAG_MAX):
		if bm.get_flag(i):
			flmask |= (1 << i)
	return {
		"is_orm": bm is ORMMaterial3D,
		"dont_receive_shadows": bm.get_flag(BaseMaterial3D.FLAG_DONT_RECEIVE_SHADOWS),
		"blend_mode": bm.blend_mode,
		"depth_draw_mode": bm.depth_draw_mode,
		"depth_test": bm.depth_test,
		"cull_mode": bm.cull_mode,
		"transparency": bm.transparency,
		"shading_mode": bm.shading_mode,
		"billboard_mode": bm.billboard_mode,
		"alpha_antialiasing_mode": bm.alpha_antialiasing_mode,
		"stencil_mode": bm.stencil_mode,
		"stencil_flags": bm.stencil_flags,
		"stencil_compare": bm.stencil_compare,
		"stencil_reference": bm.stencil_reference,
		"texture_filter": bm.texture_filter,
		"roughness_texture_channel": bm.roughness_texture_channel,
		"detail_uv_layer": bm.detail_uv_layer,
		"detail_blend_mode": bm.detail_blend_mode,
		"diffuse_mode": bm.diffuse_mode,
		"specular_mode": bm.specular_mode,
		"grow": bm.grow,
		"proximity_fade_enabled": bm.proximity_fade_enabled,
		"distance_fade_mode": bm.distance_fade_mode,
		"emission_operator": bm.emission_operator,
		"heightmap_deep_parallax": bm.heightmap_deep_parallax,
		"feature_mask": fmask,
		"flag_mask": flmask,
	}


static func build_base_material_from_fields(fields: Dictionary, _rd_backend: bool) -> BaseMaterial3D:
	var bm: BaseMaterial3D = ORMMaterial3D.new() if bool(fields.get("is_orm", false)) else StandardMaterial3D.new()
	bm.blend_mode = int(fields.get("blend_mode", BaseMaterial3D.BLEND_MODE_MIX)) as BaseMaterial3D.BlendMode
	bm.depth_draw_mode = int(fields.get("depth_draw_mode", BaseMaterial3D.DEPTH_DRAW_OPAQUE_ONLY)) as BaseMaterial3D.DepthDrawMode
	bm.depth_test = int(fields.get("depth_test", BaseMaterial3D.DEPTH_TEST_DEFAULT)) as BaseMaterial3D.DepthTest
	bm.cull_mode = int(fields.get("cull_mode", BaseMaterial3D.CULL_BACK)) as BaseMaterial3D.CullMode
	bm.transparency = int(fields.get("transparency", BaseMaterial3D.TRANSPARENCY_DISABLED)) as BaseMaterial3D.Transparency
	bm.shading_mode = int(fields.get("shading_mode", BaseMaterial3D.SHADING_MODE_PER_PIXEL)) as BaseMaterial3D.ShadingMode
	bm.billboard_mode = int(fields.get("billboard_mode", BaseMaterial3D.BILLBOARD_DISABLED)) as BaseMaterial3D.BillboardMode
	bm.alpha_antialiasing_mode = int(fields.get("alpha_antialiasing_mode", BaseMaterial3D.ALPHA_ANTIALIASING_OFF)) as BaseMaterial3D.AlphaAntiAliasing
	bm.stencil_mode = int(fields.get("stencil_mode", BaseMaterial3D.STENCIL_MODE_DISABLED)) as BaseMaterial3D.StencilMode
	bm.stencil_flags = int(fields.get("stencil_flags", 0))
	bm.stencil_compare = int(fields.get("stencil_compare", BaseMaterial3D.STENCIL_COMPARE_ALWAYS)) as BaseMaterial3D.StencilCompare
	bm.stencil_reference = int(fields.get("stencil_reference", 0))
	bm.texture_filter = int(fields.get("texture_filter", BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS)) as BaseMaterial3D.TextureFilter
	bm.roughness_texture_channel = int(fields.get("roughness_texture_channel", BaseMaterial3D.TEXTURE_CHANNEL_RED)) as BaseMaterial3D.TextureChannel
	bm.detail_uv_layer = int(fields.get("detail_uv_layer", BaseMaterial3D.DETAIL_UV_1)) as BaseMaterial3D.DetailUV
	bm.detail_blend_mode = int(fields.get("detail_blend_mode", BaseMaterial3D.BLEND_MODE_MIX)) as BaseMaterial3D.BlendMode
	bm.diffuse_mode = int(fields.get("diffuse_mode", BaseMaterial3D.DIFFUSE_BURLEY)) as BaseMaterial3D.DiffuseMode
	bm.specular_mode = int(fields.get("specular_mode", BaseMaterial3D.SPECULAR_SCHLICK_GGX)) as BaseMaterial3D.SpecularMode
	bm.grow = bool(fields.get("grow", false))
	bm.proximity_fade_enabled = bool(fields.get("proximity_fade_enabled", false))
	bm.distance_fade_mode = int(fields.get("distance_fade_mode", BaseMaterial3D.DISTANCE_FADE_DISABLED)) as BaseMaterial3D.DistanceFadeMode
	bm.emission_operator = int(fields.get("emission_operator", BaseMaterial3D.EMISSION_OP_ADD)) as BaseMaterial3D.EmissionOperator
	bm.heightmap_deep_parallax = bool(fields.get("heightmap_deep_parallax", false))
	var fmask: int = int(fields.get("feature_mask", 0))
	for i: int in range(BaseMaterial3D.FEATURE_MAX):
		bm.set_feature(i as BaseMaterial3D.Feature, (fmask & (1 << i)) != 0)
	var flmask: int = int(fields.get("flag_mask", 0))
	for i: int in range(BaseMaterial3D.FLAG_MAX):
		bm.set_flag(i as BaseMaterial3D.Flags, (flmask & (1 << i)) != 0)
	if bool(fields.get("dont_receive_shadows", false)):
		bm.set_flag(BaseMaterial3D.FLAG_DONT_RECEIVE_SHADOWS, true)
	bm.next_pass = null
	return bm


static func clone_texture_free_base_material(bm: BaseMaterial3D, rd_backend: bool) -> BaseMaterial3D:
	if bm == null:
		return null
	_test_base_material_clone_count += 1
	return build_base_material_from_fields(_extract_base_fields(bm, rd_backend), rd_backend)


static func material_signature(mat: Material, rd_backend: bool) -> String:
	if mat == null:
		return "BM_DEFAULT"
	if mat is ShaderMaterial:
		var sm := mat as ShaderMaterial
		if sm.shader == null:
			return "SM_EMPTY"
		var path := sm.shader.resource_path
		if path.begins_with("res://"):
			return "SM:" + path
		return "SM_RID:%d" % sm.shader.get_rid().get_id()
	if mat is BaseMaterial3D:
		var bm := mat as BaseMaterial3D
		var fmask := 0
		for i: int in range(BaseMaterial3D.FEATURE_MAX):
			if bm.get_feature(i):
				fmask |= (1 << i)
		var flmask := 0
		for i: int in range(BaseMaterial3D.FLAG_MAX):
			if bm.get_flag(i):
				flmask |= (1 << i)
		var prefix := "RD_BM" if rd_backend else "GL_BM"
		return "%s:%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d" % [
			prefix,
			bm.blend_mode,
			bm.depth_draw_mode,
			bm.depth_test,
			bm.cull_mode,
			bm.texture_filter,
			bm.transparency,
			bm.shading_mode,
			bm.roughness_texture_channel,
			bm.detail_uv_layer,
			bm.detail_blend_mode,
			bm.diffuse_mode,
			bm.specular_mode,
			bm.billboard_mode,
			1 if bm.grow else 0,
			1 if bm.proximity_fade_enabled else 0,
			bm.distance_fade_mode,
			bm.emission_operator,
			bm.alpha_antialiasing_mode,
			1 if bm.heightmap_deep_parallax else 0,
			1 if bm is ORMMaterial3D else 0,
			bm.stencil_mode,
			bm.stencil_flags,
			bm.stencil_compare,
			bm.stencil_reference,
			fmask,
			flmask,
		]
	return "MAT_DEFAULT"


static func build_proxy_key(
		sig: String,
		rd_backend: bool,
		instanced: bool,
		skinned: bool,
		cast_shadow: int,
		shadow_sensitive: bool,
		shadows_enabled: bool,
		with_omni: bool,
) -> String:
	var shadow_cast_flag := 1 if cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF else 0
	if rd_backend:
		var shd_flag := 1 if (shadows_enabled and shadow_sensitive) else 0
		return "RD|%s|i=%d|sk=%d|cs=%d|sh=%d" % [sig, 1 if instanced else 0, 1 if skinned else 0, shadow_cast_flag, shd_flag]
	var omni_flag := 1 if with_omni else 0
	if shadow_sensitive:
		return "GL|%s|i=%d|cs=%d|o=%d|sh=%d" % [sig, 1 if instanced else 0, shadow_cast_flag, omni_flag, 1 if shadows_enabled else 0]
	return "GL|%s|i=%d|cs=%d|o=%d" % [sig, 1 if instanced else 0, shadow_cast_flag, omni_flag]


static func environment_signature(env: Environment) -> String:
	if env == null:
		return "0"
	var sky_tag := "0"
	if env.sky != null:
		if env.sky.sky_material is ShaderMaterial:
			var sm := env.sky.sky_material as ShaderMaterial
			if sm.shader != null:
				sky_tag = sm.shader.resource_path if sm.shader.resource_path.begins_with("res://") else ("R%d" % sm.shader.get_rid().get_id())
			else:
				sky_tag = "1"
		elif env.sky.sky_material != null:
			sky_tag = env.sky.sky_material.get_class()
		else:
			sky_tag = "1"
	return "bg%d|sky=%s|f%d.%d|vf%d|gl%d|tm%d|gi%d|ao%d|il%d|sr%d|aj%d" % [
		env.background_mode,
		sky_tag,
		1 if env.fog_enabled else 0,
		env.fog_mode,
		1 if env.volumetric_fog_enabled else 0,
		1 if env.glow_enabled else 0,
		env.tonemap_mode,
		1 if env.sdfgi_enabled else 0,
		1 if env.ssao_enabled else 0,
		1 if env.ssil_enabled else 0,
		1 if env.ssr_enabled else 0,
		1 if env.adjustment_enabled else 0,
	]


static func render_context_signature(
		env: Environment,
		msaa_3d: int,
		is_scaled: bool,
		shadows_enabled: bool,
		msaa_2d: int = int(Viewport.MSAA_DISABLED),
		use_hdr_2d: bool = false,
		screen_space_aa: int = int(Viewport.SCREEN_SPACE_AA_DISABLED),
		scaling_3d_mode: int = int(Viewport.SCALING_3D_MODE_BILINEAR),
		use_debanding: bool = false,
) -> String:
	return "m%d|m2=%d|hdr=%d|aa=%d|sm=%d|db=%d|sc%d|sh%d|e=%s" % [
		msaa_3d,
		msaa_2d,
		1 if use_hdr_2d else 0,
		screen_space_aa,
		scaling_3d_mode,
		1 if use_debanding else 0,
		1 if is_scaled else 0,
		1 if shadows_enabled else 0,
		environment_signature(env),
	]


static func build_item_key(
		sig: String,
		rd_backend: bool,
		kind: StringName,
		cast_shadow: int,
		shadow_sensitive: bool,
		shadows_enabled: bool,
		light_combo: int,
		mesh_tag: String = "",
		extra_tag: String = "",
		ctx_sig: String = "",
		vertex_format_mask: int = 0,
		use_colors: bool = false,
		use_custom_data: bool = false,
) -> String:
	var eff_combo := 0 if rd_backend else (light_combo & 3)
	var eff_cs := 0
	if cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
		eff_cs = 3
	elif cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
		eff_cs = 1
	var is_standard_kind := kind == &"mesh" or kind == &"multimesh" or (rd_backend and kind == &"skinned")
	var base := ""
	if is_standard_kind and (not use_colors) and (not use_custom_data) and (eff_combo == 0 or eff_combo == 1) and eff_cs != 3 and mesh_tag.is_empty() and extra_tag.is_empty():
		base = build_proxy_key(
				sig,
				rd_backend,
				kind == &"multimesh",
				kind == &"skinned",
				cast_shadow,
				shadow_sensitive,
				shadows_enabled,
				eff_combo == 1,
		)
	else:
		var shd_flag := 1 if (shadows_enabled and shadow_sensitive) else 0
		var prefix := "RD" if rd_backend else "GL"
		base = "%s|%s|k=%s|cs=%d|lc=%d|sh=%d" % [prefix, sig, str(kind), eff_cs, eff_combo, shd_flag]
		if use_colors:
			base += "|uc=1"
		if use_custom_data:
			base += "|ud=1"
		if not mesh_tag.is_empty():
			base += "|m=" + mesh_tag
		if not extra_tag.is_empty():
			base += "|n=" + extra_tag
	if rd_backend and vertex_format_mask != 0:
		base += "|vf=%d" % vertex_format_mask
	if not ctx_sig.is_empty():
		base += "|ctx=" + ctx_sig
	return base


static func materialize_proxy_material(spec: ProxySpec, rd_backend: bool) -> Material:
	if spec == null:
		return null
	if spec.material_ref != null:
		return spec.material_ref
	if spec.kind == "shader":
		var sh: Shader = spec.shader_ref
		if sh == null and spec.shader_path.begins_with("res://") and ResourceLoader.exists(spec.shader_path):
			var loaded: Resource = load(spec.shader_path)
			if loaded is Shader:
				sh = loaded as Shader
				spec.shader_ref = sh
		if sh == null:
			return null
		var sm := ShaderMaterial.new()
		sm.shader = sh
		spec.material_ref = sm
		return sm
	if spec.kind == "default":
		var def_mat := StandardMaterial3D.new()
		spec.material_ref = def_mat
		return def_mat
	if spec.kind == "base":
		if not ProxySpec._valid_base_fields(spec.base_fields, rd_backend):
			return null
		var bm := build_base_material_from_fields(spec.base_fields, rd_backend)
		spec.material_ref = bm
		return bm
	return null


static func _make_2d_proxy_material(
		shaded: bool,
		transparency: BaseMaterial3D.Transparency,
		double_sided: bool,
		billboard: BaseMaterial3D.BillboardMode,
		msdf: bool,
		no_depth_test: bool,
		fixed_size: bool,
		tex_filter: BaseMaterial3D.TextureFilter,
		alpha_aa: BaseMaterial3D.AlphaAntiAliasing,
) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL if shaded else BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = transparency
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED if double_sided else BaseMaterial3D.CULL_BACK
	mat.set_flag(BaseMaterial3D.FLAG_SRGB_VERTEX_COLOR, true)
	mat.set_flag(BaseMaterial3D.FLAG_ALBEDO_FROM_VERTEX_COLOR, true)
	mat.set_flag(BaseMaterial3D.FLAG_ALBEDO_TEXTURE_MSDF, msdf)
	mat.set_flag(BaseMaterial3D.FLAG_DISABLE_DEPTH_TEST, no_depth_test)
	mat.set_flag(BaseMaterial3D.FLAG_FIXED_SIZE, fixed_size)
	mat.alpha_antialiasing_mode = alpha_aa
	mat.texture_filter = tex_filter
	if billboard == BaseMaterial3D.BILLBOARD_ENABLED or billboard == BaseMaterial3D.BILLBOARD_FIXED_Y:
		mat.set_flag(BaseMaterial3D.FLAG_BILLBOARD_KEEP_SCALE, true)
		mat.billboard_mode = billboard
	mat.next_pass = null
	return mat


static func _font_uses_msdf(font: Font) -> bool:
	var cur: Font = font
	var guard := 0
	while cur != null and guard < 4:
		if cur is FontFile:
			return (cur as FontFile).multichannel_signed_distance_field
		if cur is FontVariation:
			cur = (cur as FontVariation).base_font
		else:
			break
		guard += 1
	return false


static func _make_label3d_material(lbl: Label3D) -> StandardMaterial3D:
	var trans: BaseMaterial3D.Transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	match lbl.alpha_cut:
		Label3D.ALPHA_CUT_DISCARD:
			trans = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		Label3D.ALPHA_CUT_OPAQUE_PREPASS:
			trans = BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
		Label3D.ALPHA_CUT_HASH:
			trans = BaseMaterial3D.TRANSPARENCY_ALPHA_HASH
	return _make_2d_proxy_material(
			lbl.shaded,
			trans,
			lbl.double_sided,
			lbl.billboard,
			_font_uses_msdf(lbl.font),
			lbl.no_depth_test,
			lbl.fixed_size,
			lbl.texture_filter,
			lbl.alpha_antialiasing_mode,
	)


static func _make_sprite3d_material(sp: SpriteBase3D) -> StandardMaterial3D:
	var trans: BaseMaterial3D.Transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
	if sp.transparent:
		match sp.alpha_cut:
			SpriteBase3D.ALPHA_CUT_DISCARD:
				trans = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			SpriteBase3D.ALPHA_CUT_OPAQUE_PREPASS:
				trans = BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
			SpriteBase3D.ALPHA_CUT_HASH:
				trans = BaseMaterial3D.TRANSPARENCY_ALPHA_HASH
			_:
				trans = BaseMaterial3D.TRANSPARENCY_ALPHA
	return _make_2d_proxy_material(
			sp.shaded,
			trans,
			sp.double_sided,
			sp.billboard,
			false,
			sp.no_depth_test,
			sp.fixed_size,
			sp.texture_filter,
			sp.alpha_antialiasing_mode,
	)


static func _append_material_chain(
		mat: Material,
		target: Array[ProxySpec],
		seen: Dictionary,
		rd_backend: bool,
		shadows_enabled: bool,
		omni_enabled: bool,
		instanced: bool,
		skinned: bool,
		use_colors: bool,
		use_custom_data: bool,
		cast_shadow: int,
) -> void:
	var cur: Material = mat
	var depth := 0
	var visited_ids: Dictionary = {}
	while depth < MAX_NEXT_PASS_DEPTH:
		if cur != null:
			var mid := cur.get_instance_id()
			if visited_ids.has(mid):
				break
			visited_ids[mid] = true
		var effective_mat: Material = cur
		if effective_mat == null and depth == 0:
			effective_mat = StandardMaterial3D.new()
		if effective_mat == null:
			break
		_append_single_material(
				effective_mat,
				target,
				seen,
				rd_backend,
				shadows_enabled,
				omni_enabled,
				instanced,
				skinned,
				use_colors,
				use_custom_data,
				cast_shadow,
		)
		if cur == null:
			break
		cur = cur.next_pass
		depth += 1


static func _append_single_material(
		mat: Material,
		target: Array[ProxySpec],
		seen: Dictionary,
		rd_backend: bool,
		shadows_enabled: bool,
		omni_enabled: bool,
		instanced: bool,
		skinned: bool,
		use_colors: bool,
		use_custom_data: bool,
		cast_shadow: int,
) -> void:
	var shadow_sensitive := material_is_shadow_sensitive(mat)
	var sig := material_signature(mat, rd_backend)
	if sig == "SM_EMPTY":
		return
	var omni_modes: Array[bool] = [false]
	if omni_enabled and not rd_backend:
		omni_modes.append(true)
	for with_omni: bool in omni_modes:
		var key := build_proxy_key(
				sig,
				rd_backend,
				instanced,
				skinned,
				cast_shadow,
				shadow_sensitive,
				shadows_enabled,
				with_omni,
		)
		if seen.has(key):
			continue
		seen[key] = true
		var spec := ProxySpec.new()
		spec.key = key
		spec.instanced = instanced
		spec.skinned = skinned
		spec.use_colors = use_colors
		spec.use_custom_data = use_custom_data
		spec.cast_shadow = cast_shadow
		spec.shadow_sensitive = shadow_sensitive
		spec.with_omni = with_omni
		if mat is ShaderMaterial:
			var sm := mat as ShaderMaterial
			spec.kind = "shader"
			spec.shader_ref = sm.shader
			spec.shader_path = sm.shader.resource_path if sm.shader != null else ""
		elif mat is BaseMaterial3D:
			spec.kind = "base"
			spec.base_fields = _extract_base_fields(mat as BaseMaterial3D, rd_backend)
		else:
			spec.kind = "default"
			spec.base_fields = {}
		target.append(spec)


static func _append_geometry_node(
		node: GeometryInstance3D,
		target: Array[ProxySpec],
		seen: Dictionary,
		rd_backend: bool,
		shadows_enabled: bool,
		omni_enabled: bool,
) -> void:
	var cast_shadow := node.cast_shadow
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh == null:
			return
		var skinned := not mi.skeleton.is_empty() and mi.skin != null
		if mi.material_override != null:
			_append_material_chain(mi.material_override, target, seen, rd_backend, shadows_enabled, omni_enabled, false, skinned, false, false, cast_shadow)
			return
		var surface_count := mi.mesh.get_surface_count()
		for s: int in range(surface_count):
			var mat := mi.get_active_material(s)
			_append_material_chain(mat, target, seen, rd_backend, shadows_enabled, omni_enabled, false, skinned, false, false, cast_shadow)
		return
	if node is MultiMeshInstance3D:
		var mmi := node as MultiMeshInstance3D
		if mmi.multimesh == null or mmi.multimesh.mesh == null:
			return
		var mesh := mmi.multimesh.mesh
		var use_colors := mmi.multimesh.use_colors
		var use_custom := mmi.multimesh.use_custom_data
		if mmi.material_override != null:
			_append_material_chain(mmi.material_override, target, seen, rd_backend, shadows_enabled, omni_enabled, true, false, use_colors, use_custom, cast_shadow)
			return
		for s: int in range(mesh.get_surface_count()):
			var mat := mesh.surface_get_material(s)
			_append_material_chain(mat, target, seen, rd_backend, shadows_enabled, omni_enabled, true, false, use_colors, use_custom, cast_shadow)
		return
	if node is CPUParticles3D:
		var cpu := node as CPUParticles3D
		if cpu.material_override != null:
			_append_material_chain(cpu.material_override, target, seen, rd_backend, shadows_enabled, omni_enabled, true, false, true, false, cast_shadow)
			return
		if cpu.mesh != null:
			for s: int in range(cpu.mesh.get_surface_count()):
				_append_material_chain(cpu.mesh.surface_get_material(s), target, seen, rd_backend, shadows_enabled, omni_enabled, true, false, true, false, cast_shadow)
		return
	if node is GPUParticles3D:
		var gpu := node as GPUParticles3D
		if gpu.material_override != null:
			_append_material_chain(gpu.material_override, target, seen, rd_backend, shadows_enabled, omni_enabled, true, false, false, false, cast_shadow)
			return
		for p: int in range(gpu.draw_passes):
			var pass_mesh := gpu.get_draw_pass_mesh(p)
			if pass_mesh != null:
				for s: int in range(pass_mesh.get_surface_count()):
					_append_material_chain(pass_mesh.surface_get_material(s), target, seen, rd_backend, shadows_enabled, omni_enabled, true, false, false, false, cast_shadow)
		return
	if node is Label3D:
		var lbl_mat := _make_label3d_material(node as Label3D)
		_append_material_chain(lbl_mat, target, seen, rd_backend, shadows_enabled, omni_enabled, false, false, false, false, cast_shadow)
		return
	if node is SpriteBase3D:
		var sp_mat := _make_sprite3d_material(node as SpriteBase3D)
		_append_material_chain(sp_mat, target, seen, rd_backend, shadows_enabled, omni_enabled, false, false, false, false, cast_shadow)
		return
	if node.material_override != null:
		_append_material_chain(node.material_override, target, seen, rd_backend, shadows_enabled, omni_enabled, false, false, false, false, cast_shadow)


static func group_by_lighting_mode(specs: Array[ProxySpec], rd_backend: bool) -> Array[ProxySpec]:
	if rd_backend or specs.size() <= 1:
		return specs
	var base_pass: Array[ProxySpec] = []
	var omni_pass: Array[ProxySpec] = []
	for spec: ProxySpec in specs:
		if spec.with_omni:
			omni_pass.append(spec)
		else:
			base_pass.append(spec)
	base_pass.append_array(omni_pass)
	return base_pass


static func append_live_extras(
		plan: Plan,
		extra_materials: Array[Material],
		extra_shaders: Array[Shader],
		inline_extra_scenes: Array[PackedScene],
		rd_backend: bool,
) -> void:
	if plan == null:
		return
	var seen: Dictionary = {}
	for spec: ProxySpec in plan.must_warm:
		seen[spec.key] = true
	for packed: PackedScene in inline_extra_scenes:
		_append_packed_scene(packed, plan.must_warm, seen, rd_backend, plan.shadows_enabled, plan.omni_enabled)
	for mat: Material in extra_materials:
		if mat == null:
			continue
		_append_material_chain(
				mat,
				plan.must_warm,
				seen,
				rd_backend,
				plan.shadows_enabled,
				plan.omni_enabled,
				false,
				false,
				false,
				false,
				GeometryInstance3D.SHADOW_CASTING_SETTING_ON,
		)
	for sh: Shader in extra_shaders:
		if sh == null:
			continue
		var sm := ShaderMaterial.new()
		sm.shader = sh
		_append_single_material(
				sm,
				plan.must_warm,
				seen,
				rd_backend,
				plan.shadows_enabled,
				plan.omni_enabled,
				false,
				false,
				false,
				false,
				GeometryInstance3D.SHADOW_CASTING_SETTING_ON,
		)
	var pruned_deferred: Array[ProxySpec] = []
	for spec: ProxySpec in plan.deferred:
		if not seen.has(spec.key):
			pruned_deferred.append(spec)
	plan.must_warm = group_by_lighting_mode(plan.must_warm, rd_backend)
	plan.deferred = group_by_lighting_mode(pruned_deferred, rd_backend)


static func extract_dependency_path(raw_dep: String) -> String:
	var slice_count := raw_dep.get_slice_count("::")
	var dep_path := raw_dep.get_slice("::", slice_count - 1).strip_edges()
	if dep_path.begins_with("uid://"):
		var uid := ResourceUID.text_to_id(dep_path)
		if uid != ResourceUID.INVALID_ID and ResourceUID.has_id(uid):
			dep_path = ResourceUID.get_id_path(uid)
	return dep_path


static func _append_packed_scene(
		packed: PackedScene,
		target: Array[ProxySpec],
		seen: Dictionary,
		rd_backend: bool,
		shadows_enabled: bool,
		omni_enabled: bool,
) -> void:
	if packed == null:
		return
	var state := packed.get_state()
	if state != null:
		for node_idx: int in range(state.get_node_count()):
			var node_type: String = str(state.get_node_type(node_idx))
			var instanced := node_type == "MultiMeshInstance3D" or node_type == "CPUParticles3D" or node_type == "GPUParticles3D"
			var prop_count := state.get_node_property_count(node_idx)
			for p: int in range(prop_count):
				var val: Variant = state.get_node_property_value(node_idx, p)
				if val is Material:
					_append_material_chain(val as Material, target, seen, rd_backend, shadows_enabled, omni_enabled, instanced, false, false, false, GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
				elif val is Shader:
					var sm := ShaderMaterial.new()
					sm.shader = val as Shader
					_append_single_material(sm, target, seen, rd_backend, shadows_enabled, omni_enabled, instanced, false, false, false, GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
				elif val is Mesh:
					var mesh := val as Mesh
					for s: int in range(mesh.get_surface_count()):
						var smat := mesh.surface_get_material(s)
						if smat != null:
							_append_material_chain(smat, target, seen, rd_backend, shadows_enabled, omni_enabled, instanced, false, false, false, GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
				elif val is MultiMesh:
					var mm := val as MultiMesh
					if mm.mesh != null:
						for s: int in range(mm.mesh.get_surface_count()):
							var mmat := mm.mesh.surface_get_material(s)
							if mmat != null:
								_append_material_chain(mmat, target, seen, rd_backend, shadows_enabled, omni_enabled, true, false, mm.use_colors, mm.use_custom_data, GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
	var scene_path := packed.resource_path
	if scene_path.begins_with("res://"):
		_collect_resource_dependencies(scene_path, target, seen, rd_backend, shadows_enabled, omni_enabled, {}, 0)


static func _collect_resource_dependencies(
		res_path: String,
		target: Array[ProxySpec],
		seen: Dictionary,
		rd_backend: bool,
		shadows_enabled: bool,
		omni_enabled: bool,
		visited_paths: Dictionary,
		depth: int,
) -> void:
	if depth > MAX_DEPENDENCY_DEPTH or visited_paths.has(res_path):
		return
	visited_paths[res_path] = true
	_test_dependency_scan_count += 1
	var deps := ResourceLoader.get_dependencies(res_path)
	for raw_dep: String in deps:
		var dep_path := extract_dependency_path(raw_dep)
		if not dep_path.begins_with("res://") or visited_paths.has(dep_path):
			continue
		var lower := dep_path.to_lower()
		if lower.ends_with(".gdshader"):
			visited_paths[dep_path] = true
			if ResourceLoader.exists(dep_path):
				var sh := load(dep_path) as Shader
				if sh != null:
					var sm := ShaderMaterial.new()
					sm.shader = sh
					_append_single_material(sm, target, seen, rd_backend, shadows_enabled, omni_enabled, false, false, false, false, GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
		elif lower.ends_with(".tres") or lower.ends_with(".material"):
			visited_paths[dep_path] = true
			if ResourceLoader.exists(dep_path):
				var loaded := load(dep_path)
				if loaded is Material:
					_append_material_chain(loaded as Material, target, seen, rd_backend, shadows_enabled, omni_enabled, false, false, false, false, GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
		elif lower.ends_with(".tscn") or lower.ends_with(".scn"):
			_collect_resource_dependencies(dep_path, target, seen, rd_backend, shadows_enabled, omni_enabled, visited_paths, depth + 1)


static func extract_shader_deps(scene_or_res_path: String) -> Array[Shader]:
	var out: Array[Shader] = []
	var resolved := extract_dependency_path(scene_or_res_path)
	if not resolved.begins_with("res://") or not ResourceLoader.exists(resolved):
		return out
	var seen_shaders: Dictionary = {}
	if resolved.to_lower().ends_with(".gdshader"):
		var direct := load(resolved) as Shader
		if direct != null:
			out.append(direct)
		return out
	_collect_shader_deps_recursive(resolved, out, seen_shaders, {}, 0)
	return out


static func _collect_shader_deps_recursive(
		res_path: String,
		target: Array[Shader],
		seen_shaders: Dictionary,
		visited_paths: Dictionary,
		depth: int,
) -> void:
	if depth > MAX_DEPENDENCY_DEPTH or visited_paths.has(res_path):
		return
	visited_paths[res_path] = true
	var deps := ResourceLoader.get_dependencies(res_path)
	for raw_dep: String in deps:
		var dep_path := extract_dependency_path(raw_dep)
		if not dep_path.begins_with("res://") or visited_paths.has(dep_path):
			continue
		var lower := dep_path.to_lower()
		if lower.ends_with(".gdshader"):
			visited_paths[dep_path] = true
			if not seen_shaders.has(dep_path) and ResourceLoader.exists(dep_path):
				var sh := load(dep_path) as Shader
				if sh != null:
					seen_shaders[dep_path] = true
					target.append(sh)
		elif lower.ends_with(".tscn") or lower.ends_with(".scn") or lower.ends_with(".tres") or lower.ends_with(".material"):
			_collect_shader_deps_recursive(dep_path, target, seen_shaders, visited_paths, depth + 1)


static func build_plan(
		owner: Node,
		roots: Array[Node],
		cameras: Array[Camera3D],
		extra_materials: Array[Material],
		extra_shaders: Array[Shader],
		extra_scenes: Array[PackedScene],
		backend: String,
		rendering_method: String,
		shadows_override: int,
		omni_override: int,
		msaa_3d: int,
		version_key: String,
		cache_key: String,
		quality_tier: String,
		enable_cache: bool,
		cache_dir: String,
		is_current: Callable,
) -> Plan:
	var started_us := Time.get_ticks_usec()
	var rd_backend := backend == "rd"
	_ensure_light_watcher(owner, roots)
	var path_extra_scenes: Array[PackedScene] = []
	var inline_extra_scenes: Array[PackedScene] = []
	for packed: PackedScene in extra_scenes:
		if packed == null:
			continue
		if packed.resource_path.begins_with("res://"):
			path_extra_scenes.append(packed)
		else:
			inline_extra_scenes.append(packed)

	var resolved_ver := resolve_version_fingerprint(version_key)
	var fingerprint := ""
	if enable_cache and not resolved_ver.is_empty():
		fingerprint = build_fingerprint(
				resolved_ver,
				cache_key,
				quality_tier,
				backend,
				rendering_method,
				shadows_override,
				omni_override,
				msaa_3d,
				roots,
				cameras,
				path_extra_scenes,
		)
		var pre_load_epochs := _snapshot_root_epochs(roots)
		var cached := load_cached_plan(cache_dir, fingerprint, roots, rd_backend, shadows_override, omni_override)
		if cached != null:
			if not _cached_fingerprint_root_epochs.has(fingerprint):
				_cached_fingerprint_root_epochs[fingerprint] = pre_load_epochs
			append_live_extras(cached, extra_materials, extra_shaders, inline_extra_scenes, rd_backend)
			cached.plan_build_ms = float(Time.get_ticks_usec() - started_us) / 1000.0
			cached.max_slice_ms = cached.plan_build_ms
			return cached

	var pre_scan_epochs := _snapshot_root_epochs(roots)
	var pre_scan_counts := _root_child_counts(roots)
	var scan := _scan_roots_once(roots, rd_backend, shadows_override, omni_override)
	var geometry: Array = []
	for g_node: Variant in scan["geometry"]:
		geometry.append(g_node)
	var safe_roots: Array = []
	for r_node: Variant in roots:
		safe_roots.append(r_node)
	var shadows_enabled: bool = bool(scan["shadows_enabled"])
	var omni_enabled: bool = bool(scan["omni_enabled"])
	var lights_cacheable: bool = bool(scan["lights_cacheable"])

	var plan := Plan.new()
	plan.fingerprint = fingerprint
	plan.backend = backend
	plan.shadows_enabled = shadows_enabled
	plan.omni_enabled = omni_enabled
	plan.msaa_3d = msaa_3d
	plan.cache_hit = false
	plan.tracked_dir_lights = scan["tracked_dir"]
	plan.tracked_omni_lights = scan["tracked_omni"]
	plan.root_child_counts = _root_child_counts(safe_roots)
	plan.scanned_geometry_count = geometry.size()

	var views := _extract_camera_views(cameras)
	var in_view_nodes: Array = []
	var out_view_nodes: Array = []
	var max_slice_us := 0
	var slice_started := started_us
	var slice_budget := _test_scan_slice_usec if _test_scan_slice_usec >= 0 else SCAN_SLICE_USEC
	var tree := owner.get_tree() if is_instance_valid(owner) and owner.is_inside_tree() else null
	for raw_node: Variant in geometry:
		if not is_instance_valid(raw_node) or not (raw_node is GeometryInstance3D):
			continue
		var node := raw_node as GeometryInstance3D
		if _node_in_views(node, views):
			in_view_nodes.append(node)
		else:
			out_view_nodes.append(node)
		if tree != null and Time.get_ticks_usec() - slice_started > slice_budget:
			max_slice_us = maxi(max_slice_us, Time.get_ticks_usec() - slice_started)
			await tree.process_frame
			if is_current.is_valid() and not bool(is_current.call()):
				return null
			slice_started = Time.get_ticks_usec()

	plan.in_frustum_geometry_count = in_view_nodes.size()
	plan.out_of_frustum_geometry_count = out_view_nodes.size()

	var must_seen: Dictionary = {}
	for raw_node: Variant in in_view_nodes:
		if not is_instance_valid(raw_node) or not (raw_node is GeometryInstance3D):
			continue
		_append_geometry_node(raw_node as GeometryInstance3D, plan.must_warm, must_seen, rd_backend, shadows_enabled, omni_enabled)
		if tree != null and Time.get_ticks_usec() - slice_started > SCAN_SLICE_USEC:
			max_slice_us = maxi(max_slice_us, Time.get_ticks_usec() - slice_started)
			await tree.process_frame
			if is_current.is_valid() and not bool(is_current.call()):
				return null
			slice_started = Time.get_ticks_usec()

	for packed: PackedScene in path_extra_scenes:
		_append_packed_scene(packed, plan.must_warm, must_seen, rd_backend, shadows_enabled, omni_enabled)
		if tree != null and Time.get_ticks_usec() - slice_started > SCAN_SLICE_USEC:
			max_slice_us = maxi(max_slice_us, Time.get_ticks_usec() - slice_started)
			await tree.process_frame
			if is_current.is_valid() and not bool(is_current.call()):
				return null
			slice_started = Time.get_ticks_usec()

	var deferred_seen: Dictionary = must_seen.duplicate()
	for raw_node: Variant in out_view_nodes:
		if not is_instance_valid(raw_node) or not (raw_node is GeometryInstance3D):
			continue
		_append_geometry_node(raw_node as GeometryInstance3D, plan.deferred, deferred_seen, rd_backend, shadows_enabled, omni_enabled)
		if tree != null and Time.get_ticks_usec() - slice_started > SCAN_SLICE_USEC:
			max_slice_us = maxi(max_slice_us, Time.get_ticks_usec() - slice_started)
			await tree.process_frame
			if is_current.is_valid() and not bool(is_current.call()):
				return null
			slice_started = Time.get_ticks_usec()

	plan.must_warm = group_by_lighting_mode(plan.must_warm, rd_backend)
	plan.deferred = group_by_lighting_mode(plan.deferred, rd_backend)

	var all_scene_serializable := lights_cacheable
	if all_scene_serializable:
		for spec: ProxySpec in plan.must_warm:
			if not spec.is_serializable():
				all_scene_serializable = false
				break
	if all_scene_serializable:
		for spec: ProxySpec in plan.deferred:
			if not spec.is_serializable():
				all_scene_serializable = false
				break
	var lights_stable := _snapshot_root_epochs(safe_roots) == pre_scan_epochs and _root_child_counts(safe_roots) == pre_scan_counts
	if enable_cache and all_scene_serializable and lights_stable and not fingerprint.is_empty():
		if save_cached_plan(cache_dir, plan):
			_cached_fingerprint_root_epochs[fingerprint] = pre_scan_epochs

	append_live_extras(plan, extra_materials, extra_shaders, inline_extra_scenes, rd_backend)

	max_slice_us = maxi(max_slice_us, Time.get_ticks_usec() - slice_started)
	plan.plan_build_ms = float(Time.get_ticks_usec() - started_us) / 1000.0
	plan.max_slice_ms = float(max_slice_us) / 1000.0
	return plan
