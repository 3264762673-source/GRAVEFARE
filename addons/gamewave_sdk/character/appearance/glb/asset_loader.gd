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
const _MAX_GLB_VERTICES := 500000
const _CACHE_DIR := "user://character_cache"
const _TMP_STALE_SECONDS := 600

static var _disk_cache_max_bytes := 512 * 1024 * 1024
static var _disk_cache_max_files := 256
static var _tmp_stale_seconds := _TMP_STALE_SECONDS
static var _cache_lock := Mutex.new()
static var _cache_access: Dictionary[String, int] = {}
static var _pinned_files: Dictionary[String, int] = {}
static var _cache_tick := 0
static var _disk_write_count := 0
static var _startup_pruned := false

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
	var pinned_path := ""
	var error := ""

	func release_pin() -> void:
		if pinned_path.is_empty():
			return
		var p := pinned_path
		pinned_path = ""
		CharacterAssetLoader._unpin_cache_file(p)

var _flight: Transfer
var _held_pin := ""
signal _first_attempt_failed

var _browser_cache_suspect := false
var _retry_transient := false
var _priority := 0
var _generation := 0
var _request: HTTPRequest
var _resource_task: Variant
## Error code of the last failed [method fetch].
var last_error := ""

## Cancels any in-flight download.
func cancel() -> void:
	_generation += 1
	var task: Variant = _resource_task
	_resource_task = null
	ResourceTask.cancel(task)
	if _flight != null:
		_release(_flight)
	if is_instance_valid(_request):
		_request.cancel_request()
		_request.queue_free()
	_request = null
	_set_held_pin("")

func _set_held_pin(path: String) -> void:
	if _held_pin == path:
		return
	var previous := _held_pin
	_held_pin = ""
	if not path.is_empty() and _is_cache_path(path):
		_pin_cache_file(path)
		_held_pin = path
	if not previous.is_empty():
		_unpin_cache_file(previous)

func _release_held_pin() -> void:
	_set_held_pin("")

## Returns the local cache path of the GLB for [param d], downloading and verifying it (size, GLB header, SHA-256, texture limits) if absent. Hosts must be in [member CharacterDefinition.allowed_asset_hosts] or be local when allowed. Returns an empty string on failure and sets [member last_error].
func fetch(d: CharacterDescription, definition: CharacterDefinition) -> String:
	return await _fetch_reference(d.asset_url, d.asset_sha256, "glb", definition, d._asset_brotli, d._has_catalog_assets())

static func _validate_asset_url(url: String, definition: CharacterDefinition, catalog_asset: bool, debug_build: bool = OS.is_debug_build()) -> String:
	if not url.begins_with("https://") and not url.begins_with("http://"):
		return "ASSET_URL_REJECTED"
	var host := url.split("://", true, 1)[-1].split("/", true, 1)[0].split("?", true, 1)[0]
	if host.is_empty() or "@" in host or "#" in url:
		return "ASSET_URL_REJECTED"
	var local := Parts.is_local_authority(host)
	var local_allowed := definition.allow_local_assets and debug_build
	if url.begins_with("http://") and not (local and local_allowed):
		return "ASSET_URL_REJECTED"
	if local:
		return "" if local_allowed else "ASSET_HOST_REJECTED"
	if not (catalog_asset and url.begins_with("https://")) and host not in definition.allowed_asset_hosts:
		return "ASSET_HOST_REJECTED"
	return ""

func _fetch_reference(url: String, digest: String, format: String, definition: CharacterDefinition, brotli: Dictionary = {}, catalog_asset := false) -> String:
	cancel()
	_browser_cache_suspect = false
	last_error = ""
	var generation := _generation
	var url_error := _validate_asset_url(url, definition, catalog_asset)
	if not url_error.is_empty():
		return _fail(url_error)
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
		if not is_instance_valid(queue) or queue._stopping:
			return ""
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
			if not is_instance_valid(queue) or queue._stopping:
				break
			await get_tree().process_frame
		if not _current(generation):
			return ""
		var resolved_path := flight.path if flight.done else ""
		if not resolved_path.is_empty():
			_set_held_pin(resolved_path)
		_release(flight)
		if not flight.done:
			return ""
		if not resolved_path.is_empty():
			last_error = ""
			return resolved_path
		# A different mirror or transfer hint can still succeed. Each consumer
		# authorizes its own URL before it can share a content-addressed result.
		if flight.url == url and flight.brotli == brotli:
			_browser_cache_suspect = _browser_cache_suspect or flight.browser_cache_suspect
			return _fail(flight.error)
	return ""

