extends Node

const SdkLog := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")
## The per-player transfer protocol (move_sync/README.md, "Admission boundary on a managed server"), at
## /root/MoveSync/Transfer on both ends.
##
## Server: owns each player's phase, transfer epoch, ready deadline, captured
## origin state and pending result. It never touches nodes: entering and leaving
## maps are runtime operations, applied at a tick boundary.
##
## Client: owns the local player's transfer epoch and current map, mounts and
## unmounts map hosts, and answers transfer_begin with transfer_ready or
## transfer_fail.
##
## Control messages travel reliable on channel 0, the channel of spawns and
## despawns. They are queued and sent on a later frame than the lifecycle change
## they follow: an entity freed this frame leaves the tree, and is despawned, at
## the end of the frame.

const MapsScript := preload("./move_sync_maps.gd")
const CodecScript := preload("./move_sync_state_codec.gd")
const LogScript := preload("./move_sync_transfer_log.gd")

enum Phase { IN_MAP, TRANSFERRING, REENTERING_ORIGIN }

const COMPLETED := "COMPLETED"
const FAILED_REENTERED := "FAILED_REENTERED"
const DEPARTED := "DEPARTED"

## Server-side record of one player.
class Player extends RefCounted:
	var peer_id: int
	var phase: int = Phase.TRANSFERRING
	var epoch := 0
	## The map the player left, "" for an entry.
	var origin := ""
	var target := ""
	var state: Dictionary = {}
	var origin_state: Dictionary = {}
	var same_map := false
	var ready := false
	## Whether the target may be spawned as far as persistence is concerned.
	var committed := true
	## A checkpoint write of this player is in flight (section 8, serial per player).
	var writing := false
	## The target write of the current transfer committed.
	var target_written := false
	## A load failure that arrived while the target write was unresolved.
	var deferred_fail := ""
	var deadline_msec := 0
	var waiting_started_msec := 0
	var failure_reason := ""
	var on_result: Callable
	var pending_transfer_id := ""
	## Optional Visit diagnostics for this initial map entry.
	var entry_diagnostic: RefCounted

## Seconds a client has to report readiness before it is treated as departed.
var timeout_seconds := 30.0
## Map persistence (section 8), null when disabled. Provides
## write(peer_id, map_name, state, epoch, on_done) reporting COMMITTED, FENCED,
## VISIT_CLOSED, REJECTED or UNCONFIRMED once.
var persistence: Object = null

var _stopped := false
var _runtime: Node
var _log := LogScript.new()
var _last_process_msec := Time.get_ticks_msec()
var _max_process_gap_ms := 0
var _players: Dictionary[int, Player] = {}
var _outbox: Array[Array] = []

# Client state.
var _epoch := 0
var _completed_epoch := 0
var _current_map := ""
var _target_map := ""
var _target_map_epoch := 0
var _answered := false
var _handle: MapTransfer


func setup(runtime: Node) -> void:
	_runtime = runtime
	_observe("endpoint_initialized", 1, 0, "", 0)


func stop() -> void:
	_stopped = true
	_players.clear()
	_outbox.clear()
	_epoch = 0
	_completed_epoch = 0
	_current_map = ""
	_target_map = ""
	_handle = null
	set_process(false)


func _process(_delta: float) -> void:
	var observed_ms := Time.get_ticks_msec()
	_max_process_gap_ms = maxi(_max_process_gap_ms, observed_ms - _last_process_msec)
	_last_process_msec = observed_ms
	_flush_outbox()
	if not multiplayer.has_multiplayer_peer() or not multiplayer.is_server():
		return
	var now := Time.get_ticks_msec()
	for player: Player in _players.values():
		if player.phase != Phase.IN_MAP and not player.ready and now >= player.deadline_msec:
			_observe_player("ready_timeout", player)
			_depart(player, "ready_timeout")


# ── Server ──────────────────────────────────────────────────────────────────

