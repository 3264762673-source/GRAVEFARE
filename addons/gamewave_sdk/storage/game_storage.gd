## Unified Storage facade across client, server-verified player, and shared server contexts.
## In match and world releases, client access to personal stores is governed by
## [code]storage.client_access[/code] ([code]"read"[/code] or [code]"write"[/code]) in the
## active version's [code]manifest.json[/code] (defaulting to server-only). In
## [code]client_only[/code] releases, all personal stores default to [code]"write"[/code].
class_name GameStorage
extends RefCounted

const ClientEntry := preload("res://addons/gamewave_sdk/platform/services/player_data/client_entry.gd")
const _GAME_PLAYER_SCRIPT := "res://addons/gamewave_sdk/session/game_player.gd"
const _SESSION_SERVER_SCRIPT := "res://addons/gamewave_sdk/session/session_server.gd"

## Open the current player's personal cloud Storage from the client without
## joining or occupying a gameplay server. Resolves [code]/root/Platform[/code]
## automatically when [param host] is omitted.
static func for_client(host: Node = null) -> ClientStorage:
	return ClientStorage.new(_resolve_client_runtime(host))

static func _resolve_client_runtime(host: Node) -> Node:
	if host != null:
		return host.get_node_or_null("/root/Platform") if is_instance_valid(host) and host.is_inside_tree() else null
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null("Platform") if tree != null and tree.root != null else null

## Open authoritative personal Storage for a server-verified GamePlayer.
## Broad parameter typing keeps client startup free of server scripts; existing
## [code]player.get_store(name)[/code] remains a permanent shorthand.
static func for_player(player: RefCounted) -> PlayerStorage:
	return PlayerStorage.new(player if _has_script_path(player, _GAME_PLAYER_SCRIPT) else null)

## Open authoritative shared explicit-key Storage for a running SessionServer.
## Broad parameter typing keeps client startup free of server scripts; existing
## [code]server.storage().get_store(name)[/code] remains a permanent shorthand.
static func for_server(server: Node) -> ServerStorage:
	return ServerStorage.new(server if _has_script_path(server, _SESSION_SERVER_SCRIPT) else null)

static func _has_script_path(target: Object, expected_path: String) -> bool:
	if not is_instance_valid(target): return false
	var script: Script = target.get_script() as Script
	while script != null:
		if script.resource_path == expected_path:
			return true
		script = script.get_base_script()
	return false

## Client-scoped personal Storage entry returned by [method GameStorage.for_client].
class ClientStorage extends RefCounted:
	var _platform: WeakRef
	var _auth: WeakRef
	var _generation := -1
	var _stores: Dictionary[String, ClientStore] = {}

	## Bind this client Storage view to the active [code]/root/Platform[/code] auth generation.
	func _init(runtime: Node) -> void:
		if is_instance_valid(runtime) and runtime.auth != null:
			_platform = weakref(runtime)
			_auth = weakref(runtime.auth)
			_generation = runtime.auth.generation

	func _runtime() -> Node:
		var runtime: Node = _platform.get_ref() if _platform != null else null
		if runtime == null or not runtime.is_inside_tree() or runtime.get_node_or_null("/root/Platform") != runtime:
			return null
		if _auth == null or _auth.get_ref() != runtime.auth or runtime.auth.generation != _generation:
			return null
		return runtime

	## Return this player's named personal store. Handles for the same store name in
	## the active auth generation share pending write confirmation. Reserved
	## [code]world.*[/code] names fail with [code]INVALID_ARGUMENT[/code].
	func get_store(name: String) -> ClientStore:
		var runtime := _runtime()
		if runtime == null:
			return ClientStore.new(ClientEntry.new(null, name, false))
		if not _stores.has(name):
			_stores[name] = ClientStore.new(ClientEntry.for_runtime(runtime, name, false))
		return _stores[name]

## Keyless personal cloud save handle returned on the client.
class ClientStore extends RefCounted:
	var _entry: ClientEntry

	## Wrap a client personal storage entry handle.
	func _init(entry: ClientEntry) -> void:
		_entry = entry

	## Read a versioned record. A missing or deleted record has [code]found=false[/code].
	func get_entry() -> SdkStorageResult:
		return await _entry.read()

	## Transform a typed [SdkStorageRecord] into a JSON value. Returning [code]null[/code]
	## cancels the write. A confirmed revision conflict reruns the pure transform up to three attempts.
	func update(transform: Callable) -> SdkStorageResult:
		return await _entry.update(transform)

	## Confirm an uncertain write on this store using its original operation identity.
	func resolve_write() -> SdkStorageResult:
		return await _entry.resolve()