func _release(flight: Transfer) -> void:
	_flight = null
	flight.consumers -= 1
	if flight.consumers <= 0:
		if flight.done:
			flight.release_pin()
		elif is_instance_valid(flight.runner):
			flight.runner.cancel()

static func _queued_flight_wanted(queue: Node, key: String, flight: Transfer) -> bool:
	if flight.consumers > 0:
		return true
	flight.release_pin()
	if queue.flights.get(key) == flight:
		queue.flights.erase(key)
	return false

static func _run_flight(queue: Node, key: String, digest: String, format: String, flight: Transfer, script: Script) -> void:
	var runner := script.new() as CharacterAssetLoader
	flight.runner = runner
	runner._browser_cache_suspect = flight.browser_cache_suspect
	queue.add_child(runner)
	flight.path = await runner._fetch_verified(flight.url, digest, format, flight.brotli, queue, flight.priority)
	if not flight.path.is_empty() and _is_cache_path(flight.path):
		flight.pinned_path = flight.path
	flight.browser_cache_suspect = runner._browser_cache_suspect
	flight.error = runner.last_error
	flight.done = true
	if flight.consumers <= 0:
		flight.release_pin()
	if is_instance_valid(queue) and queue.flights.get(key) == flight:
		queue.flights.erase(key)
	runner.queue_free()

func _current(generation: int) -> bool:
	return generation == _generation and is_inside_tree() and not is_queued_for_deletion()

func _fetch_verified(url: String, digest: String, format: String, brotli: Dictionary, queue: Node, priority: int) -> String:
	var generation := _generation
	var wanted := _current.bind(generation)
	var limit := MAX_BYTES if format == "glb" else (128 * 1024 if format == "json" else 4 * 1024 * 1024)
	var cache := _CACHE_DIR + "/" + digest + "." + format
	var managed := _uses_resource_capability()
	if not managed and FileAccess.file_exists(cache):
		var hit_pin := [false]
		var cached: Variant = await queue.in_background(_valid_cache.bind(cache, limit, digest, format, hit_pin), wanted, priority)
		if cached == true and _current(generation):
			return cache
		if hit_pin[0]:
			_unpin_cache_file(cache)
		if not _current(generation): return ""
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
		if not decoded is PackedByteArray: return _fail("ASSET_INVALID")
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
	var store_pin := [false]
	var stored: Variant = await queue.in_background(_store.bind(bytes, temporary, cache, digest, format, limit, managed, store_pin), wanted, priority)
	if stored == true and _current(generation):
		return cache
	if store_pin[0]:
		_unpin_cache_file(cache)
	if not _current(generation): return ""
	return _fail("ASSET_CACHE_UNAVAILABLE")

static func _try_pin_existing(path: String) -> bool:
	if not _is_cache_path(path):
		return false
	var file_name := path.get_file()
	if file_name.is_empty():
		return false
	_cache_lock.lock()
	if not FileAccess.file_exists(path):
		_cache_lock.unlock()
		return false
	_pinned_files[file_name] = _pinned_files.get(file_name, 0) + 1
	_cache_tick += 1
	_cache_access[file_name] = _cache_tick
	_cache_lock.unlock()
	return true