## Entry (first join or reconnect) into `map_name`: the transfer flow with no
## origin.
## With persistence, the entry claims the record before the entity spawns.
func begin_entry(peer_id: int, map_name: String = MapsScript.MAIN, state: Dictionary = {},
		epoch: int = 1, on_result: Callable = Callable(), pending_transfer_id := "",
		pending_prepared := false, entry_diagnostic: RefCounted = null) -> void:
	if _stopped or _players.has(peer_id):
		return
	var player := Player.new()
	player.peer_id = peer_id
	player.epoch = epoch
	player.target = map_name
	player.state = state
	player.on_result = on_result
	player.pending_transfer_id = pending_transfer_id
	player.entry_diagnostic = entry_diagnostic
	_players[peer_id] = player
	if _runtime.get("_typed") != null:
		# New entry defaults and an explicit legacy checkpoint migration are the
		# only paths that fill omitted typed fields. Version 2 checkpoints have
		# already passed complete-schema validation before reaching this entry.
		var value: SimState = _runtime._typed.initial_state(state)
		if value == null:
			_depart(player, "invalid_state")
			return
		player.state = _runtime._typed.native_values(value)
	if player.entry_diagnostic != null: player.entry_diagnostic.mark("target_map_entry_started")
	if pending_prepared:
		player.committed = true
		if player.entry_diagnostic != null: player.entry_diagnostic.mark("target_pending_checkpoint_reused")
	elif persistence != null and peer_id != 1 and not pending_transfer_id.is_empty() and persistence.has_method("write_pending"):
		_start_pending_write(player, map_name, player.state)
	elif persistence != null and peer_id != 1:
		_start_write(player, "claim", map_name, player.state)
	if peer_id == 1:
		# A standalone server's own player has no client to wait for.
		player.ready = true
		_try_complete(player)
		return
	_start_waiting(player)


## Request a transfer. Returns "" when accepted, otherwise the rejection reason.
func request(peer_id: int, map_name: String, state: Dictionary, on_result: Callable) -> String:
	if peer_id == 1:
		return "host_transfer_unsupported"
	var player: Player = _players.get(peer_id)
	if player == null:
		return "not_admitted"
	if player.phase != Phase.IN_MAP:
		return "already_transferring"
	if _runtime.of(peer_id) == null:
		return "not_admitted"
	var host: MapsScript.MapHost = _runtime.map_host(map_name)
	if host == null:
		return "unknown_map"
	if host.closing:
		return "map_closing"
	var captured: Dictionary = _runtime.movement_state(peer_id)
	var destination := state
	if _runtime.get("_typed") != null:
		if captured.size() != _runtime.state_types().size():
			return "invalid_state"
		# A MapEntry is a partial override. Preserve the complete canonical
		# State, including timers and references, before ending its incarnation.
		destination = captured.duplicate()
		destination.merge(state, true)
		var value: SimState = _runtime._typed.initial_state(destination)
		if value == null:
			return "invalid_state"
		destination = _runtime._typed.native_values(value)
	elif not CodecScript.validate(state, _runtime.initial_state_types()).is_empty():
		return "invalid_state"
	player.origin = _runtime.member_map(peer_id)
	player.origin_state = captured
	player.target = map_name
	player.state = destination
	player.same_map = map_name == player.origin
	player.on_result = on_result
	player.epoch += 1
	player.phase = Phase.TRANSFERRING
	player.ready = false
	player.committed = true
	player.target_written = false
	player.deferred_fail = ""
	player.failure_reason = ""
	_runtime.apply_lifecycle(_runtime.leave_map.bind(peer_id, player.same_map))
	if persistence != null and not player.same_map:
		_start_write(player, "target", map_name, player.state)
	_start_waiting(player)
	return ""


## The current transfer epoch of a player, 0 when it has none.
func epoch_of(peer_id: int) -> int:
	var player: Player = _players.get(peer_id)
	return player.epoch if player != null else 0


