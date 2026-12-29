@tool
extends RefCounted

## Editor/build entry only. Runtime loads the generated allowlisted resource.
const MAX_FILES := 20000
const ROOTS_SETTING := "gamewave/simulation/source_roots"
const EXCLUDED := ["addons", "gamewave_generated", "build", "export", "exports", "node_modules"]
const SIMULATION_BINDING_BASES := [
	SimulationCatalogBuilder.ENTITY_SYNC_PATH,
	"res://addons/gamewave_sdk/simulation/collision_backend_3d.gd",
	"res://addons/gamewave_sdk/simulation/collision_backend_2d.gd",
]
const SIMULATION_BINDING_CLASS_NAMES := [
	"EntitySync",
	"CollisionBackend3D",
	"CollisionBackend2D",
]


## Internal editor-session owner. Builds and exports bypass this cache.
class EditorCache extends RefCounted:
	# Inner classes do not inherit the outer script's static methods. Resolve
	# this trusted editor module at construction, after its script has loaded.
	var _tools: Script = load("res://addons/gamewave_sdk/simulation/editor/catalog_tools.gd")
	var _catalog: SimulationCatalog
	var _configuration := ""
	var _sources: Dictionary[String, SourceSnapshot] = {}
	var _scenes: Dictionary[String, PackedScene] = {}
	var _artifacts: Dictionary[String, String] = {}
	var _reimported: Dictionary[String, bool] = {}
	var _reload_all := false

	func invalidate(resources: PackedStringArray) -> void:
		# Import settings can change compiled resource data without changing its
		# original bytes. Generated outputs are not source dependencies here.
		for path: String in resources:
			SourceGraph.forget(path)
			if _sources.has(path): _reimported[path] = true

	func generate(filesystem: EditorFileSystem = null) -> SimulationCatalog:
		var discovery: Discovery = _tools._discover(filesystem)
		if not discovery.error.is_empty():
			_clear()
			return SimulationCatalog.new()._invalid(discovery.error)
		var classes: Dictionary[String, String] = {}
		for entry: Dictionary in ProjectSettings.get_global_class_list():
			classes[str(entry["class"])] = str(entry.path)
		var configuration := JSON.stringify([discovery.roots, classes,
			preload("../schema/simulation_accessors.gd").REVISION])
		if not _configuration.is_empty() and configuration != _configuration: _clear()
		var candidates: Array[String] = _tools._candidate_scenes(discovery.paths, classes)
		var graph := SourceGraph.new(classes)
		graph.previous = _sources
		graph.reimported = _reimported
		for path: String in candidates: graph.visit(path)
		if not graph.error.is_empty():
			_clear()
			return SimulationCatalog.new()._invalid(graph.error)
		var noncandidate_error: String = _tools._validate_non_candidate_dependencies(discovery.paths, graph.sources)
		if not noncandidate_error.is_empty():
			_clear()
			return SimulationCatalog.new()._invalid(noncandidate_error)
		if not graph.complete:
			# Unsupported dependency discovery must only disable the optimization.
			_clear()
			return _tools._generate_paths(discovery.paths)
		var changed: Dictionary[String, bool] = {}
		for path: String in graph.sources:
			if _reload_all or _reimported.has(path) or not _sources.has(path) \
					or _sources[path].digest != graph.sources[path].digest \
					or _sources[path].context != graph.sources[path].context:
				changed[path] = true
		_tools._expand_changed(graph, changed)
		var artifacts: Dictionary[String, String] = _tools._artifact_signatures()
		var same_paths := candidates.size() == _scenes.size()
		for path: String in candidates:
			if not _scenes.has(path): same_paths = false
		if _catalog != null and same_paths and changed.is_empty() and artifacts == _artifacts:
			return _catalog
		# The editor normally reloads changed resources itself. Also refresh here
		# for external edits and headless callers, before accepting new hashes.
		var reload_paths: Dictionary[String, bool] = {}
		for path: String in changed:
			if _reload_all or _sources.has(path) \
					or (path.get_extension() != "gd" and ResourceLoader.has_cached(path)):
				reload_paths[path] = true
		for path: String in graph.sources:
			if (_catalog != null and _sources.has(path)) or path.get_extension() != "gd" \
					or not ResourceLoader.has_cached(path): continue
			var script := ResourceLoader.load(path) as Script
			if script != null and script.source_code != FileAccess.get_file_as_string(path): reload_paths[path] = true
		_tools._expand_changed(graph, reload_paths)
		var reload_error: String = _tools._refresh_sources(graph, reload_paths)
		if not reload_error.is_empty():
			_clear()
			return SimulationCatalog.new()._invalid(reload_error)
		var scenes: Array[PackedScene] = []
		var next_scenes: Dictionary[String, PackedScene] = {}
		var reusable: Dictionary[PackedScene, SimulationKind] = {}
		var previous_selected: Dictionary[String, bool] = {}
		if _catalog != null:
			for kind: SimulationKind in _catalog.kinds: previous_selected[kind.scene.resource_path] = true
			for scene: PackedScene in _catalog.collision_backends: previous_selected[scene.resource_path] = true
		var selected_unchanged := _catalog != null and artifacts == _artifacts
		for path: String in candidates:
			var scene: PackedScene = _scenes.get(path)
			if scene == null or changed.has(path):
				scene = ResourceLoader.load(path, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE_DEEP) as PackedScene
			if scene == null:
				_clear()
				return SimulationCatalog.new()._invalid("Cannot inspect scene %s during simulation import" % path)
			next_scenes[path] = scene
			if not _tools._selected(scene): continue
			scenes.append(scene)
			if changed.has(path) or not previous_selected.has(path): selected_unchanged = false
			previous_selected.erase(path)
			if _catalog != null and not changed.has(path) and artifacts == _artifacts:
				var kind := _catalog.for_scene(scene)
				if kind != null: reusable[scene] = kind
		if selected_unchanged and previous_selected.is_empty():
			_sources = graph.sources
			_scenes = next_scenes
			_reimported.clear()
			return _catalog
		var catalog: SimulationCatalog = _tools._save_catalog(SimulationCatalogBuilder.build(scenes, true, reusable), artifacts != _artifacts)
		if not catalog.valid:
			_clear()
			return catalog
		# Identity assignment may reload a scene. Cache that post-build object
		# alongside its updated file digest, not the pre-assignment snapshot.
		for kind: SimulationKind in catalog.kinds:
			next_scenes[kind.scene.resource_path] = kind.scene
		# Assigning a new scene identity changes its bytes during the build.
		for path: String in candidates:
			graph.sources[path].digest = FileAccess.get_sha256(path)
		_catalog = catalog
		_configuration = configuration
		_sources = graph.sources
		_scenes = next_scenes
		_artifacts = _tools._artifact_signatures()
		_reimported.clear()
		_reload_all = false
		return catalog

	func _clear() -> void:
		_catalog = null
		_configuration = ""
		_sources.clear()
		_scenes.clear()
		_artifacts.clear()
		_reimported.clear()
		# A failed build may already have refreshed engine objects. The next
		# attempt must reload even when an author restores the previous bytes.
		_reload_all = true


