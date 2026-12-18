extends SceneTree
## FX-03 tool: writes surface_material_override entries for FX-03 environment slots into the
## authorised wrapper scenes (usage A of the slot contract). Only adds override properties,
## the matching ext_resource lines and an [editable] marker for the model instance; it never
## touches geometry, collision, lights or node structure. Re-running is idempotent.
##   engine-cli check run --project <game> --script <game>/effects/env/tools/apply_env_overrides.gd --label FX-03 --headless [-- --dry-run]

const EnvMaterials = preload("res://effects/env/env_materials.gd")
const PREFIXES: Array[String] = ["ENV-C1-", "ENV-C2-", "ENV-C3-", "ENV-C4-"]
const EXTRA_DIRS: Array[String] = [
	"PROP-NEON-SIGNS", "PROP-EXIT-ELEVATOR", "PROP-OFFICE",
	"PROP-C3-MOON-CRT", "PROP-C3-CARROT-PAD", "PROP-C4-NULL-SIGN",
]
## Local placeholders replaced by FX-03 materials.
const REPLACE_PATHS: Dictionary = {
	"res://assets/models/ENV-C2-LIGHT/LAMP_AMBER_FLICKER.tres": "res://effects/env/materials/lamp_amber_flicker.tres",
}

var _report: Dictionary = {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var dry := "--dry-run" in OS.get_cmdline_user_args()
	var scenes: Array[String] = []
	for dir_name in DirAccess.get_directories_at("res://assets/models"):
		var wanted := dir_name in EXTRA_DIRS
		for p in PREFIXES:
			if dir_name.begins_with(p):
				wanted = true
		if not wanted:
			continue
		for f in DirAccess.get_files_at("res://assets/models/" + dir_name):
			if f.ends_with(".tscn"):
				scenes.append("res://assets/models/%s/%s" % [dir_name, f])
	var ok := true
	for path in scenes:
		var r := _patch(path, dry)
		_report[path] = r
		if r.has("error"):
			ok = false
	var out := OS.get_environment("CHECK_OUT")
	if not out.is_empty():
		var f := FileAccess.open(out.path_join("result.json"), FileAccess.WRITE)
		f.store_string(JSON.stringify({"ok": ok, "data": _report}, " "))
	print("FX03_APPLY_OVERRIDES_RESULT scenes=%d ok=%s" % [scenes.size(), ok])
	quit()


func _patch(path: String, dry: bool) -> Dictionary:
	var text := FileAccess.get_file_as_string(path)
	var original := text
	for old_path: String in REPLACE_PATHS:
		text = text.replace('path="%s"' % old_path, 'path="%s"' % REPLACE_PATHS[old_path])
	var inst: Node = (load(path) as PackedScene).instantiate()
	# node path -> {surface: material file}
	var wanted: Dictionary = {}
	var instances: Dictionary = {}
	for node: Node in inst.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null:
			continue
		for s in mi.mesh.get_surface_count():
			if mi.get_surface_override_material(s) != null:
				continue
			var src: Material = mi.mesh.surface_get_material(s)
			if src == null:
				continue
			var file := EnvMaterials.file_for(src.resource_name)
			if file.is_empty():
				continue
			var np := String(inst.get_path_to(mi))
			if not wanted.has(np):
				wanted[np] = {}
			(wanted[np] as Dictionary)[s] = file
			# The instanced GLB root that owns this mesh (for the [editable] marker).
			var owner_node: Node = mi.owner
			if owner_node != null and owner_node != inst:
				instances[String(inst.get_path_to(owner_node))] = true
	inst.free()
	var added: Array[String] = []
	for np: String in wanted:
		var surfaces: Dictionary = wanted[np]
		for s: int in surfaces:
			var res_id := _ensure_ext_resource(text, surfaces[s])
			text = res_id[1]
			text = _set_override(text, np, s, res_id[0])
			added.append("%s#%d=%s" % [np, s, String(surfaces[s]).get_file()])
	for ip: String in instances:
		var marker := '[editable path="%s"]' % ip
		if not text.contains(marker):
			text = text.rstrip("\n") + "\n\n" + marker + "\n"
	var changed := text != original
	if changed and not dry:
		var f := FileAccess.open(path, FileAccess.WRITE)
		f.store_string(text)
		f.close()
	return {"changed": changed, "overrides": added}


## Returns [id, text] for an ext_resource of the material, adding it when missing.
func _ensure_ext_resource(text: String, file: String) -> Array:
	var rx := RegEx.create_from_string('\\[ext_resource type="Material"[^\\]]*path="%s"[^\\]]*id="([^"]+)"\\]' % file)
	var m := rx.search(text)
	if m != null:
		return [m.get_string(1), text]
	var id := "fx03_" + file.get_file().get_basename()
	var line := '[ext_resource type="Material" path="%s" id="%s"]' % [file, id]
	var last := text.rfind("[ext_resource ")
	var insert_at: int
	if last >= 0:
		insert_at = text.find("\n", last) + 1
	else:
		insert_at = text.find("\n") + 1
		line = "\n" + line
	text = text.substr(0, insert_at) + line + "\n" + text.substr(insert_at)
	return [id, text]


func _set_override(text: String, node_path: String, surface: int, res_id: String) -> String:
	var slash := node_path.rfind("/")
	var node_name := node_path.substr(slash + 1) if slash >= 0 else node_path
	var parent := node_path.substr(0, slash) if slash >= 0 else "."
	var prop := "surface_material_override/%d = ExtResource(\"%s\")" % [surface, res_id]
	var header := '[node name="%s" parent="%s"]' % [node_name, parent]
	var at := text.find(header)
	if at < 0:
		var block := header + "\n" + prop + "\n"
		var editable_at := text.find("\n[editable ")
		if editable_at >= 0:
			return text.substr(0, editable_at + 1) + block + "\n" + text.substr(editable_at + 1)
		return text.rstrip("\n") + "\n\n" + block
	var body_start := text.find("\n", at) + 1
	var next_section := text.find("\n[", body_start)
	var body_end := next_section + 1 if next_section >= 0 else text.length()
	var body := text.substr(body_start, body_end - body_start)
	var key := "surface_material_override/%d = " % surface
	var lines := body.split("\n")
	var replaced := false
	for i in lines.size():
		if lines[i].begins_with(key):
			lines[i] = prop
			replaced = true
	if not replaced:
		lines.insert(0, prop)
	return text.substr(0, body_start) + "\n".join(lines) + text.substr(body_end)
