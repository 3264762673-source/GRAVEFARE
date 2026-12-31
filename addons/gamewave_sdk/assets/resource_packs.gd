## Client-side loader for optional downloadable content packs (gzip-compressed PCK files listed in a release manifest). Games choose which pack to load and when; this node bounds downloads, serializes verification and mounting, and fences cancellation. Typical use: bind this script with [code]preload()[/code] (avoid bare [code]GameWaveResourcePacks.new()[/code] or static member lookups at runtime, because Android hosts may register a native plugin singleton with the same name), call [method configure] once, then [code]await ensure(id)[/code].
## [codeblock]
## const Packs := preload("res://addons/gamewave_sdk/assets/resource_packs.gd")
## var packs := Packs.new()
## add_child(packs)
## if packs.configure(catalog, base_url) != OK:
##     return
## var result := await packs.ensure("region_0_0")
## if result.ok:
##     var scene = load("res://regions/0_0.scn")
## [/codeblock]
class_name GameWaveResourcePacks
extends Node

const Launch := preload("res://addons/gamewave_sdk/platform/contracts/common/capability_launch.gd")
const WireFields := preload("res://addons/gamewave_sdk/platform/contracts/common/wire_fields.gd")
const CapabilitySnapshot := preload("res://addons/gamewave_sdk/platform/contracts/common/capability_snapshot.gd")
const _RandomBytes := preload("res://addons/gamewave_sdk/platform/contracts/common/random_bytes.gd")
const _MAX_MANAGED_PACKS := 4096
# Match the controlled Native package ceiling. The worker pool bounds in-flight staging.
const _MAX_NATIVE_MOUNT_BYTES := 2 * 1024 * 1024 * 1024
const ResourceTask := preload("res://addons/gamewave_sdk/assets/resource_task.gd")
const _WebHost := preload("res://addons/gamewave_sdk/platform/adapters/godot/web_host.gd")

const SdkLog := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")
## Optional content packs. Games own region selection; this owner bounds
## downloads, serializes verification/mounting, and fences cancellation.

## Latest compressed bytes for [param id], including any accepted resume prefix.
## Replace the previous sample. Restarting can lower [param downloaded_bytes].
## Hosts without live samples report only successful completion. Await [method ensure] before using assets.
signal pack_progress(id: String, downloaded_bytes: int, total_bytes: int)
## Emitted when a pack request finishes (success, failure or cancellation) with the pack [param id] and a copy of the same [PackResult] that [method ensure] returns.
signal pack_finished(id: String, result: PackResult)
## Emitted on managed Web builds when the persistent-cache receipt for pack [param id] is available. [member PackResult.persistence] holds the final cache state.
signal pack_cache_settled(id: String, result: PackResult)

const HostBinding := preload("res://addons/gamewave_sdk/platform/contracts/common/controlled_host_binding.gd")
const WebCache := preload("res://addons/gamewave_sdk/assets/resource_pack_web_cache.gd")

## Largest accepted uncompressed pack size (32 MiB).
const MAX_PACK_BYTES := 32 * 1024 * 1024
## Largest accepted compressed download size (8 MiB).
const MAX_DOWNLOAD_BYTES := 8 * 1024 * 1024
## Total ordinary HTTP download budget in milliseconds.
const DOWNLOAD_TIMEOUT_MS := 120000
## Maximum ordinary HTTP wait without new bytes, including the first byte.
const DOWNLOAD_IDLE_TIMEOUT_MS := 15000
## Outer Native host reply budget, including its download deadline and reply margin.
const NATIVE_RESPONSE_TIMEOUT_MS := 130000
## Native-platform directory holding verified raw packs between runs.
const CACHE := "user://gamewave-resource-packs"

## Outcome of one pack request; timing fields are in milliseconds.
class PackResult extends RefCounted:
	## True if the pack is verified and mounted.
	var ok := false
	## Failure code; empty on success. See [method ensure].
	var code := ""
	## True if the pack was already mounted or served from a local cache rather than downloaded.
	var cached := false
	## Milliseconds from request start to completion.
	var elapsed_ms := 0
	## [code]MOUNTED[/code], [code]CANCELLED[/code] or [code]FAILED[/code].
	var runtime_status := "FAILED"
	## Where the pack came from: [code]network[/code], [code]browser[/code] (persistent browser cache), [code]native_raw[/code] (native cache file) or [code]mounted[/code] (already mounted).
	var cache_source := "network"
	## State of the browser cache write: [code]NOT_REQUESTED[/code], [code]PENDING[/code], [code]UNAVAILABLE[/code], [code]STORED[/code], [code]ALREADY_STORED[/code], [code]SKIPPED_BUDGET[/code], [code]REVOKED[/code] or [code]FAILED[/code]. A [code]PENDING[/code] value settles later through [signal pack_cache_settled].
	var persistence := "NOT_REQUESTED"
	## Reason when [member persistence] is not successful; empty otherwise.
	var persistence_error := ""
	## Identifier of the browser cache task for this request; empty without the Web adapter.
	var cache_task_id := ""
	## Browser cache generation reported by the adapter; empty without the Web adapter.
	var cache_epoch := ""
	## Browser catalog generation reported by the adapter; empty without the Web adapter.
	var catalog_epoch := ""
	## Time spent querying the persistent cache.
	var cache_query_ms := 0
	## Time spent downloading.
	var network_ms := 0
	## Compressed bytes downloaded; 0 when served from a cache and -1 when unknown.
	var network_bytes := -1
	## [code]idle[/code], [code]total[/code] or [code]host_response[/code] on a timeout; empty when unknown or not timed out.
	var timeout_kind := ""
	## Download attempt reported by the host; 0 when unavailable or served from cache.
	var download_attempt := 0
	## Time spent verifying hashes and decompressing.
	var verify_decode_ms := 0
	## Time spent writing the verified pack file.
	var file_write_ms := 0
	## Time spent mounting the pack.
	var mount_ms := 0
	## Time spent persisting to the browser cache (set when the cache settles).
	var persistence_ms := 0

## Snapshot of the pack cache returned by [method get_cache_stats]. Byte fields are -1 when unknown.
class CacheStats extends RefCounted:
	## [code]AVAILABLE[/code] when managed stats are known; otherwise [code]UNAVAILABLE[/code], [code]LEGACY_ONLY[/code] (native) or the adapter status.
	var status := "UNAVAILABLE"
	## Bytes held by the managed browser cache; -1 if unknown.
	var managed_bytes := -1
	## Bytes of unmanaged legacy cache files (native builds); -1 if unknown.
	var legacy_bytes := -1
	## Uncompressed bytes of the packs mounted in this process.
	var runtime_mounted_bytes := 0
	## Cache size budget reported by the adapter.
	var budget_bytes := 0
	## Whether the adapter enforces the budget.
	var budget_effective := false
	## Identifier of the browser storage instance.
	var storage_instance_id := ""
	## Current browser cache generation.
	var cache_epoch := ""
	## Browser storage usage estimate for the origin in bytes; -1 if unknown.
	var origin_usage_estimate := -1
	## Browser storage quota estimate for the origin in bytes; -1 if unknown.
	var origin_quota_estimate := -1
	## Error or limitation code such as [code]NATIVE_UNMANAGED[/code] or [code]LEGACY_UNMANAGED[/code]; empty when none.
	var error := ""

## Outcome of [method clear_cache]. [member deleted_bytes] is -1 when unknown.
class CacheClearResult extends RefCounted:
	## [code]UNSUPPORTED[/code] by default; otherwise the adapter status, or [code]UNKNOWN[/code].
	var status := "UNSUPPORTED"
	## Identifier of the clear request.
	var request_id := ""
	## Browser storage instance that was cleared.
	var storage_instance_id := ""
	## Cache generation reported after clearing.
	var cache_epoch := ""
	## Bytes deleted; -1 if unknown.
	var deleted_bytes := -1
	## Failure or limitation code; empty on success.
	var error := ""

class Entry extends RefCounted:
	var id: String
	var file: String
	var sha256: String
	var compressed_sha256: String
	var bytes: int
	var compressed_bytes: int
	var files: PackedStringArray

## Internal detached content snapshot, shared without download or request state.
class ValidatedCatalog extends RefCounted:
	var entries: Dictionary[String, Entry] = {}
	var ordered: Array[Entry] = []
	var fingerprint := ""

	func matches(rows: Array) -> bool:
		if rows.size() != ordered.size(): return false
		for index in rows.size():
			var raw: Variant = rows[index]
			var entry := ordered[index]
			if not raw is Dictionary: return false
			if not raw.get("id") is String or raw.id != entry.id: return false
			if not raw.get("sha256") is String or raw.sha256 != entry.sha256: return false
			if not raw.get("compressed_sha256") is String or raw.compressed_sha256 != entry.compressed_sha256: return false
			if raw.get("file") != entry.file: return false
			if not (raw.get("bytes") is int or raw.get("bytes") is float) or raw.bytes != entry.bytes: return false
			if not (raw.get("compressed_bytes") is int or raw.get("compressed_bytes") is float) or raw.compressed_bytes != entry.compressed_bytes: return false
			if not raw.get("files") is Array or raw.files.size() != entry.files.size(): return false
			var paths: Array = raw.files
			var expected := entry.files
			for path_index in paths.size():
				if not paths[path_index] is String or paths[path_index] != expected[path_index]: return false
		return true

class Pending extends RefCounted:
	signal completed(result: PackResult)
	var load_failure: Callable
	var entry: Entry
	var generation: int
	var began: int
	var request_began: int
	var stage := ""
	var retry_base := 0
	var network_ms := 0
	var network_bytes := 0
	var progress_at := 0
	var reported_bytes := -1
	var timeout_kind := ""
	var download_attempt := 0
	var verify_decode_ms := 0
	var mount_ms := 0
	var file_write_ms := 0
	var cache_query_ms := 0
	var runtime_completed := false
	var persistence_completed := false
	var runtime_result: PackResult
	var browser: Dictionary = {}
	var cache_source := "network"
	var request: HTTPRequest
	var body: PackedByteArray
	var check_cache := false
	var capability_task: Variant
	var capability_raw := false
	var capability_raw_verified := false
	var capability_cache: Dictionary
	var capability_lease: Dictionary
	var leased_path := ""
	var native_request := ""
	var inbox_path := ""
	var prepared_path := ""
	var prepared_cache := false

