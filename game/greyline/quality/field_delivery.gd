extends Node
## One loader for a campaign. Resources are mounted by the SDK only. Jobs from
## unrelated selections can finish, but only the current caller may enter play.

signal movie_ready(clip: String)

const Loader = preload("res://addons/gamewave_sdk/assets/resource_packs.gd")
const Cinema = preload("res://game/greyline/transit/cinema.gd")
const MANIFEST := "res://resource-packs/manifest.json"
const PACK_DOWNLOADS := 3
const PACK_CHUNK := 512 * 1024
# Only accept shared resources for the chapter the caller already admitted.
# Older manifests leave them in field. Optional groups may be absent.
const CHAPTER_EXTRAS := {
	# The field player, close-ups and RelayCast share the displayed equipment.
	"field": ["showcase"],
	"map2": ["later"],
	"map3": ["route", "freight"],
	"map4": ["route", "wings"],
	"map5": ["route", "freight", "wings", "report"],
}
const REELS := "res://assets/client/greyline/reels/"
const TERMINAL := ["resource_pack_policy", "PACK_UNKNOWN", "PACK_FILE_CONFLICT", "PACK_MOUNT", "PACK_CONFIG"]
var _loader: Loader
var _groups := {}
var _bytes := {}
var _received := {}
var _imports := {}
var _denied := {}
var _film_epoch := 0
var _projecting := 0
var reel_activity_ms := 0
var _projection_tier: StringName = &""
var _bridge: GameWaveHostBridge
var _subscription := 0
var cinema_tier: StringName = &"low"
var _reel_sink: FileAccess
var _temporary := ""
var _movies := {}
var _catalog_error := false
var _last_group_error := ""
var _last_cinema_cancelled := false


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


func _ready() -> void:
	if not OS.has_feature("android") or OS.has_feature("web"):
		return
	_bridge = await GameWave.host_bridge()
	if not is_inside_tree() or not is_instance_valid(_bridge):
		return
	_subscription = _bridge.subscribe("game.info_changed", _refresh_profile)
	_refresh_profile({})


func _refresh_profile(_payload: Dictionary) -> void:
	var reply := _bridge.get_mobile_info()
	var data: Variant = reply.get("data")
	var profile: Variant = data.get("selected_profile") if reply.get("status") == "ok" and data is Dictionary else null
	cinema_tier = Cinema.delivery_tier(OS.has_feature("android") and not OS.has_feature("web"), profile)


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
	var options := {"max_concurrent_downloads": PACK_DOWNLOADS, "download_chunk_size": PACK_CHUNK}
	if _loader.configure(catalog, base_url, options) != OK:
		return
	_loader.pack_progress.connect(_pack_progress)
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
	for extra in CHAPTER_EXTRAS.get(group, []):
		if _groups.has(extra) and not mounted(extra):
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


func _pack_progress(id: String, received: int, total: int) -> void:
	# The SDK reports snapshots, not deltas. A retry may restart from zero.
	if _projecting in [1, 2, 3, 4] and received > int(_received.get(id, 0)):
		var group := id.get_slice("_", 0)
		if group == _cinema_pack_id(_projecting, _projection_tier) or group == "film%d" % (_projecting + 1):
			reel_activity_ms = Time.get_ticks_msec()
	_received[id] = clampi(received, 0, total)


func _fetch(id: String, job: Dictionary) -> void:
	job.active.append(id)
	var result := await _loader.ensure(id)
	if not is_inside_tree():
		return
	job.active.erase(id)
	_received.erase(id)
	if result.ok:
		_index_imports(id)
		job.done += _bytes[id]
	else:
		if result.code in TERMINAL:
			_denied[id] = result.code
		job.error = result.code
		push_warning("FIELD_PACK %s %s" % [id, result.code])


func _batch(groups: Array, panel: Node = null, epoch: int = -1, current: Callable = Callable()) -> String:
	if _catalog_error:
		return "PACK_CONFIG"
	var pending := []
	var total := 0
	var job := {"active": [], "done": 0, "error": ""}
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
	while not pending.is_empty() or not job.active.is_empty():
		if epoch >= 0 and epoch != _film_epoch:
			return "PACK_CANCELLED"
		if not current.is_null() and (not current.is_valid() or not current.call()):
			return "PACK_CANCELLED"
		# The first chapter cover is BootVeil, while retryable transfers use the
		# Transfer panel. Only the latter exposes `cancelled`.
		if is_instance_valid(panel) and bool(panel.get(&"cancelled")):
			return "PACK_CANCELLED"
		if job.error != "":
			return job.error
		var limit := PACK_DOWNLOADS if epoch < 0 and current.is_null() else 1
		while job.active.size() < limit and not pending.is_empty() and job.error == "":
			_fetch(pending.pop_front(), job)
		if is_instance_valid(panel):
			var shown: int = job.done
			for id in job.active:
				shown += int(_received.get(id, 0))
			# Downloaded bytes can precede verification. Only mounts finish the bar.
			if job.done < total:
				shown = mini(shown, total - 1)
			if last != shown:
				last = shown
				panel.set_bytes(last, total)
		await get_tree().process_frame
		if not is_inside_tree():
			return "PACK_CANCELLED"
	if is_instance_valid(panel) and job.error == "":
		panel.set_bytes(total, total)
	return job.error


