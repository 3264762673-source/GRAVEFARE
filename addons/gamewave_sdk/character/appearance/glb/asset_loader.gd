## Bounded, hash-addressed GLB cache. No redirects or external glTF dependencies.
class_name CharacterAssetLoader
extends Node
## Maximum accepted GLB size in bytes.
const MAX_BYTES := Parts.MAX_GLB_BYTES
const Launch := preload("res://addons/gamewave_sdk/platform/contracts/common/capability_launch.gd")
const ResourceTask := preload("res://addons/gamewave_sdk/assets/resource_task.gd")
const Preparation := preload("res://addons/gamewave_sdk/character/appearance/preparation_queue.gd")
const Parts := preload("res://addons/gamewave_sdk/platform/contracts/profile/avatar_parts.gd")
## Maximum texture edge in pixels.
const MAX_TEXTURE_EDGE := 4096
## Maximum pixels per texture.
const MAX_TEXTURE_PIXELS := 32 * 1024 * 1024
const _WEB_READ_CHUNK_BYTES := 10 * 1024 * 1024
const _MAX_ASSET_ATTEMPTS := 8
const _MAX_GLB_VERTICES := 250000

enum CachePolicy { DEFAULT, RETRY_BROWSER_CONNECTION, BYPASS_BROWSER }

class Transfer extends RefCounted:
	var runner: CharacterAssetLoader
	var url: String
	var brotli: Dictionary
	var priority: int
	var browser_cache_suspect := false
	var consumers := 0
	var done := false
	var path := ""
	var error := ""

var _flight: Transfer
signal _first_attempt_failed

var _browser_cache_suspect := false
var _retry_transient := false
var _priority := 0
var _generation := 0
var _request: HTTPRequest
var _resource_task: Object
## Error code of the last failed [method fetch].
var last_error := ""

## Cancels any in-flight download.
func cancel() -> void:
	_generation += 1
	var task := _resource_task
	_resource_task = null
	ResourceTask.cancel(task)
	if _flight != null:
		_release(_flight)
	if is_instance_valid(_request):
		_request.cancel_request()
		_request.queue_free()
	_request = null

## Returns the local cache path of the GLB for [param d], downloading and verifying it (size, GLB header, SHA-256, texture limits) if absent. Hosts must be in [member CharacterDefinition.allowed_asset_hosts] or be local when allowed. Returns an empty string on failure and sets [member last_error].
func fetch(d: CharacterDescription, definition: CharacterDefinition) -> String:
	return await _fetch_reference(d.asset_url, d.asset_sha256, "glb", definition, d._asset_brotli, d._has_catalog_assets())

func _fetch_reference(url: String, digest: String, format: String, definition: CharacterDefinition, brotli: Dictionary = {}, catalog_asset := false) -> String:
	cancel()
	_browser_cache_suspect = false
	last_error = ""
	var generation := _generation
	var host := url.split("://", true, 1)[-1].split("/", true, 1)[0]
	if "@" in host or "#" in url: return _fail("ASSET_URL_REJECTED")
	var local := host.begins_with("127.0.0.1:") or host.begins_with("localhost:")
	if url.begins_with("http://") and not (definition.allow_local_assets and OS.is_debug_build() and local): return _fail("ASSET_URL_REJECTED")
	if not local and not (catalog_asset and url.begins_with("https://")) and host not in definition.allowed_asset_hosts: return _fail("ASSET_HOST_REJECTED")
	var queue := Preparation.for_tree(get_tree())
	var key := digest + "." + format
	var managed := _uses_resource_capability()
	var capability_host := Launch.host()
	var launch_generation: Variant = Launch.context().get("generation")
	if managed:
		if not is_instance_valid(capability_host): return _fail("ASSET_REQUEST_FAILED")
		# Every reference needs host authorization, including hits and mirrored URLs.
		var transfer_reference := [url, brotli.get("url", ""), brotli.get("sha256", ""),
			capability_host.get_instance_id(), launch_generation]
		key += ":" + JSON.stringify(transfer_reference).sha256_text()
	var delay := 5.0
	var attempts := 0
	while _current(generation):
		attempts += 1
		var path := await _join_flight(queue, key, url, digest, format, brotli, generation)
		if not _current(generation): return ""
		if managed and not Launch.matches(capability_host, launch_generation):
			return _fail("ASSET_REQUEST_FAILED")
		if path.is_empty() and attempts == 1:
			_first_attempt_failed.emit()
			if not _current(generation): return ""
		if last_error == "ASSET_HTTP_REJECTED":
			return _fail("ASSET_DOWNLOAD_FAILED")
		if last_error == "ASSET_REQUEST_REJECTED":
			return _fail("ASSET_REQUEST_FAILED")
		if not path.is_empty() or not _retry_transient or attempts >= _MAX_ASSET_ATTEMPTS:
			return path
		if last_error not in ["ASSET_DOWNLOAD_FAILED", "ASSET_REQUEST_FAILED"]:
			return path
		# Release the scheduler slot during backoff. Superseded requests never restart.
		await _retry_timer(delay * randf_range(0.85, 1.0)).timeout
		delay = _next_retry_delay(delay)
	return ""

