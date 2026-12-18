## Unified Leaderboards facade across client, server-verified player, and shared server contexts.
## In match and world releases, client access to boards is governed by
## [code]leaderboards.client_access[/code] ([code]"read"[/code] or [code]"write"[/code]) in the
## active version's [code]manifest.json[/code] (defaulting to server-only). In
## [code]client_only[/code] releases, all boards default to [code]"write"[/code].
class_name GameLeaderboards
extends RefCounted

const ClientEntry := preload("res://addons/gamewave_sdk/platform/services/player_data/client_entry.gd")
const _GAME_PLAYER_SCRIPT := "res://addons/gamewave_sdk/session/game_player.gd"
const _SESSION_SERVER_SCRIPT := "res://addons/gamewave_sdk/session/session_server.gd"

## Open persistent leaderboards from the client without joining or occupying a
## gameplay server. Resolves [code]/root/Platform[/code] automatically when
## [param host] is omitted.
static func for_client(host: Node = null) -> ClientLeaderboards:
	return ClientLeaderboards.new(_resolve_client_runtime(host))

static func _resolve_client_runtime(host: Node) -> Node:
	if host != null:
		return host.get_node_or_null("/root/Platform") if is_instance_valid(host) and host.is_inside_tree() else null
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null("Platform") if tree != null and tree.root != null else null

## Open authoritative account-bound leaderboards for a server-verified GamePlayer.
## Broad parameter typing keeps client startup free of server scripts; existing
## [code]player.get_board(name)[/code] remains a permanent shorthand.
static func for_player(player: RefCounted) -> PlayerLeaderboards:
	return PlayerLeaderboards.new(player if _has_script_path(player, _GAME_PLAYER_SCRIPT) else null)

## Open authoritative explicit-key leaderboards for a running SessionServer.
## Broad parameter typing keeps client startup free of server scripts; existing
## [code]server.leaderboards().get_board(name)[/code] remains a permanent shorthand.
static func for_server(server: Node) -> ServerLeaderboards:
	return ServerLeaderboards.new(server if _has_script_path(server, _SESSION_SERVER_SCRIPT) else null)

static func _has_script_path(target: Object, expected_path: String) -> bool:
	if not is_instance_valid(target): return false
	var script: Script = target.get_script() as Script
	while script != null:
		if script.resource_path == expected_path:
			return true
		script = script.get_base_script()
	return false

## Client-scoped Leaderboards entry returned by [method GameLeaderboards.for_client].
class ClientLeaderboards extends RefCounted:
	var _platform: WeakRef
	var _auth: WeakRef
	var _generation := -1
	var _boards: Dictionary[String, ClientBoard] = {}

	## Bind this client Leaderboards view to the active [code]/root/Platform[/code] auth generation.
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

	## Open a named leaderboard. Handles for the same board name in the active auth
	## generation share pending write confirmation.
	func get_board(name: String) -> ClientBoard:
		var runtime := _runtime()
		if runtime == null:
			return ClientBoard.new(ClientEntry.new(null, name, true))
		if not _boards.has(name):
			_boards[name] = ClientBoard.new(ClientEntry.for_runtime(runtime, name, true))
		return _boards[name]

## Client leaderboard handle supporting top/paginated reads and permitted self-score writes.
class ClientBoard extends RefCounted:
	var _entry: ClientEntry

	## Wrap a client leaderboard entry handle.
	func _init(entry: ClientEntry) -> void:
		_entry = entry

	## Read the current player's score record. Check [code]record.found[/code] before reading [code]record.value[/code].
	func get_entry() -> SdkLeaderboardResult:
		return SdkLeaderboardResult.from_data(await _entry.read())

	## Return a safe signed integer score or [code]null[/code] from a synchronous pure
	## transform of [SdkLeaderboardRecord]. Optional [param options] accepts
	## [code]{"metadata": value}[/code] (non-indexed display payload, canonical UTF-8
	## JSON <= 2048 bytes; pass [code]null[/code] to clear, omit to preserve).
	## Requires [code]"write"[/code] access in [code]leaderboards.client_access[/code]
	## for multiplayer releases.
	func update(transform: Callable, options: Dictionary = {}) -> SdkLeaderboardResult:
		return SdkLeaderboardResult.from_data(await _entry.update(transform, options))

	## Confirm an uncertain write on this board using its original operation identity.
	func resolve_write() -> SdkLeaderboardResult:
		return SdkLeaderboardResult.from_data(await _entry.resolve())

	## Read 1 to 100 ranked entries. Keep direction and page size unchanged when passing [param cursor].
	func get_sorted(ascending := false, page_size := 20, cursor := "") -> SdkLeaderboardResult:
		if page_size < 1 or page_size > 100:
			return SdkLeaderboardResult.new(400, SdkError.new("INVALID_ARGUMENT", "Page size must be between 1 and 100"))
		var raw := await _entry.sorted(ascending, page_size, cursor)
		if not raw.ok: return SdkLeaderboardResult.from_data(raw)
		if not raw.data.get("entries") is Array or raw.data.entries.size() > page_size or (raw.data.get("next_cursor") != null and not raw.data.next_cursor is String):
			return SdkLeaderboardResult.new(502, SdkError.new("INVALID_RESPONSE", "Malformed leaderboard page"))
		for row: Variant in raw.data.entries:
			if not row is Dictionary or not row.get("key") is String or not SdkLeaderboardRecord.valid_score(row.get("value")) or not row.get("display_name", "") is String:
				return SdkLeaderboardResult.new(502, SdkError.new("INVALID_RESPONSE", "Malformed leaderboard entry"))
		return SdkLeaderboardResult.from_data(raw)