func _required_groups(groups: Array) -> Array:
	var required := groups.duplicate()
	for group in groups:
		for extra in CHAPTER_EXTRAS.get(group, []):
			if _groups.has(extra) and not required.has(extra):
				required.append(extra)
	return required


func require_groups(groups: Array, cover: CanvasLayer, first: bool) -> bool:
	_last_group_error = ""
	groups = _required_groups(groups)
	if not _catalog_error and groups.all(func(key: String) -> bool: return mounted(key)):
		return true
	if cover == null:
		_last_group_error = await _batch(groups)
		return _last_group_error == ""
	var panel: Node = load("res://game/greyline/quality/Transfer.tscn").instantiate()
	panel.process_mode = Node.PROCESS_MODE_ALWAYS
	cover.add_child(panel)
	panel.begin(cover, first)
	# The transfer controls belong beneath the film. They become usable on skip.
	var film := cover.get_node_or_null("Transit")
	if film != null:
		cover.move_child(film, -1)
	var ok := false
	while is_inside_tree() and is_instance_valid(panel):
		var code := await _batch(groups, panel)
		if not is_inside_tree() or not is_instance_valid(panel):
			_last_group_error = "PACK_CANCELLED"
			return false
		if code == "":
			ok = true
			break
		_last_group_error = code
		if is_instance_valid(film):
			film.close("fail")
		if code == "PACK_CANCELLED" or not await panel.offer_retry(code, code not in TERMINAL):
			break
	if is_instance_valid(panel):
		panel.queue_free()
	if is_instance_valid(cover):
		cover.set_progress(0.0)
	return ok


## Queue only one optional pack at a time. On selection the chapter can join
## its in-flight SDK request and take over the remaining packs with progress.
func request_showcase(current: Callable) -> bool:
	if not _groups.has("showcase") or not current.is_valid() or not current.call():
		return false
	return await _batch(["showcase"], null, -1, current) == ""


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


func prefetch(chapter: int, tier: StringName = &"") -> void:
	if chapter in [1, 2]:
		await _batch(_required_groups(["field", "map%d" % chapter]))
	# Warm only the tier selected by the caller. This keeps high and low cinema
	# payloads in separate packs and lets the transition join the verified cache.
	if chapter == 2 and tier in [&"high", &"low"]:
		await projection(1, tier)


# A win must stay actionable without a network connection. This optional
# rig streams over the already visible scorecard, separately from map five.
func request_portrait() -> bool:
	if not _groups.has("report"):
		return false
	if not mounted("report"):
		if await _batch(["report"]) != "":
			return false
	return is_inside_tree() and mounted("report")


func _cinema_pack_id(chapter: int, tier: StringName) -> String:
	var selected := "high" if tier == &"high" else "low"
	return "cinema-%s-t%d%d" % [selected, chapter, chapter + 1]


func require_cinema_tier(chapter: int, tier: StringName, cover: CanvasLayer = null) -> bool:
	_last_cinema_cancelled = false
	# Local editor runs have no generated Schema v1 catalog. The source files
	# remain directly loadable there, while exported clients mount the selected
	# chapter pack before Transit receives its first frame.
	if chapter < 1 or chapter > 4:
		return true
	Cinema.register_bundled_variants()
	var pack_id := _cinema_pack_id(chapter, tier)
	if not _groups.has(pack_id):
		return true
	var epoch := _film_epoch
	# The cover is a CanvasLayer, never a Transfer panel. Background jobs have
	# no UI owner, and must retire before a different reel uses the shared sink.
	if cover != null:
		if not await require_groups([pack_id], cover, false):
			_last_cinema_cancelled = _last_group_error == "PACK_CANCELLED"
			return false
	elif await _batch([pack_id], null, epoch) != "":
		return false
	if not _current(epoch):
		return false
	var selected := "high" if tier == &"high" else "low"
	var clip := "transit%d%d_%s" % [chapter, chapter + 1, selected]
	var tail := "transit%d%d_tail_%s" % [chapter, chapter + 1, selected]
	for name in [clip, tail]:
		var target := "user://field_%s.ogv" % name
		if Cinema.valid(name, target):
			_movies[name] = target
			_movies[Cinema.path(name).get_file().get_basename()] = target
			continue
		await _unpack(name, epoch)
		if not _current(epoch) or not _movies.has(name):
			return false
	return true


func cinema_cancelled() -> bool:
	return _last_cinema_cancelled