# Network backoff follows elapsed time, including while gameplay is paused.
func _retry_timer(seconds: float) -> SceneTreeTimer:
	return get_tree().create_timer(seconds, true, false, true)

static func _next_retry_delay(seconds: float) -> float:
	return minf(seconds * 2.0, 300.0)

func _join_flight(queue: Node, key: String, url: String, digest: String, format: String, brotli: Dictionary, generation: int) -> String:
	var source := get_script()
	while _current(generation):
		var flight := queue.flights.get(key) as Transfer
		if flight == null or flight.consumers == 0:
			flight = Transfer.new()
			flight.browser_cache_suspect = _browser_cache_suspect
			flight.url = url
			flight.brotli = brotli.duplicate()
			flight.priority = _priority
			queue.flights[key] = flight
			queue.transfer(_run_flight.bind(queue, key, digest, format, flight, source), _queued_flight_wanted.bind(queue, key, flight), _priority)
		_flight = flight
		flight.consumers += 1
		while _current(generation) and not flight.done:
			await get_tree().process_frame
		if not _current(generation):
			return ""
		_release(flight)
		if not flight.path.is_empty():
			last_error = ""
			return flight.path
		# A different mirror or transfer hint can still succeed. Each consumer
		# authorizes its own URL before it can share a content-addressed result.
		if flight.url == url and flight.brotli == brotli:
			_browser_cache_suspect = _browser_cache_suspect or flight.browser_cache_suspect
			return _fail(flight.error)
	return ""

func _release(flight: Transfer) -> void:
	_flight = null
	flight.consumers -= 1
	if flight.consumers == 0 and not flight.done and is_instance_valid(flight.runner):
		flight.runner.cancel()

static func _queued_flight_wanted(queue: Node, key: String, flight: Transfer) -> bool:
	if flight.consumers > 0:
		return true
	if queue.flights.get(key) == flight:
		queue.flights.erase(key)
	return false

static func _run_flight(queue: Node, key: String, digest: String, format: String, flight: Transfer, script: Script) -> void:
	var runner := script.new() as CharacterAssetLoader
	flight.runner = runner
	runner._browser_cache_suspect = flight.browser_cache_suspect
	queue.add_child(runner)
	flight.path = await runner._fetch_verified(flight.url, digest, format, flight.brotli, queue, flight.priority)
	flight.browser_cache_suspect = runner._browser_cache_suspect
	flight.error = runner.last_error
	flight.done = true
	if queue.flights.get(key) == flight:
		queue.flights.erase(key)
	runner.queue_free()

func _current(generation: int) -> bool:
	return generation == _generation and is_inside_tree() and not is_queued_for_deletion()