## Server-verified per-player Leaderboards entry returned by [method GameLeaderboards.for_player].
class PlayerLeaderboards extends RefCounted:
	var _player: WeakRef

	## Bind this per-player Leaderboards view to a server-verified [GamePlayer] handle.
	func _init(player: RefCounted) -> void:
		_player = weakref(player) if is_instance_valid(player) else null

	## Return the verified player's personal board handle ([code]user_<player_id>[/code]).
	func get_board(name: String) -> RefCounted:
		var player: RefCounted = _player.get_ref() if _player != null else null
		if is_instance_valid(player):
			return player.call("get_board", name)
		return _UnavailablePlayerBoard.new()

## Server shared explicit-key Leaderboards entry returned by [method GameLeaderboards.for_server].
class ServerLeaderboards extends RefCounted:
	var _server: WeakRef
	var _valid_server := false

	## Bind this shared Leaderboards view to a running [SessionServer] node.
	func _init(server: Node) -> void:
		_valid_server = is_instance_valid(server)
		_server = weakref(server) if _valid_server else null

	## Return an explicit-key shared board handle for server-owned keys and value filters.
	func get_board(name: String) -> RefCounted:
		var server: Node = _server.get_ref() if _server != null else null
		if is_instance_valid(server):
			var service: Variant = server.call("leaderboards")
			if service is Node and is_instance_valid(service):
				return service.call("get_board", name)
		return _UnavailableServerBoard.new(_valid_server)

class _UnavailablePlayerBoard extends RefCounted:
	func _failure() -> SdkLeaderboardResult:
		return SdkLeaderboardResult.new(400, SdkError.new("INVALID_PLAYER", "Expected a live server GamePlayer handle"))
	func get_entry() -> SdkLeaderboardResult: return _failure()
	func update(_transform: Callable, _options: Dictionary = {}) -> SdkLeaderboardResult: return _failure()
	func resolve_write() -> SdkLeaderboardResult: return _failure()
	func get_sorted(_ascending := false, _page_size := 20, _cursor := "") -> SdkLeaderboardResult:
		return _failure()

class _UnavailableServerBoard extends RefCounted:
	var _valid_server := false
	func _init(valid_server: bool) -> void:
		_valid_server = valid_server
	func _failure() -> SdkLeaderboardResult:
		if not _valid_server:
			return SdkLeaderboardResult.new(403, SdkError.new("NOT_SERVER", "Expected a live SessionServer node"))
		return SdkLeaderboardResult.new(503, SdkError.new("STORAGE_UNAVAILABLE", "Runtime leaderboard is unavailable"))
	func get_entry(_key: String) -> SdkLeaderboardResult: return _failure()
	func set_entry(_key: String, _value: Variant, _options: Dictionary = {}) -> SdkLeaderboardResult: return _failure()
	func update(_key: String, _transform: Callable, _options: Dictionary = {}) -> SdkLeaderboardResult: return _failure()
	func delete(_key: String) -> SdkLeaderboardResult: return _failure()
	func resolve_write(_key: String, _operation_id: String, _attempt_id: String) -> SdkLeaderboardResult:
		return _failure()
	func get_sorted(_ascending := false, _page_size := 20, _min_value: Variant = null, _max_value: Variant = null, _cursor := "") -> SdkLeaderboardResult:
		return _failure()