## Server-verified per-player Storage entry returned by [method GameStorage.for_player].
class PlayerStorage extends RefCounted:
	var _player: WeakRef

	## Bind this per-player Storage view to a server-verified [GamePlayer] handle.
	func _init(player: RefCounted) -> void:
		_player = weakref(player) if is_instance_valid(player) else null

	## Return the verified player's personal store handle ([code]user_<player_id>[/code]).
	func get_store(name: String) -> RefCounted:
		var player: RefCounted = _player.get_ref() if _player != null else null
		if is_instance_valid(player):
			return player.call("get_store", name)
		return _UnavailablePlayerStore.new()

	## Return the verified player's World-scoped store handle ([code]world.<name>[/code]).
	func get_world_store(name: String) -> RefCounted:
		var player: RefCounted = _player.get_ref() if _player != null else null
		if is_instance_valid(player):
			return player.call("get_world_store", name)
		return _UnavailablePlayerStore.new()

## Server shared explicit-key Storage entry returned by [method GameStorage.for_server].
class ServerStorage extends RefCounted:
	var _server: WeakRef
	var _valid_server := false

	## Bind this shared Storage view to a running [SessionServer] node.
	func _init(server: Node) -> void:
		_valid_server = is_instance_valid(server)
		_server = weakref(server) if _valid_server else null

	## Return an explicit-key shared store handle for server-owned keys.
	func get_store(name: String) -> RefCounted:
		var server: Node = _server.get_ref() if _server != null else null
		if is_instance_valid(server):
			var service: Variant = server.call("storage")
			if service is Node and is_instance_valid(service):
				return service.call("get_store", name)
		return _UnavailableServerStore.new(_valid_server)

class _UnavailablePlayerStore extends RefCounted:
	func _failure() -> SdkStorageResult:
		return SdkStorageResult.failure_result("INVALID_PLAYER", "Expected a live server GamePlayer handle", 400)
	func get_entry() -> SdkStorageResult: return _failure()
	func update(_transform: Callable) -> SdkStorageResult: return _failure()
	func resolve_write() -> SdkStorageResult: return _failure()
	func query_write(_operation_id: String, _attempt_id: String) -> SdkStorageReceiptResult:
		return SdkStorageReceiptResult.failure_result("INVALID_PLAYER", "Expected a live server GamePlayer handle", 400)

class _UnavailableServerStore extends RefCounted:
	var _valid_server := false
	func _init(valid_server: bool) -> void:
		_valid_server = valid_server
	func _failure() -> SdkStorageResult:
		if not _valid_server:
			return SdkStorageResult.failure_result("NOT_SERVER", "Expected a live SessionServer node", 403)
		return SdkStorageResult.failure_result("STORAGE_UNAVAILABLE", "Runtime Storage is unavailable", 503)
	func get_entry(_key: String, _visit_id: String = "") -> SdkStorageResult: return _failure()
	func set_entry(_key: String, _value: Variant) -> SdkStorageResult: return _failure()
	func delete(_key: String) -> SdkStorageResult: return _failure()
	func update(_key: String, _transform: Callable, _guard: Callable = Callable(), _visit_id: String = "") -> SdkStorageResult:
		return _failure()
	func resolve_write(_key: String, _operation_id: String, _attempt_id: String, _replay_guard: Callable = Callable()) -> SdkStorageResult:
		return _failure()
	func query_write(_key: String, _operation_id: String, _attempt_id: String) -> SdkStorageReceiptResult:
		if not _valid_server:
			return SdkStorageReceiptResult.failure_result("NOT_SERVER", "Expected a live SessionServer node", 403)
		return SdkStorageReceiptResult.failure_result("STORAGE_UNAVAILABLE", "Runtime Storage is unavailable", 503)
	func list_entries(options: Dictionary = {}) -> SdkStorageListResult:
		var code := "STORAGE_UNAVAILABLE" if _valid_server else "NOT_SERVER"
		var message := "Runtime Storage is unavailable" if _valid_server else "Expected a live SessionServer node"
		var status := 503 if _valid_server else 403
		return SdkStorageListResult.from_data(SdkDataResult.failure(code, message, status), options.duplicate(true))