func _fetch_verified(url: String, digest: String, format: String, brotli: Dictionary, queue: Node, priority: int) -> String:
	var generation := _generation
	var wanted := _current.bind(generation)
	var limit := MAX_BYTES if format == "glb" else (128 * 1024 if format == "json" else 4 * 1024 * 1024)
	var cache := "user://character_cache/" + digest + "." + format
	if not _uses_resource_capability() and FileAccess.file_exists(cache):
		var cached: Variant = await queue.in_background(_valid_cache.bind(cache, limit, digest, format), wanted, priority)
		if not _current(generation): return ""
		if cached == true: return cache
	var bytes := PackedByteArray()
	var policy := CachePolicy.DEFAULT
	if OS.has_feature("web"):
		policy = CachePolicy.BYPASS_BROWSER if _browser_cache_suspect else CachePolicy.RETRY_BROWSER_CONNECTION
	if format == "glb" and Parts.valid_brotli(brotli, url):
		var packed := await _download_reference(brotli.url, brotli.sha256, int(brotli.size_bytes), 60.0, generation, policy)
		if not _current(generation): return ""
		if not last_error.is_empty(): return ""
		var decoded: Variant = await queue.in_background(_decode.bind(packed, brotli, digest), wanted, priority)
		if not _current(generation): return ""
		bytes = decoded
		if bytes.is_empty(): return _fail("ASSET_INVALID")
	else:
		bytes = await _download_reference(url, digest, limit, 45.0, generation, policy)
		if not _current(generation): return ""
		if not last_error.is_empty(): return ""
		var valid: Variant = await queue.in_background(_verify_reference.bind(bytes, digest, format), wanted, priority)
		if not _current(generation): return ""
		if valid != true: return _fail("ASSET_INVALID")
	var temporary := "%s.%d.%d.tmp" % [cache, OS.get_process_id(), get_instance_id()]
	var stored: Variant = await queue.in_background(_store.bind(bytes, temporary, cache), wanted, priority)
	if not _current(generation): return ""
	if stored != true: return _fail("ASSET_CACHE_UNAVAILABLE")
	return cache

static func _valid_cache(path: String, limit: int, digest: String, format: String) -> bool:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > limit:
		return false
	return _verify_reference(file.get_buffer(file.get_length()), digest, format)

static func _decode(packed: PackedByteArray, brotli: Dictionary, digest: String) -> PackedByteArray:
	if packed.size() == int(brotli.size_bytes) and _sha256(packed) == brotli.sha256:
		var decoded := packed.decompress(int(brotli.decoded_bytes), FileAccess.COMPRESSION_BROTLI)
		if decoded.size() == int(brotli.decoded_bytes) and verify(decoded, digest):
			return decoded
	return PackedByteArray()

static func _store(bytes: PackedByteArray, temporary: String, path: String) -> bool:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return false
	var written := file.store_buffer(bytes)
	file.close()
	if written and DirAccess.rename_absolute(temporary, path) == OK:
		return true
	DirAccess.remove_absolute(temporary)
	return false

# The inbox receiver survives a cancelled consumer so a late response still
# retires the host's temporary file. Only the matching request owns that file.
class DesktopAsset extends Node:
	var id := Crypto.new().generate_random_bytes(16).hex_encode()
	var limit: int
	var done := false
	var abandoned := false
	var error := "ASSET_DOWNLOAD_FAILED"
	var bytes := PackedByteArray()

	func abandon() -> void:
		abandoned = true
		if done: queue_free()

	func receive(message: Dictionary) -> void:
		if done or message.get("request_id") != id: return
		done = true
		if message.get("ok") == true:
			var data: Dictionary = message.get("data", {})
			var path: String = data.get("path", "")
			if path.is_absolute_path() and path.get_file().begins_with("avatar-") and path.ends_with(".bin"):
				if not abandoned:
					var file := FileAccess.open(path, FileAccess.READ)
					if file != null and file.get_length() > 0 and file.get_length() <= limit:
						bytes = file.get_buffer(file.get_length())
						if bytes.size() == file.get_length(): error = ""
					file = null
				DirAccess.remove_absolute(path)
		elif message.get("error") == "not_authorized":
			error = "ASSET_HTTP_REJECTED"
		if abandoned: queue_free()

