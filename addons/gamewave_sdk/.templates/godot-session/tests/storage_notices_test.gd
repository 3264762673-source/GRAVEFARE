extends SceneTree

const Storage := preload("res://server/session_storage.gd")
const Player := preload("res://game/player.gd")
var failures := 0
var checks := 0

class Store extends RefCounted:
	signal released()
	var tree: SceneTree
	var value: Variant = null
	var calls: int = 0
	var confirms: int = 0
	var hold: bool = false
	var unknown: bool = false
	var confirmable: bool = false
	var rejected: bool = false
	var mismatched_receipt: bool = false
	func update(_key: String, transform: Callable) -> SdkDataResult:
		calls += 1
		if hold: await released
		else: await tree.process_frame
		var next: Variant = transform.call({"found": value != null, "deleted": false, "revision": "1" if value != null else "0", "value": value})
		if next == null: return SdkDataResult.success({"cancelled": true})
		value = next.duplicate(true)
		if unknown:
			return SdkDataResult.failure("OUTCOME_UNKNOWN", "lost receipt", 0, {"operation_id": "op", "attempt_id": "attempt"})
		return SdkDataResult.success({"record": {"value": value.duplicate(true)}})
	func resolve_write(_key: String, operation: String, attempt: String) -> SdkDataResult:
		confirms += 1
		await tree.process_frame
		if rejected:
			return SdkDataResult.failure("QUOTA_EXCEEDED", "Confirmed rejection", 409, {"receipt": {
				"status": "rejected", "operation_id": "another-operation" if mismatched_receipt else operation,
				"attempt_id": attempt, "error_code": "QUOTA_EXCEEDED"}})
		return SdkDataResult.success({"record": {"value": value}}) if confirmable else SdkDataResult.failure("OUTCOME_UNKNOWN", "pending")

class Service extends Node:
	var store: Store
	func get_store(_name: String) -> RefCounted: return store

class Runtime extends Node:
	signal player_joined(player: PlatformPlayer)
	signal player_left(player: PlatformPlayer)
	var storage: Service
	var players: Dictionary[int, PlatformPlayer] = {}
	func is_managed() -> bool: return false
	func game_session_id() -> String: return ""
	func joined_players() -> Array: return players.values()
	func is_peer_admitted(id: int) -> bool: return players.has(id)
	func remove_player(id: int, _code: String, _message: String) -> void: players.erase(id)
	func join(id: int) -> void:
		var player := PlatformPlayer.new()
		player.peer_id = id
		player.user_id = "1001"
		players[id] = player
		player_joined.emit(player)
	func leave(id: int) -> void:
		var player := players[id]
		players.erase(id)
		player_left.emit(player)

func _initialize() -> void:
	_run.call_deferred()
	_watchdog()

func _watchdog() -> void:
	await create_timer(15.0).timeout
	push_error("Storage/notice test did not complete")
	quit(1)

func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(label)

func frames() -> void:
	for i: int in 5: await process_frame

