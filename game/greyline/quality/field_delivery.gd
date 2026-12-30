extends Node
## One loader for a campaign. Resources are mounted by the SDK only. Jobs from
## unrelated selections can finish, but only the current caller may enter play.

const Loader = preload("res://addons/gamewave_sdk/assets/resource_packs.gd")
const MANIFEST := "res://resource-packs/manifest.json"
const REELS := "res://assets/client/greyline/reels/"
const TERMINAL := ["resource_pack_policy", "PACK_UNKNOWN", "PACK_FILE_CONFLICT", "PACK_MOUNT", "PACK_CONFIG"]
var _loader: Loader
var _groups := {}
var _bytes := {}
var _imports := {}
var _denied := {}
var _film_epoch := 0
var _movies := {}
var _catalog_error := false


static func install(host: Node) -> Node:
	if not FileAccess.file_exists(MANIFEST):
		return null
	var catalog: Variant = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST))
	if catalog is Dictionary and catalog.get("packs") == []:
		return null
	var owner: Node = load("res://game/greyline/quality/field_delivery.gd").new()
	owner.name = "FieldDelivery"
	owner.process_mode = Node.PROCESS_MODE_ALWAYS
	host.add_child(owner)
	owner.add_to_group(&"field_delivery")
	owner._configure(catalog)
	return owner


func _configure(catalog: Variant) -> void:
	_catalog_error = true
	if not catalog is Dictionary or catalog.get("schema_version") != 1:
		return
	var base_url := ""
	var args := OS.get_cmdline_user_args()
	for i in args.size():
		if args[i] == "--resource-packs-url" and i + 1 < args.size():
			base_url = args[i + 1]
		elif args[i].begins_with("--resource-packs-url="):
			base_url = args[i].trim_prefix("--resource-packs-url=")
	_loader = Loader.new()
	add_child(_loader)
	if _loader.configure(catalog, base_url, {"max_concurrent_downloads": 2, "download_chunk_size": 262144}) != OK:
		return
	for row in catalog.packs:
		var id := String(row.id)
		var group := id.get_slice("_", 0)
		if not _groups.has(group):
			_groups[group] = []
		_groups[group].append(id)
		_bytes[id] = int(row.compressed_bytes)
		_imports[id] = row.files.filter(func(path: String) -> bool: return path.ends_with(".import"))
	_catalog_error = not _groups.has("station")


func mounted(group: String) -> bool:
	if _catalog_error or not _groups.has(group):
		return false
	for id in _groups[group]:
		if not _loader.is_mounted(id):
			return false
	return true


# The boot UID cache omits deferred imports. Read only the SDK-verified
# sidecars and never replace a previously registered resource.
func _index_imports(id: String) -> void:
	for path: String in _imports.get(id, []):
		var cfg := ConfigFile.new()
		if cfg.load(path) != OK:
			continue
		var uid := ResourceUID.text_to_id(str(cfg.get_value("remap", "uid", "")))
		if uid != ResourceUID.INVALID_ID and not ResourceUID.has_id(uid):
			ResourceUID.add_id(uid, path.trim_suffix(".import"))
	_imports.erase(id)


func _fetch(id: String, job: Dictionary) -> void:
	var result := await _loader.ensure(id)
	if not is_inside_tree():
		return
	if result.ok:
		_index_imports(id)
		job.done += _bytes[id]
	else:
		if result.code in TERMINAL:
			_denied[id] = result.code
		job.error = result.code
		push_warning("FIELD_PACK %s %s" % [id, result.code])
	job.active -= 1


func _batch(groups: Array, panel: Node = null, epoch: int = -1) -> String:
	if _catalog_error:
		return "PACK_CONFIG"
	var pending := []
	var total := 0
	var job := {"active": 0, "done": 0, "error": ""}
	for group in groups:
		if not _groups.has(group):
			return "PACK_CONFIG"
		for id in _groups[group]:
			if _denied.has(id):
				return _denied[id]
			total += int(_bytes[id])
			if _loader.is_mounted(id):
				_index_imports(id)
				job.done += _bytes[id]
			else:
				pending.append(id)
	var last := -1
	while not pending.is_empty() or job.active > 0:
		if epoch >= 0 and epoch != _film_epoch:
			return "PACK_CANCELLED"
		if is_instance_valid(panel) and panel.cancelled:
			return "PACK_CANCELLED"
		if job.error != "":
			return job.error
		while job.active < (2 if epoch < 0 else 1) and not pending.is_empty() and job.error == "":
			job.active += 1
			_fetch(pending.pop_front(), job)
		if is_instance_valid(panel) and last != job.done:
			last = job.done
			panel.set_bytes(last, total)
		await get_tree().process_frame
		if not is_inside_tree():
			return "PACK_CANCELLED"
	if is_instance_valid(panel) and job.error == "":
		panel.set_bytes(total, total)
	return job.error