func phase_of(peer_id: int) -> int:
	var player: Player = _players.get(peer_id)
	return player.phase if player != null else -1


## Persistence gate (section 8): the target may be spawned only once its
## checkpoint write has committed.
func set_committed(peer_id: int, epoch: int, committed: bool) -> void:
	var player: Player = _players.get(peer_id)
	if player == null or player.epoch != epoch:
		return
	player.committed = committed
	_try_complete(player)


## Players whose transfer names `map_name` as its destination. With the map's
## members these are its leases (section 10).
func pending_arrivals(map_name: String) -> int:
	var count := 0
	for player: Player in _players.values():
		if player.phase != Phase.IN_MAP and player.target == map_name:
			count += 1
	return count


## An already accepted arrival retains its map lease while close rejects new work.
func owns_arrival(peer_id: int, map_name: String) -> bool:
	var player: Player = _players.get(peer_id)
	return not _stopped and player != null and player.phase != Phase.IN_MAP and player.target == map_name


## A client reported readiness for transfer `epoch`.
func accept_ready(peer_id: int, epoch: int) -> bool:
	var player: Player = _players.get(peer_id)
	var rejection := ""
	if _stopped: rejection = "stopped"
	elif player == null: rejection = "player_absent"
	elif player.epoch != epoch: rejection = "stale_epoch"
	elif player.phase == Phase.IN_MAP: rejection = "already_in_map"
	elif player.ready: rejection = "already_ready"
	if not rejection.is_empty():
		_observe("ready_rejected", peer_id, epoch, player.target if player != null else "",
			_runtime.map_epoch(player.target) if player != null else 0, rejection)
		return false
	player.ready = true
	_observe_player("ready_accepted", player)
	if player.entry_diagnostic != null: player.entry_diagnostic.mark("target_map_ready_accepted")
	_try_complete(player)
	return true


## A client cannot load the map of transfer `epoch`.
func accept_fail(peer_id: int, epoch: int, reason: String) -> bool:
	if _stopped: return false
	var player: Player = _players.get(peer_id)
	if player == null or player.epoch != epoch or player.phase == Phase.IN_MAP:
		return false
	if player.phase == Phase.REENTERING_ORIGIN or player.origin.is_empty() or player.same_map:
		_depart(player, reason if not reason.is_empty() else "load_failed")
		return true
	if player.writing:
		# Never a second write while the first is unresolved: re-entry waits for
		# the target write's outcome (section 5, step 1).
		player.deferred_fail = reason if not reason.is_empty() else "load_failed"
		return true
	reenter_origin(peer_id, reason, player.target_written)
	return true


## Re-enter the origin (section 5): a transfer of its own, with a new epoch. The
## origin is written only when the target write committed; otherwise the record
## still names the origin.
func reenter_origin(peer_id: int, reason: String, write_origin: bool) -> void:
	var player: Player = _players.get(peer_id)
	if player == null or player.phase != Phase.TRANSFERRING or player.origin.is_empty():
		return
	var origin: MapsScript.MapHost = _runtime.map_host(player.origin)
	if origin == null or origin.closing:
		_depart(player, "origin_closed")
		return
	player.failure_reason = reason
	player.phase = Phase.REENTERING_ORIGIN
	player.epoch += 1
	player.target = player.origin
	player.state = player.origin_state
	player.ready = false
	player.committed = true
	if write_origin and persistence != null:
		_start_write(player, "origin", player.origin, player.origin_state)
	_start_waiting(player)
	_runtime.collect_maps()


func _start_write(player: Player, kind: String, map_name: String, state: Dictionary) -> void:
	player.writing = true
	player.committed = false
	# The runtime preserves complete typed State or the legacy state-only subset.
	persistence.write(player.peer_id, map_name, _runtime.checkpoint_state(state), player.epoch,
		_on_written.bind(player, player.epoch, kind))


