## Server-side owner of Pod-local membership, queue reservations and run lifetime. Created by [SessionServer] and exposed as [code]server.rooms[/code]
## when the [code]rooms[/code] start option is given. Mutating methods take a verified [GamePlayer] and return a [RoomResult]; check [member RoomResult.ok].
class_name RoomService
extends Node

const SdkLog := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")

const TeamSearch := preload("room_team_search.gd")

## Emitted whenever room, member or run state changes and clients are republished, and when the service stops.
signal membership_changed()
## Internal per-account membership record.
class Member extends RefCounted:
	var account := ""
	var id := RoomWire.id()
	var room := ""
	var ready := false
	var online := true
	var name := ""
	var offline_at := 0
	var offline_grace_ms := 0
	var disconnected_visit := ""
	var ended_ticket := ""
	var queue_reason := ""
	var team := 0

## Internal matchmaking group (a party queued together).
class Group extends RefCounted:
	var id := RoomWire.id()
	var room := ""
	var members: Array[String] = []
	var order := 0
	var deadline := 0
	var queue := ""

## Internal authoritative record of one room.
class State extends RefCounted:
	var id := RoomWire.id()
	var capacity := 0
	var public := true
	var data: Dictionary = {}
	var phase := RoomView.Phase.OPEN
	var revision := 0
	var members: Array[String] = []
	var run: RoomRun
	var close_after_run := false

## Internal remembered result of one command.
class Receipt extends RefCounted:
	var fingerprint := ""
	var result: RoomResult
	var replay_requested := false

## Internal per-peer client subscription state.
class Subscription extends RefCounted:
	var generation := 0
	var token := ""
	var account := ""
	var serial := 0
	var receipts: Dictionary[String, Receipt] = {}
	var in_flight: Dictionary[String, Receipt] = {}
	var window := 0
	var requests := 0

## Internal ticket and transfer owner. Static waiters retain this record, never the room node.
class GlobalTicket extends RefCounted:
	signal settled(result: RoomResult)
	var pending := true
	var renewing := false
	var cancel_requested := false
	var id := ""
	var visit_id := ""
	var queue_key := ""
	var target_map_id := ""
	var renew_at := 0
	var state := "QUEUED"
	var assignment_id := ""
	var rooms: WeakRef
	var server: WeakRef
	var runtime: Node
	var source: RuntimeBinding

	func current_rooms(account: String) -> RoomService:
		var service := rooms.get_ref() as RoomService
		if service == null or service._stopped or service._global_tickets.get(account) != self: return null
		return service

	func source_valid() -> bool:
		var owner := server.get_ref() as SessionServer
		if owner == null or not is_instance_valid(runtime) or owner._runtime != runtime: return false
		return source == null or matches_binding(runtime, source)

	static func matches_binding(node: Node, binding: RuntimeBinding) -> bool:
		if not is_instance_valid(node) or binding == null or not node.has_method("_world_binding_context"): return false
		var current: RuntimeBinding = node._world_binding_context()
		return current != null and current.to_wire() == binding.to_wire()

var _dedicated: RoomDedicated
var _server: SessionServer
var _rules: RoomRules
var _channel: RoomChannel
var _instance := RoomWire.id()
var _revision := 0
var _members: Dictionary[String, Member] = {}
var _rooms: Dictionary[String, State] = {}
var _runs: Dictionary[String, RoomRun] = {}
var _groups: Dictionary[String, Group] = {}
var _queued: Dictionary[String, String] = {}
var _subscriptions: Dictionary[int, Subscription] = {}
var _returns: Dictionary[String, RoomResult] = {}
var _mode := ""
var _max_rooms := 0
var _max_runs := 0
var _max_players := 0
var _prepare_ms := 0
var _grace_ms := 0
var _configured_grace_ms := 0
var _local_grace_ms := 0
var _explicit_grace := false
var _mps_seat_window_ms := 0
var _sequence := 0
var _connection_sequence := 0
var _global_runtime: Node
var _global_tickets: Dictionary[String, GlobalTicket] = {}
var _global_assignment_states: Dictionary[String, String] = {}
var _stopped := false
var _mutating := false
var _clock := 0.0
var _team_rules: RoomMatchRules
var _team_count := 0
var _team_size := 0
var _queue_revision := 0
var _search_revision := -1
var _search_rotation := 0
var _search: TeamSearch
var _search_groups: Array[Group] = []
var _pools: Dictionary[String, RoomMatchRules] = {}
var _pool_dimensions: Dictionary[String, Vector2i] = {}
var _pool_turn := 0
var _search_key := ""
var _queue_ms := 120000

## Configures the service from [param rules] and binds the shared [RoomChannel]. Returns false if the rules are [code]null[/code] or invalid, team dimensions are out of range, or the channel is unavailable or already has a service.
func setup(server: SessionServer, rules: RoomRules) -> bool:
	if rules == null or not rules.valid(): return false
	if not is_instance_valid(server) or not is_instance_valid(server._runtime): return false
	if rules.matchmaking != null:
		var tc := rules.matchmaking.team_count
		var ts := rules.matchmaking.team_size
		if tc < 1 or ts < 1 or tc > 64 or ts > 64 or tc * ts > 64: return false
	if rules.global_matchmaking:
		for method: String in ["global_matchmaking_enqueue", "global_matchmaking_cancel", "global_matchmaking_ack"]:
			if not server._runtime.has_method(method): return false
		if not server._runtime.has_signal("global_match_assignments"): return false
	var channel := RoomChannel.ensure(server)
	if channel == null or is_instance_valid(channel.service): return false
	_server = server
	_rules = rules
	_mode = rules.mode
	_max_rooms = rules.max_rooms
	_max_runs = rules.max_runs
	_max_players = rules.max_players
	_team_rules = rules.matchmaking
	_queue_ms = int(rules.queue_seconds * 1000)
	# Freeze dimensions without copying the game predicate or trusting later edits.
	for key: String in rules.matchmaking_queues:
		_pools[key] = rules.matchmaking_queues[key]
		_pool_dimensions[key] = Vector2i(_pools[key].team_count, _pools[key].team_size)
	if _team_rules != null:
		_team_count = _team_rules.team_count
		_team_size = _team_rules.team_size
		_max_players = _team_count * _team_size
	_prepare_ms = int(rules.prepare_seconds * 1000)
	_configured_grace_ms = int(minf(rules.reconnect_seconds, 3600.0) * 1000)
	_local_grace_ms = int(minf(rules.reconnect_seconds, RoomRules.MAX_RECONNECT_SECONDS) * 1000)
	_explicit_grace = rules._reconnect_seconds_explicit
	_grace_ms = _local_grace_ms
	_mps_seat_window_ms = 0
	_channel = channel
	_channel.service = self
	_server._runtime.roster_changed.connect(_roster_changed)
	if _server._runtime.has_signal("room_peer_lost"): _server._runtime.room_peer_lost.connect(_room_peer_lost)
	if _server._runtime.has_signal("room_seat_window_changed"): _server._runtime.room_seat_window_changed.connect(_apply_room_seat_window)
	if _server._runtime.has_signal("room_seat_deadline_confirmed"): _server._runtime.room_seat_deadline_confirmed.connect(_on_room_seat_deadline_confirmed)
	if _server._runtime.has_method("_room_seat_window_ms"): _apply_room_seat_window(int(_server._runtime._room_seat_window_ms()))
	if rules.global_matchmaking:
		_global_runtime = _server._runtime
		_global_runtime.global_match_assignments.connect(_global_assignments)
	if rules.execution == RoomRules.Execution.DEDICATED:
		_dedicated = RoomDedicated.new()
		add_child(_dedicated)
		_dedicated.setup(self)
	return true

## Stops the service: retires all runs and stops their games, clears rooms, groups and subscriptions, and emits [signal membership_changed]. Safe to call more than once.
func stop() -> void:
	if _stopped: return
	_stopped = true
	for member: Member in _members.values(): _clear_room_hold(member)
	var runtime: Node = _server._runtime if is_instance_valid(_server) else null
	if is_instance_valid(runtime):
		if runtime.has_signal("room_peer_lost") and runtime.room_peer_lost.is_connected(_room_peer_lost):
			runtime.room_peer_lost.disconnect(_room_peer_lost)
		if runtime.has_signal("room_seat_window_changed") and runtime.room_seat_window_changed.is_connected(_apply_room_seat_window):
			runtime.room_seat_window_changed.disconnect(_apply_room_seat_window)
		if runtime.has_signal("room_seat_deadline_confirmed") and runtime.room_seat_deadline_confirmed.is_connected(_on_room_seat_deadline_confirmed):
			runtime.room_seat_deadline_confirmed.disconnect(_on_room_seat_deadline_confirmed)
		if runtime.has_signal("roster_changed") and runtime.roster_changed.is_connected(_roster_changed):
			runtime.roster_changed.disconnect(_roster_changed)
	if is_instance_valid(_global_runtime) and _global_runtime.global_match_assignments.is_connected(_global_assignments):
		_global_runtime.global_match_assignments.disconnect(_global_assignments)
	for ticket: GlobalTicket in _global_tickets.values():
		if ticket.state not in ["TRANSFERRING", "COMPLETED"]: RoomService._cancel_global.call_deferred(ticket)
	for run: RoomRun in _runs.values():
		run._retired = true
		if is_instance_valid(run._game): run._game.stop()
	_subscriptions.clear()
	_groups.clear()
	_queued.clear()
	_rooms.clear()
	_members.clear()
	_runs.clear()
	_returns.clear()
	_global_tickets.clear()
	_global_assignment_states.clear()
	_search = null
	_search_groups.clear()
	membership_changed.emit()
	if is_instance_valid(_channel) and _channel.service == self: _channel.service = null

func _valid_player(player: GamePlayer) -> bool:
	return not _stopped and player != null and is_instance_valid(_server) and _server.player(player.id) == player and player.online

## Current server-owned audience IDs; an absent/retired scope is empty.
func room_id_for(player: GamePlayer) -> String:
	if not _valid_player(player): return ""
	var room := _room_of(player.id)
	return room.id if room != null else ""