## Internal worker data. The owner reads results only after joining the task.
class NativePreparation extends RefCounted:
	var entry: Entry
	var body: PackedByteArray
	var inbox_path: String
	var leased_path: String
	var capability_lease: Dictionary
	var cache_path: String
	var temporary_path: String
	var check_cache: bool
	var valid_cache := false
	var raw_body := false
	var code := ""
	var stage := ""
	var verify_ms := 0
	var write_ms := 0

	# Android also registers a plugin named GameWaveResourcePacks. Keep this
	# lookup local: a global class-name call can resolve to that JNI singleton.
	static func digest(content: PackedByteArray) -> String:
		var context := HashingContext.new()
		context.start(HashingContext.HASH_SHA256)
		context.update(content)
		return context.finish().hex_encode()

	func run() -> void:
		var began := Time.get_ticks_msec()
		if check_cache:
			var cache := FileAccess.open(cache_path, FileAccess.READ)
			valid_cache = cache != null and cache.get_length() == entry.bytes and FileAccess.get_sha256(cache_path) == entry.sha256
			verify_ms = Time.get_ticks_msec() - began
			return
		if not inbox_path.is_empty():
			var inbox := FileAccess.open(inbox_path, FileAccess.READ)
			if inbox != null and inbox.get_length() == entry.compressed_bytes:
				body = inbox.get_buffer(entry.compressed_bytes)
			inbox = null
			DirAccess.remove_absolute(inbox_path)
			if body.size() != entry.compressed_bytes:
				code = "PACK_HOST_BYTES"
				stage = "host"
				return
		if not leased_path.is_empty():
			var leased := FileAccess.open(leased_path, FileAccess.READ)
			var size := leased.get_length() if leased != null else 0
			if size not in [entry.bytes, entry.compressed_bytes]:
				var cache_info: Variant = capability_lease.get("cache")
				var from_cache: bool = capability_lease.get("cache_hit") == true or (cache_info is Dictionary and cache_info.get("source") == "persistent")
				code = "PACK_HOST_BYTES"
				stage = "cache_read" if from_cache else "host"
				return
			body = leased.get_buffer(size)
			leased.close()
			raw_body = body.size() == entry.bytes and body.slice(0, 4).get_string_from_ascii() == "GDPC"
		var raw := body
		if not raw_body:
			if body.size() != entry.compressed_bytes or digest(body) != entry.compressed_sha256:
				code = "PACK_DOWNLOAD_HASH"
				stage = "verify_decode"
				return
			raw = body.decompress(entry.bytes, FileAccess.COMPRESSION_GZIP)
		body = PackedByteArray()
		if raw.size() != entry.bytes or raw.slice(0, 4).get_string_from_ascii() != "GDPC" or digest(raw) != entry.sha256:
			code = "PACK_HASH"
			stage = "verify_decode"
			return
		verify_ms = Time.get_ticks_msec() - began
		var write_began := Time.get_ticks_msec()
		if DirAccess.make_dir_recursive_absolute(cache_path.get_base_dir()) != OK:
			code = "PACK_CACHE"
			stage = "cache_write"
			return
		var file := FileAccess.open(temporary_path, FileAccess.WRITE)
		if file == null:
			code = "PACK_CACHE"
			stage = "cache_write"
			return
		file.store_buffer(raw)
		if file.get_error() != OK:
			code = "PACK_CACHE"
			stage = "cache_write"
		file.close()
		write_ms = Time.get_ticks_msec() - write_began

static var _native_preparing := 0

## Internal receiver retaining cleanup ownership after the loader leaves its tree.
class NativeCleanup extends Node:
	var host: WeakRef
	var owned: Dictionary[String, bool] = {}
	static func remove_inbox(message: Dictionary) -> void:
		var data: Variant = message.get("data")
		if not data is Dictionary or not data.get("path") is String: return
		var path: String = data.path
		if path.is_absolute_path() and path.get_file().begins_with("resource-") and path.ends_with(".pck.gz"):
			DirAccess.remove_absolute(path)
	func bind(source: Object, requests: Dictionary[String, bool]) -> void:
		host = weakref(source)
		owned = requests.duplicate()
		source.resource_pack_received.connect(_on_response)
	func _on_response(message: Dictionary) -> void:
		var id := str(message.get("request_id", ""))
		if not owned.has(id): return
		owned.erase(id)
		remove_inbox(message)
		if owned.is_empty():
			_disconnect()
			queue_free()
	func _disconnect() -> void:
		var source: Object = host.get_ref()
		if is_instance_valid(source) and source.resource_pack_received.is_connected(_on_response):
			source.resource_pack_received.disconnect(_on_response)
	func _exit_tree() -> void:
		_disconnect()

var _entries: Dictionary[String, Entry] = {}
static var _mounted: Dictionary[String, String] = {}
var _pending: Dictionary[String, Pending] = {}
var _reporting_complete: Dictionary[String, bool] = {}
var _queue: Array[Pending] = []
var _active: Array[Pending] = []
var _ready: Array[Pending] = []
var _max_concurrent_downloads := 1
var _download_chunk_size := 65536
var _generation := 0
var _base_url := ""
var _accepting := false
var _retired := false
var _fingerprint := ""
static var _catalog_hash := ""
static var _validated_catalog: ValidatedCatalog
static var _mounted_bytes := 0
static var _native_stages: Dictionary
static var _cache_state := CapabilitySnapshot.new("resource.cache")
var _web: WebCache
var _web_requested := false
var _cache_game_id := ""
var _capability_host: Variant
var _capability_generation: Variant
var _capability_mount_root := ""
var _cache_clear_tasks: Array = []
var _native_host: Object
var _native_binding: Dictionary = {}
var _native_pending: Dictionary[String, Pending] = {}
# Download ownership survives observer cancellation until the host replies.
# The host broadcasts replies to every loader, including unrelated owners.
var _native_owned: Dictionary[String, bool] = {}
var _pack_attempts: Dictionary[String, int] = {}

## Installs the pack catalog from [param manifest] ([code]schema_version[/code] 1, [code]codec[/code] [code]gzip[/code], a [code]packs[/code] array of entries with [code]id[/code], [code]file[/code], [code]sha256[/code], [code]compressed_sha256[/code], [code]bytes[/code], [code]compressed_bytes[/code] and [code]files[/code]) and downloads from [param base_url] ([code]https://[/code], or [code]http://127.0.0.1[/code] and [code]http://localhost[/code] for local tests; on Web an empty URL uses the [code]resource-packs/[/code] folder of the client). Pending requests of a previous catalog are cancelled with [code]PACK_CANCELLED[/code].
## [param options] may set [code]download_chunk_size[/code] (65536 to 1048576), [code]max_concurrent_downloads[/code] (1 to 4) and [code]cache_game_id[/code]. Returns [constant OK], [constant ERR_INVALID_PARAMETER] (bad options or URL, or node not in the tree), [constant ERR_INVALID_DATA] (bad manifest), [constant ERR_ALREADY_IN_USE] (a different catalog or hash is already mounted in this process), [constant ERR_UNAVAILABLE] (selected Web host or game identity unavailable) or [constant ERR_BUSY].
## The manifest is release content, not an authenticated platform API. Relative file names resolve below [param base_url]; never include player credentials.
func configure(manifest: Dictionary, base_url: String = "", options: Dictionary = {}) -> Error:
	if Launch.is_unsupported_host():
		var code := Launch.unsupported_host_code()
		var message := Launch.unsupported_host_message()
		SdkLog.event(SdkLog.Level.ERROR, "assets", {"event": "gamewave.host_unsupported", "error_code": code, "message": message})
		SdkLog.warn("assets", message)
		_report_failure("", "config", code, "", 1, 0, "", 0, 0, -1)
		return ERR_UNAVAILABLE
	var err := _configure_catalog(manifest, base_url, options)
	if err != OK:
		_report_config_failure(err)
	return err

func _configure_catalog(manifest: Dictionary, base_url: String = "", options: Dictionary = {}) -> Error:
	var context := Launch.context()
	var managed := Launch.view() != null
	var host := Launch.host()
	var mount_root := CACHE
	if managed:
		if not is_instance_valid(host) or not host.has_method("get_cached_resource"):
			return ERR_UNAVAILABLE
		if OS.has_feature("web"):
			var runtime_root: Variant = context.get("runtime_root")
			var instance: Variant = context.get("runtime_instance_id")
			if not runtime_root is String or not instance is String \
					or RegEx.create_from_string("^[A-Za-z0-9_-]{1,128}\\z").search(instance) == null \
					or runtime_root != "/gamewave-runtime/%s/packs" % instance:
				return ERR_UNAVAILABLE
			mount_root = runtime_root
	var legacy_host: Object
	if not managed and not OS.has_feature("web") and Engine.has_singleton("GameWaveHost"):
		legacy_host = Engine.get_singleton("GameWaveHost")
	var legacy_controlled: bool = is_instance_valid(legacy_host) and legacy_host.has_method("get_protocol") and legacy_host.call("get_protocol") == 2
	if legacy_controlled:
		var host_error := _bind_native(legacy_host)
		if host_error != OK: return host_error
	for key: Variant in options:
		if key not in ["download_chunk_size", "max_concurrent_downloads", "cache_game_id"]: return ERR_INVALID_PARAMETER
	var cache_game: Variant = options.get("cache_game_id", "")
	if not cache_game is String or (not cache_game.is_empty() and RegEx.create_from_string("^[A-Za-z0-9_-]{1,128}\\z").search(cache_game) == null): return ERR_INVALID_PARAMETER
	if managed:
		if not context.get("game_id") is String or context.game_id.is_empty():
			return ERR_UNAVAILABLE
		var bound_game: Variant = ProjectSettings.get_setting("platform_sdk/game_id", "")
		if not bound_game is String or not cache_game.is_empty() and cache_game != context.game_id \
				or not bound_game.is_empty() and bound_game != context.game_id:
			return ERR_INVALID_PARAMETER
		cache_game = context.game_id
	elif OS.has_feature("web") and (_WebHost.is_configured() or not cache_game.is_empty()):
		# An explicit managed-cache request also fails closed without a host.
		if not _WebHost.is_configured(): return ERR_UNAVAILABLE
		var legacy_context := _WebHost.call_json("host.snapshot", {})
		var host_game: Variant = legacy_context.get("game_id")
		if not host_game is String or host_game.is_empty(): return ERR_UNAVAILABLE
		var bound_game: Variant = ProjectSettings.get_setting("platform_sdk/game_id", "")
		if not bound_game is String: return ERR_INVALID_PARAMETER
		if not cache_game.is_empty() and cache_game != host_game: return ERR_INVALID_PARAMETER
		if not bound_game.is_empty() and bound_game != host_game: return ERR_INVALID_PARAMETER
		cache_game = host_game
		if base_url.is_empty():
			var client_root: Variant = legacy_context.get("client_base_url")
			if not client_root is String or client_root.is_empty(): return ERR_UNAVAILABLE
			base_url = client_root.trim_suffix("/") + "/resource-packs/"
	var chunk: Variant = options.get("download_chunk_size", 65536)
	var concurrent: Variant = options.get("max_concurrent_downloads", 1)
	if not chunk is int or chunk < 65536 or chunk > 1048576: return ERR_INVALID_PARAMETER
	if not concurrent is int or concurrent < 1 or concurrent > 4: return ERR_INVALID_PARAMETER
	if "@" in base_url or "?" in base_url or "#" in base_url: return ERR_INVALID_PARAMETER
	if _retired or not is_inside_tree() or not managed and not legacy_controlled and not base_url.begins_with("https://") and not base_url.begins_with("http://127.0.0.1:") and not base_url.begins_with("http://localhost:"):
		return ERR_INVALID_PARAMETER
	if manifest.get("schema_version") != 1 or manifest.get("codec") != "gzip" or not manifest.get("packs") is Array:
		return ERR_INVALID_DATA
	if managed and manifest.packs.size() > _MAX_MANAGED_PACKS:
		return ERR_INVALID_DATA
	var catalog := _validated_catalog
	if catalog == null or not catalog.matches(manifest.packs):
		catalog = ValidatedCatalog.new()
		# Match the CLI pack basename contract, including dotted version suffixes.
		var safe := RegEx.create_from_string("^[A-Za-z0-9_-][A-Za-z0-9_.-]{0,95}\\z")
		var hash_pattern := RegEx.create_from_string("^[a-f0-9]{64}$")
		for raw: Variant in manifest.packs:
			if not raw is Dictionary or not raw.get("id") is String or safe.search(raw.id) == null or catalog.entries.has(raw.id): return ERR_INVALID_DATA
			if not raw.get("sha256") is String or hash_pattern.search(raw.sha256) == null: return ERR_INVALID_DATA
			if not raw.get("compressed_sha256") is String or hash_pattern.search(raw.compressed_sha256) == null: return ERR_INVALID_DATA
			if raw.get("file") != raw.sha256 + ".pck.gz": return ERR_INVALID_DATA
			if not _size(raw.get("bytes"), MAX_PACK_BYTES) or not _size(raw.get("compressed_bytes"), MAX_DOWNLOAD_BYTES): return ERR_INVALID_DATA
			if not raw.get("files") is Array or raw.files.is_empty(): return ERR_INVALID_DATA
			var paths := PackedStringArray()
			var seen: Dictionary[String, bool] = {}
			for path: Variant in raw.files:
				if not path is String or not path.begins_with("res://") or path.length() <= 6 or path.trim_prefix("res://").begins_with("/") or "\\" in path or ".." in path.split("/") or seen.has(path): return ERR_INVALID_DATA
				seen[path] = true
				paths.append(path)
			var entry := Entry.new()
			entry.id = raw.id; entry.file = raw.file; entry.sha256 = raw.sha256
			entry.compressed_sha256 = raw.compressed_sha256
			entry.bytes = int(raw.bytes); entry.compressed_bytes = int(raw.compressed_bytes)
			entry.files = paths
			if _mounted.has(entry.id) and _mounted[entry.id] != entry.sha256: return ERR_ALREADY_IN_USE
			catalog.entries[entry.id] = entry
			catalog.ordered.append(entry)
		var ids := catalog.entries.keys()
		ids.sort()
		var identity := PackedStringArray()
		for id: String in ids: identity.append(id + ":" + catalog.entries[id].sha256 + ";")
		catalog.fingerprint = "".join(identity).sha256_text()
		catalog.entries.make_read_only()
		catalog.ordered.make_read_only()
	# A reused catalog is content only; mounts may have changed since validation.
	for id: String in _mounted:
		if catalog.entries.has(id) and catalog.entries[id].sha256 != _mounted[id]: return ERR_ALREADY_IN_USE
	var fingerprint := catalog.fingerprint
	if not _mounted.is_empty() and _catalog_hash != fingerprint: return ERR_ALREADY_IN_USE
	var web: WebCache
	if not managed and OS.has_feature("web") and not cache_game.is_empty():
		web = WebCache.new()
		var web_error := web.initialize(cache_game)
		if web_error != OK: return web_error
	var generation := _generation + 1
	_accepting = false
	cancel_pending()
	if generation != _generation: return ERR_BUSY
	if managed and not Launch.matches(host, context.get("generation")): return ERR_UNAVAILABLE
	if managed and not OS.has_feature("web"):
		if context.has("resource_pack_root") and not (OS.has_feature("mobile") or OS.has_feature("android") or OS.has_feature("ios")):
			# Only the trusted Host may select the isolated virtual mount root.
			if not context.resource_pack_root is String or context.resource_pack_root != "user://gamewave-resource-packs": return ERR_UNAVAILABLE
			mount_root = context.resource_pack_root
		else:
			mount_root = _native_stage(get_tree(), context.generation)
		if mount_root.is_empty(): return ERR_UNAVAILABLE
	_entries = catalog.entries
	if fingerprint != _fingerprint:
		_pack_attempts.clear()
	# Retain only the latest snapshot. Older owners keep their installed entries.
	_validated_catalog = catalog
	_download_chunk_size = chunk
	_max_concurrent_downloads = concurrent
	_fingerprint = fingerprint
	_base_url = base_url.trim_suffix("/") + "/"
	_cache_game_id = cache_game
	_capability_host = host
	_capability_generation = context.get("generation")
	_capability_mount_root = mount_root if managed else ""
	_web_requested = web != null
	_web = web
	_accepting = generation == _generation
	return OK

