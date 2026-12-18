extends Node

signal finished(success: bool)

class Source:
	var url: String
	var sha256: String

var _started := false
var _retired := false
var _request: HTTPRequest

func start(target: FontVariation, cache_directory: String = "user://font-cache") -> void:
	if _started or _retired:
		return
	_started = true
	var entries: Variant = target.get_meta("remote_fonts", [])
	var sources: Array[Source] = []
	if entries is Array:
		for entry: Variant in entries:
			if not entry is Dictionary or not entry.get("url") is String or not entry.get("sha256") is String:
				finished.emit(false)
				return
			var source := Source.new()
			source.url = entry["url"]
			source.sha256 = entry["sha256"]
			if source.sha256.length() != 64 or not source.sha256.is_valid_hex_number():
				finished.emit(false)
				return
			sources.append(source)
	if sources.is_empty():
		finished.emit(false)
		return
	var fonts: Array[Font] = []
	for source: Source in sources:
		var font: FontFile = await _load_font(source, cache_directory)
		if _retired or is_queued_for_deletion():
			return
		if font == null:
			push_warning("700 字重加载失败，继续使用随包的 400 字重。")
			finished.emit(false)
			return
		fonts.append(font)
	# 整条后备链就绪后再发布；保留资源身份，让已有控件收到 changed。
	target.fallbacks = fonts.slice(1)
	target.base_font = fonts[0]
	finished.emit(true)

func _load_font(source: Source, cache_directory: String) -> FontFile:
	var cache_path := cache_directory.path_join(source.sha256 + ".woff2")
	if FileAccess.file_exists(cache_path):
		var cached := _decode_font(FileAccess.get_file_as_bytes(cache_path), source.sha256)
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
	var font := _decode_font(body, source.sha256)
	if font != null and DirAccess.make_dir_recursive_absolute(cache_directory) == OK:
		var file := FileAccess.open(cache_path, FileAccess.WRITE)
		if file != null:
			file.store_buffer(body)
			file.close()
	return font

func _decode_font(bytes: PackedByteArray, sha256: String) -> FontFile:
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