func _run() -> void:
	await process_frame
	check(WorldPersistence._typed_record({"found": true, "value": {"visits": 1}}) == null, "incomplete CAS records cannot be published as valid typed game data")
	check(WorldPersistence._typed_record({"found": false, "deleted": false, "revision": "0", "value": null}) != null, "valid absent records preserve their explicit typed state")
	var raw := {"found": true, "deleted": false, "revision": "1", "value": {"flags": [1]}}
	var record := WorldPersistence._typed_record(raw)
	record.value.flags[0] = 9
	check(raw.value.flags[0] == 1, "game transforms receive detached record values")
	var presence := SessionPresence.new()
	root.add_child(presence)
	var notices: Array[String] = []
	presence.member_joined.connect(func(m: SessionMember) -> void: notices.append(m.display_name + " joined"))
	presence.member_left.connect(func(m: SessionMember) -> void: notices.append(m.display_name + " left"))
	presence.activate()
	var token: String = presence._token
	var alice := {"peer_id": 2, "display_name": "Alice", "joined_at_unix_ms": 1}
	var bob := {"peer_id": 3, "display_name": "Bob", "joined_at_unix_ms": 2}
	presence._receive_roster(token, 0, [alice])
	check(notices.is_empty() and presence.online_count == 1, "initial roster is a silent baseline")
	presence._receive_roster(token, 1, [alice, bob])
	presence._receive_roster(token, 1, [alice, bob])
	presence._receive_roster("stale", 2, [])
	check(notices == ["Bob joined"] and presence.online_count == 2, "joins use names and duplicate/stale snapshots are ignored")
	presence._receive_roster(token, 2, [alice, {"peer_id": 3}])
	check(presence.online_count == 2 and notices.size() == 1, "malformed roster is rejected atomically")
	presence._receive_roster(token, 2, [alice])
	check(notices == ["Bob joined", "Bob left"], "admitted departure announces once")
	presence.deactivate()
	presence._receive_roster(token, 3, [])
	check(notices.size() == 2 and presence.online_count == 0, "local teardown and late snapshots never announce remote departures")
	presence.activate()
	token = presence._token
	presence._receive_roster(token, 0, [alice])
	presence.member_left.connect(func(_m: SessionMember) -> void: presence.deactivate(), CONNECT_ONE_SHOT)
	var replacement := alice.duplicate()
	replacement.joined_at_unix_ms = 4
	presence._receive_roster(token, 1, [replacement])
	check(notices[-1] == "Alice left" and presence.online_count == 0, "reentrant retirement stops replacement join notifications")
	presence.queue_free()
	var hud := load("res://client/session_hud.gd").new() as Control
	root.add_child(hud)
	for i: int in 6:
		var member := SessionMember.new()
		member.display_name = "[b]Alice[/b]\nsecond line"
		hud.member_joined(member)
	check(hud._notices.size() == 5 and hud._board.text.count("\n") == 5 and hud._board.text.contains("[b]Alice[/b] second line"), "notice board bounds history and treats names as plain single-line text")
	hud.clear_notices()
	check(hud._notices.is_empty() and hud._board.text == "Session notices", "new local entry clears notices from its previous session")
	hud.queue_free()
	check(SessionPlayerProgress.from_wire({"version": true, "visits": 1, "position": {"x": 0, "y": 0}}) == null and SessionPlayerProgress.from_wire({"version": 1, "visits": 1, "position": {"x": 1e100, "y": 0}}) == null, "saved schema rejects bool versions and unrepresentable coordinates")

	var store := Store.new()
	store.tree = self
	var runtime := Runtime.new()
	runtime.storage = Service.new()
	runtime.storage.store = store
	runtime.add_child(runtime.storage)
	root.add_child(runtime)
	var persistence := Storage.new()
	root.add_child(persistence)
	persistence._bind_runtime(runtime)
	runtime.join(2)
	await frames()
	check(store.value.visits == 1 and persistence._entries[2].status == "loaded", "admitted join atomically loads and increments account visits")
	var node := Player.new()
	root.add_child(node)
	persistence._entries[2].node = node
	await frames()
	# MoveSync always passes every declared input field; so does this test.
	node._move_tick(0.0, node._move_input())
	node.position = Vector2(99, 99)
	node._move_tick(0.0, node._move_input())
	check(node.position == Vector2.ZERO, "replaying initialization applies the same frozen restored point")
	node.position = Vector2(23, 45)
	persistence._capture(persistence._entries[2])
	runtime.leave(2)
	runtime.join(3)
	await frames()
	await frames()
	check(store.value.visits == 2 and persistence._entries[3].progress.position == Vector2(23, 45), "same-account rejoin waits for departure checkpoint and restores coordinates")
	store.unknown = true
	await persistence._checkpoint(persistence._entries[3])
	var writes := store.calls
	await persistence._checkpoint(persistence._entries[3])
	check(store.calls == writes and store.confirms == 1 and persistence._unknown.has("1001"), "unknown receipt blocks a new transform and uses confirmation")
	store.unknown = false
	store.confirmable = true
	await persistence._checkpoint(persistence._entries[3])
	check(store.calls == writes + 1 and persistence._unknown.is_empty(), "confirmed previous outcome allows the next checkpoint")
	check(await persistence.flush(), "confirmed and successfully saved account no longer reports an old unknown failure")
	store.unknown = true
	await persistence._checkpoint(persistence._entries[3])
	writes = store.calls
	store.unknown = false
	store.rejected = true
	store.mismatched_receipt = true
	await persistence._checkpoint(persistence._entries[3])
	check(store.calls == writes and persistence._unknown.has("1001"), "another operation's terminal receipt cannot release this account")
	store.mismatched_receipt = false
	await persistence._checkpoint(persistence._entries[3])
	check(store.calls == writes + 1 and persistence._unknown.is_empty(), "confirmed rejected outcome releases the gate for a new write")
	store.rejected = false
	runtime.leave(3)
	await frames()
	store.value = {"visits": "bad"}
	runtime.join(4)
	await frames()
	check(persistence._entries[4].status == "unavailable" and store.value == {"visits": "bad"}, "malformed saved progress is never silently overwritten")
	runtime.leave(4)
	store.value = null
	store.hold = true
	runtime.join(5)
	runtime.leave(5)
	store.released.emit()
	await frames()
	check(store.value == null and persistence._entries.is_empty() and persistence._locks.is_empty() and persistence._jobs == 0, "late load after departure neither restores nor retains an async gate")
	store.hold = false
	store.value = null
	runtime.join(6)
	await frames()
	var current_entry: RefCounted = persistence._entries[6]
	persistence._left(runtime.players[6])
	check(persistence._entries.get(6) == current_entry, "retained departure cannot remove a currently admitted same-ID replacement")
	store.hold = true
	persistence._checkpoint(persistence._entries[6])
	persistence.queue_free()
	await process_frame
	store.released.emit()
	await frames()
	check(store.value.visits == 1, "retired template cannot submit a late checkpoint transform")
	node.queue_free()
	runtime.queue_free()
	await frames()
	for rejoin_id: int in [2, 3]:
		for occupied: bool in [false, true]:
			await _test_reentrant_rejoin(rejoin_id, occupied)
	print("STORAGE_NOTICES_RESULT failures=%d checks=%d" % [failures, checks])
	quit(failures)