# The launcher supplies a private writable scratch root and removes it after
# reaping the child. Inside Godot, keep mounted files through all Node exit callbacks.
static func _native_stage(tree: SceneTree, generation: Variant) -> String:
	var existing: String = _native_stages.get(generation, "")
	if not existing.is_empty():
		return existing
	var scratch := OS.get_environment("TEMP" if OS.get_name() == "Windows" else "TMPDIR")
	if scratch.is_empty(): scratch = OS.get_temp_dir()
	if not scratch.is_absolute_path(): return ""
	var key := _RandomBytes.hex_or_fallback(16)
	if key.length() != 32: return ""
	var stage := scratch.path_join("gamewave-packs-" + key)
	_native_stages[generation] = stage
	if not tree.root.tree_exiting.is_connected(_remove_native_stages):
		tree.root.tree_exiting.connect(_remove_native_stages, CONNECT_ONE_SHOT)
	return stage

static func _remove_native_stages() -> void:
	var stages := _native_stages.duplicate()
	_native_stages.clear()
	for generation: Variant in stages:
		_remove_native_stage(generation, str(stages[generation]))

static func _remove_native_stage(generation: Variant, stage: String) -> void:
	_native_stages.erase(generation)
	var parent := DirAccess.open(stage.get_base_dir())
	if parent == null or parent.is_link(stage.get_file()):
		return
	var directory := DirAccess.open(stage)
	if directory == null: return
	var staging_name := RegEx.create_from_string("^[a-f0-9]{64}\\.pck(?:\\.[a-f0-9]{32}\\.tmp)?\\z")
	for filename: String in directory.get_files():
		if staging_name.search(filename) != null and not directory.is_link(filename):
			directory.remove(filename)
	DirAccess.remove_absolute(stage)

static func _size(value: Variant, limit: int) -> bool:
	return (value is int or value is float) and float(value) == floorf(float(value)) and float(value) >= 4 and float(value) <= limit

## Returns true if the configured catalog contains a pack with this [param id].
func has_pack(id: String) -> bool:
	return _entries.has(id)

## Returns true if pack [param id] of the current catalog is already mounted in this process with its expected hash.
func is_mounted(id: String) -> bool:
	return _fingerprint == _catalog_hash and _entries.has(id) and _mounted.get(id, "") == _entries[id].sha256

## Downloads or reads from cache, verifies and mounts pack [param id]. Awaitable. Concurrent calls for the same id share one request. Returns a [PackResult]. Failure codes include [code]PACK_UNKNOWN[/code] (not configured or id not in the catalog), [code]PACK_CATALOG_CONFLICT[/code], [code]PACK_CANCELLED[/code], [code]PACK_HOST_RETIRED[/code] (the launch changed), [code]PACK_HTTP_<status>[/code], [code]PACK_TRANSPORT_<result>[/code], [code]PACK_DOWNLOAD_HASH[/code], [code]PACK_HASH[/code], [code]PACK_FILE_CONFLICT[/code], [code]PACK_MOUNT_BUDGET[/code] (managed Native runtime capacity) and [code]PACK_MOUNT[/code]. A failure of one download does not cancel unrelated packs.
## Set [param required_for_startup] for a pack required to reach the first playable
## frame, including its retries. Optional prefetches never report a load outcome.
func ensure(id: String, required_for_startup := false) -> PackResult:
	var failure := GameWaveStartup._watch_content(self, id) if required_for_startup else Callable()
	if Launch.is_unsupported_host():
		var host_code := Launch.unsupported_host_code()
		_report_early_failure(id, "host", host_code, failure)
		return _result(host_code)
	if not _capability_mount_root.is_empty() and not _capability_current():
		_report_early_failure(id, "host", "PACK_HOST_RETIRED")
		return _result("PACK_HOST_RETIRED")
	if _web_requested and _web.is_retiring(): return _result("PACK_CANCELLED")
	if not _accepting or not is_inside_tree() or not _entries.has(id):
		_report_early_failure(id, "config", "PACK_UNKNOWN", failure)
		return _result("PACK_UNKNOWN")
	if not _mounted.is_empty() and _catalog_hash != _fingerprint:
		_report_early_failure(id, "config", "PACK_CATALOG_CONFLICT", failure)
		return _result("PACK_CATALOG_CONFLICT")
	if is_mounted(id):
		_report_complete(id, _entries[id].compressed_bytes)
		return _result("", true)
	if _pending.has(id):
		var shared := _pending[id]
		# A required waiter can own a new launch while the transfer is still
		# running. An optional waiter must never replace that binding.
		if failure.is_valid(): shared.load_failure = failure
		return _copy_result(await shared.completed)
	var task := Pending.new()
	task.load_failure = failure
	task.entry = _entries[id]; task.generation = _generation; task.began = Time.get_ticks_msec()
	task.retry_base = int(_pack_attempts.get(id, 0))
	_pending[id] = task
	_queue.append(task)
	_pump.call_deferred()
	return _copy_result(await task.completed)

## Cancels all queued and active downloads. Their awaiting callers receive [code]PACK_CANCELLED[/code] and [signal pack_finished] is emitted for each. Packs already mounted stay mounted.
func cancel_pending() -> void:
	# Pending browser commits remain active after download callers complete.
	# An idle host cancel would create a polling node during tree finalization.
	if _web != null and _web.available and not _active.is_empty():
		_web.request("cancel", {}, _generation)
	_generation += 1
	var clears := _cache_clear_tasks.duplicate()
	_cache_clear_tasks.clear()
	for receipt: Variant in clears:
		ResourceTask.cancel(receipt)
	_native_pending.clear()
	var active := _active.duplicate()
	_active.clear()
	_ready.clear()
	_queue.clear()
	var canceled := _pending.values()
	_pending.clear()
	for task: Pending in active:
		var receipt: Variant = task.capability_task
		task.capability_task = null
		ResourceTask.cancel(receipt)
		_release_pending_lease(task)
		if task.runtime_completed and not task.browser.is_empty() and _web != null and _web.available:
			_web.finish_pack("cancel", {"task_id":str(task.browser.get("task_id", ""))}, task.generation, _on_web_persistence.bind(task))
		if is_instance_valid(task.request):
			task.request.cancel_request()
			task.request.queue_free()
		task.request = null
		task.body = PackedByteArray()
		if not task.inbox_path.is_empty(): DirAccess.remove_absolute(task.inbox_path)
		if not task.prepared_cache and not task.prepared_path.is_empty(): DirAccess.remove_absolute(task.prepared_path)
	for task: Pending in canceled:
		var result := _result("PACK_CANCELLED")
		task.completed.emit(result)
		pack_finished.emit(task.entry.id, result)

func _exit_tree() -> void:
	_retired = true
	_accepting = false
	# Transfer before cancellation emits observer callbacks: those callbacks may
	# synchronously dispatch a late host reply while this node is still exiting.
	if not _native_owned.is_empty() and is_instance_valid(_native_host):
		var cleanup := NativeCleanup.new()
		cleanup.bind(_native_host, _native_owned)
		_native_owned.clear()
		# The root may be removing children. The connected receiver already owns
		# replies while this attachment waits for the current notification to end.
		get_tree().root.add_child.call_deferred(cleanup)
	if is_instance_valid(_native_host) and _native_host.resource_pack_received.is_connected(_on_native_response):
		_native_host.resource_pack_received.disconnect(_on_native_response)
	cancel_pending()