func _start_pending_write(player: Player, map_name: String, state: Dictionary) -> void:
	player.writing = true
	player.committed = false
	persistence.write_pending(player.peer_id, player.pending_transfer_id, map_name,
		_runtime.checkpoint_state(state), player.epoch,
		_on_written.bind(player, player.epoch, "pending"))


## The outcome of a checkpoint write, mapped to results (section 8).
func _on_written(outcome: String, player: Player, epoch: int, kind: String) -> void:
	if _players.get(player.peer_id) != player or player.epoch != epoch:
		return
	player.writing = false
	if outcome == "COMMITTED":
		if kind == "target":
			player.target_written = true
			if not player.deferred_fail.is_empty():
				reenter_origin(player.peer_id, player.deferred_fail, true)
				return
		player.committed = true
		if kind == "pending" and player.entry_diagnostic != null:
			player.entry_diagnostic.mark("target_pending_checkpoint_committed")
		_try_complete(player)
		return
	if kind == "target" and outcome == "REJECTED":
		# Proven not committed: the record still names the origin.
		var reason := player.deferred_fail if not player.deferred_fail.is_empty() else "checkpoint_rejected"
		reenter_origin(player.peer_id, reason, false)
		return
	var reasons := {"FENCED": "checkpoint_fenced", "VISIT_CLOSED": "visit_closed",
		"REJECTED": "checkpoint_rejected", "UNCONFIRMED": "checkpoint_unconfirmed"}
	_depart(player, reasons.get(outcome, "checkpoint_unconfirmed"))


## The player left the session; any transfer in progress ends as departed.
func depart(peer_id: int) -> void:
	var player: Player = _players.get(peer_id)
	if player == null:
		return
	_players.erase(peer_id)
	if player.phase != Phase.IN_MAP:
		_finish(player, DEPARTED, player.failure_reason if not player.failure_reason.is_empty() else "disconnected")
	_runtime.collect_maps()


func _start_waiting(player: Player) -> void:
	player.waiting_started_msec = Time.get_ticks_msec()
	player.deadline_msec = player.waiting_started_msec + int(timeout_seconds * 1000.0)
	_observe_player("begin_queued", player)
	_send(player.peer_id, &"_transfer_begin",
		[player.epoch, player.target, _runtime.map_epoch(player.target)])
	set_process(true)


func _try_complete(player: Player) -> void:
	if _players.get(player.peer_id) != player or player.phase == Phase.IN_MAP \
			or not player.ready or not player.committed:
		return
	var epoch := player.epoch
	_runtime.apply_lifecycle(func() -> void: _complete(player, epoch))


func _complete(player: Player, epoch: int) -> void:
	if _players.get(player.peer_id) != player or player.epoch != epoch:
		return
	if _runtime.enter_map(player.peer_id, player.target, player.state) == null:
		_observe_player("entity_entry_failed", player)
		_depart(player, "map_unavailable")
		return
	if player.entry_diagnostic != null:
		player.entry_diagnostic.mark("target_character_spawned")
		player.entry_diagnostic = null
	var reentered := player.phase == Phase.REENTERING_ORIGIN
	player.phase = Phase.IN_MAP
	_observe_player("entry_completed", player)
	if player.peer_id != 1:
		_send(player.peer_id, &"_transfer_completed", [epoch])
	_runtime.collect_maps()
	if reentered:
		_finish(player, FAILED_REENTERED, player.failure_reason)
	else:
		_finish(player, COMPLETED, "")


func _depart(player: Player, reason: String) -> void:
	if _players.get(player.peer_id) != player:
		return
	player.failure_reason = reason
	# The runtime's departure path ends in depart(), which reports the result.
	_runtime.remove_player(player.peer_id, "MAP_TRANSFER_" + reason.to_upper(), reason)
	if _players.get(player.peer_id) == player:
		depart(player.peer_id)


func _finish(player: Player, code: String, reason: String) -> void:
	var callback := player.on_result
	player.on_result = Callable()
	if callback.is_valid():
		callback.call(code, reason)