## Internal dependency observation shared by scenes in one pass.
class SourceSnapshot extends RefCounted:
	var digest := ""
	var context := ""
	var dependencies: Array[String] = []
	var complete := true


## Internal source discovery. No scene constructors or game callbacks run here.
class SourceGraph extends RefCounted:
	# Parsing is shared between full and incremental checks. This cache stores
	# only dependency syntax; every pass hashes current files and full builds
	# still reconstruct and validate every kind. No catalog is cached here.
	static var _parsed: Dictionary[String, SourceSnapshot] = {}
	static var _parsed_classes: Dictionary[String, String] = {}
	static var _parser_digest := ""
	var previous: Dictionary[String, SourceSnapshot] = {}
	var reimported: Dictionary[String, bool] = {}
	var sources: Dictionary[String, SourceSnapshot] = {}
	var global_classes: Dictionary[String, String] = {}
	var order: Array[String] = []
	var complete := true
	var error := ""
	var _identifier := RegEx.new()
	var _context := ""

	static func forget(path: String) -> void:
		_parsed.erase(path)

	func _init(classes: Dictionary[String, String]) -> void:
		global_classes = classes
		var parser_digest := FileAccess.get_sha256("res://addons/gamewave_sdk/simulation/schema/simulation_catalog_builder.gd")
		_context = JSON.stringify([classes, parser_digest]).sha256_text()
		if _parsed_classes != classes or _parser_digest != parser_digest:
			_parsed.clear()
			_parsed_classes = classes.duplicate()
			_parser_digest = parser_digest
		_identifier.compile("\\b[A-Za-z_][A-Za-z0-9_]*\\b")

	func visit(path: String) -> void:
		if sources.has(path): return
		if sources.size() >= MAX_FILES:
			error = "Simulation source dependencies exceed the bounded build profile"
			complete = false
			return
		if not path.begins_with("res://"):
			complete = false
			return
		if not FileAccess.file_exists(path):
			error = "Missing simulation source dependency " + path
			complete = false
			return
		var digest := FileAccess.get_sha256(path)
		if digest.is_empty():
			complete = false
			return
		var source: SourceSnapshot
		if not reimported.has(path) and previous.has(path) and previous[path].digest == digest and previous[path].context == _context:
			source = previous[path]
		elif not reimported.has(path) and _parsed.has(path) and _parsed[path].digest == digest and _parsed[path].context == _context:
			source = _parsed[path]
		else:
			source = SourceSnapshot.new()
			source.digest = digest
			source.context = _context
			for dependency: String in ResourceLoader.get_dependencies(path):
				source.dependencies.append(dependency.get_slice("::", dependency.get_slice_count("::") - 1))
			if path.get_extension() == "gd":
				var text := FileAccess.get_file_as_string(path)
				var code := SimulationCatalogBuilder._code_only(text)
				if not SimulationCatalogBuilder._append_source_preload_paths(text, path, source.dependencies, code):
					source.complete = false
				for token: RegExMatch in _identifier.search_all(code):
					var name := token.get_string()
					if global_classes.has(name) and global_classes[name] != path:
						source.dependencies.append(global_classes[name])
			var unique: Dictionary[String, bool] = {}
			for dependency: String in source.dependencies: unique[dependency] = true
			source.dependencies.assign(unique.keys())
			if _parsed.size() >= MAX_FILES and not _parsed.has(path): _parsed.clear()
			_parsed[path] = source
		if not source.complete: complete = false
		sources[path] = source
		for dependency: String in source.dependencies: visit(dependency)
		order.append(path)