func _pump() -> void:
	if not is_inside_tree(): return
	if _web_requested and _web.is_retiring(): return
	# Completed bodies keep their slot until verified/mounted. This bounds both
	# HTTP work and retained compressed buffers when the main thread is busy.
	while _active.size() < _max_concurrent_downloads and not _queue.is_empty():
		var task: Pending = _queue.pop_front()
		if task.generation != _generation: continue
		_active.append(task)
		if not _capability_mount_root.is_empty():
			_start_capability(task)
			continue
		if _web_requested:
			if _web.available: _start_web(task, _web)
			else: _start_request(task)
			continue
		var path := CACHE.path_join(task.entry.sha256 + ".pck")
		if FileAccess.file_exists(path):
			task.check_cache = true
			_ready.append(task)
			continue
		_start_request(task)
	set_process(not _ready.is_empty() or not _native_pending.is_empty() or _has_capability_tasks() or _has_http_requests())

static func _release_pending_lease(task: Pending) -> void:
	var receipt := task.capability_lease
	task.capability_lease = {}
	task.leased_path = ""
	ResourceTask.release_result(receipt)

func _capability_current() -> bool:
	return Launch.matches(_capability_host, _capability_generation)

func _has_capability_tasks() -> bool:
	for task: Pending in _active:
		if typeof(task.capability_task) != TYPE_NIL:
			return true
	return false

func _start_capability(task: Pending) -> void:
	task.network_bytes = -1
	if not _capability_current():
		task.stage = "host"
		_finish(task, "PACK_HOST_RETIRED")
		return
	task.request_began = Time.get_ticks_msec()
	var receipt: Variant = _capability_host.call("get_cached_resource", {"kind": "pack", "id": task.entry.id})
	if not _current(task) or not _capability_current():
		ResourceTask.cancel(receipt)
		if _current(task):
			task.stage = "host"
			_finish(task, "PACK_HOST_RETIRED")
		return
	if not ResourceTask.is_task(receipt):
		task.stage = "host"
		_finish(task, "PACK_HOST_UNAVAILABLE")
		return
	task.capability_task = receipt

# A listener can synchronously ensure an already mounted pack.
func _report_complete(id: String, size: int) -> void:
	if _reporting_complete.has(id) or not pack_progress.has_connections(): return
	# A process-owned mount can outlive its host. Lease release can also retire a binding.
	if not _native_binding.is_empty() and not _same_native_binding(): return
	if not _capability_mount_root.is_empty() and not _capability_current(): return
	_reporting_complete[id] = true
	pack_progress.emit(id, size, size)
	_reporting_complete.erase(id)

# A snapshot is advisory. Never use it as a timeout, lease, traffic counter or mount receipt.
func _sample_progress(task: Pending, value: Variant) -> void:
	if not value is Dictionary or not _current(task) or task.runtime_completed: return
	var size := task.entry.compressed_bytes
	if not value.get("total_bytes") is int or value.total_bytes != size: return
	var done: Variant = value.get("downloaded_bytes")
	if not done is int or done < 0 or done > size or done == task.reported_bytes: return
	task.reported_bytes = done
	pack_progress.emit(task.entry.id, done, size)

func _poll_capability_tasks() -> void:
	for task: Pending in _active.duplicate():
		var receipt: Variant = task.capability_task
		if not _current(task) or typeof(receipt) == TYPE_NIL:
			continue
		if not is_instance_valid(receipt):
			task.capability_task = null
			task.stage = "host"
			_finish(task, "PACK_HOST_RETIRED" if not _capability_current() else "PACK_HOST_UNAVAILABLE")
			continue
		var bound := _capability_current()
		if not bound or Time.get_ticks_msec() - task.request_began >= NATIVE_RESPONSE_TIMEOUT_MS:
			task.capability_task = null
			ResourceTask.cancel(receipt)
			task.stage = "host"
			if bound:
				task.timeout_kind = "host_response"
				task.network_ms = Time.get_ticks_msec() - task.request_began
			_finish(task, "PACK_HOST_TIMEOUT" if bound else "PACK_HOST_RETIRED")
			continue
		if not receipt.call("is_completed"):
			if receipt.has_method("get_progress") and pack_progress.has_connections():
				var sample: Variant = receipt.call("get_progress")
				if _capability_current(): _sample_progress(task, sample)
			continue
		task.capability_task = null
		var result := ResourceTask.result(receipt)
		if not _current(task):
			ResourceTask.release_result(result)
			continue
		if not _capability_current():
			ResourceTask.release_result(result)
			task.stage = "host"
			_finish(task, "PACK_HOST_RETIRED")
			continue
		if result.get("status") != "READY":
			_apply_capability_diagnostics(task, result, true)
			var fail_code := _nonempty_error_code(result.get("error"), "PACK_HOST_UNAVAILABLE" if result.get("status") == "UNAVAILABLE" else "PACK_HOST_DOWNLOAD")
			var default_stage := "cache_read" if task.cache_source in ["browser", "native_raw"] else "host"
			task.stage = _stage_for_code(_sanitize_error_code(fail_code), default_stage)
			ResourceTask.release_result(result)
			_finish(task, fail_code)
			continue
		var path := ResourceTask.lease_path(result) if not OS.has_feature("web") else ""
		if not path.is_empty():
			task.leased_path = path
			task.capability_lease = result
			if not _current(task):
				_release_pending_lease(task)
				continue
			if not _capability_current():
				task.stage = "host"
				_finish(task, "PACK_HOST_RETIRED")
				continue
			_apply_capability_diagnostics(task, result, false)
		else:
			var body := ResourceTask.read_and_release(result, maxi(task.entry.bytes, task.entry.compressed_bytes))
			if not _current(task): continue
			if not _capability_current():
				task.stage = "host"
				_finish(task, "PACK_HOST_RETIRED")
				continue
			_apply_capability_diagnostics(task, result, false)
			task.capability_raw = body.size() == task.entry.bytes and body.slice(0, 4).get_string_from_ascii() == "GDPC"
			var raw_verified_claim: bool = OS.has_feature("web") and result.get("body_format") == "sdk_pack_raw_v1"
			if raw_verified_claim:
				if not task.capability_raw or not WireFields.unsigned(result.get("raw_bytes")) or int(result.get("raw_bytes", -1)) != task.entry.bytes:
					task.stage = "cache_read" if task.cache_source in ["browser", "native_raw"] else "host"
					_finish(task, "PACK_HOST_BYTES")
					continue
				if not result.get("raw_sha256") is String or result.raw_sha256 != task.entry.sha256:
					task.stage = "verify_decode"
					_finish(task, "PACK_HASH")
					continue
				task.capability_raw_verified = true
			elif not task.capability_raw and body.size() != task.entry.compressed_bytes:
				task.stage = "cache_read" if task.cache_source in ["browser", "native_raw"] else "host"
				_finish(task, "PACK_HOST_BYTES")
				continue
			task.body = body
		if task.capability_raw_verified:
			var reporting: Variant = result.get("cache")
			if reporting is Dictionary and reporting.get("timings") is Dictionary:
				task.verify_decode_ms = int(reporting.timings.get("verify_decode_ms", 0))
		_ready.append(task)

func _start_web(task: Pending, adapter: WebCache) -> void:
	# The ABI's stats request is a bootstrap barrier; configure stays synchronous
	# and does not make games wait for browser storage or catalog discovery.
	var entry := task.entry
	task.request_began = Time.get_ticks_msec()
	adapter.begin_pack({"kind":"sdk_pack", "url":_base_url + entry.file,
		"compressed_bytes":entry.compressed_bytes, "compressed_sha256":entry.compressed_sha256,
		"raw_bytes":entry.bytes, "raw_sha256":entry.sha256}, task.generation, _on_web_response.bind(task, adapter))

func _on_web_response(response: Dictionary, task: Pending, adapter: WebCache) -> void:
	if not _current(task): return
	var raw_timings: Variant = response.get("timings")
	var timings: Dictionary = raw_timings if raw_timings is Dictionary else {}
	task.network_ms = int(timings.get("download_ms", 0))
	task.network_bytes = int(timings.get("network_bytes", 0))
	task.timeout_kind = str(timings.get("timeout_kind", ""))
	task.download_attempt = int(timings.get("attempt", 0))
	if response.get("kind") != "bytes_ready":
		if response.get("source") == "persistent" or response.get("cache_hit") == true:
			task.cache_source = "browser"
		var web_code := _nonempty_error_code(response.get("error"), "PACK_ADAPTER")
		task.stage = _stage_for_code(_sanitize_error_code(web_code), "cache_read" if task.cache_source == "browser" else "host")
		if task.network_ms <= 0 and task.request_began > 0 and task.cache_source != "browser":
			task.network_ms = maxi(0, Time.get_ticks_msec() - task.request_began)
		_finish(task, web_code)
		return
	task.browser = response
	task.cache_source = "browser" if response.get("source") == "persistent" else "network"
	task.network_bytes = 0 if task.cache_source == "browser" else task.entry.compressed_bytes
	task.cache_query_ms = int(timings.get("cache_query_ms", 0))
	task.body = adapter.take_bytes(str(response.get("body_ref", "")))
	var raw: bool = response.get("body_format") == "sdk_pack_raw_v1"
	if task.body.size() != (task.entry.bytes if raw else task.entry.compressed_bytes) or (raw and (response.get("raw_sha256") != task.entry.sha256 or response.get("raw_bytes") != task.entry.bytes or task.body.slice(0, 4).get_string_from_ascii() != "GDPC")):
		task.stage = "cache_read" if task.cache_source == "browser" else "host"
		_finish(task, "PACK_ADAPTER_BYTES")
		return
	if raw: task.verify_decode_ms = int(timings.get("verify_decode_ms", 0))
	_ready.append(task)
	set_process(true)

func _start_request(task: Pending) -> void:
	if _native_host != null:
		_start_native(task)
		return
	task.request = HTTPRequest.new()
	task.request.timeout = DOWNLOAD_TIMEOUT_MS / 1000.0
	task.request.body_size_limit = MAX_DOWNLOAD_BYTES
	task.request.download_chunk_size = _download_chunk_size
	task.request.accept_gzip = false
	add_child(task.request)
	task.request.request_completed.connect(_on_response.bind(task, _generation), CONNECT_ONE_SHOT)
	task.request_began = Time.get_ticks_msec()
	task.progress_at = task.request_began
	task.download_attempt = 1
	var error := task.request.request(_base_url + task.entry.file)
	if error != OK:
		task.stage = "download"
		_finish(task, "PACK_REQUEST")
	else: set_process(true)

# Resource replies have their own typed signal and IDs, so downloads cannot
# consume or block the serial World/profile/connection response lane.
func _bind_native(host: Object) -> Error:
	if not is_instance_valid(host) or not host.has_method("get_resource_pack") or not host.has_signal("resource_pack_received"):
		return ERR_UNAVAILABLE
	var binding := HostBinding.read(host)
	if binding.is_empty():
		return ERR_UNAVAILABLE
	if _native_host != null:
		return OK if host == _native_host and binding == _native_binding else ERR_UNAVAILABLE
	_native_host = host
	_native_binding = binding
	host.resource_pack_received.connect(_on_native_response)
	return OK

