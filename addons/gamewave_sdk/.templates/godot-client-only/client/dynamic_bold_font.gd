extends Node

signal finished(success: bool)

class Source:
	var slot: int
	var url: String
	var sha256: String

var _started := false
var _retired := false
var _request: HTTPRequest

func start(target: FontVariation, cache_directory: String = "user://font-cache") -> void:
	if _started or _retired:
		return
	_started = true
	if target == null or not OS.has_feature("threads"):
		finished.emit(false)
		return
	var entries: Variant = target.get_meta("remote_fonts", [])
	var sources: Array[Source] = []
	var slot_count := 0
	if entries is Array:
		slot_count = entries.size()
		for index: int in entries.size():
			var entry: Variant = entries[index]
			if entry == null:
				continue
			if not entry is Dictionary or not entry.get("url") is String or not entry.get("sha256") is String:
				finished.emit(false)
				return
			var source := Source.new()
			source.slot = index
			source.url = entry["url"]
			source.sha256 = entry["sha256"]
			if source.sha256.length() != 64 or not source.sha256.is_valid_hex_number():
				finished.emit(false)
				return
			sources.append(source)
	if sources.is_empty():
		finished.emit(false)
		return
	var loaded_by_slot: Dictionary = {}
	for source: Source in sources:
		var font: FontFile = await _load_font(source, cache_directory)
		if _retired or is_queued_for_deletion():
			return
		if font == null:
			push_warning("Failed to load 700 weight font; continuing with bundled 400 weight.")
			finished.emit(false)
			return
		loaded_by_slot[source.slot] = font
	var merged := _merge_bold_chain(_extract_regular_chain(target), loaded_by_slot, slot_count)
	if merged.is_empty():
		finished.emit(false)
		return
	# Publish only after the full fallback chain is ready; keep resource identity so existing controls receive changed.
	target.fallbacks = merged.slice(1)
	target.base_font = merged[0]
	finished.emit(true)

func _extract_regular_chain(target: FontVariation) -> Array[Font]:
	var chain: Array[Font] = []
	if target.base_font is FontVariation:
		var regular_root := target.base_font as FontVariation
		if regular_root.base_font != null:
			var primary := FontVariation.new()
			primary.base_font = regular_root.base_font
			primary.variation_opentype = regular_root.variation_opentype.duplicate()
			chain.append(primary)
		for fallback: Font in regular_root.fallbacks:
			if fallback != null:
				chain.append(fallback)
	elif target.base_font != null:
		chain.append(target.base_font)
	for fallback: Font in target.fallbacks:
		if fallback != null:
			chain.append(fallback)
	return chain

func _merge_bold_chain(regular_chain: Array[Font], loaded_by_slot: Dictionary, slot_count: int) -> Array[Font]:
	var total := maxi(regular_chain.size(), slot_count)
	var merged: Array[Font] = []
	for index: int in total:
		if loaded_by_slot.has(index):
			merged.append(loaded_by_slot[index])
		elif index < regular_chain.size():
			merged.append(regular_chain[index])
	return merged

func _load_font(source: Source, cache_directory: String) -> FontFile:
	var cache_path := cache_directory.path_join(source.sha256 + ".woff2")
	if FileAccess.file_exists(cache_path):
		var cached := await _prepare_font(get_tree(), source.sha256, PackedByteArray(), cache_path)
		if _retired or is_queued_for_deletion():
			return null
		if cached != null:
			return cached
	_request = HTTPRequest.new()
	_request.timeout = 30.0
	_request.body_size_limit = 33554432
	add_child(_request)
	if _request.request(source.url) != OK:
		_request.queue_free()
		return null
	var response: Array = await _request.request_completed
	_request.queue_free()
	if _retired or is_queued_for_deletion() or response[0] != HTTPRequest.RESULT_SUCCESS or response[1] != 200:
		return null
	var body: PackedByteArray = response[3]
	var font := await _prepare_font(get_tree(), source.sha256, body)
	if _retired or is_queued_for_deletion():
		return null
	if font != null and DirAccess.make_dir_recursive_absolute(cache_directory) == OK:
		var file := FileAccess.open(cache_path, FileAccess.WRITE)
		if file != null:
			file.store_buffer(body)
			file.close()
	return font

# The tree owns the join even if the requesting scene disappears mid-decode.
static func _prepare_font(tree: SceneTree, sha256: String, bytes: PackedByteArray, cache_path: String = "") -> FontFile:
	var worker := Thread.new()
	if worker.start(_decode_font.bind(sha256, bytes, cache_path)) != OK:
		return null
	tree.root.tree_exiting.connect(worker.wait_to_finish, CONNECT_ONE_SHOT)
	while worker.is_alive():
		await tree.process_frame
	tree.root.tree_exiting.disconnect(worker.wait_to_finish)
	return worker.wait_to_finish() as FontFile

# Only touch private data here. The caller publishes the font on the main thread.
static func _decode_font(sha256: String, bytes: PackedByteArray, cache_path: String) -> FontFile:
	if not cache_path.is_empty():
		bytes = FileAccess.get_file_as_bytes(cache_path)
	if bytes.is_empty():
		return null
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(bytes)
	if hash.finish().hex_encode() != sha256:
		return null
	var font := FontFile.new()
	font.allow_system_fallback = false
	font.data = bytes
	if font.get_supported_chars().is_empty() or font.get_font_weight() != 700:
		return null
	return font

func _exit_tree() -> void:
	_retired = true
	if is_instance_valid(_request):
		_request.cancel_request()