## Internal discovery result; an error never becomes a cached empty catalog.
class Discovery extends RefCounted:
	var roots: Array[String] = []
	var paths: Array[String] = []
	var error := ""


static func generate(assign_missing_ids: bool = true) -> SimulationCatalog:
	var discovery := _discover()
	if not discovery.error.is_empty(): return SimulationCatalog.new()._invalid(discovery.error)
	return _generate_paths(discovery.paths, assign_missing_ids)


static func _discover(filesystem: EditorFileSystem = null) -> Discovery:
	var result := Discovery.new()
	var roots: Variant = ProjectSettings.get_setting(ROOTS_SETTING, PackedStringArray(["res://"]))
	if not roots is PackedStringArray and not roots is Array:
		result.error = "%s must contain trusted res:// source roots" % ROOTS_SETTING
		return result
	var visited: Dictionary[String, bool] = {}
	for root: Variant in roots:
		if not root is String or not root.begins_with("res://") or ".." in root:
			result.error = "Invalid trusted simulation source root"
			return result
		result.roots.append(root)
		var directory := filesystem.get_filesystem_path(root) if filesystem != null else null
		result.error = _scan_index(directory, result.paths, visited) if directory != null else _scan(root, result.paths, visited)
		if not result.error.is_empty(): return result
	result.paths.sort()
	return result


static func _generate_paths(paths: Array[String], assign_missing_ids: bool = true) -> SimulationCatalog:
	# Inspect fresh scene data without resetting cached rendering resources.
	# Scripts still need explicit refresh: bypassing the resource cache does not
	# recompile an already loaded GDScript.
	var classes: Dictionary[String, String] = {}
	for entry: Dictionary in ProjectSettings.get_global_class_list():
		classes[str(entry["class"])] = str(entry.path)
	var candidates := _candidate_scenes(paths, classes)
	var graph := SourceGraph.new(classes)
	for path: String in candidates: graph.visit(path)
	if not graph.error.is_empty(): return SimulationCatalog.new()._invalid(graph.error)
	var noncandidate_error := _validate_non_candidate_dependencies(paths, graph.sources)
	if not noncandidate_error.is_empty(): return SimulationCatalog.new()._invalid(noncandidate_error)
	var changed: Dictionary[String, bool] = {}
	for path: String in graph.sources:
		if path.get_extension() != "gd":
			changed[path] = true
			continue
		if not ResourceLoader.has_cached(path):
			continue
		var script := ResourceLoader.load(path) as Script
		if script == null: return SimulationCatalog.new()._invalid("Cannot load simulation script " + path)
		if script.source_code != FileAccess.get_file_as_string(path): changed[path] = true
	_expand_changed(graph, changed)
	var error := _refresh_sources(graph, changed)
	if not error.is_empty(): return SimulationCatalog.new()._invalid(error)
	var scenes: Array[PackedScene] = []
	for path: String in candidates:
		var scene := ResourceLoader.load(path, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE_DEEP) as PackedScene
		if scene == null:
			return SimulationCatalog.new()._invalid("Cannot inspect scene %s during simulation import" % path)
		if _selected(scene):
			scenes.append(scene)
	return _save_catalog(SimulationCatalogBuilder.build(scenes, assign_missing_ids), true)