func _same_native_binding() -> bool:
	return HostBinding.matches(_native_host, _native_binding)

func _start_native(task: Pending) -> void:
	if not _same_native_binding():
		task.stage = "host"
		_finish(task, "PACK_HOST_RETIRED")
		return
	task.native_request = _RandomBytes.hex_or_fallback(16)
	task.request_began = Time.get_ticks_msec()
	task.download_attempt = 1
	_native_pending[task.native_request] = task
	_native_owned[task.native_request] = true
	var started: int = _native_host.get_resource_pack(task.entry.id, task.native_request)
	if started != OK:
		_native_owned.erase(task.native_request)
		_native_pending.erase(task.native_request)
		task.stage = "host"
		_finish(task, "PACK_HOST_BUSY" if started == ERR_BUSY else "PACK_HOST_UNAVAILABLE")
	set_process(not _native_pending.is_empty() or _has_capability_tasks() or _has_http_requests() or not _ready.is_empty())

func _on_native_response(message: Dictionary) -> void:
	var id: String = str(message.get("request_id", ""))
	if not _native_owned.has(id): return
	_native_owned.erase(id)
	var task: Pending = _native_pending.get(id)
	_native_pending.erase(id)
	var data: Variant = message.get("data")
	var path := ""
	if data is Dictionary and data.get("path") is String:
		path = data.path
	# Only the fixed host emits this signal. Restrict inbox names as well, so
	# malformed replies never turn cleanup into an arbitrary-file operation.
	var inbox_path := path.is_absolute_path() and path.get_file().begins_with("resource-") and path.ends_with(".pck.gz")
	if task == null or not _current(task):
		if inbox_path: DirAccess.remove_absolute(path)
		return
	var same_binding := _same_native_binding()
	var valid_envelope: bool = same_binding and message.get("protocol") == 2 and message.get("type") == "resource_pack_response"
	if not valid_envelope or message.get("ok") != true:
		if inbox_path: DirAccess.remove_absolute(path)
		if valid_envelope:
			_apply_native_failure_diagnostics(task, data)
		var denied: bool = valid_envelope and message.get("error") == "resource_pack_policy"
		var native_code := ("resource_pack_policy" if denied else "PACK_HOST_DOWNLOAD") if same_binding else "PACK_HOST_RETIRED"
		task.stage = "download" if native_code == "PACK_HOST_DOWNLOAD" else "host"
		_finish(task, native_code)
		return
	if not inbox_path:
		task.stage = "host"
		_finish(task, "PACK_HOST_BYTES")
		return
	task.inbox_path = path
	task.network_ms = Time.get_ticks_msec() - task.request_began
	task.network_bytes = task.entry.compressed_bytes
	_ready.append(task)
	set_process(true)

static func _remove_native_inbox(message: Dictionary) -> void:
	NativeCleanup.remove_inbox(message)

func _current(task: Pending) -> bool:
	return task.generation == _generation and _active.has(task) and not (_web_requested and _web.is_retiring())

func _on_response(transport: int, status: int, _headers: PackedStringArray, body: PackedByteArray, task: Pending, generation: int) -> void:
	if generation != _generation or not _current(task): return
	task.network_bytes = maxi(task.network_bytes, body.size())
	task.network_ms = Time.get_ticks_msec() - task.request_began
	if transport != HTTPRequest.RESULT_SUCCESS:
		task.stage = "download"
		if transport == HTTPRequest.RESULT_TIMEOUT: task.timeout_kind = "total"
		_finish(task, "PACK_TRANSPORT_%d" % transport)
		return
	if status != 200:
		task.stage = "download"
		_finish(task, "PACK_HTTP_%d" % status)
		return
	task.network_ms = Time.get_ticks_msec() - task.request_began
	task.request.queue_free()
	task.request = null
	task.body = body
	_ready.append(task)
	set_process(true)

func _has_http_requests() -> bool:
	for task: Pending in _active:
		if is_instance_valid(task.request): return true
	return false

func _poll_http_requests() -> void:
	var now := Time.get_ticks_msec()
	for task: Pending in _active.duplicate():
		if not _current(task) or not is_instance_valid(task.request): continue
		var received := task.request.get_downloaded_bytes()
		if received > task.network_bytes:
			task.network_bytes = received
			task.progress_at = now
			if received <= task.entry.compressed_bytes and pack_progress.has_connections():
				_sample_progress(task, {"downloaded_bytes":received, "total_bytes":task.entry.compressed_bytes})
				if not _current(task) or not is_instance_valid(task.request): continue
		var total_expired := now - task.request_began >= DOWNLOAD_TIMEOUT_MS
		if total_expired or now - task.progress_at >= DOWNLOAD_IDLE_TIMEOUT_MS:
			task.stage = "download"
			task.timeout_kind = "total" if total_expired else "idle"
			task.network_ms = now - task.request_began
			task.request.cancel_request()
			_finish(task, "PACK_TRANSPORT_%d" % HTTPRequest.RESULT_TIMEOUT)

func _process(_delta: float) -> void:
	# At most one cache validation or decoded PCK commit per frame. There is no
	# await within a commit, so callbacks cannot interleave filesystem writes.
	set_process(false)
	_poll_http_requests()
	_poll_capability_tasks()
	for task: Pending in _native_pending.values():
		if not _current(task) or not _native_pending.has(task.native_request): continue
		if not _same_native_binding() or Time.get_ticks_msec() - task.request_began >= NATIVE_RESPONSE_TIMEOUT_MS:
			_native_pending.erase(task.native_request)
			task.stage = "host"
			if _same_native_binding(): task.timeout_kind = "host_response"
			task.network_ms = Time.get_ticks_msec() - task.request_began
			_finish(task, "PACK_HOST_TIMEOUT" if _same_native_binding() else "PACK_HOST_RETIRED")
		elif pack_progress.has_connections() and _native_host.has_method("get_resource_pack_progress"):
			var sample: Variant = _native_host.call("get_resource_pack_progress", task.native_request)
			if _same_native_binding(): _sample_progress(task, sample)
	set_process(not _native_pending.is_empty() or _has_capability_tasks() or _has_http_requests() or not _ready.is_empty())
	if _ready.is_empty(): return
	var task: Pending = _ready.pop_front()
	if not _current(task): return
	if (not _capability_mount_root.is_empty() and not _capability_current()) \
			or (_native_host != null and not _same_native_binding()):
		if not task.inbox_path.is_empty(): DirAccess.remove_absolute(task.inbox_path)
		if not task.prepared_cache and not task.prepared_path.is_empty(): DirAccess.remove_absolute(task.prepared_path)
		task.stage = "host"
		_finish(task, "PACK_HOST_RETIRED")
		return
	if not OS.has_feature("web"):
		if not task.prepared_path.is_empty():
			_commit_native(task)
		elif _native_preparing < 4:
			_start_native_preparation(task)
		else:
			_ready.push_front(task)
	elif task.check_cache:
		task.check_cache = false
		var path := CACHE.path_join(task.entry.sha256 + ".pck")
		var verify_began := Time.get_ticks_msec()
		var valid := FileAccess.get_file_as_bytes(path).size() == task.entry.bytes and FileAccess.get_sha256(path) == task.entry.sha256
		task.verify_decode_ms = Time.get_ticks_msec() - verify_began
		if valid:
			task.cache_source = "native_raw"
			_mount(task, path, true)
		else:
			_report_corrupt_cache(task)
			if not _mounted.values().has(task.entry.sha256):
				DirAccess.remove_absolute(path)
			_start_request(task)
	elif task.capability_raw:
		var content := task.body
		task.body = PackedByteArray()
		if task.capability_raw_verified:
			_write_and_mount(task, content)
		else:
			var began := Time.get_ticks_msec()
			if _hash(content) == task.entry.sha256:
				task.verify_decode_ms = Time.get_ticks_msec() - began
				_write_and_mount(task, content)
			else:
				task.stage = "verify_decode"
				_finish(task, "PACK_HASH")
	elif task.browser.get("body_format") == "sdk_pack_raw_v1":
		var content := task.body
		task.body = PackedByteArray()
		_write_and_mount(task, content)
	else:
		_verify_and_mount(task)
	set_process(not _ready.is_empty() or not _native_pending.is_empty() or _has_capability_tasks() or _has_http_requests())

func _start_native_preparation(task: Pending) -> void:
	var job := NativePreparation.new()
	job.entry = task.entry
	job.body = task.body
	task.body = PackedByteArray()
	job.raw_body = task.capability_raw
	job.leased_path = task.leased_path
	job.capability_lease = task.capability_lease
	task.leased_path = ""
	task.capability_lease = {}
	job.inbox_path = task.inbox_path
	task.inbox_path = ""
	var directory := _capability_mount_root if not _capability_mount_root.is_empty() else CACHE
	job.cache_path = directory.path_join(job.entry.sha256 + ".pck")
	job.check_cache = task.check_cache
	task.check_cache = false
	job.temporary_path = job.cache_path + "." + _RandomBytes.hex_or_fallback(16) + ".tmp"
	_native_preparing += 1
	var worker := WorkerThreadPool.add_task(job.run, false, "Prepare resource pack")
	_collect_native_preparation(get_tree(), weakref(self), task, job, worker)

# The tree and worker task own completion even if the requesting node exits.
static func _collect_native_preparation(tree: SceneTree, owner_ref: WeakRef, task: Pending, job: NativePreparation, worker: int) -> void:
	while not WorkerThreadPool.is_task_completed(worker):
		await tree.process_frame
	WorkerThreadPool.wait_for_task_completion(worker)
	_native_preparing -= 1
	ResourceTask.release_result(job.capability_lease)
	job.capability_lease = {}
	var owner: GameWaveResourcePacks = owner_ref.get_ref()
	if owner == null or not owner._current(task) or not job.code.is_empty():
		if not job.check_cache: DirAccess.remove_absolute(job.temporary_path)
		if owner != null and owner._current(task):
			task.verify_decode_ms = job.verify_ms
			task.file_write_ms = job.write_ms
			task.stage = job.stage
			owner._finish(task, job.code)
		return
	if (not owner._capability_mount_root.is_empty() and not owner._capability_current()) \
			or (owner._native_host != null and not owner._same_native_binding()):
		if not job.check_cache: DirAccess.remove_absolute(job.temporary_path)
		task.stage = "host"
		owner._finish(task, "PACK_HOST_RETIRED")
		return
	task.verify_decode_ms = job.verify_ms
	task.file_write_ms = job.write_ms
	if job.check_cache and not job.valid_cache:
		owner._report_corrupt_cache(task)
		if not _mounted.values().has(task.entry.sha256) and FileAccess.file_exists(job.cache_path):
			var current := FileAccess.open(job.cache_path, FileAccess.READ)
			if current != null:
				var current_size := current.get_length()
				current.close()
				if current_size != task.entry.bytes or FileAccess.get_sha256(job.cache_path) != task.entry.sha256:
					DirAccess.remove_absolute(job.cache_path)
		owner._start_request(task)
		return
	task.prepared_cache = job.check_cache
	task.prepared_path = job.cache_path if job.check_cache else job.temporary_path
	owner._ready.append(task)
	owner.set_process(true)