func _test_reentrant_rejoin(rejoin_id: int, occupied: bool) -> void:
	var store := Store.new()
	store.tree = self
	var runtime := Runtime.new()
	runtime.storage = Service.new()
	runtime.storage.store = store
	runtime.add_child(runtime.storage)
	root.add_child(runtime)
	# Register before persistence to exercise replacement arriving inside the
	# older departure notification, including reuse of the same peer ID.
	runtime.player_left.connect(func(_player: PlatformPlayer) -> void: runtime.join(rejoin_id), CONNECT_ONE_SHOT)
	var persistence := Storage.new()
	root.add_child(persistence)
	persistence._bind_runtime(runtime)
	runtime.join(2)
	await frames()
	var node := Player.new()
	root.add_child(node)
	persistence._entries[2].node = node
	await frames()
	node._move_tick(0.0, node._move_input())
	node.position = Vector2(23, 45)
	persistence._capture(persistence._entries[2])
	if occupied:
		store.hold = true
		persistence._checkpoint(persistence._entries[2])
	runtime.leave(2)
	if occupied:
		await frames()
		check(persistence._entries[rejoin_id].status == "loading" and persistence._departures.get("1001", 0) == 1,
			"replacement waits behind departure even while an earlier checkpoint holds the account lock")
		store.hold = false
		store.released.emit()
	await frames()
	await frames()
	check(store.value.visits == 2 and persistence._entries[rejoin_id].progress.position == Vector2(23, 45)
		and persistence._departures.is_empty() and persistence._locks.is_empty() and persistence._jobs == 0,
		"reentrant same-account replacement restores the departing position for peer %d (occupied=%s)" % [rejoin_id, occupied])
	persistence.queue_free()
	runtime.queue_free()
	node.queue_free()
	await frames()