static func _uses_resource_capability() -> bool:
	var view := Launch.view()
	if view == null:
		return false
	# The dedicated Web preview publishes only its parent port. Its existing
	# direct CDN loader remains subject to the viewer's asset allowlist.
	if OS.has_feature("web") and not view.has_method("get_cached_resource") \
			and Launch.context().get("runtime_kind") == "preview" and view.get("preview_port") != null:
		return false
	return true

func _download_reference(url: String, digest: String, limit: int, timeout: float, generation: int, policy: CachePolicy) -> PackedByteArray:
	if _uses_resource_capability():
		return await _download_capability(url, digest, limit, timeout, generation)
	if OS.has_feature("web") or not Engine.has_singleton("GameWaveHost"):
		return await _download(url, limit, timeout, generation, policy)
	var host := Engine.get_singleton("GameWaveHost")
	if not host.has_method("get_avatar_asset") or not host.has_signal("avatar_asset_received"):
		# Older and standalone runtimes retain their established transport.
		return await _download(url, limit, timeout, generation, policy)
	var reply := DesktopAsset.new()
	reply.limit = limit
	Preparation.for_tree(get_tree()).add_child(reply)
	tree_exiting.connect(reply.abandon, CONNECT_ONE_SHOT)
	host.connect("avatar_asset_received", reply.receive)
	var started: int = host.call("get_avatar_asset", url, digest, reply.id)
	if started != OK:
		reply.queue_free()
		last_error = "ASSET_REQUEST_FAILED" if started == ERR_BUSY else "ASSET_REQUEST_REJECTED"
		return PackedByteArray()
	var deadline := Time.get_ticks_msec() + int(timeout * 1000)
	while not reply.done and _current(generation) and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	if not reply.done:
		reply.abandon()
		last_error = "ASSET_DOWNLOAD_FAILED"
		return PackedByteArray()
	last_error = reply.error
	reply.queue_free()
	return reply.bytes

func _download_capability(url: String, digest: String, limit: int, timeout: float, generation: int) -> PackedByteArray:
	var host := Launch.host()
	if not is_instance_valid(host) or not host.has_method("get_cached_resource"):
		last_error = "ASSET_REQUEST_REJECTED"
		return PackedByteArray()
	var launch_generation: Variant = Launch.context().get("generation")
	var task: Object = host.call("get_cached_resource", {"kind": "immutable", "url": url, "sha256": digest}) as Object
	if not _current(generation) or not Launch.matches(host, launch_generation):
		ResourceTask.cancel(task)
		return PackedByteArray()
	if not ResourceTask.is_task(task):
		last_error = "ASSET_REQUEST_REJECTED"
		return PackedByteArray()
	_resource_task = task
	var deadline := Time.get_ticks_msec() + int(timeout * 1000)
	while _current(generation) and Launch.matches(host, launch_generation) and Time.get_ticks_msec() < deadline:
		if task.call("is_completed"):
			_resource_task = null
			var result := ResourceTask.result(task)
			var bytes := ResourceTask.read_and_release(result, limit)
			if not _current(generation) or not Launch.matches(host, launch_generation):
				return PackedByteArray()
			if not bytes.is_empty():
				return bytes
			var error: Variant = result.get("error")
			last_error = "ASSET_HTTP_REJECTED" if error in ["not_authorized", "RESOURCE_NOT_AUTHORIZED"] else "ASSET_DOWNLOAD_FAILED"
			return PackedByteArray()
		await get_tree().process_frame
	if _resource_task == task:
		_resource_task = null
		ResourceTask.cancel(task)
		if _current(generation): last_error = "ASSET_DOWNLOAD_FAILED"
	return PackedByteArray()