static func _candidate_scenes(paths: Array[String], global_classes: Dictionary[String, String]) -> Array[String]:
	# Sound static pre-filter: skip text scenes that provably cannot contain an
	# EntitySync node, an inherited EntitySync binding, or a CollisionBackend
	# root script. Any ambiguity fails open to full PackedScene inspection.
	var candidates: Array[String] = []
	var script_cache: Dictionary[String, bool] = {}
	var scene_cache: Dictionary[String, bool] = {}
	var visiting: Dictionary[String, bool] = {}
	for path: String in paths:
		if _scene_may_be_selected(path, global_classes, script_cache, scene_cache, visiting):
			candidates.append(path)
	return candidates


static func _scene_may_be_selected(scene_path: String, global_classes: Dictionary[String, String],
		script_cache: Dictionary[String, bool], scene_cache: Dictionary[String, bool],
		visiting: Dictionary[String, bool]) -> bool:
	if scene_cache.has(scene_path): return scene_cache[scene_path]
	if visiting.has(scene_path): return true
	if not scene_path.begins_with("res://") or not FileAccess.file_exists(scene_path): return true
	if scene_path.get_extension() != "tscn":
		scene_cache[scene_path] = true
		return true
	var file := FileAccess.open(scene_path, FileAccess.READ)
	if file == null: return true
	visiting[scene_path] = true
	var result := _inspect_tscn_candidate(scene_path, file, global_classes, script_cache, scene_cache, visiting)
	visiting.erase(scene_path)
	scene_cache[scene_path] = result
	return result


static func _validate_non_candidate_dependencies(paths: Array[String],
		checked_sources: Dictionary[String, SourceSnapshot]) -> String:
	# Preserve the missing-dependency and bounded-profile gates for skipped
	# non-candidate scenes without hashing or deep-loading ordinary media.
	var visited: Dictionary[String, bool] = {}
	var stack: Array[String] = []
	for path: String in paths:
		if not checked_sources.has(path):
			stack.append(path)
	while not stack.is_empty():
		var current: String = stack.pop_back()
		if checked_sources.has(current) or visited.has(current):
			continue
		if checked_sources.size() + visited.size() >= MAX_FILES:
			return "Simulation source dependencies exceed the bounded build profile"
		if not current.begins_with("res://"):
			continue
		if not FileAccess.file_exists(current):
			return "Missing simulation source dependency " + current
		visited[current] = true
		var deps: Array[String] = []
		for raw_dep: String in ResourceLoader.get_dependencies(current):
			var dep := raw_dep.get_slice("::", raw_dep.get_slice_count("::") - 1)
			if not dep.is_empty():
				deps.append(dep)
		if current.get_extension() == "gd":
			var text := FileAccess.get_file_as_string(current)
			var code := SimulationCatalogBuilder._code_only(text)
			SimulationCatalogBuilder._append_source_preload_paths(text, current, deps, code)
		for dep: String in deps:
			if not checked_sources.has(dep) and not visited.has(dep):
				stack.append(dep)
	return ""


