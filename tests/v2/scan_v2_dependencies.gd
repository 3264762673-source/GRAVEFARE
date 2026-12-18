extends SceneTree
## D40-PACK: what the V2 campaign build really needs. Starting from the entry scene, GameRoot, the
## autoloads, the V2 campaign levels and the training room, follows ResourceLoader.get_dependencies
## recursively plus every "res://..." string literal found in reached scripts and text resources
## (load() / preload() / path constants). Prints V2_DEPS_RESULT with the reached set per top
## directory and writes the full list to $CHECK_OUT/v2_deps.json.
## User args: extra start paths, and `--stop=<res:// prefix>` entries that are not followed (the
## old-mode entry points: hidden menu rows that would load Hero Squad / classic chapters). The
## second scan with the stops tells what the V2 campaign itself shares with the old modes.
## Run: engine-cli check run --project <game> --headless --script <game>/tests/v2/scan_v2_dependencies.gd

const ROOTS: Array[String] = [
	"res://scenes/Main.tscn",
	"res://game/GameRoot.tscn",
	"res://game/v2/campaign/campaign.tres",
	"res://game/v2/training/V2Training.tscn",
]

var reached: Dictionary = {}
var queue: Array[String] = []
var via: Dictionary = {}
var stops: Array[String] = []
var stopped: Dictionary = {}


func _initialize() -> void:
	var starts: Array[String] = ROOTS.duplicate()
	# Autoloads.
	for prop in ProjectSettings.get_property_list():
		var name: String = prop.name
		if name.begins_with("autoload/"):
			var value: String = String(ProjectSettings.get_setting(name)).trim_prefix("*")
			starts.append(value)
	# Campaign mission scenes.
	var campaign: Resource = load("res://game/v2/campaign/campaign.tres")
	if campaign != null:
		for m in campaign.get("missions"):
			starts.append(String(m.get("scene_path")))
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--stop="):
			stops.append(arg.trim_prefix("--stop="))
		else:
			starts.append(arg)
	for s in starts:
		_push(s, "root")
	while not queue.is_empty():
		var path: String = queue.pop_front()
		_visit(path)
	var groups: Dictionary = {}
	for p: String in reached.keys():
		var parts := p.trim_prefix("res://").split("/")
		var key := "/".join(parts.slice(0, mini(3, parts.size() - 1))) if parts.size() > 1 else parts[0]
		groups[key] = int(groups.get(key, 0)) + 1
	var out := OS.get_environment("CHECK_OUT")
	var data := {"count": reached.size(), "groups": groups, "files": reached.keys(), "via": via,
		"stops": stops, "stopped": stopped}
	if out != "":
		var f := FileAccess.open(out.path_join("v2_deps.json"), FileAccess.WRITE)
		f.store_string(JSON.stringify(data, " "))
		f.close()
		var r := FileAccess.open(out.path_join("result.json"), FileAccess.WRITE)
		r.store_string(JSON.stringify({"ok": true, "data": {"count": reached.size()}}))
		r.close()
	print("V2_DEPS_RESULT reached=%d" % reached.size())
	quit()


func _push(path: String, from: String) -> void:
	if path.is_empty() or not path.begins_with("res://"):
		return
	if path.begins_with("uid://"):
		return
	if reached.has(path):
		return
	for s in stops:
		if path.begins_with(s):
			stopped[path] = from
			return
	if not ResourceLoader.exists(path) and not FileAccess.file_exists(path) and not DirAccess.dir_exists_absolute(path):
		return
	reached[path] = true
	via[path] = from
	queue.append(path)


func _visit(path: String) -> void:
	if DirAccess.dir_exists_absolute(path):
		return
	for dep in ResourceLoader.get_dependencies(path):
		var parts: PackedStringArray = dep.split("::")
		var target: String = parts[parts.size() - 1]
		if target.begins_with("uid://"):
			var id := ResourceUID.text_to_id(target)
			if ResourceUID.has_id(id):
				target = ResourceUID.get_id_path(id)
		_push(target, path)
	var ext := path.get_extension()
	if ext in ["gd", "tscn", "tres", "gdshader", "json", "cfg"]:
		var text := FileAccess.get_file_as_string(path)
		var rx := RegEx.new()
		rx.compile("res://[A-Za-z0-9_./%{}\\-]+")
		for m in rx.search_all(text):
			var s := m.get_string()
			if s.contains("%") or s.contains("{"):
				# Formatted path: keep its directory prefix as a reached directory marker.
				_mark_pattern(s, path)
				continue
			_push(s.trim_suffix("."), path)


## Formatted paths ("res://game/data/enemies/%s.tres"): reach every file in that directory that
## matches the static prefix and suffix.
func _mark_pattern(pattern: String, from: String) -> void:
	var cut := pattern.find("%")
	var cut2 := pattern.find("{")
	if cut < 0 or (cut2 >= 0 and cut2 < cut):
		cut = cut2
	var head := pattern.substr(0, cut)
	var dir := head.get_base_dir()
	var prefix := head.get_file()
	var tail := pattern.substr(cut).get_extension()
	var d := DirAccess.open(dir)
	if d == null:
		return
	for f in d.get_files():
		if f.ends_with(".import") or f.ends_with(".uid"):
			continue
		if f.begins_with(prefix) and (tail == "" or f.get_extension() == tail):
			_push(dir.path_join(f), from + " (pattern " + pattern + ")")