func _download(url: String, limit: int, timeout: float, generation: int, cache_policy: CachePolicy = CachePolicy.DEFAULT) -> PackedByteArray:
	_request = HTTPRequest.new()
	if OS.has_feature("web"):
		# The browser can already hold the whole response. Limit the per-request buffer to the asset budget.
		_request.download_chunk_size = clampi(limit, 256, _WEB_READ_CHUNK_BYTES)
	_request.timeout = timeout
	# Web Fetch delivers the decoded response body even when Content-Encoding is visible.
	_request.accept_gzip = not OS.has_feature("web")
	_request.use_threads = not OS.has_feature("web")
	_request.body_size_limit = limit
	_request.max_redirects = 0
	add_child(_request)
	var request := _request
	var headers := PackedStringArray()
	if cache_policy == CachePolicy.BYPASS_BROWSER:
		# Fetch changes its default cache mode to no-store for an explicit conditional
		# header. Cross-origin servers must allow If-None-Match in the CORS preflight.
		var tag := Crypto.new().generate_random_bytes(16).hex_encode()
		headers.append('If-None-Match: "gw-avatar-cache-retry-%s"' % tag)
	var start_error := request.request(url, headers)
	if start_error != OK:
		request.queue_free()
		_request = null
		last_error = "ASSET_REQUEST_REJECTED"
		if start_error in [ERR_CANT_CONNECT, ERR_CANT_RESOLVE, ERR_CONNECTION_ERROR, ERR_TIMEOUT]:
			last_error = "ASSET_REQUEST_FAILED"
		return PackedByteArray()
	# Poll so cancellation can complete even though HTTPRequest emits no completion
	# on cancel. The owner generation also protects an A -> B -> A load sequence.
	var box := {"done":false, "response":[]}
	request.request_completed.connect(func(result: int, code: int, headers: PackedStringArray, body: PackedByteArray) -> void: box.response = [result,code,headers,body]; box.done = true, CONNECT_ONE_SHOT)
	var started := Time.get_ticks_msec()
	var progress_at := started
	var received := 0
	while not box.done and _current(generation):
		await get_tree().process_frame
		if not _current(generation): return PackedByteArray()
		var count := request.get_downloaded_bytes()
		if count > received:
			progress_at = Time.get_ticks_msec()
			received = count
		elif not OS.has_feature("web") and not box.done and Time.get_ticks_msec() - progress_at >= 45000:
			request.cancel_request()
			box.response = [HTTPRequest.RESULT_TIMEOUT, 0, [], PackedByteArray()]
			break
	if generation != _generation or not is_inside_tree(): return PackedByteArray()
	request.queue_free()
	_request = null
	var response: Array = box.response
	if response[0] != HTTPRequest.RESULT_SUCCESS or response[1] != 200:
		var status: int = response[1]
		var elapsed_ms := Time.get_ticks_msec() - started
		push_warning("Avatar download %s: HTTP %d, transport %d, %d bytes, %d ms" % [
			url.get_slice("?", 0).get_file(), status, response[0], received, elapsed_ms])
		if cache_policy == CachePolicy.RETRY_BROWSER_CONNECTION and status == 0 and response[0] == HTTPRequest.RESULT_CONNECTION_ERROR:
			_browser_cache_suspect = true
			var remaining := timeout - elapsed_ms / 1000.0
			if remaining > 0.0:
				return await _download(url, limit, remaining, generation, CachePolicy.BYPASS_BROWSER)
		last_error = _download_error(response[0], status)
		return PackedByteArray()
	return response[3]