## Detached current membership for authoritative game policy and presentation.
##
## These views do not authorize a request: resolve each sender through [method SessionServer.player_for_peer], then check room phase, run and map. Chat uses [code]ChatScope.ROOM[/code] or [code]ChatScope.RUN[/code] with [method room_id_for] and [method run_id_for] as the audience; RUN chat ends at ENDING, ROOM chat continues while the group remains.
func view_for(player: GamePlayer) -> RoomView:
	if not _valid_player(player): return null
	var room := _room_of(player.id)
	return _view(room) if room != null else null

## Public room identity for a verified player; never exposes an account ID.
func member_id_for(player: GamePlayer) -> String:
	if not _valid_player(player) or not _members.has(player.id): return ""
	return _members[player.id].id

## Server directory content for game-specific map labels. Private rooms stay out.
func public_rooms() -> Array[RoomView]:
	var result: Array[RoomView] = []
	if _stopped: return result
	for room: State in _rooms.values():
		if room.public: result.append(_view(room))
	return result

## Returns the identifier of the run [param player] currently takes part in, or empty. Empty once the run is ending or the player has returned.
func run_id_for(player: GamePlayer) -> String:
	if not _valid_player(player): return ""
	var room := _room_of(player.id)
	if room == null or room.run == null or room.run._retired or room.run._view.phase >= RoomRunView.Phase.ENDING: return ""
	for seat: RoomRun.Seat in room.run._seats:
		if seat.account == player.id and not seat.returned: return room.run.id
	return ""

func _draining() -> bool:
	return SessionServer._is_server_runtime(_server._runtime) and _server._runtime.current_world_drain() != null

func _peer(player: GamePlayer) -> int:
	if player == null: return 0
	for peer: int in _subscriptions:
		if _subscriptions[peer].account == player.id and _server.player_for_peer(peer) == player: return peer
	return 0

func _connection_generation(peer: int) -> int:
	var sub: Subscription = _subscriptions.get(peer)
	return sub.generation if sub != null else 0

func _seat_current(seat: RoomRun.Seat, peer: int) -> bool:
	return seat.peer == peer and seat.connection_generation > 0 \
		and seat.connection_generation == _connection_generation(peer)

func _apply_room_seat_window(window_ms: int) -> void:
	if window_ms <= 0:
		_mps_seat_window_ms = 0
		_grace_ms = _local_grace_ms
		return
	_mps_seat_window_ms = clampi(window_ms, 1000, 3600000)
	_grace_ms = mini(_configured_grace_ms, _mps_seat_window_ms) if _explicit_grace else _mps_seat_window_ms

func _on_room_seat_deadline_confirmed(visit_id: String, until_ms: int) -> void:
	if visit_id.is_empty() or until_ms <= 0: return
	var unix_now_ms := int(Time.get_unix_time_from_system() * 1000)
	var remaining_ms := until_ms - unix_now_ms
	var ticks_now := Time.get_ticks_msec()
	for account: String in _members.keys():
		var member: Member = _members.get(account)
		if member == null or member.disconnected_visit != visit_id or member.offline_at <= 0: continue
		if remaining_ms <= 0:
			var before_revision := _revision
			_expire_member(account)
			if _revision != before_revision: _publish()
			return
		var auth_member_grace := maxi(1, maxi(0, ticks_now - member.offline_at) + remaining_ms)
		if auth_member_grace < _member_grace_ms(member):
			member.offline_grace_ms = auth_member_grace
		var room := _room_of(account)
		if room != null and room.run != null:
			for seat: RoomRun.Seat in room.run._seats:
				if seat.account != account or seat.released or seat.departure_at <= 0: continue
				var auth_seat_grace := maxi(1, maxi(0, ticks_now - seat.departure_at) + remaining_ms)
				if auth_seat_grace < _seat_grace_ms(seat):
					seat.departure_grace_ms = auth_seat_grace
				break
		return

func _expire_member(account: String) -> void:
	var member: Member = _members.get(account)
	if member == null: return
	_clear_room_hold(member)
	var expired_room := _room_of(account)
	if expired_room != null and expired_room.run != null and _expires_seats(expired_room.run):
		for seat: RoomRun.Seat in expired_room.run._seats:
			if seat.account == account and not seat.released: _release_seat(expired_room.run, seat)
	elif expired_room == null or expired_room.run == null:
		_remove_member(account)
	if _room_of(account) == null:
		_members.erase(account)
		_returns.erase(account)

func _member_grace_ms(member: Member) -> int:
	return member.offline_grace_ms if member.offline_grace_ms > 0 else _grace_ms

func _seat_grace_ms(seat: RoomRun.Seat) -> int:
	return seat.departure_grace_ms if seat.departure_grace_ms > 0 else _grace_ms

func _room_peer_lost(account: String, visit_id: String) -> void:
	if _stopped: return
	var room := _room_of(account)
	if room == null or room.run != null and (room.run._dedicated == "source" or room.run._view.phase >= RoomRunView.Phase.ENDING): return
	var member := _members[account]
	if visit_id.is_empty() or member.disconnected_visit == visit_id: return
	var lost_at := Time.get_ticks_msec()
	if not member.disconnected_visit.is_empty() and lost_at - member.offline_at >= _member_grace_ms(member): return
	var grace_ms := _grace_ms
	if room.run != null:
		for seat: RoomRun.Seat in room.run._seats:
			if seat.account != account: continue
			if seat.released or seat.early_return: return
			seat.departure_at = lost_at
			seat.departure_grace_ms = grace_ms
			break
	# A replacement Visit can connect and disconnect between two room ticks.
	_clear_room_hold(member)
	member.disconnected_visit = visit_id
	member.offline_at = lost_at
	member.offline_grace_ms = grace_ms
	var runtime: Node = _server._runtime if is_instance_valid(_server) else null
	if is_instance_valid(runtime) and runtime.has_method("_hold_disconnected_room_seat"):
		runtime._hold_disconnected_room_seat(visit_id, int(Time.get_unix_time_from_system() * 1000) + grace_ms)

func _clear_room_hold(member: Member) -> void:
	if member.disconnected_visit.is_empty(): return
	var runtime: Node = _server._runtime if is_instance_valid(_server) else null
	if is_instance_valid(runtime) and runtime.has_method("_release_disconnected_room_seat"):
		runtime._release_disconnected_room_seat(member.disconnected_visit)
	member.disconnected_visit = ""

func _roster_changed(status: RosterStatus, now := Time.get_ticks_msec()) -> void:
	# Retire immediately on admission departure, even when the same account/peer
	# rejoins between room ticks. Tokens cannot keep an old connection alive.
	var before_revision := _revision
	var membership_updated := false
	var admitted: Dictionary[int, String] = {}
	var admitted_accounts: Dictionary[String, bool] = {}
	for player: PlatformPlayer in status.joined_players:
		admitted[player.peer_id] = player.user_id
		admitted_accounts[player.user_id] = true
		var member: Member = _members.get(player.user_id)
		if member == null or member.offline_at == 0: continue
		if not member.disconnected_visit.is_empty():
			var joined_visit: String = _server._runtime.world_visit_id(player.peer_id)
			if joined_visit.is_empty() or joined_visit == member.disconnected_visit: continue
		if now - member.offline_at >= _member_grace_ms(member):
			_expire_member(player.user_id)
			membership_updated = true
			continue
		# Admission time decides the return, even if the next room tick is late.
		_clear_room_hold(member)
		member.offline_at = 0
		member.offline_grace_ms = 0
		var room := _room_of(player.user_id)
		if not member.online:
			member.online = true
			if room != null: _touch(room)
			membership_updated = true
		if room != null and room.run != null:
			for seat: RoomRun.Seat in room.run._seats:
				if seat.account == player.user_id and not seat.released: _seat_reconnected(room.run, seat, now)
	for account: String in _global_tickets.keys():
		var ticket: GlobalTicket = _global_tickets.get(account)
		# Source departure is part of an accepted World Transfer. Its operation
		# owns the terminal ACK or cancellation and must survive this roster edge.
		if not admitted_accounts.has(account) and (ticket == null or ticket.state != "TRANSFERRING"):
			_cancel_for(account, "MATCH_QUEUE_DISCONNECTED")
	for peer: int in _subscriptions.keys():
		if admitted.get(peer, "") != _subscriptions[peer].account:
			_cancel_for(_subscriptions[peer].account, "MATCH_QUEUE_DISCONNECTED")
			_subscriptions.erase(peer)
			_revision += 1
	if membership_updated and _revision != before_revision:
		_publish()
	_accept_global_arrivals.call_deferred(status)

func _refresh_seat(seat: RoomRun.Seat, player: GamePlayer) -> void:
	if seat.released or seat.early_return: return
	var peer := _peer(player) if _valid_player(player) else 0
	var generation := _connection_generation(peer)
	if seat.peer == peer and seat.connection_generation == generation: return
	seat.peer = peer
	seat.connection_generation = generation
	seat.arrived = false
	seat.loaded = false
	seat.returned = false
	seat.operation += 1
	seat.transferring = false
	_returns.erase(seat.account)
	_revision += 1

func _member(player: GamePlayer) -> Member:
	if not _members.has(player.id):
		var member := Member.new()
		member.account = player.id
		member.name = player.display_name.substr(0, 256)
		_members[player.id] = member
	return _members[player.id]

func _person(account: String) -> RoomMember:
	var member := _members[account]
	var view := RoomMember.new()
	view.id = member.id
	view.display_name = member.name
	view.ready = member.ready
	view.online = member.online
	view.team = member.team
	return view

func _view(room: State) -> RoomView:
	var view := RoomView.new()
	view.id = room.id
	view.mode = _mode
	view.capacity = room.capacity
	view.phase = room.phase
	view.revision = room.revision
	view.data = room.data.duplicate(true)
	for account: String in room.members: view.members.append(_person(account))
	view.host_id = view.members[0].id if not view.members.is_empty() else ""
	return view