static func _valid_cache(path: String, limit: int, digest: String, format: String, pin_box: Variant = null) -> bool:
	var should_pin: bool = pin_box is Array and not (pin_box as Array).is_empty()
	var pinned := _try_pin_existing(path)
	if _is_cache_path(path) and not pinned:
		return false
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > limit:
		if file != null:
			file.close()
		if pinned:
			_unpin_cache_file(path, false)
		return false
	var bytes := file.get_buffer(file.get_length())
	file.close()
	var ok := _verify_reference(bytes, digest, format)
	if not ok:
		if pinned:
			_unpin_cache_file(path, false)
		return false
	if should_pin and pinned:
		pin_box[0] = true
	elif pinned:
		_unpin_cache_file(path, false)
	if not _startup_pruned:
		_startup_pruned = true
		_prune_disk_cache(path.get_base_dir(), path.get_file())
	return true

static func _decode(packed: PackedByteArray, brotli: Dictionary, digest: String) -> PackedByteArray:
	if packed.size() == int(brotli.size_bytes) and _sha256(packed) == brotli.sha256:
		var decoded := packed.decompress(int(brotli.decoded_bytes), FileAccess.COMPRESSION_BROTLI)
		if decoded.size() == int(brotli.decoded_bytes) and verify(decoded, digest):
			return decoded
	return PackedByteArray()

static func _touch_cache_entry(file_name: String) -> void:
	_cache_lock.lock()
	_cache_tick += 1
	_cache_access[file_name] = _cache_tick
	_cache_lock.unlock()

static func _is_cache_path(path: String) -> bool:
	return path.begins_with(_CACHE_DIR + "/") or path.begins_with(_CACHE_DIR + "_")

static func _pin_cache_file(path: String) -> void:
	if not _is_cache_path(path):
		return
	var file_name := path.get_file()
	if file_name.is_empty():
		return
	_cache_lock.lock()
	_pinned_files[file_name] = _pinned_files.get(file_name, 0) + 1
	_cache_tick += 1
	_cache_access[file_name] = _cache_tick
	_cache_lock.unlock()

static func _unpin_cache_file(path: String, prune := true) -> void:
	if not _is_cache_path(path):
		return
	var file_name := path.get_file()
	if file_name.is_empty():
		return
	var released := false
	_cache_lock.lock()
	var count: int = _pinned_files.get(file_name, 0)
	if count <= 1:
		if _pinned_files.has(file_name):
			_pinned_files.erase(file_name)
			released = true
	else:
		_pinned_files[file_name] = count - 1
	_cache_lock.unlock()
	if released and prune:
		var dir_path := path.get_base_dir()
		if not dir_path.is_empty() and DirAccess.dir_exists_absolute(dir_path):
			_prune_disk_cache(dir_path)

static func _store(bytes: PackedByteArray, temporary: String, path: String, digest := "", format := "", limit := MAX_BYTES, reuse_existing := false, pin_box: Variant = null) -> bool:
	var dir_path := path.get_base_dir()
	var file_name := path.get_file()
	var should_pin: bool = pin_box is Array and not (pin_box as Array).is_empty()
	DirAccess.make_dir_recursive_absolute(dir_path)
	if reuse_existing and _try_pin_existing(path):
		var existing := FileAccess.open(path, FileAccess.READ)
		var existing_ok := false
		if existing != null and existing.get_length() == bytes.size():
			var existing_bytes := existing.get_buffer(existing.get_length())
			existing.close()
			existing_ok = digest.is_empty() or _verify_reference(existing_bytes, digest, format)
		elif existing != null:
			existing.close()
		if existing_ok:
			if should_pin:
				pin_box[0] = true
			else:
				_unpin_cache_file(path, false)
			_prune_disk_cache(dir_path, file_name)
			return true
		_unpin_cache_file(path, false)
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return false
	var written := file.store_buffer(bytes)
	file.close()
	var renamed := false
	if written:
		# Publish the renamed file and register its first pin under the same lock
		# so concurrent pruning cannot observe an unpinned committed file.
		_cache_lock.lock()
		renamed = DirAccess.rename_absolute(temporary, path) == OK
		if renamed:
			_disk_write_count += 1
			_cache_tick += 1
			_cache_access[file_name] = _cache_tick
			if should_pin and _is_cache_path(path) and not file_name.is_empty():
				_pinned_files[file_name] = _pinned_files.get(file_name, 0) + 1
				pin_box[0] = true
		_cache_lock.unlock()
	if renamed:
		_prune_disk_cache(dir_path, file_name)
		return true
	DirAccess.remove_absolute(temporary)
	return false