# Preserve a permanent rejection through a shared transfer before exposing the public error.
static func _download_error(result: int, status: int) -> String:
	var retryable_transport_failure := result in [
		HTTPRequest.RESULT_CANT_CONNECT, HTTPRequest.RESULT_CANT_RESOLVE, HTTPRequest.RESULT_CONNECTION_ERROR,
		HTTPRequest.RESULT_NO_RESPONSE, HTTPRequest.RESULT_TIMEOUT, HTTPRequest.RESULT_CHUNKED_BODY_SIZE_MISMATCH,
		HTTPRequest.RESULT_BODY_DECOMPRESS_FAILED,
	]
	if result != HTTPRequest.RESULT_SUCCESS and not retryable_transport_failure:
		return "ASSET_HTTP_REJECTED"
	if status in [408, 429, 500, 502, 503, 504] or (retryable_transport_failure and status in [0, 200]):
		return "ASSET_DOWNLOAD_FAILED"
	return "ASSET_HTTP_REJECTED"

static func _verify_reference(bytes: PackedByteArray, digest: String, format: String) -> bool:
	if format == "glb" or format == "animation":
		return verify(bytes, digest, format == "animation")
	if format == "json":
		return _sha256(bytes) == digest
	var size := _image_dimensions(bytes, "image/" + format)
	return size.x > 0 and size.y > 0 and size.x <= MAX_TEXTURE_EDGE and size.y <= MAX_TEXTURE_EDGE \
		and size.x * size.y <= MAX_TEXTURE_PIXELS and _sha256(bytes) == digest

static func _sha256(bytes: PackedByteArray) -> String:
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(bytes)
	return hash.finish().hex_encode()

## Returns whether [param bytes] is a valid GLB within limits whose SHA-256 hex equals [param digest].
static func verify(bytes: PackedByteArray, digest: String, animation_only := false) -> bool:
	if bytes.size()<20 or bytes.size()>MAX_BYTES or bytes.decode_u32(0)!=0x46546c67 or bytes.decode_u32(4)!=2 or bytes.decode_u32(8)!=bytes.size(): return false
	if _sha256(bytes)!=digest: return false
	var length := bytes.decode_u32(12)
	if bytes.decode_u32(16)!=0x4e4f534a or length > bytes.size()-20: return false
	var raw: Variant = JSON.parse_string(bytes.slice(20,20+length).get_string_from_utf8())
	if not raw is Dictionary: return false
	for key in ["buffers","bufferViews","images","animations","nodes","meshes","skins","accessors","textures","materials","extensionsRequired","extensionsUsed"]:
		if not raw.get(key,[]) is Array or raw.get(key,[]).size()>4096: return false
	if raw.get("animations",[]).size()>32 or raw.get("nodes",[]).size()>1024 or raw.get("meshes",[]).size()>128: return false
	# Compressed geometry cannot bypass the decoded vertex budget.
	for extension: Variant in raw.get("extensionsUsed",[]):
		if extension not in ["KHR_materials_unlit","KHR_texture_transform","KHR_materials_emissive_strength","KHR_materials_specular","KHR_materials_ior","EXT_texture_webp"]: return false
	var bin_start:=20+length
	if bin_start+8>bytes.size() or bytes.decode_u32(bin_start+4)!=0x004e4942: return false
	var bin_size:=bytes.decode_u32(bin_start)
	bin_start+=8
	if bin_start+bin_size!=bytes.size(): return false
	if raw.get("buffers",[]).size()!=1: return false
	var buffer: Variant=raw.buffers[0]
	if not buffer is Dictionary or buffer.has("uri") or not _whole(buffer.get("byteLength"),bin_size): return false
	for view: Variant in raw.get("bufferViews",[]):
		if not view is Dictionary or view.get("buffer")!=0 or not _whole(view.get("byteOffset",0),bin_size) or not _whole(view.get("byteLength"),bin_size): return false
		if view.get("byteOffset",0)+view.byteLength>bin_size: return false
	for skin: Variant in raw.get("skins",[]):
		if not skin is Dictionary or not skin.get("joints") is Array or skin.joints.size()>256: return false
	for accessor: Variant in raw.get("accessors",[]):
		if not accessor is Dictionary or not _whole(accessor.get("count"),600000): return false
	var vertices:=0
	for mesh: Variant in raw.get("meshes",[]):
		if not mesh is Dictionary or not mesh.get("primitives") is Array or mesh.primitives.size()>128: return false
		for primitive: Variant in mesh.primitives:
			if not primitive is Dictionary or not primitive.get("attributes") is Dictionary: return false
			var index: Variant=primitive.attributes.get("POSITION")
			if not _whole(index,raw.get("accessors",[]).size()-1): return false
			vertices+=int(raw.accessors[int(index)].count)
	if animation_only:
		if not raw.get("meshes", []).is_empty() or not raw.get("images", []).is_empty() or raw.get("animations", []).is_empty(): return false
	elif vertices<=0 or vertices>_MAX_GLB_VERTICES: return false
	var pixels:=0
	for texture: Variant in raw.get("images",[]):
		if not texture is Dictionary or texture.has("uri") or not _whole(texture.get("bufferView"),raw.get("bufferViews",[]).size()-1): return false
		var view: Dictionary=raw.bufferViews[int(texture.bufferView)]
		var at:=bin_start+int(view.get("byteOffset",0))
		var size:=int(view.byteLength)
		var dimensions:=_image_dimensions(bytes.slice(at,at+size),texture.get("mimeType",""))
		if dimensions.x<=0 or dimensions.y<=0 or dimensions.x>MAX_TEXTURE_EDGE or dimensions.y>MAX_TEXTURE_EDGE: return false
		pixels+=dimensions.x*dimensions.y
	return pixels<=MAX_TEXTURE_PIXELS