func require_groups(groups: Array, cover: CanvasLayer, first: bool) -> bool:
	# Chapter five also uses the optional portrait rig in its mandatory finale.
	if "map5" in groups and "report" not in groups and _groups.has("report"):
		groups = groups + ["report"]
	if not _catalog_error and groups.all(func(key: String) -> bool: return mounted(key)):
		return true
	if cover == null:
		return await _batch(groups) == ""
	var panel: Node = load("res://game/greyline/quality/Transfer.tscn").instantiate()
	panel.process_mode = Node.PROCESS_MODE_ALWAYS
	cover.add_child(panel)
	panel.begin(cover, first)
	var ok := false
	while is_inside_tree() and is_instance_valid(panel):
		var code := await _batch(groups, panel)
		if not is_inside_tree() or not is_instance_valid(panel):
			return false
		if code == "":
			ok = true
			break
		if code == "PACK_CANCELLED" or not await panel.offer_retry(code, code not in TERMINAL):
			break
	if is_instance_valid(panel):
		panel.queue_free()
	if is_instance_valid(cover):
		cover.set_progress(0.0)
	return ok


func attach_world_fonts(theme: Theme) -> void:
	if theme == null or await _batch(["type"]) != "" or not is_inside_tree():
		return
	var fallback := theme.default_font.fallbacks.duplicate()
	for suffix in ["", "JP", "KR", "SC", "TC"]:
		var font := load("res://assets/fonts/generated/NotoSans%s-400.woff2" % suffix) as FontFile
		if font != null and not fallback.has(font):
			font.allow_system_fallback = false
			fallback.append(font)
	theme.default_font.fallbacks = fallback


func prefetch(chapter: int) -> void:
	if chapter in [1, 2]:
		var groups: Array[String] = ["field", "map%d" % chapter]
		# Older hosted catalogs put shared transition dependencies in later.
		# Use it when present while keeping locally generated catalogs valid.
		if chapter == 2 and _groups.has("later"):
			groups.append("later")
		await _batch(groups)


# A win must stay actionable without a network connection. This optional
# rig streams over the already visible scorecard, separately from map five.
func request_portrait() -> bool:
	if not _groups.has("report"):
		return false
	if not mounted("report"):
		if await _batch(["report"]) != "":
			return false
	return is_inside_tree() and mounted("report")


func projection(chapter: int) -> void:
	# Optional video never gates the next chapter. Do not fetch the next
	# map here: paid maps must wait for the ticket check.
	_film_epoch += 1
	var epoch := _film_epoch
	var group := "epilogue" if chapter == 5 else "film%d" % (chapter + 1)
	if await _batch([group], null, epoch) != "" or not is_inside_tree() or epoch != _film_epoch:
		return
	var names := ["after_two_taps"] if chapter == 5 else ["transit%d%d" % [chapter, chapter+1], "transit%d%d_tail" % [chapter, chapter+1]]
	for clip in names:
		if not _movies.has(clip):
			await _unpack(clip, epoch)


func _unpack(clip: String, epoch: int) -> void:
	var target := "user://field_%s.ogv" % clip
	var sink := FileAccess.open(target, FileAccess.WRITE)
	if sink == null:
		return
	var total := 0
	var complete := false
	for part in 16:
		var path := REELS + "%s_%02d.res" % [clip, part]
		var reel := ResourceLoader.load(path, "Resource", ResourceLoader.CACHE_MODE_IGNORE)
		if reel == null or not reel.has_meta("frames"):
			_discard_movie(sink, target)
			return
		total = int(reel.get_meta("total"))
		var data: PackedByteArray = reel.get_meta("frames")
		for start in range(0, data.size(), 524288):
			if epoch != _film_epoch:
				_discard_movie(sink, target)
				return
			sink.store_buffer(data.slice(start, start + 524288))
			if sink.get_error() != OK:
				_discard_movie(sink, target)
				return
			await get_tree().process_frame
			if not is_inside_tree():
				_discard_movie(sink, target)
				return
		if sink.get_position() == total:
			complete = true
			break
	if complete:
		sink.close()
		_movies[clip] = target
	else:
		_discard_movie(sink, target)


func _discard_movie(sink: FileAccess, target: String) -> void:
	if sink != null:
		sink.close()
	if FileAccess.file_exists(target):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(target))


static func resolve(tree: SceneTree, path: String) -> String:
	var service := tree.get_first_node_in_group(&"field_delivery")
	if service == null:
		return path
	return service.movie(path)


func movie(path: String) -> String:
	return _movies.get(path.get_file().get_basename(), "")


func _exit_tree() -> void:
	_film_epoch += 1
	if is_instance_valid(_loader):
		_loader.cancel_pending()