static func _prune_disk_cache(cache_dir: String, protected_file := "", now_override := -1) -> void:
	_cache_lock.lock()
	var dir := DirAccess.open(cache_dir)
	if dir == null:
		_cache_lock.unlock()
		return
	var now_sec := now_override if now_override >= 0 else int(Time.get_unix_time_from_system())
	var stale_threshold := _tmp_stale_seconds
	var entries: Array[Dictionary] = []
	var total_bytes := 0
	var max_bytes := _disk_cache_max_bytes
	var max_files := _disk_cache_max_files
	dir.list_dir_begin()
	while true:
		var name := dir.get_next()
		if name.is_empty():
			break
		if dir.current_is_dir():
			continue
		var full := cache_dir.path_join(name)
		if name.ends_with(".tmp"):
			# Only reclaim temporary files past the conservative age threshold so active
			# writers in this or another sharing process can still rename their commits.
			var modified := FileAccess.get_modified_time(full)
			if modified > 0 and now_sec - modified >= stale_threshold:
				DirAccess.remove_absolute(full)
			continue
		var f := FileAccess.open(full, FileAccess.READ)
		if f == null:
			continue
		var size := f.get_length()
		f.close()
		total_bytes += size
		var access_tick: int = _cache_access.get(name, 0)
		var modified_time := FileAccess.get_modified_time(full)
		entries.append({
			"name": name,
			"path": full,
			"size": size,
			"has_tick": access_tick > 0,
			"tick": access_tick,
			"mtime": modified_time,
		})
	dir.list_dir_end()
	if total_bytes > max_bytes or entries.size() > max_files:
		entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			if a.has_tick != b.has_tick:
				return not a.has_tick
			if a.has_tick:
				return a.tick < b.tick
			if a.mtime != b.mtime:
				return a.mtime < b.mtime
			return String(a.name) < String(b.name)
		)
		var remaining := entries.size()
		for entry: Dictionary in entries:
			if total_bytes <= max_bytes and remaining <= max_files:
				break
			if entry.name == protected_file or _pinned_files.get(entry.name, 0) > 0:
				continue
			if DirAccess.remove_absolute(entry.path) == OK:
				total_bytes -= int(entry.size)
				remaining -= 1
				_cache_access.erase(entry.name)
	_cache_lock.unlock()