func _room_of(account: String) -> State:
	return _rooms.get(_members[account].room) if _members.has(account) else null

func _checked_rule(result: Variant) -> RoomResult:
	if not result is SdkResult: return RoomResult.failure("ROOM_RULE_INVALID", "Room rules must return SdkResult")
	return RoomResult.success() if result.ok else RoomResult.failure(result.error.code, result.error.message)

## Server side. Creates a room from [param spec] with [param player] as its first member.
## Failure codes: [code]ROOM_NOT_ADMITTED[/code], [code]ROOM_BUSY[/code], [code]ROOM_DRAINING[/code], [code]ROOM_SPEC_INVALID[/code], [code]ROOM_OCCUPIED[/code], [code]ROOM_CAPACITY[/code], or the failure returned by [method RoomRules.can_join].
func create(player: GamePlayer, spec: RoomSpec) -> RoomResult:
	if not _valid_player(player): return RoomResult.failure("ROOM_NOT_ADMITTED", "A current admitted player is required")
	if _mutating: return RoomResult.failure("ROOM_BUSY", "A room mutation is already being decided")
	_mutating = true
	var result := _create(player, spec)
	_mutating = false
	_publish()
	return result

func _create(player: GamePlayer, supplied: RoomSpec) -> RoomResult:
	if _draining(): return RoomResult.failure("ROOM_DRAINING", "This Runtime is retiring")
	var spec := RoomSpec.from_wire(supplied.to_wire()) if supplied != null else null
	var capacity := _team_size if _team_rules != null else _max_players
	var minimum := 1 if _team_rules != null else _rules.min_players
	if spec == null or spec.mode != _mode or spec.capacity > capacity or spec.capacity < minimum:
		return RoomResult.failure("ROOM_SPEC_INVALID", "The requested mode/capacity is not supported")
	var member := _member(player)
	if not member.room.is_empty() or _queued.has(player.id): return RoomResult.failure("ROOM_OCCUPIED", "Leave the current group or queue first")
	if _rooms.size() >= _max_rooms: return RoomResult.failure("ROOM_CAPACITY", "This Runtime has reached its room limit")
	var room := State.new()
	room.capacity = spec.capacity
	room.public = spec.public
	room.data = spec.data
	var allowed := _checked_rule(_rules.can_join(player, _view(room)))
	if not allowed.ok or not _valid_player(player): return allowed if not allowed.ok else RoomResult.failure("ROOM_NOT_ADMITTED", "Player admission changed")
	_rooms[room.id] = room
	room.members.append(player.id)
	member.room = room.id
	_touch(room)
	var result := RoomResult.success()
	result.room = _view(room)
	return result

## Server side. Adds [param player] to room [param room_id]; joining the room the player is already in succeeds.
## Failure codes: [code]ROOM_NOT_ADMITTED[/code], [code]ROOM_BUSY[/code], [code]ROOM_DRAINING[/code], [code]ROOM_GONE[/code], [code]ROOM_OCCUPIED[/code], [code]ROOM_LOCKED[/code] (not open), [code]ROOM_FULL[/code], or the failure from [method RoomRules.can_join].
func join(player: GamePlayer, room_id: String) -> RoomResult:
	if not _valid_player(player): return RoomResult.failure("ROOM_NOT_ADMITTED", "A current admitted player is required")
	if _mutating: return RoomResult.failure("ROOM_BUSY", "A room mutation is already being decided")
	_mutating = true
	var result := _join(player, room_id)
	_mutating = false
	_publish()
	return result

func _join(player: GamePlayer, room_id: String) -> RoomResult:
	if _draining(): return RoomResult.failure("ROOM_DRAINING", "This Runtime is retiring")
	var room: State = _rooms.get(room_id)
	if room == null: return RoomResult.failure("ROOM_GONE", "The Pod-local room no longer exists")
	var member := _member(player)
	if member.room == room_id:
		var existing := RoomResult.success()
		existing.room = _view(room)
		return existing
	if not member.room.is_empty() or _queued.has(player.id): return RoomResult.failure("ROOM_OCCUPIED", "Leave the current group or queue first")
	if room.phase != RoomView.Phase.OPEN: return RoomResult.failure("ROOM_LOCKED", "The room is already queued or starting")
	if room.members.size() >= room.capacity: return RoomResult.failure("ROOM_FULL", "The room has no free seats")
	var allowed := _checked_rule(_rules.can_join(player, _view(room)))
	if not allowed.ok: return allowed
	if not _valid_player(player) or _rooms.get(room_id) != room or room.phase != RoomView.Phase.OPEN:
		return RoomResult.failure("ROOM_GONE", "The rule callback retired its owner")
	room.members.append(player.id)
	member.room = room_id
	member.ready = false
	_touch(room)
	var result := RoomResult.success()
	result.room = _view(room)
	return result

## Server side. Removes [param player] from its room and cancels its queue ticket. Succeeds if the player has no room. Fails with [code]ROOM_RUN_ACTIVE[/code] while the room has a run.
func remove(player: GamePlayer) -> RoomResult:
	if not _valid_player(player): return RoomResult.failure("ROOM_NOT_ADMITTED", "A current admitted player is required")
	var room := _room_of(player.id)
	if room == null: return RoomResult.success()
	if room.run != null: return RoomResult.failure("ROOM_RUN_ACTIVE", "A running participant must finish or depart this session")
	_cancel_for(player.id)
	_remove_member(player.id)
	_publish()
	return RoomResult.success()

## Server side. Sets the ready flag of [param player]. Fails with [code]ROOM_LOCKED[/code] unless the player's room is open.
func set_ready(player: GamePlayer, value: bool) -> RoomResult:
	if not _valid_player(player): return RoomResult.failure("ROOM_NOT_ADMITTED", "A current admitted player is required")
	var room := _room_of(player.id)
	if room == null or room.phase != RoomView.Phase.OPEN: return RoomResult.failure("ROOM_LOCKED", "Ready requires an open room")
	_members[player.id].ready = value
	_touch(room)
	_publish()
	return RoomResult.success()

## 服务端入口：游戏先校验自己的配置规则，当前房主才能替换开放且没有运行的房间数据。
## [param expected_revision] 必须等于当前房间版本；只接受有界普通数据。实际变更才推进版本和广播，保留所有成员的准备状态。返回独立的已提交房间快照。
func update_data(player: GamePlayer, data: Dictionary, expected_revision: int) -> RoomResult:
	if not _valid_player(player): return RoomResult.failure("ROOM_NOT_ADMITTED", "A current admitted player is required")
	if _mutating: return RoomResult.failure("ROOM_BUSY", "A room mutation is already being decided")
	if _draining(): return RoomResult.failure("ROOM_DRAINING", "This Runtime is retiring")
	var room := _room_of(player.id)
	if room == null: return RoomResult.failure("ROOM_GONE", "The room no longer exists")
	if room.phase != RoomView.Phase.OPEN or room.run != null: return RoomResult.failure("ROOM_LOCKED", "The room is starting or running")
	if room.members[0] != player.id: return RoomResult.failure("ROOM_HOST_REQUIRED", "Only the room host may update settings")
	if room.revision != expected_revision: return RoomResult.failure("ROOM_CHANGED", "Refresh the current room before updating settings")
	if not RoomWire.safe(data): return RoomResult.failure("ROOM_DATA_INVALID", "Room data must be bounded plain values")
	var changed := room.data != data
	if changed:
		room.data = data.duplicate(true)
		_touch(room)
	var result := RoomResult.success()
	result.room = _view(room)
	if changed: _publish()
	return result

## Server-only permission: the game first validates its resolved-player rules.
## Acceptance starts a transfer; RoomClient.return_completed confirms arrival.
##
## Only RUNNING accepts an individual return; PREPARING rejects it and ENDING already returns everyone. [param run_id] fences delayed requests from an older round. The SDK keeps membership until the origin-map transfer completes, then releases the seat; a released seat cannot be affected by later callbacks. A return failure or timeout retires only that connection, and the final released seat ends the run. The member list of a run is the original participant snapshot. Returning players go back to the same parent logical shard when compatible, otherwise to a compatible public World of the same release; a full or unavailable destination is an explicit transfer failure.
func return_player(player: GamePlayer, run_id: String) -> RoomResult:
	if not _valid_player(player): return RoomResult.failure("ROOM_NOT_ADMITTED", "A current admitted player is required")
	var room := _room_of(player.id)
	if room == null or room.run == null or room.run.id != run_id:
		var previous: RoomResult = _returns.get(player.id)
		if room == null and previous != null and previous.run != null and previous.run.id == run_id: return previous.copy()
		return RoomResult.failure("ROOM_RUN_CHANGED", "The player no longer belongs to this run")
	var run := room.run
	if run._view.phase != RoomRunView.Phase.RUNNING: return RoomResult.failure("ROOM_RUN_NOT_RUNNING", "The run is preparing or already ending")
	for seat: RoomRun.Seat in run._seats:
		if seat.account != player.id or seat.released: continue
		if not _seat_current(seat, _peer(player)) or not seat.arrived or not seat.loaded:
			return RoomResult.failure("ROOM_NOT_READY", "Wait for the current run arrival")
		if run._dedicated == "target": return _dedicated.return_player(run, seat, player)
		if not seat.early_return:
			seat.early_return = true
			seat.return_deadline = Time.get_ticks_msec() + _prepare_ms
			_revision += 1
			_move(run, seat, true)
			_publish()
		var accepted := RoomResult.success()
		accepted.run = run.view()
		return accepted
	return RoomResult.failure("ROOM_RUN_CHANGED", "The run no longer owns this player")

func _release_seat(run: RoomRun, seat: RoomRun.Seat) -> void:
	if seat.released: return
	seat.released = true
	seat.returned = true
	seat.transferring = false
	seat.operation += 1
	# Released seats are terminal even after reconnect and later room enrollment.
	var room := _room_of(seat.account)
	if room != null and room.run == run: _remove_member(seat.account)
	_revision += 1
	if run._view.phase <= RoomRunView.Phase.RUNNING:
		for other: RoomRun.Seat in run._seats:
			if not other.released: return
		_end(run, RoomOutcome.new("players_returned"), false)