static func _inspect_tscn_candidate(scene_path: String, file: FileAccess,
		global_classes: Dictionary[String, String], script_cache: Dictionary[String, bool],
		scene_cache: Dictionary[String, bool], visiting: Dictionary[String, bool]) -> bool:
	var ext_scenes: Dictionary[String, String] = {}
	var script_paths: Dictionary[String, bool] = {}
	var root_instance_ids: Array[String] = []
	var saw_root_node := false
	var root_has_instance := false
	var quote_char := ""
	while not file.eof_reached():
		var raw_line := file.get_line()
		if not quote_char.is_empty():
			quote_char = _scan_tscn_string_state(raw_line, quote_char)
			continue
		var line := raw_line.strip_edges()
		if _is_section_tag(line, "ext_resource"):
			if not line.ends_with("]"):
				return true
			var attrs := _parse_section_attrs(line.substr(13, line.length() - 14))
			if not attrs.ok:
				return true
			var values: Dictionary[String, String] = attrs.values
			var type_attr := _unquote_tscn_attr(values, "type")
			var path_attr := _unquote_tscn_attr(values, "path")
			var uid_attr := _unquote_tscn_attr(values, "uid")
			var id_attr := _unquote_tscn_attr(values, "id")
			if not type_attr.ok or not path_attr.ok or not uid_attr.ok or not id_attr.ok:
				return true
			var resource_type: String = type_attr.value
			var resource_path: String = path_attr.value
			var resource_uid: String = uid_attr.value
			var resource_id: String = id_attr.value
			if not resource_uid.is_empty():
				var resolved_uid := _resolve_extends_path(scene_path, resource_uid)
				if not resolved_uid.is_empty():
					resource_path = resolved_uid
			if resource_path.begins_with("res://"):
				resource_path = resource_path.simplify_path()
			if resource_type.is_empty():
				return true
			if resource_type == "Script" or resource_type.ends_with("Script") or resource_path.get_extension() == "gd":
				if resource_path.get_extension() != "gd":
					return true
				script_paths[resource_path] = true
			elif resource_type == "PackedScene" or resource_path.get_extension() in ["tscn", "scn"]:
				if not resource_id.is_empty():
					ext_scenes[resource_id] = resource_path
		elif _is_section_tag(line, "sub_resource"):
			if not line.ends_with("]"):
				return true
			var attrs := _parse_section_attrs(line.substr(13, line.length() - 14))
			if not attrs.ok:
				return true
			var sub_type_attr := _unquote_tscn_attr(attrs.values, "type")
			if not sub_type_attr.ok or sub_type_attr.value.is_empty() \
					or sub_type_attr.value == "Script" or sub_type_attr.value.ends_with("Script"):
				return true
		elif _is_section_tag(line, "node"):
			if not line.ends_with("]"):
				return true
			var attrs := _parse_section_attrs(line.substr(5, line.length() - 6))
			if not attrs.ok:
				return true
			var values: Dictionary[String, String] = attrs.values
			if not values.has("parent"):
				saw_root_node = true
				if values.has("instance"):
					root_has_instance = true
					var instance_id := _extract_ext_resource_id(values["instance"])
					if instance_id.is_empty():
						return true
					root_instance_ids.append(instance_id)
		else:
			quote_char = _scan_tscn_string_state(raw_line, "")
	if not quote_char.is_empty() or not saw_root_node:
		return true
	for raw_dependency: String in ResourceLoader.get_dependencies(scene_path):
		var dep := raw_dependency.get_slice("::", raw_dependency.get_slice_count("::") - 1)
		if dep.begins_with("res://"):
			dep = dep.simplify_path()
		if dep.get_extension() == "gd":
			script_paths[dep] = true
	for script_path: String in script_paths:
		if _script_may_be_simulation_binding(script_path, global_classes, script_cache, {}):
			return true
	if root_has_instance:
		for instance_id: String in root_instance_ids:
			var base_scene := ext_scenes.get(instance_id, "")
			if base_scene.is_empty() or not FileAccess.file_exists(base_scene):
				return true
			if _scene_may_be_selected(base_scene, global_classes, script_cache, scene_cache, visiting):
				return true
	return false


static func _scan_tscn_string_state(line: String, quote_char: String) -> String:
	var escaped := false
	var index := 0
	var length := line.length()
	while index < length:
		var ch := line[index]
		if not quote_char.is_empty():
			if escaped:
				escaped = false
			elif ch == "\\":
				escaped = true
			elif ch == quote_char:
				quote_char = ""
		else:
			if ch == ";":
				break
			elif ch == "\"" or ch == "'":
				quote_char = ch
		index += 1
	return quote_char


static func _is_section_tag(line: String, tag: String) -> bool:
	var prefix := "[" + tag
	if not line.begins_with(prefix):
		return false
	if line.length() == prefix.length():
		return true
	var next := line[prefix.length()]
	return next == " " or next == "\t" or next == "]"


static func _is_attr_key_char(ch: String) -> bool:
	var code := ch.unicode_at(0)
	return (code >= 65 and code <= 90) or (code >= 97 and code <= 122) \
		or (code >= 48 and code <= 57) or ch == "_"