func projection(chapter: int, tier: StringName = &"", allow_download: bool = true) -> void:
	# Optional video never gates the next chapter. Do not fetch the next
	# map here: paid maps must wait for the ticket check.
	if chapter < 1 or chapter > 5 or (preparing(chapter) and tier == _projection_tier):
		return
	cancel_projection()
	var epoch := _film_epoch
	_projecting = chapter
	reel_activity_ms = Time.get_ticks_msec()
	_projection_tier = tier
	# Give any required map requests first use of the SDK download slots.
	await get_tree().process_frame
	if not _current(epoch):
		return
	var main := "transit%d%d" % [chapter, chapter + 1]
	var has_tier := chapter < 5 and tier in [&"high", &"low"] and _groups.has(_cinema_pack_id(chapter, tier))
	var group := "epilogue" if chapter == 5 else "film%d" % (chapter + 1)
	if not allow_download and not mounted(_cinema_pack_id(chapter, tier) if has_tier else group):
		_projecting = 0
		return
	if has_tier:
		var ready := await require_cinema_tier(chapter, tier)
		if not _current(epoch):
			return
		if ready:
			# Cached clips do not emit _unpack's per-file signal.
			movie_ready.emit(main)
			if _current(epoch):
				_projecting = 0
			return
	# Older manifests and failed optional tiers can still show the base film.
	var names := ["after_two_taps"] if chapter == 5 else [main, main + "_tail"]
	var pending: Array[String] = []
	for clip: String in names:
		var target := "user://field_%s.ogv" % clip
		if Cinema.valid(clip, target):
			_movies[clip] = target
			movie_ready.emit(clip)
			if not _current(epoch):
				return
		else:
			_movies.erase(clip)
			pending.append(clip)
	if not pending.is_empty():
		if (allow_download or mounted(group)) and await _batch([group], null, epoch) == "":
			for clip in pending:
				if not _current(epoch):
					return
				await _unpack(clip, epoch)
	if _current(epoch):
		_projecting = 0


func preparing(chapter: int) -> bool:
	return _projecting == chapter and chapter > 0


func _current(epoch: int) -> bool:
	return epoch == _film_epoch and is_inside_tree() and not is_queued_for_deletion()


func cancel_projection() -> void:
	_film_epoch += 1
	_projecting = 0
	_discard_partial()


func _discard_partial() -> void:
	if _reel_sink != null:
		_reel_sink.close()
		_reel_sink = null
	if not _temporary.is_empty():
		DirAccess.remove_absolute(_temporary)
		_temporary = ""


func _unpack(clip: String, epoch: int) -> void:
	if not _current(epoch) or Cinema.metadata(clip).is_empty():
		return
	var target := "user://field_%s.ogv" % clip
	var partial := target + ".%d.part" % get_instance_id()
	_reel_sink = FileAccess.open(partial, FileAccess.WRITE)
	if _reel_sink == null:
		return
	_temporary = partial
	var complete := await _write_reels(clip, epoch)
	if not _current(epoch):
		# A newer request owns the sink. Cancellation already discarded ours.
		return
	_reel_sink.close()
	_reel_sink = null
	if not complete or not Cinema.valid(clip, partial) or DirAccess.rename_absolute(partial, target) != OK:
		_discard_partial()
		return
	_temporary = ""
	_movies[clip] = target
	_movies[Cinema.path(clip).get_file().get_basename()] = target
	movie_ready.emit(clip)


func _read_reel(clip: String, part: int) -> Resource:
	var reel_stem := clip
	if clip.ends_with("_high"):
		reel_stem = "high_" + clip.trim_suffix("_high")
	elif clip.ends_with("_low"):
		reel_stem = "low_" + clip.trim_suffix("_low")
	var path := REELS + "%s_%02d.res" % [reel_stem, part]
	if not FileAccess.file_exists(path):
		return null
	return ResourceLoader.load(path, "Resource", ResourceLoader.CACHE_MODE_IGNORE)


func _write_reels(clip: String, epoch: int) -> bool:
	var total: int = int(Cinema.metadata(clip).get("bytes", 0))
	if total <= 0:
		return false
	for part in 16:
		var reel := _read_reel(clip, part)
		if reel == null or not reel.has_meta("total") or not reel.has_meta("frames"):
			return false
		var declared: Variant = reel.get_meta("total")
		if not declared is int or declared != total or not reel.get_meta("frames") is PackedByteArray:
			return false
		var data: PackedByteArray = reel.get_meta("frames")
		if data.is_empty() or data.size() > total - _reel_sink.get_position():
			return false
		for start in range(0, data.size(), 524288):
			if not _reel_sink.store_buffer(data.slice(start, start + 524288)):
				return false
			reel_activity_ms = Time.get_ticks_msec()
			await get_tree().process_frame
			if not _current(epoch):
				return false
		if _reel_sink.get_position() == total:
			return _reel_sink.get_error() == OK
	return false


static func resolve(tree: SceneTree, path: String) -> String:
	var service := tree.get_first_node_in_group(&"field_delivery")
	if service == null:
		return path
	return service.movie(path)


func movie(path: String) -> String:
	var clip := path.get_file().get_basename()
	if _movies.has(clip):
		return _movies[clip]
	# Quality-selected local clips are already in the client pack. Returning the
	# authored path keeps them usable when no optional reel was downloaded.
	return path if FileAccess.file_exists(path) else ""


func _exit_tree() -> void:
	if _subscription != 0 and is_instance_valid(_bridge):
		_bridge.unsubscribe(_subscription)
	cancel_projection()
	if is_instance_valid(_loader):
		_loader.cancel_pending()