# The inbox receiver survives a cancelled consumer so a late response still
# retires the host's temporary file. Only the matching request owns that file.
class DesktopAsset extends Node:
	const ABANDON_CLEANUP_SECONDS := 60.0
	static var _expired_by_host: Dictionary = {}

	var id := Crypto.new().generate_random_bytes(16).hex_encode()
	var limit: int
	var done := false
	var abandoned := false
	var error := "ASSET_DOWNLOAD_FAILED"
	var bytes := PackedByteArray()
	var host: Object
	var abandon_cleanup_seconds := ABANDON_CLEANUP_SECONDS
	var _cleanup_scheduled := false

	static func _retire_temp_file(message: Dictionary) -> void:
		if message.get("ok") != true:
			return
		var data: Dictionary = message.get("data", {})
		var path: String = data.get("path", "")
		if path.is_absolute_path() and path.get_file().begins_with("avatar-") and path.ends_with(".bin"):
			DirAccess.remove_absolute(path)

	static func _register_expired(target_host: Object, request_id: String) -> void:
		for stale_key in _expired_by_host.keys():
			if (_expired_by_host[stale_key].host as WeakRef).get_ref() == null:
				_expired_by_host.erase(stale_key)
		if not is_instance_valid(target_host) or not target_host.has_signal("avatar_asset_received"):
			return
		var host_key := target_host.get_instance_id()
		var entry: Dictionary = _expired_by_host.get(host_key, {})
		if entry.is_empty():
			var callback := _on_expired_host_message.bind(host_key)
			entry = {"host": weakref(target_host), "ids": {}, "callback": callback}
			_expired_by_host[host_key] = entry
			target_host.connect("avatar_asset_received", callback)
		entry.ids[request_id] = true

	static func _on_expired_host_message(message: Dictionary, host_key: int) -> void:
		var entry: Dictionary = _expired_by_host.get(host_key, {})
		if entry.is_empty():
			return
		var request_id := str(message.get("request_id", ""))
		var ids: Dictionary = entry.ids
		if not ids.has(request_id):
			return
		ids.erase(request_id)
		_retire_temp_file(message)
		if ids.is_empty():
			_disconnect_expired_host(host_key)

	static func _disconnect_expired_host(host_key: int) -> void:
		var entry: Dictionary = _expired_by_host.get(host_key, {})
		if entry.is_empty():
			return
		_expired_by_host.erase(host_key)
		var target_host: Object = (entry.host as WeakRef).get_ref()
		var callback: Callable = entry.callback
		if is_instance_valid(target_host) and target_host.has_signal("avatar_asset_received") and target_host.is_connected("avatar_asset_received", callback):
			target_host.disconnect("avatar_asset_received", callback)

	func _disconnect_host() -> void:
		if is_instance_valid(host) and host.has_signal("avatar_asset_received") and host.is_connected("avatar_asset_received", receive):
			host.disconnect("avatar_asset_received", receive)
		host = null

	func _exit_tree() -> void:
		_disconnect_host()

	func abandon() -> void:
		if abandoned:
			return
		abandoned = true
		if done:
			_disconnect_host()
			queue_free()
			return
		if _cleanup_scheduled or not is_inside_tree():
			return
		_cleanup_scheduled = true
		var timer := get_tree().create_timer(abandon_cleanup_seconds, true, false, true)
		timer.timeout.connect(_on_abandon_timeout, CONNECT_ONE_SHOT)

	func _on_abandon_timeout() -> void:
		if done or is_queued_for_deletion():
			return
		done = true
		var target_host := host
		_disconnect_host()
		_register_expired(target_host, id)
		queue_free()

	func receive(message: Dictionary) -> void:
		if done or message.get("request_id") != id: return
		done = true
		_disconnect_host()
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
	reply.host = host
	Preparation.for_tree(get_tree()).add_child(reply)
	tree_exiting.connect(reply.abandon, CONNECT_ONE_SHOT)
	host.connect("avatar_asset_received", reply.receive)
	var started: int = host.call("get_avatar_asset", url, digest, reply.id)
	if started != OK:
		if tree_exiting.is_connected(reply.abandon):
			tree_exiting.disconnect(reply.abandon)
		reply._disconnect_host()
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
	if tree_exiting.is_connected(reply.abandon):
		tree_exiting.disconnect(reply.abandon)
	last_error = reply.error
	reply.queue_free()
	return reply.bytes

func _download_capability(url: String, digest: String, limit: int, timeout: float, generation: int) -> PackedByteArray:
	var host: Variant = Launch.host()
	if not is_instance_valid(host) or not host.has_method("get_cached_resource"):
		last_error = "ASSET_REQUEST_REJECTED"
		return PackedByteArray()
	var launch_generation: Variant = Launch.context().get("generation")
	var task: Variant = host.call("get_cached_resource", {"kind": "immutable", "url": url, "sha256": digest})
	if not _current(generation) or not Launch.matches(host, launch_generation):
		ResourceTask.cancel(task)
		return PackedByteArray()
	if not ResourceTask.is_task(task):
		last_error = "ASSET_REQUEST_REJECTED"
		return PackedByteArray()
	_resource_task = task
	var deadline := Time.get_ticks_msec() + int(timeout * 1000)
	while _current(generation) and is_instance_valid(task) and Launch.matches(host, launch_generation) and Time.get_ticks_msec() < deadline:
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
	if is_same(_resource_task, task):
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
	if not _current(generation): return PackedByteArray()
	request.queue_free()
	_request = null
	var response: Array = box.response
	if response.size() < 4:
		last_error = "ASSET_DOWNLOAD_FAILED"
		return PackedByteArray()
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
		if not accessor is Dictionary or not _whole(accessor.get("count"),2000000): return false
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