func _tick_early_return(run: RoomRun, seat: RoomRun.Seat, now: int) -> void:
	if seat.released or not seat.early_return: return
	var player := _server.player(seat.account)
	if not _valid_player(player) or not _seat_current(seat, _peer(player)):
		_release_seat(run, seat)
		return
	if now >= seat.return_deadline:
		var failed := RoomResult.failure("ROOM_RETURN_TIMEOUT", "The individual return deadline expired")
		failed.command_id = RoomWire.id()
		failed.run = run.view()
		_returns[seat.account] = failed
		_release_seat(run, seat)
		_server._runtime.remove_player(_peer(player), "ROOM_RETURN_TIMEOUT", "The room return deadline expired")
	elif not seat.transferring:
		_move(run, seat, true)

## Server side. Starts a run for room [param room_id]; success means the run was accepted and is preparing, not that play has begun. Starting a room that already has a run returns that run.
## Failure codes: [code]ROOM_BUSY[/code], [code]ROOM_DRAINING[/code], [code]ROOM_GONE[/code], [code]ROOM_LOCKED[/code], [code]MATCH_TEAMS_REQUIRED[/code], [code]ROOM_RUN_CAPACITY[/code], [code]ROOM_NOT_READY[/code], [code]ROOM_EXECUTION_UNAVAILABLE[/code], or the failure from [method RoomRules.can_start].
##
## A close during a run returns its players and dissolves the group; normal completion keeps the group and resets Ready. The server enforces capacity, verified identity, single occupancy and run ownership regardless of the [RoomRules] callbacks.
func start(room_id: String) -> RoomResult:
	if _stopped or _mutating: return RoomResult.failure("ROOM_BUSY", "The room owner is not available")
	_mutating = true
	var result := _start(room_id)
	_mutating = false
	_publish()
	return result

func _start(room_id: String) -> RoomResult:
	if _draining(): return RoomResult.failure("ROOM_DRAINING", "This Runtime is retiring")
	var room: State = _rooms.get(room_id)
	if room == null: return RoomResult.failure("ROOM_GONE", "The Pod-local room no longer exists")
	if room.run != null:
		var repeated := RoomResult.success()
		repeated.run = room.run.view()
		return repeated
	if room.phase != RoomView.Phase.OPEN: return RoomResult.failure("ROOM_LOCKED", "The room cannot start in this phase")
	if _team_rules != null and not _teams_valid(_view(room)):
		return RoomResult.failure("MATCH_TEAMS_REQUIRED", "Queue this party to form the configured teams")
	if _runs.size() >= _max_runs: return RoomResult.failure("ROOM_RUN_CAPACITY", "This Runtime has reached its running-game limit")
	var before := _view(room)
	for account: String in room.members:
		var player := _server.player(account)
		if not _valid_player(player) or not _subscriptions.has(_peer(player)) or _server._sync.of(_peer(player)) == null:
			return RoomResult.failure("ROOM_NOT_READY", "Every frozen candidate must have a current character")
	var allowed := _checked_rule(_rules.can_start(before.copy()))
	if not allowed.ok: return allowed
	if _stopped or _rooms.get(room_id) != room or room.revision != before.revision:
		return RoomResult.failure("ROOM_CHANGED", "The rule callback retired its room")
	var execution := _rules.execution_for(before.copy())
	if _stopped or _rooms.get(room_id) != room or room.revision != before.revision:
		return RoomResult.failure("ROOM_CHANGED", "The rule callback retired its room")
	if not _execution_available(execution):
		return RoomResult.failure("ROOM_EXECUTION_UNAVAILABLE", "The selected room execution is not enabled")
	return _begin_run(room, before, execution)

func _execution_available(execution: RoomRules.Execution) -> bool:
	return execution == RoomRules.Execution.LOCAL or (execution == RoomRules.Execution.DEDICATED and _dedicated != null)

func _begin_run(room: State, before: RoomView, execution: RoomRules.Execution) -> RoomResult:
	var room_id := room.id
	var run := RoomRun.new()
	run._owner = weakref(self)
	run._view = RoomRunView.new()
	run._view.id = RoomWire.id()
	run._view.room_id = room_id
	run._view.map_id = "room_" + run.id.substr(0, 24)
	run._view.scene_key = _mode
	run._view.members = before.members
	run._deadline = Time.get_ticks_msec() + _prepare_ms
	for account: String in room.members:
		var player := _server.player(account)
		var seat := RoomRun.Seat.new()
		seat.account = account
		seat.peer = _peer(player)
		seat.connection_generation = _connection_generation(seat.peer)
		seat.origin_map = _server._sync.member_map(seat.peer)
		seat.origin_state = _server._sync.movement_state(seat.peer).duplicate(true)
		var origin := _rules.return_entry(player, before.copy(), MapEntry.new(seat.origin_map, seat.origin_state))
		if _rooms.get(room.id) != room or room.revision != before.revision or room.run != null or not _valid_player(player) or not _seat_current(seat, _peer(player)):
			return RoomResult.failure("ROOM_CHANGED", "Room changed while selecting the return entry")
		if origin == null or origin.map_name != seat.origin_map:
			return RoomResult.failure("ROOM_RETURN_ENTRY_INVALID", "Return entry must retain the origin map and valid Character state")
		var invalid_state: bool
		if _server._sync.get("_typed") != null:
			invalid_state = _server._sync.checkpoint_state(origin.state).is_empty()
		else:
			invalid_state = not SessionServer._dep("res://addons/gamewave_sdk/move_sync/move_sync_state_codec.gd").call("validate", origin.state, _server._sync.initial_state_types()).is_empty()
		if invalid_state:
			return RoomResult.failure("ROOM_RETURN_ENTRY_INVALID", "Return entry must retain the origin map and valid Character state")
		seat.origin_state = origin.state.duplicate(true)
		run._seats.append(seat)
	for seat: RoomRun.Seat in run._seats:
		if not _seat_current(seat, _peer(_server.player(seat.account))):
			return RoomResult.failure("ROOM_CHANGED", "Connection changed while selecting the return entry")
	for seat: RoomRun.Seat in run._seats:
		_returns.erase(seat.account)
	room.run = run
	room.phase = RoomView.Phase.STARTING
	_touch(room)
	run._plan = RoomLaunchPlan.new()
	run._plan._run = run.view()
	run._plan._instance = _instance
	run._plan._room_revision = room.revision
	run._plan._data = room.data.duplicate(true)
	var context := _server.context()
	run._plan._game_id = context.game_id if context != null else ""
	run._plan._release_id = str(_server._runtime.context.get("release_id", "")) if SessionServer._is_server_runtime(_server._runtime) else ""
	run._plan._deadline_ms = run._deadline
	_runs[run.id] = run
	if execution == RoomRules.Execution.DEDICATED:
		run._dedicated = "source"
		_dedicated.launch(run)
	else:
		_launch_local.call_deferred(run)
	var result := RoomResult.success()
	result.run = run.view()
	return result

func _dedicated_origin(player: GamePlayer) -> MapEntry:
	if not _valid_player(player): return null
	var room := _room_of(player.id)
	if room == null or room.run == null or not _live(room.run) or room.run._dedicated != "source": return null
	for seat: RoomRun.Seat in room.run._seats:
		if seat.account == player.id and _seat_current(seat, _peer(player)) and not seat.returned:
			return MapEntry.new(seat.origin_map, seat.origin_state)
	return null

## Server side. Closes room [param room_id]: with a run, the run is ended with the reason [code]room_closed[/code] and the room is dissolved afterwards; otherwise all members are removed. Succeeds if the room does not exist.
func close(room_id: String) -> RoomResult:
	var room: State = _rooms.get(room_id)
	if room == null: return RoomResult.success()
	if room.run != null:
		room.close_after_run = true
		_end(room.run, RoomOutcome.new("room_closed"), true)
		return RoomResult.success()
	for account: String in room.members.duplicate():
		_cancel_for(account, "MATCH_QUEUE_CLOSED")
		_remove_member(account)
	_publish()
	return RoomResult.success()

func _live(run: RoomRun) -> bool:
	return not _stopped and not run._retired and _runs.get(run.id) == run and is_instance_valid(_server) and _server._running

func _launch_local(run: RoomRun) -> void:
	if not _live(run) or run._view.phase != RoomRunView.Phase.PREPARING: return
	var game := _rules.create_game(run)
	if not _live(run) or not is_instance_valid(game):
		if is_instance_valid(game): game.free()
		if _live(run): _end(run, RoomOutcome.new("game_invalid"), true)
		return
	run._game = game
	game.completed.connect(_completed.bind(run))
	if _server.open_map(run._view.map_id, game) != OK:
		if game.get_parent() == null: game.free()
		_end(run, RoomOutcome.new("map_open_failed"), true)
		return
	var result: Variant = await game.prepare(run)
	if not _live(run) or run._view.phase != RoomRunView.Phase.PREPARING: return
	if not result is SessionResult or not result.ok:
		_end(run, RoomOutcome.new("prepare_failed"), true)
		return
	run._prepared = true
	_publish() # Only _tick_run dispatches arrivals after this prepare barrier.