func _commit_native(task: Pending) -> void:
	var path := task.prepared_path
	task.prepared_path = ""
	if task.prepared_cache:
		task.cache_source = "native_raw"
	else:
		if not _capability_mount_root.is_empty():
			if _mounted.get(task.entry.id, "") == task.entry.sha256:
				DirAccess.remove_absolute(path)
				task.cache_source = "mounted"
				_finish(task, "", true)
				return
			if _mounted_bytes + task.entry.bytes > _MAX_NATIVE_MOUNT_BYTES:
				DirAccess.remove_absolute(path)
				task.stage = "mount"
				_finish(task, "PACK_MOUNT_BUDGET")
				return
		var directory := _capability_mount_root if not _capability_mount_root.is_empty() else CACHE
		var final_path := directory.path_join(task.entry.sha256 + ".pck")
		if not _capability_mount_root.is_empty() and _mounted.values().has(task.entry.sha256):
			DirAccess.remove_absolute(path)
		elif DirAccess.rename_absolute(path, final_path) != OK:
			DirAccess.remove_absolute(path)
			task.stage = "cache_write"
			_finish(task, "PACK_CACHE")
			return
		path = final_path
	_mount(task, path, task.prepared_cache, not _capability_mount_root.is_empty())

func _verify_and_mount(task: Pending) -> void:
	var decode_began := Time.get_ticks_msec()
	var entry := task.entry
	var body := task.body
	task.body = PackedByteArray()
	if body.size() != entry.compressed_bytes or _hash(body) != entry.compressed_sha256:
		task.stage = "verify_decode"
		_finish(task, "PACK_DOWNLOAD_HASH")
		return
	var content := body.decompress(entry.bytes, FileAccess.COMPRESSION_GZIP)
	if content.size() != entry.bytes or content.slice(0, 4).get_string_from_ascii() != "GDPC" or _hash(content) != entry.sha256:
		task.stage = "verify_decode"
		_finish(task, "PACK_HASH")
		return
	task.verify_decode_ms = Time.get_ticks_msec() - decode_began
	_write_and_mount(task, content)

func _write_and_mount(task: Pending, content: PackedByteArray) -> void:
	if not _current(task): return
	var entry := task.entry
	var write_began := Time.get_ticks_msec()
	var directory: String = _web.runtime_root if _web_requested else CACHE
	if not _capability_mount_root.is_empty(): directory = _capability_mount_root
	var write_code := "PACK_RUNTIME_WRITE" if _web_requested or not _capability_mount_root.is_empty() else "PACK_CACHE"
	if DirAccess.make_dir_recursive_absolute(directory) != OK:
		task.stage = "cache_write"
		_finish(task, write_code)
		return
	var path := directory.path_join(entry.sha256 + ".pck")
	var file := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	if file == null:
		task.stage = "cache_write"
		_finish(task, write_code)
		return
	file.store_buffer(content)
	var write_error := file.get_error()
	file.close()
	if write_error != OK or DirAccess.rename_absolute(path + ".tmp", path) != OK:
		DirAccess.remove_absolute(path + ".tmp")
		task.stage = "cache_write"
		_finish(task, write_code)
		return
	task.file_write_ms = Time.get_ticks_msec() - write_began
	_mount(task, path, false)

func _mount(task: Pending, path: String, cached: bool, discard_if_rejected := false) -> void:
	if not _current(task): return
	# Another owner may have pinned a different catalog while HTTP was in flight.
	if not _mounted.is_empty() and _catalog_hash != _fingerprint:
		task.stage = "mount"
		_reject_mount(task, path, "PACK_CATALOG_CONFLICT", discard_if_rejected)
		return
	if _mounted.get(task.entry.id, "") == task.entry.sha256:
		task.cache_source = "mounted"
		_finish(task, "", true)
		return
	for virtual_path in task.entry.files:
		if FileAccess.file_exists(virtual_path):
			task.stage = "mount"
			_reject_mount(task, path, "PACK_FILE_CONFLICT", discard_if_rejected)
			return
	var mount_began := Time.get_ticks_msec()
	if not ProjectSettings.load_resource_pack(path, false):
		task.stage = "mount"
		_reject_mount(task, path, "PACK_MOUNT", discard_if_rejected)
		return
	task.mount_ms = Time.get_ticks_msec() - mount_began
	_catalog_hash = _fingerprint
	_mounted[task.entry.id] = task.entry.sha256
	_mounted_bytes += task.entry.bytes
	if _web_requested:
		_web.protect_runtime(path)
		_web.record_mounted(task.entry.bytes)
	_finish(task, "", cached or task.cache_source in ["browser", "native_raw"])

func _reject_mount(task: Pending, path: String, code: String, discard: bool) -> void:
	if discard and not _mounted.values().has(task.entry.sha256):
		DirAccess.remove_absolute(path)
	_finish(task, code)

func _finish(task: Pending, code: String, cached := false) -> void:
	if not _current(task): return
	_release_pending_lease(task)
	if not _current(task): return
	if is_instance_valid(task.request): task.request.queue_free()
	task.request = null
	task.body = PackedByteArray()
	_pending.erase(task.entry.id)
	var result := _result(code, cached)
	result.cache_source = task.cache_source
	result.cache_query_ms = task.cache_query_ms
	result.network_ms = task.network_ms
	result.network_bytes = task.network_bytes
	result.timeout_kind = task.timeout_kind
	result.download_attempt = task.download_attempt
	result.verify_decode_ms = task.verify_decode_ms
	result.file_write_ms = task.file_write_ms
	result.mount_ms = task.mount_ms
	if not task.browser.is_empty():
		result.cache_task_id = str(task.browser.get("task_id", ""))
		result.cache_epoch = str(task.browser.get("cache_epoch", ""))
		result.catalog_epoch = str(task.browser.get("catalog_epoch", ""))
	if result.ok:
		if not _capability_mount_root.is_empty():
			_apply_cache_receipt(result, task.capability_cache)
		elif _web_requested:
			result.persistence = "PENDING" if not task.browser.is_empty() else "UNAVAILABLE"
			if result.persistence == "UNAVAILABLE": result.persistence_error = _web.unavailable_reason
		else: result.persistence = "ALREADY_STORED" if cached else "STORED"
	var pending_commit := result.ok and result.persistence == "PENDING"
	if not pending_commit:
		_active.erase(task)
		if not task.browser.is_empty() and _web != null: _web.request("cancel", {"task_id":result.cache_task_id}, task.generation)
	task.runtime_completed = true
	result.elapsed_ms = Time.get_ticks_msec() - task.began
	task.runtime_result = _copy_result(result)
	if result.ok:
		_pack_attempts.erase(task.entry.id)
	elif code != "PACK_CANCELLED":
		# Record before diagnostics and completion callbacks can synchronously retry.
		if task.load_failure.is_valid():
			task.load_failure.call(_sanitize_error_code(code), not _sanitize_timeout_kind(result.timeout_kind).is_empty())
		var total_attempt := task.retry_base + maxi(1, task.download_attempt)
		_pack_attempts[task.entry.id] = total_attempt
		var stage := task.stage if not task.stage.is_empty() else _stage_for_code(_sanitize_error_code(code), "host")
		var report_source := result.cache_source
		if stage in ["host", "config"] and report_source not in ["browser", "native_raw"]:
			report_source = ""
		_report_failure(task.entry.id, stage, code, result.timeout_kind, total_attempt, total_attempt - 1,
			report_source, result.elapsed_ms, result.network_ms, result.network_bytes)
	if result.ok and task.reported_bytes != task.entry.compressed_bytes:
		_report_complete(task.entry.id, task.entry.compressed_bytes)
	task.completed.emit(result)
	pack_finished.emit(task.entry.id, _copy_result(result))
	SdkLog.event(SdkLog.Level.INFO if result.ok else SdkLog.Level.WARN, "assets", {"id": task.entry.id, "ok": result.ok, "code": code, "cached": cached, "elapsed_ms": result.elapsed_ms, "bytes": task.entry.bytes, "network_bytes":task.network_bytes, "timeout_kind":task.timeout_kind, "attempt":task.download_attempt, "cache_source":result.cache_source, "runtime_status":result.runtime_status, "persistence":result.persistence, "cache_query_ms":task.cache_query_ms, "network_ms": task.network_ms, "verify_decode_ms": task.verify_decode_ms, "file_write_ms":task.file_write_ms, "mount_ms": task.mount_ms}, "GAMEWAVE_RESOURCE_PACK ")
	if pending_commit:
		_settle_web.call_deferred(task, _copy_result(task.runtime_result), _web)
	else:
		_pump.call_deferred()
		if result.ok and not task.capability_cache.is_empty() and OS.has_feature("web"):
			_emit_capability_settled.call_deferred(task.generation, task.entry.id, _copy_result(task.runtime_result))

func _apply_capability_diagnostics(task: Pending, result: Dictionary, is_failure: bool) -> void:
	var from_cache := false
	if result.get("cache_hit") == true:
		from_cache = true
		task.cache_source = "browser" if OS.has_feature("web") else "native_raw"
		if not is_failure:
			task.network_bytes = 0
	if WireFields.unsigned(result.get("network_bytes")):
		task.network_bytes = int(result.network_bytes)
	var timings: Variant = result.get("timings")
	var reporting: Variant = result.get("cache")
	if reporting is Dictionary:
		if not is_failure:
			task.capability_cache = reporting.duplicate(true)
		if reporting.get("source") == "persistent":
			from_cache = true
			task.cache_source = "browser" if OS.has_feature("web") else "native_raw"
			if not is_failure:
				task.network_bytes = 0
		if not timings is Dictionary:
			timings = reporting.get("timings")
	if timings is Dictionary:
		if WireFields.unsigned(timings.get("cache_query_ms")):
			task.cache_query_ms = int(timings.cache_query_ms)
		if WireFields.unsigned(timings.get("download_ms")):
			task.network_ms = int(timings.download_ms)
		if WireFields.unsigned(timings.get("network_bytes")):
			task.network_bytes = int(timings.network_bytes)
		if WireFields.unsigned(timings.get("attempt")):
			task.download_attempt = int(timings.attempt)
		var kind := _sanitize_timeout_kind(str(timings.get("timeout_kind", "")))
		if not kind.is_empty():
			task.timeout_kind = kind
	if is_failure and not from_cache and task.network_ms <= 0 and task.request_began > 0:
		task.network_ms = maxi(0, Time.get_ticks_msec() - task.request_began)

func _apply_native_failure_diagnostics(task: Pending, data: Variant) -> void:
	if data is Dictionary:
		if WireFields.unsigned(data.get("network_bytes")):
			task.network_bytes = int(data.network_bytes)
		if WireFields.unsigned(data.get("download_ms")):
			task.network_ms = int(data.download_ms)
		if WireFields.unsigned(data.get("attempt")):
			task.download_attempt = int(data.attempt)
		var kind := _sanitize_timeout_kind(str(data.get("timeout_kind", "")))
		if not kind.is_empty():
			task.timeout_kind = kind
	if task.network_ms <= 0 and task.request_began > 0:
		task.network_ms = maxi(0, Time.get_ticks_msec() - task.request_began)