func _send(peer_id: int, method: StringName, args: Array) -> void:
	_outbox.append([Engine.get_process_frames(), peer_id, method, args])
	set_process(true)


func _flush_outbox() -> void:
	if _outbox.is_empty():
		return
	var frame := Engine.get_process_frames()
	var keep: Array[Array] = []
	for message: Array in _outbox:
		if int(message[0]) >= frame:
			keep.append(message)
			continue
		var peer_id := int(message[1])
		var method: StringName = message[2]
		var args: Array = message[3]
		var stage := "begin" if method == &"_transfer_begin" else "completed"
		var epoch := int(args[0])
		var map_name := str(args[1]) if method == &"_transfer_begin" else ""
		var map_epoch := int(args[2]) if method == &"_transfer_begin" else 0
		if multiplayer.has_multiplayer_peer() and (peer_id == 1 or peer_id in multiplayer.get_peers()):
			var error: int = callv("rpc_id", [peer_id, method] + args)
			_observe(stage + "_sent", peer_id, epoch, map_name, map_epoch, "", error, null, int(message[0]))
		else:
			_observe(stage + "_send_skipped", peer_id, epoch, map_name, map_epoch, "peer_unavailable")
	_outbox = keep


@rpc("any_peer", "call_remote", "reliable")
func _transfer_ready(epoch: int) -> void:
	if multiplayer.is_server():
		var sender := multiplayer.get_remote_sender_id()
		_observe("ready_received", sender, epoch, "", 0)
		accept_ready(sender, epoch)


@rpc("any_peer", "call_remote", "reliable")
func _transfer_fail(epoch: int, reason: String) -> void:
	if multiplayer.is_server():
		var sender := multiplayer.get_remote_sender_id()
		_observe("load_failure_received", sender, epoch, "", 0, "client_reported_failure")
		accept_fail(sender, epoch, reason.left(64))


# ── Client ──────────────────────────────────────────────────────────────────

@rpc("authority", "call_remote", "reliable")
func _transfer_begin(epoch: int, map_name: String, map_epoch: int) -> void:
	accept_begin(epoch, map_name, map_epoch)


@rpc("authority", "call_remote", "reliable")
func _transfer_completed(epoch: int) -> void:
	accept_completed(epoch)


## The local player starts transfer `epoch` into `map_name`. By reliable
## ordering every despawn of the map it left has already arrived.
func accept_begin(epoch: int, map_name: String, map_epoch: int) -> bool:
	_observe("begin_received", 1, epoch, map_name, map_epoch)
	var rejection := ""
	if _stopped: rejection = "stopped"
	elif epoch <= _epoch: rejection = "stale_epoch"
	elif not MapsScript.valid_name(map_name): rejection = "invalid_map_name"
	if not rejection.is_empty():
		_observe("begin_rejected", 1, epoch, map_name, map_epoch, rejection)
		return false
	_epoch = epoch
	var same_map := map_name == _current_map and not _current_map.is_empty()
	if not same_map:
		_runtime.leave_client_map(_current_map)
		_current_map = ""
	else:
		_runtime.reset_authority_visit()
	_target_map = map_name
	_target_map_epoch = map_epoch
	_answered = false
	var required := not same_map and map_name != MapsScript.MAIN
	_handle = MapTransfer.new(map_name, required, epoch, self)
	_observe("map_load_requested", 1, epoch, map_name, map_epoch, "loader_required" if required else "automatic")
	_runtime.transfer_started.emit(_handle)
	if not required:
		local_ready(epoch, null)
	elif not _answered and _runtime.transfer_started.get_connections().is_empty():
		SdkLog.error("sync", "[move_sync] the server transferred this player to map \"%s\", but nothing "
			% map_name + "is connected to transfer_started to load it")
		local_fail(epoch, "map_loader_missing")
	return true