static func _parse_section_attrs(body: String) -> Dictionary:
	var values: Dictionary[String, String] = {}
	var index := 0
	var length := body.length()
	while index < length:
		while index < length and (body[index] == " " or body[index] == "\t"):
			index += 1
		if index >= length:
			break
		var key_start := index
		while index < length and _is_attr_key_char(body[index]):
			index += 1
		if index == key_start:
			return {"ok": false, "values": values}
		var key := body.substr(key_start, index - key_start)
		while index < length and (body[index] == " " or body[index] == "\t"):
			index += 1
		if index >= length or body[index] != "=":
			return {"ok": false, "values": values}
		index += 1
		while index < length and (body[index] == " " or body[index] == "\t"):
			index += 1
		if index >= length:
			return {"ok": false, "values": values}
		var val_start := index
		if body[index] == "\"":
			index += 1
			var escaped := false
			var closed := false
			while index < length:
				var ch := body[index]
				index += 1
				if escaped:
					escaped = false
				elif ch == "\\":
					escaped = true
				elif ch == "\"":
					closed = true
					break
			if not closed:
				return {"ok": false, "values": values}
		else:
			var depth := 0
			var in_quote := false
			var escaped := false
			while index < length:
				var ch := body[index]
				if in_quote:
					if escaped:
						escaped = false
					elif ch == "\\":
						escaped = true
					elif ch == "\"":
						in_quote = false
				else:
					if ch == "\"":
						in_quote = true
					elif ch == "(" or ch == "[" or ch == "{":
						depth += 1
					elif ch == ")" or ch == "]" or ch == "}":
						depth -= 1
						if depth < 0:
							return {"ok": false, "values": values}
					elif depth == 0 and (ch == " " or ch == "\t"):
						break
				index += 1
			if in_quote or depth != 0:
				return {"ok": false, "values": values}
		if values.has(key):
			return {"ok": false, "values": values}
		values[key] = body.substr(val_start, index - val_start)
	return {"ok": true, "values": values}


static func _unquote_tscn_attr(values: Dictionary[String, String], key: String) -> Dictionary:
	if not values.has(key):
		return {"ok": true, "value": ""}
	var raw := values[key]
	if raw.length() < 2 or not raw.begins_with("\"") or not raw.ends_with("\""):
		return {"ok": false, "value": ""}
	var inner := raw.substr(1, raw.length() - 2)
	if inner.contains("\\"):
		return {"ok": false, "value": ""}
	return {"ok": true, "value": inner}


static func _extract_ext_resource_id(value: String) -> String:
	var regex := RegEx.new()
	if regex.compile("^ExtResource\\([ \\t]*\"?([^\"\\) \\t]+)\"?[ \\t]*\\)$") != OK:
		return ""
	var found := regex.search(value.strip_edges())
	return found.get_string(1) if found != null else ""


static func _script_may_be_simulation_binding(script_path: String,
		global_classes: Dictionary[String, String], script_cache: Dictionary[String, bool],
		visiting: Dictionary[String, bool]) -> bool:
	if script_path.begins_with("res://"):
		script_path = script_path.simplify_path()
	if script_path in SIMULATION_BINDING_BASES:
		return true
	if script_cache.has(script_path):
		return script_cache[script_path]
	if visiting.has(script_path):
		return true
	if not script_path.begins_with("res://") or not FileAccess.file_exists(script_path):
		return true
	var source := FileAccess.get_file_as_string(script_path)
	var code := SimulationCatalogBuilder._code_only(source)
	var extends_regex := RegEx.new()
	# Stop immediately after `extends` via lookahead because _code_only blanks
	# string literals into spaces; a greedy `[ \t]+` would consume `extends "..."`.
	if extends_regex.compile("(?m)^(?:class_name[ \\t]+[A-Za-z_][A-Za-z0-9_]*[ \\t]+)?extends(?=[ \\t])") != OK:
		return true
	var found := extends_regex.search(code)
	if found == null:
		# No standard top-level extends: check for unusual top-level syntax such
		# as semicolon-separated extends before concluding implicit RefCounted.
		var unusual := RegEx.new()
		if unusual.compile("(?m)^(?![ \\t]|class[ \\t]+).*\\bextends\\b") != OK:
			return true
		var result := unusual.search(code) != null
		script_cache[script_path] = result
		return result
	var start := found.get_end()
	var line_end := source.find("\n", start)
	if line_end < 0:
		line_end = source.length()
	var raw_line := source.substr(start, line_end - start)
	var code_line := code.substr(start, line_end - start)
	var offset := 0
	while offset < raw_line.length() and raw_line[offset] in [" ", "\t"]:
		offset += 1
	var rest := raw_line.substr(offset)
	var result := true
	visiting[script_path] = true
	if rest.begins_with("\"") or rest.begins_with("'"):
		var quote := rest[0]
		var end_quote := rest.find(quote, 1)
		if end_quote > 1:
			var trailing_code := code_line.substr(offset + end_quote + 1).strip_edges()
			if trailing_code.is_empty():
				var target := rest.substr(1, end_quote - 1)
				var resolved := _resolve_extends_path(script_path, target)
				if not resolved.is_empty():
					result = _script_may_be_simulation_binding(resolved, global_classes, script_cache, visiting)
	else:
		var ident_regex := RegEx.new()
		if ident_regex.compile("^([A-Za-z_][A-Za-z0-9_]*)") == OK:
			var ident := ident_regex.search(rest)
			if ident != null:
				var trailing_code := code_line.substr(offset + ident.get_end()).strip_edges()
				if trailing_code.is_empty():
					var base_name := ident.get_string(1)
					if base_name in SIMULATION_BINDING_CLASS_NAMES:
						result = true
					elif global_classes.has(base_name):
						result = _script_may_be_simulation_binding(global_classes[base_name], global_classes, script_cache, visiting)
					elif ClassDB.class_exists(base_name):
						result = false
	visiting.erase(script_path)
	script_cache[script_path] = result
	return result