func _move(run: RoomRun, seat: RoomRun.Seat, returning: bool) -> void:
	if not _live(run) or seat.released or seat.transferring: return
	if not returning and (not run._prepared or seat.arrived or run._view.phase > RoomRunView.Phase.RUNNING): return
	var player := _server.player(seat.account)
	if not _valid_player(player): return
	var peer := _peer(player)
	# Admission can precede the initial map transfer. A reconnect must finish
	# baseline subscription and actor entry before a room transfer may replace it.
	if not _seat_current(seat, peer) or _server._sync.of(peer) == null: return
	seat.transferring = true
	seat.operation += 1
	var operation_id := seat.operation
	var operation_peer := peer
	var operation_generation := seat.connection_generation
	var target := seat.origin_map if returning else run._view.map_id
	var state := seat.origin_state if returning else {}
	var operation := _server.transfer(seat.peer, target, state)
	var result := await operation.wait_for_result()
	if not _live(run) or seat.operation != operation_id: return
	seat.transferring = false
	# A departed connection cannot complete or fail a replacement connection's
	# transfer. Let the next tick resume the seat after its new admission.
	var current := _server.player(seat.account)
	if not _valid_player(current) or _peer(current) != operation_peer or _connection_generation(operation_peer) != operation_generation:
		seat.arrived = false
		seat.loaded = false
		return
	if result == null or not result.ok:
		SdkLog.warn("rooms", "[rooms] transfer failed run=%s peer=%d returning=%s code=%s reason=%s" % [run.id, seat.peer, returning,
			result.code if result != null else "CANCELLED", result.message() if result != null else "observer retired"])
		if returning:
			var failed := RoomResult.failure("ROOM_RETURN_FAILED", result.message() if result != null else "Return observation retired")
			failed.command_id = RoomWire.id()
			failed.run = run.view()
			_returns[seat.account] = failed
			seat.returned = true
			if _valid_player(current): _server._runtime.remove_player(operation_peer, "ROOM_RETURN_FAILED", "The room return failed")
		else:
			_end(run, RoomOutcome.new("map_transfer_failed"), true)
	else:
		if returning:
			seat.returned = true
			var returned := RoomResult.success()
			returned.command_id = RoomWire.id()
			returned.run = run.view()
			returned.return_map = target
			_returns[seat.account] = returned
		else:
			seat.arrived = true
	if returning and seat.early_return: _release_seat(run, seat)
	_revision += 1
	_publish()

func _completed(outcome: RoomOutcome, run: RoomRun) -> void:
	if not _live(run): return
	var checked := RoomOutcome.from_wire(outcome.to_wire()) if outcome != null else null
	if checked == null: _end(run, RoomOutcome.new("outcome_invalid"), true)
	elif run._view.phase == RoomRunView.Phase.RUNNING: _end(run, checked, false)
	elif run._view.outcome != null and run._view.outcome.to_wire() != checked.to_wire():
		SdkLog.warn("rooms", "[rooms] conflicting completion rejected for " + run.id)

func _end(run: RoomRun, outcome: RoomOutcome, aborted: bool) -> void:
	if run._dedicated == "source":
		_dedicated.cancel(run)
		return
	if not _live(run) or run._view.phase >= RoomRunView.Phase.ENDING: return
	run._view.phase = RoomRunView.Phase.ENDING
	run._view.outcome = outcome.copy()
	run._aborted = aborted
	for seat: RoomRun.Seat in run._seats:
		if not seat.released and not _valid_player(_server.player(seat.account)):
			_release_seat(run, seat)
	run._deadline = Time.get_ticks_msec() + _prepare_ms
	_touch(_rooms[run._view.room_id])
	if is_instance_valid(run._game): run._game.stop()
	if _live(run): _publish()

func _expires_seats(run: RoomRun) -> bool:
	return run._dedicated.is_empty() or run._dedicated == "target" and run._view.phase == RoomRunView.Phase.RUNNING

func _seat_reconnected(run: RoomRun, seat: RoomRun.Seat, now: int) -> void:
	if seat.departure_at == 0: return
	if run._dedicated.is_empty() and run._view.phase == RoomRunView.Phase.PREPARING:
		seat.reconnect_load_deadline = now + _prepare_ms
	seat.departure_at = 0
	seat.departure_grace_ms = 0

func _tick_run(run: RoomRun, now: int) -> void:
	if not _live(run): return
	if _dedicated != null and _dedicated.tick(run): return
	for seat: RoomRun.Seat in run._seats: _refresh_seat(seat, _server.player(seat.account))
	if run._dedicated.is_empty():
		for seat: RoomRun.Seat in run._seats: _tick_early_return(run, seat, now)
	if run._view.phase <= RoomRunView.Phase.RUNNING:
		var all_ready := run._prepared and is_instance_valid(run._game)
		var prepare_timed_out := not all_ready and now >= run._deadline
		for seat: RoomRun.Seat in run._seats:
			if seat.released or seat.early_return: continue
			var player := _server.player(seat.account)
			if seat.departure_at > 0 and now - seat.departure_at >= _seat_grace_ms(seat) and _expires_seats(run):
				_release_seat(run, seat)
				continue
			var member: Member = _members.get(seat.account)
			if not _valid_player(player) or (member != null and not member.disconnected_visit.is_empty()):
				if seat.departure_at == 0:
					seat.departure_at = now
					seat.departure_grace_ms = _grace_ms
				all_ready = false
				continue
			_seat_reconnected(run, seat, now)
			if run._prepared and not seat.arrived:
				_move(run, seat, false)
			if not (seat.arrived and seat.loaded) and now >= maxi(run._deadline, seat.reconnect_load_deadline):
				prepare_timed_out = true
			all_ready = all_ready and seat.arrived and seat.loaded
		if run._view.phase == RoomRunView.Phase.PREPARING and (prepare_timed_out or (run._dedicated == "target" and now >= run._deadline and not all_ready)):
			_end(run, RoomOutcome.new("prepare_timeout"), true)
		if all_ready and run._view.phase == RoomRunView.Phase.PREPARING:
			if run._dedicated == "target": _dedicated.activate(run)
			else: _start_game(run)
	if not _live(run) or run._view.phase != RoomRunView.Phase.ENDING: return
	var finished := true
	for seat: RoomRun.Seat in run._seats:
		if seat.returned: continue
		if seat.early_return:
			finished = false
			continue
		var player := _server.player(seat.account)
		if not _valid_player(player):
			seat.returned = true
			continue
		if now >= run._deadline:
			seat.returned = true
			seat.operation += 1
			_server._runtime.remove_player(_peer(player), "ROOM_RETURN_TIMEOUT", "The room return deadline expired")
			var failed := RoomResult.failure("ROOM_RETURN_TIMEOUT", "The return deadline expired")
			failed.command_id = RoomWire.id()
			failed.run = run.view()
			_returns[seat.account] = failed
			continue
		finished = false
		if not seat.transferring: _move(run, seat, true)
	if finished: _finish(run)

func _finish(run: RoomRun) -> void:
	if not _live(run): return
	run._view.phase = RoomRunView.Phase.ABORTED if run._aborted else RoomRunView.Phase.FINISHED
	run._retired = true
	var room := _rooms[run._view.room_id]
	room.run = null
	room.phase = RoomView.Phase.OPEN
	for account: String in room.members: _members[account].ready = false
	if room.close_after_run or room.members.is_empty():
		for account: String in room.members:
			_members[account].room = ""
			_members[account].team = 0
		room.members.clear()
		room.phase = RoomView.Phase.CLOSED
		_rooms.erase(room.id)
	_server.close_map(run._view.map_id)
	_runs.erase(run.id)
	_touch(room)
	_publish()

## Returns whether [param peer] may send gameplay input. True if the peer's player is in no run; during a run only once it has arrived and loaded on the run map while the run is running, or after it has returned. False for unknown peers.
func can_input(peer: int) -> bool:
	var player := _server.player_for_peer(peer) if not _stopped and is_instance_valid(_server) else null
	if player == null: return false
	var room := _room_of(player.id)
	if room == null or room.run == null: return true
	for seat: RoomRun.Seat in room.run._seats:
		if seat.account == player.id:
			return not seat.early_return and _seat_current(seat, peer) and (seat.returned or (room.run._view.phase == RoomRunView.Phase.RUNNING and seat.arrived and seat.loaded \
				and _server._sync.member_map(peer) == room.run._view.map_id))
	return false

func _touch(room: State) -> void:
	room.revision += 1
	_revision += 1

func _remove_member(account: String) -> void:
	var room := _room_of(account)
	if room != null:
		room.members.erase(account)
		_touch(room)
		if room.members.is_empty() and room.run == null: _rooms.erase(room.id)
	if _members.has(account):
		_clear_room_hold(_members[account])
		_members[account].room = ""
		_members[account].ready = false
		_members[account].team = 0

func _cancel_for(account: String, reason := "MATCH_QUEUE_CANCELLED") -> void:
	if _global_tickets.has(account):
		var ticket: GlobalTicket = _global_tickets[account]
		# An accepted transfer owns its terminal ACK or failure cancellation.
		if ticket.state == "TRANSFERRING": return
		_global_tickets.erase(account)
		if ticket.state != "COMPLETED": RoomService._cancel_global.call_deferred(ticket)
	if not _queued.has(account): return
	var id: String = _queued[account]
	var group: Group = _groups.get(id)
	if group == null: return
	for member: String in group.members:
		_queued.erase(member)
		if _members.has(member):
			_members[member].ended_ticket = id
			_members[member].queue_reason = reason
	_groups.erase(id)
	_queue_revision += 1
	if _rooms.has(group.room):
		var room := _rooms[group.room]
		room.phase = RoomView.Phase.OPEN
		_touch(room)
	_revision += 1

static func _cancel_global(ticket: GlobalTicket) -> void:
	if ticket == null or not ticket.source_valid(): return
	ticket.cancel_requested = true
	await ticket.runtime.global_matchmaking_cancel(ticket.id, ticket.visit_id, ticket.queue_key, ticket.target_map_id)

static func _renew_global(account: String, ticket: GlobalTicket) -> void:
	if ticket == null or ticket.pending or ticket.renewing or ticket.cancel_requested or ticket.state != "QUEUED": return
	if ticket.current_rooms(account) == null or not ticket.source_valid(): return
	ticket.renewing = true
	var result: SdkDataResult = await ticket.runtime.global_matchmaking_enqueue(ticket.id, ticket.visit_id, ticket.queue_key, ticket.target_map_id)
	ticket.renewing = false
	if not ticket.source_valid(): return
	if ticket.cancel_requested:
		# A late enqueue may restore the lease even if the reply was lost.
		await _cancel_global(ticket)
	elif ticket.state == "QUEUED" and not result.ok:
		var rooms := ticket.current_rooms(account)
		if rooms != null: rooms._cancel_for(account, "MATCH_QUEUE_FAILED")