## Answer of a MapTransfer handle. Returns false for a stale handle.
func local_ready(epoch: int, scene: Node) -> bool:
	if epoch != _epoch or _answered:
		_observe("local_ready_rejected", 1, epoch, _target_map, _target_map_epoch,
			"stale_epoch" if epoch != _epoch else "already_answered")
		return false
	_observe("map_mount_started", 1, epoch, _target_map, _target_map_epoch)
	if _runtime.mount_client_map(_target_map, scene) == null:
		_observe("map_mount_failed", 1, epoch, _target_map, _target_map_epoch, "map_unavailable")
		return false
	_observe("map_mount_succeeded", 1, epoch, _target_map, _target_map_epoch)
	_answered = true
	# Batches of the target map are accepted from now on; epochs are unique per
	# opening, so none of them can belong to another map.
	_runtime.set_current_map_epoch(_target_map_epoch)
	if multiplayer.has_multiplayer_peer() and 1 in multiplayer.get_peers():
		var error := rpc_id(1, &"_transfer_ready", epoch)
		_observe("ready_sent", 1, epoch, _target_map, _target_map_epoch, "", error)
	else:
		_observe("ready_send_skipped", 1, epoch, _target_map, _target_map_epoch, "server_unavailable")
	return true


func local_fail(epoch: int, reason: String) -> void:
	if epoch != _epoch or _answered:
		return
	_answered = true
	_observe("map_load_failed", 1, epoch, _target_map, _target_map_epoch, "client_reported_failure")
	if multiplayer.has_multiplayer_peer() and 1 in multiplayer.get_peers():
		var error := rpc_id(1, &"_transfer_fail", epoch, reason)
		_observe("load_failure_sent", 1, epoch, _target_map, _target_map_epoch, "", error)
	else:
		_observe("load_failure_send_skipped", 1, epoch, _target_map, _target_map_epoch, "server_unavailable")


func accept_completed(epoch: int) -> bool:
	_observe("completed_received", 1, epoch, _target_map, _target_map_epoch)
	if _stopped or epoch != _epoch:
		_observe("completed_rejected", 1, epoch, _target_map, _target_map_epoch,
			"stopped" if _stopped else "stale_epoch")
		return false
	_current_map = _target_map
	_completed_epoch = epoch
	_runtime.transfer_completed.emit(_current_map)
	return true


## Client: whether the local player is in a transfer, or has not entered a map.
func is_transferring() -> bool:
	return _epoch == 0 or _epoch != _completed_epoch


## Client: the map the local player is in, "" while it has none.
func current_map() -> String:
	return "" if is_transferring() else _current_map


func _observe_player(stage: String, player: Player) -> void:
	var waiting := MapTransferDiagnostic.Waiting.new()
	waiting.phase = player.phase
	waiting.ready = player.ready
	waiting.committed = player.committed
	waiting.deadline_msec = player.deadline_msec
	waiting.wait_elapsed_ms = maxi(0, Time.get_ticks_msec() - player.waiting_started_msec)
	_observe(stage, player.peer_id, player.epoch, player.target, _runtime.map_epoch(player.target), "", OK, waiting)


func _observe(stage: String, peer_id: int, epoch: int, map_name: String, map_epoch: int,
		reason: String = "", error: int = OK,
		waiting: MapTransferDiagnostic.Waiting = null, queued_frame: int = -1) -> void:
	if not is_instance_valid(_runtime): return
	var event := MapTransferDiagnostic.new()
	event.stage = stage
	event.peer_id = peer_id
	event.transfer_epoch = epoch
	# Invalid remote names are never echoed into logs.
	event.map_name = map_name if MapsScript.valid_name(map_name) else ""
	event.map_epoch = map_epoch
	event.reason = reason
	event.engine_error = error
	event.waiting = waiting
	event.queued_frame = queued_frame
	event.process_gap_ms = maxi(0, Time.get_ticks_msec() - _last_process_msec)
	event.max_process_gap_ms = _max_process_gap_ms
	_log.record(_runtime, event)