func _report_config_failure(err: Error) -> void:
	var code := "PACK_CONFIG_ERROR"
	match err:
		ERR_INVALID_DATA:
			code = "PACK_CONFIG_INVALID"
		ERR_INVALID_PARAMETER:
			code = "PACK_CONFIG_PARAM"
		ERR_ALREADY_IN_USE:
			code = "PACK_CATALOG_CONFLICT"
		ERR_UNAVAILABLE:
			code = "PACK_HOST_UNAVAILABLE"
		ERR_BUSY:
			code = "PACK_HOST_BUSY"
	_report_failure("", "config", code, "", 1, 0, "", 0, 0, -1)

func _report_early_failure(pack_id: String, stage: String, code: String, failure := Callable()) -> void:
	if code == "PACK_CANCELLED":
		return
	if failure.is_valid(): failure.call(_sanitize_error_code(code), false)
	var safe_id := "unknown_pack"
	var attempt := 1
	if _entries.has(pack_id):
		safe_id = _entries[pack_id].id
		attempt = int(_pack_attempts.get(pack_id, 0)) + 1
		_pack_attempts[pack_id] = attempt
	_report_failure(safe_id, stage, code, "", attempt, attempt - 1, "", 0, 0, -1)

func _report_corrupt_cache(task: Pending) -> void:
	var attempt := task.retry_base + 1
	var elapsed_ms := maxi(0, Time.get_ticks_msec() - task.began)
	_report_failure(task.entry.id, "cache_read", "PACK_HASH", "", attempt, task.retry_base,
		"native_raw", elapsed_ms, 0, 0, "cache_corrupt")

func _report_failure(pack_id: String, stage: String, code: String, timeout_kind: String,
		attempt: int, retry_count: int, cache_source: String, elapsed_ms: int,
		network_ms: int, network_bytes: int, reason_override: String = "") -> void:
	if code == "PACK_CANCELLED":
		return
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return
	var runtime := tree.root.get_node_or_null("Platform")
	if not is_instance_valid(runtime) or not runtime.has_method("_report_resource_pack_failure"):
		return
	var safe_id := _sanitize_pack_id(pack_id)
	var safe_stage := stage if stage in ["config", "cache_read", "download", "verify_decode", "cache_write", "mount", "host"] else "host"
	var safe_code := _sanitize_error_code(code)
	var safe_timeout := _sanitize_timeout_kind(timeout_kind)
	var safe_source := cache_source if cache_source in ["network", "browser", "native_raw", "mounted"] else ""
	var safe_attempt := maxi(1, attempt)
	var safe_retry := maxi(0, retry_count)
	var safe_elapsed := maxi(0, elapsed_ms)
	var safe_network_ms := maxi(0, network_ms)
	var safe_network_bytes := maxi(-1, network_bytes)
	var reason := reason_override if not reason_override.is_empty() else (safe_timeout if not safe_timeout.is_empty() else safe_code)
	var details := {
		"pack_id": safe_id,
		"stage": safe_stage,
		"code": safe_code,
		"reason": reason,
		"timeout_kind": safe_timeout,
		"attempt": safe_attempt,
		"retry_count": safe_retry,
		"cache_source": safe_source,
		"elapsed_ms": safe_elapsed,
		"network_ms": safe_network_ms,
		"network_bytes": safe_network_bytes,
	}
	var http_status := _http_status_from_code(safe_code)
	if http_status > 0:
		details["http_status"] = http_status
	var parts := PackedStringArray([
		"resource_pack failed",
	])
	if not safe_id.is_empty():
		parts.append("pack_id=%s" % safe_id)
	parts.append("stage=%s" % safe_stage)
	parts.append("code=%s" % safe_code)
	if not safe_timeout.is_empty():
		parts.append("timeout_kind=%s" % safe_timeout)
	elif not reason_override.is_empty():
		parts.append("reason=%s" % reason_override)
	parts.append("attempt=%d" % safe_attempt)
	parts.append("retry_count=%d" % safe_retry)
	if not safe_source.is_empty():
		parts.append("cache_source=%s" % safe_source)
	parts.append("elapsed_ms=%d" % safe_elapsed)
	parts.append("network_ms=%d" % safe_network_ms)
	parts.append("network_bytes=%d" % safe_network_bytes)
	runtime.call("_report_resource_pack_failure", {
		"message": " ".join(parts),
		"details": details,
	})

static func _stage_for_code(code: String, fallback: String) -> String:
	var upper := code.to_upper()
	if upper in ["PACK_UNKNOWN", "PACK_CONFIG_INVALID", "PACK_CONFIG_PARAM", "PACK_CONFIG_ERROR"]:
		return "config"
	if upper in ["PACK_MOUNT", "PACK_FILE_CONFLICT", "PACK_MOUNT_BUDGET", "PACK_CATALOG_CONFLICT"]:
		return "mount"
	if upper in ["PACK_DOWNLOAD_HASH", "PACK_HASH", "DOWNLOAD_HASH_MISMATCH", "DOWNLOAD_SIZE_MISMATCH"]:
		return "verify_decode"
	if upper in ["PACK_CACHE", "PACK_RUNTIME_WRITE", "CACHE_WRITE_FAILED", "CACHE_QUOTA_EXCEEDED"]:
		return "cache_write"
	if upper.begins_with("PACK_HTTP_") or upper.begins_with("PACK_TRANSPORT_") or upper == "PACK_REQUEST" \
			or upper == "PACK_HOST_DOWNLOAD" or upper.begins_with("DOWNLOAD_") or upper.begins_with("NETWORK_"):
		return "download"
	if upper.begins_with("CACHE_"):
		return "cache_read"
	return fallback

static func _sanitize_pack_id(raw_id: String) -> String:
	if raw_id.is_empty():
		return ""
	var safe := RegEx.create_from_string("^[A-Za-z0-9_-][A-Za-z0-9_.-]{0,95}\\z")
	if safe != null and safe.search(raw_id) != null:
		return raw_id
	return "invalid_pack_id"

static func _nonempty_error_code(raw: Variant, fallback: String) -> String:
	if raw is String:
		var trimmed: String = raw.strip_edges()
		if not trimmed.is_empty():
			return trimmed
	return fallback

const _KNOWN_TELEMETRY_ERROR_CODES := {
	"PACK_UNKNOWN": "PACK_UNKNOWN",
	"PACK_CONFIG_INVALID": "PACK_CONFIG_INVALID",
	"PACK_CONFIG_PARAM": "PACK_CONFIG_PARAM",
	"PACK_CONFIG_ERROR": "PACK_CONFIG_ERROR",
	"PACK_CATALOG_CONFLICT": "PACK_CATALOG_CONFLICT",
	"PACK_FILE_CONFLICT": "PACK_FILE_CONFLICT",
	"PACK_MOUNT": "PACK_MOUNT",
	"PACK_MOUNT_BUDGET": "PACK_MOUNT_BUDGET",
	"PACK_DOWNLOAD_HASH": "PACK_DOWNLOAD_HASH",
	"PACK_HASH": "PACK_HASH",
	"PACK_CACHE": "PACK_CACHE",
	"PACK_RUNTIME_WRITE": "PACK_RUNTIME_WRITE",
	"PACK_REQUEST": "PACK_REQUEST",
	"PACK_ADAPTER": "PACK_ADAPTER",
	"PACK_ADAPTER_BYTES": "PACK_ADAPTER_BYTES",
	"PACK_HOST_RETIRED": "PACK_HOST_RETIRED",
	"PACK_HOST_UNAVAILABLE": "PACK_HOST_UNAVAILABLE",
	"PACK_HOST_BUSY": "PACK_HOST_BUSY",
	"PACK_HOST_TIMEOUT": "PACK_HOST_TIMEOUT",
	"PACK_HOST_DOWNLOAD": "PACK_HOST_DOWNLOAD",
	"PACK_HOST_BYTES": "PACK_HOST_BYTES",
	"PACK_HOST_ERROR": "PACK_HOST_ERROR",
	"RESOURCE_PACK_POLICY": "resource_pack_policy",
	"RESOURCE_REJECTED": "RESOURCE_REJECTED",
	"ADAPTER_UNAVAILABLE": "ADAPTER_UNAVAILABLE",
	"ADAPTER_BUSY": "ADAPTER_BUSY",
	"ADAPTER_REPLY_MISMATCH": "ADAPTER_REPLY_MISMATCH",
	"ADAPTER_SEQUENCE": "ADAPTER_SEQUENCE",
	"ABI_MISMATCH": "ABI_MISMATCH",
	"INSTANCE_RETIRED": "INSTANCE_RETIRED",
	"DOWNLOAD_TIMEOUT": "DOWNLOAD_TIMEOUT",
	"DOWNLOAD_FAILED": "DOWNLOAD_FAILED",
	"DOWNLOAD_NETWORK": "DOWNLOAD_NETWORK",
	"DOWNLOAD_ABORTED": "DOWNLOAD_ABORTED",
	"DOWNLOAD_SIZE_MISMATCH": "DOWNLOAD_SIZE_MISMATCH",
	"DOWNLOAD_HASH_MISMATCH": "DOWNLOAD_HASH_MISMATCH",
	"NETWORK_ERROR": "NETWORK_ERROR",
	"NETWORK_OFFLINE": "NETWORK_OFFLINE",
	"CACHE_BUSY": "CACHE_BUSY",
	"CACHE_CORRUPT": "CACHE_CORRUPT",
	"CACHE_UNAVAILABLE": "CACHE_UNAVAILABLE",
	"CACHE_QUOTA_EXCEEDED": "CACHE_QUOTA_EXCEEDED",
	"CACHE_READ_FAILED": "CACHE_READ_FAILED",
	"CACHE_WRITE_FAILED": "CACHE_WRITE_FAILED",
	"CACHE_RECEIPT_UNAVAILABLE": "CACHE_RECEIPT_UNAVAILABLE",
	"CACHE_RESULT_UNCONFIRMED": "CACHE_RESULT_UNCONFIRMED",
	"HOST_UNSUPPORTED": "HOST_UNSUPPORTED",
	"HOST_ABI_INVALID": "HOST_ABI_INVALID",
	"HOST_UNAVAILABLE": "HOST_UNAVAILABLE",
	"HOST_BUSY": "HOST_BUSY",
	"HOST_TIMEOUT": "HOST_TIMEOUT",
	"UNAVAILABLE": "UNAVAILABLE",
	"TIMEOUT": "TIMEOUT",
	"POLICY_DENIED": "POLICY_DENIED",
}

static func _sanitize_error_code(raw_code: String) -> String:
	var upper := raw_code.strip_edges().to_upper()
	if _KNOWN_TELEMETRY_ERROR_CODES.has(upper):
		return _KNOWN_TELEMETRY_ERROR_CODES[upper]
	var http_digits := ""
	if upper.begins_with("PACK_HTTP_"):
		http_digits = upper.trim_prefix("PACK_HTTP_")
	elif upper.begins_with("HTTP_"):
		http_digits = upper.trim_prefix("HTTP_")
	if not http_digits.is_empty():
		var http_re := RegEx.create_from_string("^[1-5][0-9]{2}\\z")
		if http_re != null and http_re.search(http_digits) != null:
			return "PACK_HTTP_" + http_digits
	if upper.begins_with("PACK_TRANSPORT_"):
		var code_digits := upper.trim_prefix("PACK_TRANSPORT_")
		var transport_re := RegEx.create_from_string("^[0-9]{1,2}\\z")
		if transport_re != null and transport_re.search(code_digits) != null:
			var value := int(code_digits)
			if value >= 0 and value <= 20:
				return "PACK_TRANSPORT_%d" % value
	return "PACK_HOST_ERROR"