func _global_assignments(assignments: Array[GlobalMatchAssignment]) -> void:
	if _stopped or not is_instance_valid(_global_runtime) or _server._runtime != _global_runtime: return
	for assignment: GlobalMatchAssignment in assignments:
		var observed := str(_global_assignment_states.get(assignment.id, ""))
		if observed == "COMPLETED":
			# Roster departure may already have removed the completed ticket.
			if GlobalTicket.matches_binding(_global_runtime, assignment.source_binding):
				_global_runtime.global_matchmaking_ack(assignment.id)
			continue
		if observed in ["STARTING", "TRANSFERRING", "CANCELLING"]: continue
		var player := _server.player(assignment.user_id)
		var ticket: GlobalTicket = _global_tickets.get(assignment.user_id)
		if player == null or not _valid_player(player) or ticket == null or ticket.id != assignment.ticket_id or ticket.visit_id != assignment.source_visit_id:
			continue
		if ticket.state != "QUEUED" or not GlobalTicket.matches_binding(ticket.runtime, assignment.source_binding): continue
		ticket.source = assignment.source_binding.copy()
		ticket.state = "MATCHED"
		ticket.assignment_id = assignment.id
		if assignment.action != "TRANSFER" or assignment.transfer == null:
			_global_assignment_states[assignment.id] = "CANCELLING"
			RoomService._fail_global_assignment.call_deferred(assignment.user_id, ticket)
			continue
		var operation: SessionOperation = _server._adopt_room_transfer(player, assignment.transfer, 0)
		if operation.accepted:
			ticket.state = "TRANSFERRING"
			_global_assignment_states[assignment.id] = "TRANSFERRING"
			RoomService._finish_global_transfer(assignment.user_id, ticket, operation)
		else:
			_global_assignment_states[assignment.id] = "CANCELLING"
			RoomService._fail_global_assignment.call_deferred(assignment.user_id, ticket)

# Register immediately: the operation may already be done or settle during server retirement.
# Its terminal request belongs to the source ticket even after stop() clears every local index.
static func _finish_global_transfer(account: String, ticket: GlobalTicket, operation: SessionOperation) -> void:
	var result: SessionResult = await operation.wait_for_result()
	if not ticket.source_valid(): return
	var rooms := ticket.current_rooms(account)
	if result != null and result.ok:
		ticket.state = "COMPLETED"
		if rooms != null: rooms._global_assignment_states[ticket.assignment_id] = "COMPLETED"
		await ticket.runtime.global_matchmaking_ack(ticket.assignment_id)
		return
	if rooms != null: rooms._global_assignment_states[ticket.assignment_id] = "CANCELLING"
	await _fail_global_assignment(account, ticket)

static func _fail_global_assignment(account: String, ticket: GlobalTicket) -> void:
	if ticket.state != "TRANSFERRING" and ticket.current_rooms(account) == null: return
	await _cancel_global(ticket)
	var rooms := ticket.current_rooms(account)
	if rooms != null and ticket.source_valid():
		rooms._global_assignment_states.erase(ticket.assignment_id)
		rooms._global_tickets.erase(account)
		rooms._cancel_for(account, "MATCH_QUEUE_FAILED")

func _accept_global_arrivals(status: RosterStatus) -> void:
	if not _rules.global_matchmaking or _stopped: return
	for identity: PlatformPlayer in status.joined_players:
		var player := _server.player(identity.user_id)
		if player == null or not _valid_player(player): continue
		var entry := player.entry_context
		if entry == null or entry.kind != "transfer": continue
		var formation := str(entry.data.get("formation_id", ""))
		var minimum := int(entry.data.get("minimum_players", 0))
		var capacity := int(entry.data.get("capacity", 0))
		if not formation.is_empty() and minimum > 0 and capacity >= minimum:
			_install_global_member(player, formation, minimum, capacity)

func _install_global_member(player: GamePlayer, formation: String, minimum: int, capacity: int) -> void:
	if formation.is_empty() or not _valid_player(player): return
	var current := _room_of(player.id)
	if current != null and current.id == formation: return
	if current != null: _remove_member(player.id)
	var room: State = _rooms.get(formation)
	if room == null:
		room = State.new()
		room.id = formation
		room.capacity = capacity
		room.public = false
		room.data = {"global_match": true, "minimum_players": minimum}
		_rooms[formation] = room
	if room.members.size() >= room.capacity: return
	var member := _member(player)
	member.room = formation
	member.ready = true
	if player.id not in room.members: room.members.append(player.id)
	_touch(room)
	_publish()

func _try_start_global_rooms() -> void:
	if not _rules.global_matchmaking or _mutating: return
	for room: State in _rooms.values():
		if room.run != null or room.phase != RoomView.Phase.OPEN or room.data.get("global_match") != true: continue
		if room.members.size() < int(room.data.get("minimum_players", _rules.min_players)): continue
		_start(room.id)

func _enqueue(player: GamePlayer, key: String) -> RoomResult:
	if _draining(): return RoomResult.failure("ROOM_DRAINING", "This Runtime is retiring")
	if (not _pools.is_empty() and not _pools.has(key)) or (_pools.is_empty() and key != _mode): return RoomResult.failure("MATCH_QUEUE_INVALID", "Only the configured local mode is available")
	if _queued.has(player.id):
		var existing := RoomResult.success()
		existing.ticket_id = _queued[player.id]
		return existing
	if _groups.size() >= 128: return RoomResult.failure("MATCH_QUEUE_FULL", "This Pod queue is full")
	var room := _room_of(player.id)
	var group := Group.new()
	group.queue = key
	var policy: RoomMatchRules = _pools.get(key, _team_rules)
	var party_limit := _pool_dimensions[key].y if _pools.has(key) else (_team_size if policy != null else _max_players)
	if room != null:
		if _rules.global_matchmaking and room.members.size() != 1: return RoomResult.failure("MATCH_GROUP_UNSUPPORTED", "Global matchmaking v1 accepts one player per source ticket")
		if room.phase != RoomView.Phase.OPEN or room.members[0] != player.id: return RoomResult.failure("ROOM_HOST_REQUIRED", "Only the host of an open room can enqueue its group")
		if policy != null and room.members.size() > party_limit: return RoomResult.failure("MATCH_PARTY_TOO_LARGE", "A party must fit entirely in one team")
		for account: String in room.members:
			if not _valid_player(_server.player(account)) or not _members[account].ready: return RoomResult.failure("ROOM_NOT_READY", "All group members must be online and ready")
		group.room = room.id
		group.members.assign(room.members)
		room.phase = RoomView.Phase.QUEUED
		_touch(room)
	else:
		_member(player)
		group.members.append(player.id)
	_sequence += 1
	group.order = _sequence
	group.deadline = Time.get_ticks_msec() + _queue_ms
	_groups[group.id] = group
	_queue_revision += 1
	for account: String in group.members:
		_queued[account] = group.id
		_members[account].ended_ticket = ""
		_members[account].queue_reason = ""
	_revision += 1
	var result := RoomResult.success()
	result.ticket_id = group.id
	return result

func _enqueue_global(player: GamePlayer, key: String, target_map_id := "") -> RoomResult:
	var current: GlobalTicket = _global_tickets.get(player.id)
	if current != null:
		if current.visit_id != player._incarnation or current.queue_key != key or current.target_map_id != target_map_id:
			return RoomResult.failure("MATCHMAKING_CONFLICT", "Cancel the current ticket before changing queue or map")
		if current.state != "QUEUED":
			return RoomResult.failure("MATCH_ALREADY_RESOLVED", "The ticket is no longer queued; inspect current room state")
		if current.pending:
			# Each command needs its own receipt, even when sharing one MPS request.
			var outcome: RoomResult = await current.settled
			if not outcome.ok: return RoomResult.failure(outcome.error.code, outcome.error.message)
		if _global_tickets.get(player.id) != current or not _valid_player(player):
			return RoomResult.failure("ROOM_NOT_ADMITTED", "Player admission changed")
		var replay := RoomResult.success()
		replay.ticket_id = current.id
		return replay
	var result := _enqueue(player, key)
	if not result.ok: return result
	var ticket := GlobalTicket.new()
	ticket.rooms = weakref(self)
	ticket.server = weakref(_server)
	ticket.runtime = _server._runtime
	ticket.id = result.ticket_id
	ticket.visit_id = player._incarnation
	ticket.queue_key = key
	ticket.target_map_id = target_map_id
	ticket.renew_at = Time.get_ticks_msec() + 5000
	_global_tickets[player.id] = ticket
	var queued: SdkDataResult = await _server._runtime.global_matchmaking_enqueue(ticket.id, ticket.visit_id, key, target_map_id)
	if ticket.state == "QUEUED" and (not queued.ok or not _valid_player(player) or _global_tickets.get(player.id) != ticket):
		# Departure can race enqueue. Compensate only the original request.
		await _cancel_global(ticket)
		if _global_tickets.get(player.id) == ticket and ticket.state == "QUEUED":
			_global_tickets.erase(player.id)
			_cancel_for(player.id, "MATCH_QUEUE_FAILED")
			# A replacement subscription may already have seen the pending ticket.
			# Publish the rollback independently of the retired command's reply.
			_publish()
		result = RoomResult.failure(queued.error.code, queued.error.message) if not queued.ok else RoomResult.failure("ROOM_NOT_ADMITTED", "Player admission changed")
	ticket.pending = false
	ticket.settled.emit(result)
	return result