static func _resolve_extends_path(script_path: String, target: String) -> String:
	if target.is_empty() or target.contains("\\"):
		return ""
	if target.begins_with("uid://"):
		var uid := ResourceUID.text_to_id(target)
		if uid == ResourceUID.INVALID_ID or not ResourceUID.has_id(uid):
			return ""
		return ResourceUID.get_id_path(uid)
	if target.begins_with("res://"):
		return target.simplify_path()
	var joined := script_path.get_base_dir().path_join(target).simplify_path()
	return joined if joined.begins_with("res://") else ""


static func _expand_changed(graph: SourceGraph, changed: Dictionary[String, bool]) -> void:
	# Dependency cycles are conservative: every reachable parent is invalidated.
	var expanded := true
	while expanded:
		expanded = false
		for path: String in graph.sources:
			if changed.has(path): continue
			for dependency: String in graph.sources[path].dependencies:
				if changed.has(dependency):
					changed[path] = true
					expanded = true
					break


static func _refresh_sources(graph: SourceGraph, changed: Dictionary[String, bool]) -> String:
	# Refresh dependencies before recompiling scripts that preload them. Replace
	# cache entries, not populated objects whose setters can reject reloads.
	for path: String in graph.order:
		if not changed.has(path) or not ResourceLoader.exists(path): continue
		if path.get_extension() == "gd":
			var script := ResourceLoader.load(path) as Script
			if script == null: return "Cannot load simulation script " + path
			script.source_code = FileAccess.get_file_as_string(path)
			if script.reload(true) != OK: return "Cannot recompile simulation script " + path
		else:
			if not ResourceLoader.has_cached(path): continue
			var resource := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE_DEEP)
			if resource == null: return "Cannot reload simulation source " + path
			# Ignored loads have a path but are not registered in the engine cache.
			resource.resource_path = ""
			resource.take_over_path(path)
	return ""


static func _selected(scene: PackedScene) -> bool:
	# SceneState inspection never runs scene constructors or _ready().
	return not SimulationCatalogBuilder._binding_nodes(scene.get_state()).is_empty() \
		or SimulationCatalogBuilder._has_inherited_binding(scene.get_state()) \
		or SimulationCatalogBuilder._is_collision_backend(scene.get_state())


static func _save_catalog(catalog: SimulationCatalog, force_write: bool = false) -> SimulationCatalog:
	if not catalog.valid: return catalog
	if not _prune_accessors(catalog):
		return catalog._invalid("Cannot remove obsolete generated simulation accessors")
	if catalog.kinds.is_empty():
		for path: String in [SimulationCatalog.PATH, SimulationCatalogBuilder.MANIFEST_PATH]:
			if FileAccess.file_exists(path) and DirAccess.remove_absolute(path) != OK:
				return catalog._invalid("Cannot remove the empty generated simulation catalog")
		return catalog
	# The small derived manifest contains paths, not Resource references. A scene
	# rename must not require loading a previous catalog that references old paths.
	var previous := JSON.new()
	if not force_write and FileAccess.file_exists(SimulationCatalogBuilder.MANIFEST_PATH) \
			and FileAccess.file_exists(SimulationCatalog.PATH) \
			and previous.parse(FileAccess.get_file_as_string(SimulationCatalogBuilder.MANIFEST_PATH)) == OK \
			and previous.data is Dictionary and previous.data.get("fingerprint") is String \
			and previous.data.fingerprint == catalog.fingerprint \
			and previous.data.get("accessor_revision") == preload("../schema/simulation_accessors.gd").REVISION:
		var previous_scenes: Variant = previous.data.get("scenes")
		var current_scenes: Dictionary = {}
		for kind: SimulationKind in catalog.kinds: current_scenes[kind.kind_id] = kind.scene.resource_path
		if previous_scenes is Dictionary and previous_scenes == current_scenes:
			return catalog
	if DirAccess.make_dir_recursive_absolute("res://gamewave_generated") != OK:
		return catalog._invalid("Cannot create gamewave_generated; check project write access")
	if ResourceSaver.save(catalog, SimulationCatalog.PATH) != OK:
		return catalog._invalid("Cannot write the generated simulation catalog")
	var scene_paths: Dictionary = {}
	for kind: SimulationKind in catalog.kinds: scene_paths[kind.kind_id] = kind.scene.resource_path
	var manifest := FileAccess.open(SimulationCatalogBuilder.MANIFEST_PATH, FileAccess.WRITE)
	if manifest == null:
		return catalog._invalid("Cannot write the generated simulation import manifest")
	manifest.store_string(JSON.stringify({"fingerprint": catalog.fingerprint, "scenes": scene_paths,
		"accessor_revision": preload("../schema/simulation_accessors.gd").REVISION}, "\t"))
	return catalog