static func _sanitize_timeout_kind(raw_kind: String) -> String:
	return raw_kind if raw_kind in ["idle", "total", "host_response"] else ""

static func _http_status_from_code(code: String) -> int:
	if not code.begins_with("PACK_HTTP_"):
		return 0
	var suffix := code.trim_prefix("PACK_HTTP_")
	if not suffix.is_valid_int():
		return 0
	var status := int(suffix)
	return status if status >= 100 and status <= 599 else 0

static func _apply_cache_receipt(outcome: PackResult, cache: Dictionary) -> void:
	var persistence: Variant = cache.get("persistence")
	if persistence not in ["STORED", "ALREADY_STORED", "SKIPPED_BUDGET", "UNAVAILABLE", "REVOKED", "FAILED"]:
		outcome.persistence = "UNAVAILABLE"
		outcome.persistence_error = "CACHE_RECEIPT_UNAVAILABLE"
		return
	outcome.persistence = persistence
	outcome.persistence_error = str(cache.get("persistence_error", ""))
	outcome.cache_task_id = str(cache.get("task_id", ""))
	outcome.cache_epoch = str(cache.get("cache_epoch", ""))
	outcome.catalog_epoch = str(cache.get("catalog_epoch", ""))
	var timings: Variant = cache.get("timings")
	if timings is Dictionary:
		outcome.persistence_ms = int(timings.get("persistence_ms", 0))

func _emit_capability_settled(generation: int, id: String, result: PackResult) -> void:
	if is_inside_tree() and generation == _generation and _capability_current():
		pack_cache_settled.emit(id, result)

func _settle_web(task: Pending, mounted: PackResult, adapter: WebCache) -> void:
	if not _current(task): return
	adapter.finish_pack("authorize_commit", {"task_id":mounted.cache_task_id,
		"body_grant":str(task.browser.get("body_grant", "")), "compressed_sha256":task.entry.compressed_sha256,
		"raw_sha256":task.entry.sha256, "raw_bytes":task.entry.bytes}, task.generation, _on_web_persistence.bind(task))

func _on_web_persistence(row: Dictionary, task: Pending) -> void:
	if task.persistence_completed or not task.runtime_completed or not is_inside_tree(): return
	if row.get("status") not in ["STORED", "ALREADY_STORED", "SKIPPED_BUDGET", "UNAVAILABLE", "REVOKED", "FAILED"]: return
	task.persistence_completed = true
	_active.erase(task)
	var settled := _copy_result(task.runtime_result)
	settled.persistence = str(row.get("status", "FAILED"))
	settled.persistence_error = str(row.get("error", ""))
	if row.get("kind") != "error" and int(row.get("seq", 0)) <= int(task.browser.get("seq", 0)):
		settled.persistence = "FAILED"
		settled.persistence_error = "ADAPTER_SEQUENCE"
	var timings: Dictionary = row.get("timings", {})
	settled.persistence_ms = int(timings.get("persistence_ms", 0))
	pack_cache_settled.emit(task.entry.id, settled)
	_pump.call_deferred()

## Returns a [CacheStats] snapshot. Awaitable. Web builds with the browser adapter query the persistent cache; native builds report only the legacy cache size with status [code]LEGACY_ONLY[/code].
func get_cache_stats() -> CacheStats:
	var result := CacheStats.new()
	result.runtime_mounted_bytes = _mounted_bytes
	if not _capability_mount_root.is_empty() and OS.has_feature("web"):
		var generation := _generation
		var deadline := Time.get_ticks_msec() + 30000
		var snapshot := _cache_state.current() if _capability_current() else {}
		while snapshot.get("status") == "INITIALIZING" and is_inside_tree() and Time.get_ticks_msec() < deadline:
			await get_tree().process_frame
			if generation != _generation or not _capability_current():
				snapshot = {}
				break
			snapshot = _cache_state.current()
		_apply_cache_stats(result, snapshot)
		if snapshot.is_empty(): result.error = "ADAPTER_UNAVAILABLE"
		return result
	if _web == null or not _web.available:
		result.error = "LEGACY_UNMANAGED" if OS.has_feature("web") else "NATIVE_UNMANAGED"
		if not OS.has_feature("web"):
			result.status = "LEGACY_ONLY"
			if not _capability_mount_root.is_empty() and _capability_current():
				var snapshot := _cache_state.current()
				if WireFields.unsigned(snapshot.get("bytes")):
					result.status = "AVAILABLE"
					result.managed_bytes = int(snapshot.bytes)
					result.error = ""
			var directory := DirAccess.open(CACHE)
			if directory == null: return result
			var total := 0
			var names := RegEx.create_from_string("^[a-f0-9]{64}\\.pck\\z")
			for filename: String in directory.get_files():
				if directory.is_link(filename): return result
				if names.search(filename) == null: continue
				var file := FileAccess.open(CACHE.path_join(filename), FileAccess.READ)
				if file == null: return result
				total += file.get_length()
				file.close()
			result.legacy_bytes = total
		return result
	var row: Dictionary = await _web.request("stats", {}, _generation)
	_apply_cache_stats(result, row)
	return result

static func _apply_cache_stats(result: CacheStats, row: Dictionary) -> void:
	result.status = str(row.get("status", "UNAVAILABLE"))
	result.error = str(row.get("error", ""))
	if row.get("managed_bytes") != null: result.managed_bytes = int(row.managed_bytes)
	result.budget_bytes = int(row.get("budget_bytes", 0))
	result.budget_effective = bool(row.get("budget_effective", false))
	result.storage_instance_id = str(row.get("storage_instance_id", ""))
	result.cache_epoch = str(row.get("cache_epoch", ""))
	if row.get("storage_estimate") is Dictionary:
		result.origin_usage_estimate = int(row.storage_estimate.get("usage", -1))
		result.origin_quota_estimate = int(row.storage_estimate.get("quota", -1))

## Clears the game's persistent Web resource cache. Awaitable. Mounted packs and saves remain intact. Native builds and Web builds without an adapter report [code]NATIVE_CLEAR_UNSUPPORTED[/code] or [code]ADAPTER_UNAVAILABLE[/code].
func clear_cache() -> CacheClearResult:
	var result := CacheClearResult.new()
	if not _capability_mount_root.is_empty() and OS.has_feature("web"):
		return await _clear_capability_cache()
	if _web == null or not _web.available:
		result.error = "NATIVE_CLEAR_UNSUPPORTED" if not OS.has_feature("web") else "ADAPTER_UNAVAILABLE"
		return result
	var stats: CacheStats = await get_cache_stats()
	if stats.status != "AVAILABLE":
		result.status = "UNKNOWN"; result.error = stats.error
		return result
	result.request_id = _RandomBytes.hex_or_fallback(16)
	result.storage_instance_id = stats.storage_instance_id
	var row: Dictionary = await _web.request("clear", {"storage_instance_id":stats.storage_instance_id, "expected_epoch":stats.cache_epoch}, _generation, result.request_id)
	result.status = str(row.get("status", "UNKNOWN")) if row.get("kind") != "error" else "UNKNOWN"
	result.error = str(row.get("error", ""))
	result.cache_epoch = str(row.get("cache_epoch", ""))
	if row.get("deleted_bytes") != null: result.deleted_bytes = int(row.deleted_bytes)
	return result

func _clear_capability_cache() -> CacheClearResult:
	var result := CacheClearResult.new()
	var generation := _generation
	var stats := await get_cache_stats()
	result.status = "UNKNOWN"
	if generation != _generation or not _capability_current() or not is_inside_tree():
		result.error = "INSTANCE_RETIRED"
		return result
	if stats.status != "AVAILABLE":
		result.error = stats.error
		return result
	result.request_id = _RandomBytes.hex_or_fallback(16)
	result.storage_instance_id = stats.storage_instance_id
	var task: Variant = _capability_host.call("get_cached_resource", {"kind": "cache_clear",
		"request_id": result.request_id, "storage_instance_id": stats.storage_instance_id,
		"expected_epoch": stats.cache_epoch})
	if not ResourceTask.is_task(task):
		result.error = "ADAPTER_REPLY_MISMATCH"
		return result
	if generation != _generation or not _capability_current():
		ResourceTask.cancel(task)
		result.error = "INSTANCE_RETIRED"
		return result
	_cache_clear_tasks.append(task)
	var deadline := Time.get_ticks_msec() + 30000
	var tree := get_tree()
	while generation == _generation and is_inside_tree() and _capability_current() and is_instance_valid(task) and Time.get_ticks_msec() < deadline:
		if task.call("is_completed"):
			var row := ResourceTask.result(task)
			if generation != _generation or not _capability_current(): break
			result.status = str(row.get("status", "UNKNOWN")) if row.get("kind") != "error" else "UNKNOWN"
			result.error = str(row.get("error", ""))
			result.cache_epoch = str(row.get("cache_epoch", ""))
			if row.get("deleted_bytes") != null: result.deleted_bytes = int(row.deleted_bytes)
			if result.status == "CLEARED": _cache_state.close()
			break
		await tree.process_frame
	var owns_task := _cache_clear_tasks.has(task)
	_cache_clear_tasks.erase(task)
	if generation != _generation or not is_inside_tree() or not _capability_current():
		result.error = "INSTANCE_RETIRED"
	elif not is_instance_valid(task) or not task.call("is_completed"):
		result.error = "CACHE_RESULT_UNCONFIRMED"
	if owns_task: ResourceTask.cancel(task)
	return result

static func _hash(body: PackedByteArray) -> String:
	return NativePreparation.digest(body)

static func _result(code: String, cached := false) -> PackResult:
	var result := PackResult.new()
	result.ok = code.is_empty(); result.code = code; result.cached = cached
	result.runtime_status = "MOUNTED" if result.ok else ("CANCELLED" if code == "PACK_CANCELLED" else "FAILED")
	if cached: result.cache_source = "mounted"; result.network_bytes = 0
	return result

static func _copy_result(source: PackResult) -> PackResult:
	var result := PackResult.new()
	result.ok = source.ok; result.code = source.code
	result.cached = source.cached; result.elapsed_ms = source.elapsed_ms
	result.runtime_status = source.runtime_status; result.cache_source = source.cache_source
	result.persistence = source.persistence; result.persistence_error = source.persistence_error
	result.cache_task_id = source.cache_task_id; result.cache_epoch = source.cache_epoch; result.catalog_epoch = source.catalog_epoch
	result.cache_query_ms = source.cache_query_ms; result.network_ms = source.network_ms
	result.network_bytes = source.network_bytes
	result.timeout_kind = source.timeout_kind
	result.download_attempt = source.download_attempt
	result.verify_decode_ms = source.verify_decode_ms; result.file_write_ms = source.file_write_ms
	result.mount_ms = source.mount_ms; result.persistence_ms = source.persistence_ms
	return result