func _match_groups() -> void:
	if _rules.global_matchmaking: return
	if _draining() or _groups.is_empty() or _runs.size() >= _max_runs: return
	if not _pools.is_empty():
		var keys := _pools.keys()
		var key: String = keys[_pool_turn % keys.size()]
		_match_teams(key, _pools[key])
		if _search == null: _pool_turn += 1
		return
	if _team_rules != null:
		_match_teams(_mode, _team_rules)
		return
	var ordered := _groups.values()
	ordered.sort_custom(func(a: Group, b: Group) -> bool: return a.order < b.order)
	var selected: Array[Group] = []
	var count := 0
	# At capacity, a feasible batch must reclaim at least one queued source room.
	# Reserve its oldest group first so older solos cannot starve that batch.
	if _rooms.size() >= _max_rooms:
		for group: Group in ordered:
			if _rooms.has(group.room):
				selected.append(group)
				count = group.members.size()
				break
		if selected.is_empty(): return
	for group: Group in ordered:
		if group in selected or count + group.members.size() > _max_players: continue
		selected.append(group)
		count += group.members.size()
	if count < _rules.min_players: return
	_commit_match(selected, {})

func _teams_valid(view: RoomView, team_count := 0, team_size := 0) -> bool:
	if team_count == 0: team_count = _team_count
	if team_size == 0: team_size = _team_size
	if view.members.size() != team_count * team_size: return false
	var counts: Array[int] = []
	counts.resize(team_count)
	counts.fill(0)
	for member: RoomMember in view.members:
		if member.team < 1 or member.team > team_count: return false
		counts[member.team - 1] += 1
	for count: int in counts:
		if count != team_size: return false
	return true

func _candidate_ready(group: Group) -> bool:
	if _groups.get(group.id) != group or Time.get_ticks_msec() >= group.deadline: return false
	for account: String in group.members:
		var player := _server.player(account)
		if not _valid_player(player) or _queued.get(account) != group.id or _server._sync.of(_peer(player)) == null: return false
	return true

func _match_teams(key: String, policy: RoomMatchRules) -> void:
	var shape := _pool_dimensions.get(key, Vector2i(_team_count, _team_size))
	if _search == null or _search_revision != _queue_revision or _search_key != key:
		var ordered := _groups.values()
		ordered.sort_custom(func(a: Group, b: Group) -> bool: return a.order < b.order)
		_search_groups.clear()
		for i in ordered.size():
			var group: Group = ordered[(i + _search_rotation) % ordered.size()]
			if group.queue == key and _candidate_ready(group): _search_groups.append(group)
		if _rooms.size() >= _max_rooms:
			# Feasible full-directory plans reclaim a source; try these first.
			var sources: Array[Group] = []
			var solos: Array[Group] = []
			for group: Group in _search_groups:
				if _rooms.has(group.room): sources.append(group)
				else: solos.append(group)
			_search_groups.assign(sources + solos)
		if _search_groups.is_empty():
			_search = null
			return
		var sizes: Array[int] = []
		for group: Group in _search_groups: sizes.append(group.members.size())
		_search = TeamSearch.new(sizes, shape.x, shape.y)
		_search_key = key
		_search_revision = _queue_revision
	var search := _search
	var budget := 256
	var plans := 0
	var deadline := Time.get_ticks_usec() + 2000
	while budget > 0 and plans < 4 and Time.get_ticks_usec() < deadline:
		var selection: TeamSearch.Selection = search.next(budget)
		budget -= search.steps_used
		if selection == null:
			if search.exhausted:
				_search_rotation += 1
				_search = null
			return
		plans += 1
		var selected: Array[Group] = []
		var slots: Dictionary[String, int] = {}
		for i in selection.slots.size():
			if selection.slots[i] == 0: continue
			var group := _search_groups[i]
			selected.append(group)
			slots[group.id] = selection.slots[i]
		if _commit_match(selected, slots, policy, key, shape.x, shape.y):
			_search = null
			return
		if _stopped or _queue_revision != _search_revision: return

func _commit_match(selected: Array[Group], slots: Dictionary[String, int], policy: RoomMatchRules = null, key := "", team_count := 0, team_size := 0) -> bool:
	if policy == null and _team_rules != null: policy = _team_rules
	if team_count == 0: team_count = _team_count
	if team_size == 0: team_size = _team_size
	var total := team_count * team_size if policy != null else _max_players
	for group: Group in selected:
		if not key.is_empty() and group.queue != key: return false
	var reclaimed: Dictionary[String, bool] = {}
	for group: Group in selected:
		if _rooms.has(group.room): reclaimed[group.room] = true
	if _rooms.size() - reclaimed.size() + 1 > _max_rooms: return false
	var candidate := State.new()
	candidate.capacity = total
	if not _pools.is_empty(): candidate.data = {"queue": key}
	var proposed := RoomView.new()
	proposed.id = candidate.id
	proposed.mode = _mode
	proposed.capacity = total
	proposed.data = candidate.data.duplicate(true)
	var teams: Array[RoomMatchRules.Team] = []
	for i in team_count:
		var team := RoomMatchRules.Team.new()
		team.id = i + 1
		teams.append(team)
	var origin := 0
	for group: Group in selected:
		if not _candidate_ready(group): return false
		origin += 1
		var party := RoomMatchRules.Party.new()
		party.waiting_seconds = maxf(0.0, float(Time.get_ticks_msec() - (group.deadline - _queue_ms)) / 1000.0)
		for account: String in group.members:
			var player := _server.player(account)
			party.players.append(player)
			var member := _person(account)
			member.ready = true
			member.team = slots[group.id] if policy != null else origin
			proposed.members.append(member)
		if policy != null: teams[slots[group.id] - 1].parties.append(party)
	proposed.host_id = proposed.members[0].id
	if policy != null and not _teams_valid(proposed, team_count, team_size): return false
	var revision := _revision
	var queue_revision := _queue_revision
	var allowed := true
	var execution := RoomRules.Execution.LOCAL
	_mutating = true
	if policy != null: allowed = policy.allows(teams)
	if allowed and not _stopped and _revision == revision and _queue_revision == queue_revision:
		allowed = _checked_rule(_rules.can_start(proposed.copy())).ok
	if allowed and not _stopped and _revision == revision and _queue_revision == queue_revision:
		execution = _rules.execution_for(proposed.copy())
		allowed = _execution_available(execution)
	_mutating = false
	# Game callbacks may cancel, close or retire authority. Commit no stale plan.
	if not allowed or _stopped or _revision != revision or _queue_revision != queue_revision or _draining(): return false
	if _runs.size() >= _max_runs or _rooms.size() - reclaimed.size() + 1 > _max_rooms: return false
	for group: Group in selected:
		if not _candidate_ready(group): return false
	var room := candidate
	var team := 0
	for group: Group in selected:
		team += 1
		for account: String in group.members:
			_remove_member(account)
			_members[account].room = room.id
			_members[account].ready = true
			_members[account].team = slots[group.id] if policy != null else team
			room.members.append(account)
			_queued.erase(account)
		_groups.erase(group.id)
		_rooms.erase(group.room)
	_rooms[room.id] = room
	_queue_revision += 1
	_touch(room)
	_begin_run(room, _view(room), execution)
	_publish()
	return true

func _process(delta: float) -> void:
	if _stopped or not is_instance_valid(_server) or not _server._running: return
	_clock += delta
	if _clock < 0.05: return
	_clock = 0.0
	_tick(Time.get_ticks_msec())

func _tick(now: int) -> void:
	var before_revision := _revision
	for account: String in _members.keys():
		var member := _members[account]
		var player := _server.player(account)
		# A cached online handle cannot confirm a replacement Visit.
		var online := _valid_player(player) and member.disconnected_visit.is_empty()
		if member.offline_at > 0 and now - member.offline_at >= _member_grace_ms(member):
			_expire_member(account)
			if not _members.has(account):
				continue
		if online != member.online:
			member.online = online
			if online:
				member.offline_at = 0
				member.offline_grace_ms = 0
			elif member.offline_at == 0:
				member.offline_at = now
				member.offline_grace_ms = _grace_ms
			_cancel_for(account, "MATCH_QUEUE_DISCONNECTED")
			var room := _room_of(account)
			if room != null: _touch(room)
			_publish()

	for group: Group in _groups.values():
		if _draining(): _cancel_for(group.members[0], "MATCH_QUEUE_CLOSED")
		elif now >= group.deadline: _cancel_for(group.members[0], "MATCH_QUEUE_TIMEOUT")
	for account: String in _global_tickets.keys():
		var ticket: GlobalTicket = _global_tickets.get(account)
		if ticket != null and ticket.state == "QUEUED" and not ticket.renewing and now >= ticket.renew_at:
			ticket.renew_at = now + 5000
			RoomService._renew_global.call_deferred(account, ticket)
	for run: RoomRun in _runs.values(): _tick_run(run, now)
	_match_groups()
	_try_start_global_rooms()
	if _revision != before_revision: _publish()