static func _scan_index(directory: EditorFileSystemDirectory, files: Array[String], visited: Dictionary[String, bool]) -> String:
	var path := directory.get_path()
	if visited.has(path): return ""
	visited[path] = true
	if visited.size() + files.size() > MAX_FILES:
		return "Simulation source discovery exceeds the bounded build profile"
	for index: int in directory.get_subdir_count():
		var child := directory.get_subdir(index)
		if child.get_name().begins_with(".") or child.get_name() in EXCLUDED: continue
		var parent := DirAccess.open(path)
		if parent == null or parent.is_link(child.get_name()):
			return "Simulation source roots cannot contain directory symlinks: " + child.get_path()
		var error := _scan_index(child, files, visited)
		if not error.is_empty(): return error
	for index: int in directory.get_file_count():
		var file := directory.get_file_path(index)
		if file.get_extension() in ["tscn", "scn"]: files.append(file)
		if visited.size() + files.size() > MAX_FILES:
			return "Simulation source discovery exceeds the bounded build profile"
	return ""


static func _owned_accessor(name: String) -> bool:
	var pattern := RegEx.new()
	pattern.compile("^accessors_(bundle_)?[0-9a-f]{64}_[0-9]+\\.gd$")
	return pattern.search(name) != null


static func _artifact_signatures() -> Dictionary[String, String]:
	var result: Dictionary[String, String] = {}
	for path: String in [SimulationCatalog.PATH, SimulationCatalogBuilder.MANIFEST_PATH]:
		result[path] = FileAccess.get_sha256(path) if FileAccess.file_exists(path) else ""
	var directory := DirAccess.open("res://gamewave_generated")
	if directory != null:
		for name: String in directory.get_files():
			if _owned_accessor(name):
				var path := "res://gamewave_generated/" + name
				result[path] = FileAccess.get_sha256(path)
	return result


static func _scan(path: String, files: Array[String], visited: Dictionary[String, bool]) -> String:
	var directory := DirAccess.open(path)
	if directory == null:
		return "Cannot inspect simulation source root %s" % path
	if visited.has(path):
		return ""
	visited[path] = true
	if visited.size() + files.size() > MAX_FILES:
		return "Simulation source discovery exceeds the bounded build profile"
	for child: String in directory.get_directories():
		if child.begins_with(".") or child in EXCLUDED:
			continue
		# Match EditorFileSystem by skipping ignored directories and nested projects.
		if directory.file_exists(child.path_join(".gdignore")) or directory.file_exists(child.path_join("project.godot")):
			continue
		if directory.is_link(child):
			return "Simulation source roots cannot contain directory symlinks: %s" % path.path_join(child)
		var error := _scan(path.path_join(child), files, visited)
		if not error.is_empty():
			return error
	for file: String in directory.get_files():
		if file.get_extension() in ["tscn", "scn"]:
			files.append(path.path_join(file))
		if visited.size() + files.size() > MAX_FILES:
			return "Simulation source discovery exceeds the bounded build profile"
	return ""


static func _prune_accessors(catalog: SimulationCatalog) -> bool:
	# Only this generator's derived files are owned here. Keep game-authored
	# files and unrelated generated artifacts. Removed schema helpers otherwise
	# retain preloads of old models during a subsequent all-resources export.
	var current: Dictionary[String, bool] = {}
	for kind: SimulationKind in catalog.kinds:
		var schemas: Array[SimulationSchema] = [kind.state_schema]
		if kind.controls_schema != null: schemas.append(kind.controls_schema)
		schemas.append_array(kind.command_schemas.values())
		schemas.append_array(kind.event_schemas.values())
		for schema: SimulationSchema in schemas:
			if schema._accessor_bundle != null: current[schema._accessor_bundle.resource_path.get_file()] = true
	var directory := DirAccess.open("res://gamewave_generated")
	if directory == null: return true
	for name: String in directory.get_files():
		if not _owned_accessor(name) or current.has(name): continue
		if directory.remove(name) != OK: return false
		if directory.file_exists(name + ".uid") and directory.remove(name + ".uid") != OK: return false
	return true
