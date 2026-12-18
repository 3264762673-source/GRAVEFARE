## Access player data and play checkpoints from a published client-only game.
## The platform host supplies and renews the session. Keep a handle for each save slot.
## @deprecated: Use [code]GameStorage.for_client()[/code], [code]GameLeaderboards.for_client()[/code], and [method GameWave.reach_checkpoint] instead. Scheduled for removal from new SDK packages after 2026-12-22; backend endpoints remain permanently supported for already published releases.
class_name GameClientSession
extends RefCounted

const ClientEntry := preload("../platform/services/player_data/client_entry.gd")
var _platform: WeakRef
var _auth: WeakRef
var _generation := -1
var _stores: Dictionary[String, PlayerStore] = {}
var _boards: Dictionary[String, PlayerBoard] = {}

## Open the local game's client data API. A valid host session becomes available
## when the published release runs in an authenticated GameWave player.
## @deprecated: Use [code]GameStorage.for_client()[/code] and [code]GameLeaderboards.for_client()[/code] instead (scheduled for removal from new SDK packages after 2026-12-22).
static func start(host: Node) -> GameClientSession:
	var runtime := host.get_node_or_null("/root/Platform") if is_instance_valid(host) and host.is_inside_tree() else null
	if runtime != null and runtime._client_data_session != null and runtime._client_data_session._current():
		return runtime._client_data_session
	var session := GameClientSession.new()
	if runtime != null:
		session._platform = weakref(runtime)
		session._auth = weakref(runtime.auth)
		session._generation = runtime.auth.generation
		runtime._client_data_session = session
	return session

func _current() -> bool:
	var runtime: Node = _platform.get_ref() if _platform != null else null
	return runtime != null and runtime.is_inside_tree() and runtime.get_node_or_null("/root/Platform") == runtime and _auth != null and _auth.get_ref() == runtime.auth and runtime.auth.generation == _generation

## Check the Host checkpoint policy for this current runtime and auth generation.
## The optional label is retained for source compatibility and never sent to Host.
## @deprecated: Await [method GameWave.reach_checkpoint] directly instead (scheduled for removal from new SDK packages after 2026-12-22).
func reach_checkpoint(_next_stage_label: String = "") -> bool:
	if not _current(): return false
	return await GameWave._reach_checkpoint_for(_platform.get_ref(), _auth.get_ref(), _generation)

## Return this player's named personal store. Every handle for the same name in
## this session shares pending write confirmation. Reserved World names fail.
## @deprecated: Use [code]GameStorage.for_client().get_store(name)[/code] instead (scheduled for removal from new SDK packages after 2026-12-22).
func get_player_store(name: String) -> PlayerStore:
	if not _stores.has(name):
		_stores[name] = PlayerStore.new(ClientEntry.for_runtime(_platform.get_ref() if _current() else null, name, false))
	return _stores[name]

## Open a named leaderboard. Only the current player's entry is writable.
## @deprecated: Use [code]GameLeaderboards.for_client().get_board(name)[/code] instead (scheduled for removal from new SDK packages after 2026-12-22).
func get_player_board(name: String) -> PlayerBoard:
	if not _boards.has(name):
		_boards[name] = PlayerBoard.new(ClientEntry.for_runtime(_platform.get_ref() if _current() else null, name, true))
	return _boards[name]

## Keyless personal cloud save handle.
class PlayerStore extends RefCounted:
	var _entry: ClientEntry
	## Created by the session.
	func _init(entry: ClientEntry) -> void: _entry = entry
	## Read a versioned record. A new player's record has found=false.
	func get_entry() -> SdkStorageResult: return await _entry.read()
	## Transform a typed record into a JSON value. A null return cancels the write.
	## A confirmed revision conflict can run the pure transform again, up to three attempts.
	func update(transform: Callable) -> SdkStorageResult: return await _entry.update(transform)
	## Confirm the existing uncertain write with its original operation identity.
	func resolve_write() -> SdkStorageResult: return await _entry.resolve()

## Per-game signed integer scores. The game owns the scoring rule.
class PlayerBoard extends RefCounted:
	var _entry: ClientEntry
	## Created by the session.
	func _init(entry: ClientEntry) -> void: _entry = entry
	## Read the current player's record. Check found before using its value.
	func get_entry() -> SdkLeaderboardResult: return SdkLeaderboardResult.from_data(await _entry.read())
	## Return an integer score or null from a synchronous transform of an SdkLeaderboardRecord.
	## A confirmed conflict can run the transform again with the latest record.
	func update(transform: Callable) -> SdkLeaderboardResult: return SdkLeaderboardResult.from_data(await _entry.update(transform))
	## Confirm an uncertain write on this handle.
	func resolve_write() -> SdkLeaderboardResult: return SdkLeaderboardResult.from_data(await _entry.resolve())
	## Read up to 100 entries. Keep the direction and page size when reusing a cursor.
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