## Internal: handles one client command from [RoomChannel] (subscribe, list, create, join, leave, ready, start, enqueue, cancel, loaded) and publishes the reply. Enforces command serials (returning [code]ROOM_COMMAND_EXPIRED[/code] for stale or conflicting replays), a rate limit and instance and revision checks.
func receive(peer: int, token: String, command_id: String, instance: String, revision: int, verb: String, data: Dictionary) -> void:
	if _stopped or not _server._listening: return
	var player := _server.player_for_peer(peer)
	if player == null: return
	_member(player)
	if verb == "subscribe":
		_note_dedicated_return(player)
		var existing: Subscription = _subscriptions.get(peer)
		if existing != null and existing.account == player.id and existing.token == token:
			_send(peer)
			return
		_connection_sequence += 1
		var sub := Subscription.new()
		sub.generation = _connection_sequence
		sub.token = token
		sub.account = player.id
		_subscriptions[peer] = sub
		var room := _room_of(player.id)
		if room != null and room.run != null: _returns.erase(player.id)
		_revision += 1
		_send(peer)
		return
	var sub: Subscription = _subscriptions.get(peer)
	if sub == null or sub.token != token or sub.account != player.id: return
	var now := Time.get_ticks_msec()
	if now - sub.window >= 1000:
		sub.window = now
		sub.requests = 0
	sub.requests += 1
	if sub.requests > 64: return
	if instance != _instance:
		_send(peer, RoomResult.failure("ROOM_INSTANCE_LOST", "The previous Pod has retired"), command_id)
		return
	var serial: Variant = data.get("_sequence")
	if not serial is int or serial < 1 or serial > 1000000000 or command_id != "%032x" % serial: return
	var fingerprint := JSON.stringify([verb, revision, data]).sha256_text()
	if serial <= sub.serial:
		var pending: Receipt = sub.in_flight.get(command_id)
		if pending != null and pending.fingerprint == fingerprint:
			# Coalesce retransmissions without retaining a coroutine per packet.
			pending.replay_requested = true
			return
		var previous: Receipt = sub.receipts.get(command_id)
		var result := previous.result.copy() if previous != null and previous.fingerprint == fingerprint else RoomResult.failure("ROOM_COMMAND_EXPIRED", "An old or conflicting command cannot execute again")
		_send(peer, result, command_id)
		return
	sub.serial = serial
	var room := _room_of(player.id)
	var receipt := Receipt.new()
	receipt.fingerprint = fingerprint
	var result: RoomResult
	if verb in ["ready", "start", "leave", "enqueue"] and room != null and revision != room.revision:
		result = RoomResult.failure("ROOM_CHANGED", "Read the current room before expressing a new intent")
	else:
		match verb:
			"list":
				result = RoomResult.success()
				var offset: Variant = data.get("offset", 0)
				if not offset is int or offset < 0: result = RoomResult.failure("ROOM_QUERY_INVALID", "Offset must be nonnegative")
				else:
					var index := 0
					for listed: State in _rooms.values():
						if not listed.public: continue
						index += 1
						if index <= offset or result.rooms.size() >= 32: continue
						var summary := RoomSummary.new()
						summary.id = listed.id
						summary.mode = _mode
						summary.count = listed.members.size()
						summary.capacity = listed.capacity
						summary.phase = listed.phase
						result.rooms.append(summary)
			"create": result = create(player, RoomSpec.from_wire(data))
			"join": result = join(player, data.get("room", "") if data.get("room") is String else "")
			"leave": result = remove(player)
			"ready": result = set_ready(player, data.ready) if data.get("ready") is bool else RoomResult.failure("ROOM_REQUEST_INVALID", "Ready must be boolean")
			"start": result = start(room.id) if room != null and room.members[0] == player.id else RoomResult.failure("ROOM_HOST_REQUIRED", "Only the room host may request start")
			"enqueue":
				var queue_key: String = data.get("queue", "") if data.get("queue") is String else ""
				var target_map_id: String = data.get("target_map_id", "") if data.get("target_map_id") is String else ""
				if not _rules.global_matchmaking:
					result = _enqueue(player, queue_key)
				elif sub.in_flight.size() >= 128:
					result = RoomResult.failure("ROOM_BUSY", "Too many room commands are pending")
				else:
					sub.in_flight[command_id] = receipt
					result = await _enqueue_global(player, queue_key, target_map_id)
					sub.in_flight.erase(command_id)
					if _stopped or _subscriptions.get(peer) != sub or _server.player_for_peer(peer) != player: return
			"cancel":
				var current_ticket: GlobalTicket = _global_tickets.get(player.id)
				if (current_ticket != null and current_ticket.state != "QUEUED") or not data.get("ticket") is String or not _queued.has(player.id) or _queued[player.id] != data.ticket:
					result = RoomResult.failure("MATCH_ALREADY_RESOLVED", "The ticket is no longer queued; inspect current room state")
				else:
					_cancel_for(player.id)
					result = RoomResult.success()
			"loaded":
				result = RoomResult.failure("ROOM_RUN_STALE", "This load acknowledgement belongs to no current run")
				if room != null and room.run != null and data.get("run") == room.run.id and room.run._view.phase <= RoomRunView.Phase.RUNNING:
					for seat: RoomRun.Seat in room.run._seats:
						if seat.account == player.id and _seat_current(seat, peer) and _server._sync.member_map(peer) == room.run._view.map_id:
							seat.loaded = true
							result = RoomResult.success()
			_: result = RoomResult.failure("ROOM_COMMAND_INVALID", "Unknown room command")
	receipt.result = result.copy()
	sub.receipts[command_id] = receipt
	if sub.receipts.size() > 128: sub.receipts.erase(sub.receipts.keys()[0])
	_revision += 1
	_send(peer, result, command_id)
	if receipt.replay_requested and not _stopped and _subscriptions.get(peer) == sub and _server.player_for_peer(peer) == player:
		_send(peer, receipt.result, command_id)
	_publish()

func _send(peer: int, result: RoomResult = null, command_id := "") -> void:
	var sub: Subscription = _subscriptions.get(peer)
	if sub == null: return
	var player := _server.player_for_peer(peer)
	if player == null or player.id != sub.account:
		_subscriptions.erase(peer)
		return
	var room := _room_of(player.id)
	var run: RoomRunView
	if room != null and room.run != null:
		for seat: RoomRun.Seat in room.run._seats:
			if seat.account == player.id and not seat.returned: run = room.run.view()
	if result != null:
		result = result.copy()
		result.command_id = command_id
		result.revision = _revision
	var returned: RoomResult = _returns.get(player.id)
	var member: Member = _members.get(player.id)
	if member == null:
		_subscriptions.erase(peer)
		return
	var snapshot := {"schema": 1, "instance": _instance, "revision": _revision,
		"room": _view(room).to_wire() if room != null else null, "run": run.to_wire() if run != null else null,
		"playable": can_input(peer), "self": member.id, "ticket": _queued.get(player.id, ""), "result": result.to_wire() if result != null else null,
		"returned": returned.to_wire() if returned != null else null}
	if not member.ended_ticket.is_empty():
		snapshot["ended_ticket"] = member.ended_ticket
		snapshot["queue_reason"] = member.queue_reason
	_channel.publish(peer, sub.token, snapshot)

func _publish() -> void:
	if _stopped: return
	membership_changed.emit()
	for peer: int in _subscriptions.keys(): _send(peer)

func _exit_tree() -> void:
	stop()

func _start_game(run: RoomRun) -> void:
	if not _live(run) or run._view.phase != RoomRunView.Phase.PREPARING: return
	run._view.phase = RoomRunView.Phase.RUNNING
	var room := _rooms[run._view.room_id]
	room.phase = RoomView.Phase.ACTIVE
	_touch(room)
	_publish()
	if _live(run) and run._view.phase == RoomRunView.Phase.RUNNING: run._game.start(run)

func _adopt_dedicated(assignment: RoomRunAssignment, elapsed_ms := 0) -> RoomRun:
	if not RoomWire.identifier(assignment.run_id) or not RoomWire.identifier(assignment.room_id): return null
	for member: RoomRunAssignment.Seat in assignment.seats:
		if not RoomWire.identifier(member.member_id): return null
	var room := State.new()
	room.id = assignment.room_id
	room.public = false
	room.capacity = assignment.seats.size()
	room.data = assignment.data.duplicate(true)
	room.phase = RoomView.Phase.STARTING
	var run := RoomRun.new()
	run._owner = weakref(self)
	run._dedicated = "target"
	run._view = RoomRunView.new()
	run._view.id = assignment.run_id
	run._view.room_id = room.id
	run._view.map_id = "room_" + run.id.substr(0, 24)
	run._view.scene_key = _mode
	run._deadline = Time.get_ticks_msec() + maxi(0, assignment.start_deadline - assignment.server_time - maxi(0, elapsed_ms))
	for member: RoomRunAssignment.Seat in assignment.seats:
		if not RoomWire.identifier(member.member_id): return null
		var person := Member.new()
		person.account = member.account
		person.id = member.member_id
		person.name = member.display_name
		person.room = room.id
		person.team = member.team
		person.ready = true
		person.online = false
		_members[person.account] = person
		room.members.append(person.account)
		run._view.members.append(_person(person.account))
		var seat := RoomRun.Seat.new()
		seat.account = person.account
		run._seats.append(seat)
	room.run = run
	_rooms[room.id] = room
	_runs[run.id] = run
	run._plan = RoomLaunchPlan.new()
	run._plan._run = run.view()
	run._plan._data = assignment.data.duplicate(true)
	run._plan._game_id = _server._runtime.game_id()
	run._plan._release_id = assignment.source.release_id
	run._plan._parent_shard_id = assignment.parent_shard_id
	run._plan._deadline_ms = run._deadline
	return run

func _finish_dedicated_source(run: RoomRun, reason: String) -> void:
	if not _live(run): return
	var room: State = _rooms.get(run._view.room_id)
	if room == null or room.run != run: return
	# Frozen history must not keep a new waiting group attached to a remote run.
	run._view.outcome = RoomOutcome.new(reason)
	run._view.phase = RoomRunView.Phase.FINISHED if reason == "launched" else RoomRunView.Phase.ABORTED
	run._retired = true
	room.run = null
	room.phase = RoomView.Phase.OPEN
	var accounts := room.members.duplicate()
	for account: String in accounts:
		if reason == "launched" or not _valid_player(_server.player(account)): _remove_member(account)
		elif _members.has(account):
			_members[account].ready = false
			var failed := RoomResult.failure("ROOM_LAUNCH_FAILED", reason)
			failed.command_id = RoomWire.id()
			failed.run = run.view()
			_returns[account] = failed
	_runs.erase(run.id)
	# Admission may have already subscribed while the old group still existed.
	# Reconstruct its receipt only from the current player's trusted provenance.
	if reason == "launched":
		for account: String in accounts: _note_dedicated_return(_server.player(account), run.id)
	_touch(room)
	_publish()


func _note_dedicated_return(player: GamePlayer, expected_run := "") -> void:
	if _dedicated == null or not _valid_player(player) or _room_of(player.id) != null: return
	var entry := player.entry_context
	if entry == null or entry.kind != "transfer" or not RoomWire.identifier(entry.data.get("room_run_return")): return
	if not expected_run.is_empty() and entry.data.room_run_return != expected_run: return
	var map_id: String = _server._sync.member_map(player.connection_id)
	if map_id.is_empty(): return
	var result := RoomResult.success()
	result.command_id = entry.transfer_id.sha256_text().left(32)
	result.return_run_id = entry.data.room_run_return
	result.return_map = map_id
	_returns[player.id] = result