static func _whole(value: Variant, maximum: int) -> bool:
	return (value is float or value is int) and is_finite(float(value)) and value==floor(value) and value>=0 and value<=maximum
static func _be32(b: PackedByteArray, at: int) -> int:
	return (int(b[at])<<24)|(int(b[at+1])<<16)|(int(b[at+2])<<8)|int(b[at+3])
static func _image_dimensions(b: PackedByteArray, mime: String) -> Vector2i:
	if mime=="image/png" and b.size()>=24 and b.slice(0,8)==PackedByteArray([137,80,78,71,13,10,26,10]):
		return Vector2i(_be32(b,16),_be32(b,20))
	if mime == "image/webp" and b.size() >= 30 and b.slice(0, 4).get_string_from_ascii() == "RIFF" \
			and b.slice(8, 12).get_string_from_ascii() == "WEBP":
		match b.slice(12, 16).get_string_from_ascii():
			"VP8X":
				return Vector2i(1 + (b.decode_u32(24) & 0xffffff), 1 + (b.decode_u32(26) >> 8))
			"VP8L":
				if b[20] == 0x2f:
					var dimensions := b.decode_u32(21)
					return Vector2i(1 + (dimensions & 0x3fff), 1 + ((dimensions >> 14) & 0x3fff))
			"VP8 ":
				if b.slice(23, 26) == PackedByteArray([0x9d, 0x01, 0x2a]):
					return Vector2i(b.decode_u16(26) & 0x3fff, b.decode_u16(28) & 0x3fff)
	if mime=="image/jpeg" and b.size()>4 and b[0]==255 and b[1]==216:
		var at:=2
		while at+4<=b.size():
			if b[at]!=255: return Vector2i.ZERO
			var marker:=int(b[at+1]); at+=2
			if marker==255: at-=1; continue
			if marker==216 or marker==1 or (marker>=208 and marker<=215): continue
			var length: int=(int(b[at])<<8)|int(b[at+1])
			if length<2 or at+length>b.size(): return Vector2i.ZERO
			if marker in [192,193,194,195,197,198,199,201,202,203,205,206,207] and length>=8:
				return Vector2i((int(b[at+5])<<8)|int(b[at+6]),(int(b[at+3])<<8)|int(b[at+4]))
			at+=length
	return Vector2i.ZERO

func _fail(code: String) -> String:
	last_error = code
	return ""
func _exit_tree() -> void: cancel()
