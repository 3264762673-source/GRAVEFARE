extends Node

const ServerPerf := preload("res://addons/gamewave_sdk/monitoring/server_performance.gd")
const SdkLog := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")
const SyncHealth := preload("./sync_health.gd")
var _health := SyncHealth.new()

## Observation points consumed by SessionMetrics. They are internal to the SDK:
## the movement driver does not depend on the monitoring module, and games do not
## call these signals directly.
signal snapshot_observed(server_tick: int, local_tick: int, age_ms: float, received_at_ms: int)
signal render_target_observed(latest_server_tick: float, render_target_tick: float)
signal prediction_replayed(ticks: int)
signal prediction_replay_measured(duration_us: int)
signal prediction_corrected(position_error: float)

## Snapshot interpolation alternative to netfox rollback. The server simulates
## each tick and broadcasts authoritative state. Clients sample the snapshot
## buffer with RTT-based delay; the owner can opt into local prediction and
## receipt-based reconciliation. Both drivers use the same character callbacks:
## _move_state, _move_input and _move_tick.
##
## This comparison uses netfox's synchronized NetworkTime clock. That advantage
## may not be available to other snapshot implementations.

const BufferScript := preload("../interpolation/snapshot_interpolation/snapshot_buffer.gd")
const ClockScript := preload("../interpolation/snapshot_interpolation/presentation_clock.gd")
const ClockRecovery := preload("move_sync_clock_recovery.gd")
const Packets := preload("snapshot_packets.gd")
const InputGate := preload("input_send_gate.gd")
const ConfigScript := preload("./move_sync_config.gd")
const PING_INTERVAL := 0.5
# Ordinary jitter stays rate-limited; beyond 500 ms of extra lag, slow catch-up would
# keep reliable Character states visibly behind the latest available poses.
const PRESENTATION_RECOVERY_LAG_SECONDS := 0.5
const PREDICTION_HISTORY_SECONDS := 2.0
const INPUT_ACK_FIELD := "input_ack"
const MAX_INPUT_SEQUENCE := 1 << 60
## The view period of a state entry (move_sync/README.md, "Area of interest").
const PERIOD_FIELD := "period"

var _server_ticks: Array[Array] = []

var _ms: Node                       # MoveSync
var _buffer
var _presentation_clock := ClockScript.new()
var _clock_recovery := ClockRecovery.new()
var _last_process_usec := 0
## Conservative RTT estimate until the first pong avoids initial underbuffering.
const RTT_UNTIL_MEASURED := 120.0

var _rtt_ms := RTT_UNTIL_MEASURED
var _ping_clock := 0.0
var _ping_nonce: int = 0
var _pending_ping_nonce: int = 0
var _ping_stamp: int = 0
var _accepted_pongs := 0
var _input_sequence := 0
## Highest accepted input sequence per entity generation. Generations are unique
## within a process, so a respawned entity never inherits its predecessor's
## sequence and input sent for the predecessor never reaches it.
var _last_input_sequence: Dictionary[int, int] = {}
var _invalid_input_reported: Dictionary = {}
## Optional local prediction. Disabled by default and never used by the server.
var _prediction_enabled := false
# Last gate decision from the actual simulation boundary, never called by telemetry.
var _prediction_gate_open := false
var _prediction_generation := 0
var _prediction_map_epoch := 0
var _prediction_peer_id := 0
var _predicted_tick := -1
var _last_reconciled_tick := -1
var _prediction_history: Array[Dictionary] = []
var _prediction_history_limit := 1
var _warned_missing_input_ack := false
var _packets := Packets.new()
var _receiving := false
var _oversized_reported := false
var _input_gate := InputGate.new()
var _deduplicate_input := false
var _snapshot_interval_us := 0
var _latest_snapshot_tick := -1
var _last_snapshot_send_us := -1
var _last_received_snapshot_ms := -1
var _last_received_snapshot_epoch := -1


func setup(move_sync: Node) -> void:
	_health._stop()
	_health = SyncHealth.new()
	_health._attach(move_sync)
	_clock_recovery.stop()
	_ms = move_sync
	_receiving = false
	_input_gate.reset()
	_latest_snapshot_tick = -1
	_last_snapshot_send_us = -1
	_last_received_snapshot_ms = -1
	var rate: Variant = ProjectSettings.get_setting("platform_sdk/move_sync/snapshot_send_rate", 0)
	_snapshot_interval_us = 0
	if (rate is int or rate is float) and is_finite(float(rate)) and float(rate) > 0.0:
		_snapshot_interval_us = maxi(1, int(ceil(1000000.0 / minf(float(rate), float(NetworkTime.tickrate)))))
	_deduplicate_input = ProjectSettings.get_setting("platform_sdk/move_sync/snapshot_deduplicate_input", false) == true
	# Other drivers retain their existing publication boundary.
	if _ms._typed != null or _ms.mode() != "snapshot": _snapshot_interval_us = 0
	if _snapshot_interval_us > 0 and not NetworkTime.after_tick_loop.is_connected(_flush_latest_snapshot):
		NetworkTime.after_tick_loop.connect(_flush_latest_snapshot)
	_packets.clear()
	_oversized_reported = false
	_presentation_clock.reset()
	_last_process_usec = Time.get_ticks_usec()
	_rtt_ms = RTT_UNTIL_MEASURED
	_ping_clock = 0.0
	_pending_ping_nonce = 0
	_input_sequence = 0
	_last_input_sequence.clear()
	_invalid_input_reported.clear()
	# Rollback mode also runs this node for server entities; its Character is
	# predicted by netfox, never here.
	_prediction_enabled = _ms._typed == null and _ms.mode() == "snapshot" and ConfigScript.snapshot_prediction_enabled()
	_prediction_history_limit = maxi(1, int(ceil(float(NetworkTime.tickrate) * PREDICTION_HISTORY_SECONDS)))
	_warned_missing_input_ack = false
	_reset_prediction_tracking()
	# An explicit valid tick rate is required; invalid values disable the buffer.
	var configured_delay: Variant=ProjectSettings.get_setting("platform_sdk/move_sync/snapshot_min_delay_ticks",BufferScript.DEFAULT_MIN_DELAY_TICKS)
	if not (configured_delay is int or configured_delay is float) or not is_finite(float(configured_delay)) or float(configured_delay)<0 or float(configured_delay)>BufferScript.DEFAULT_MAX_DELAY_TICKS:
		SdkLog.error("sync", "[move_sync] snapshot_min_delay_ticks must be a finite number between 0 and 24")
		return
	_buffer = BufferScript.new(float(NetworkTime.tickrate),BufferScript.DEFAULT_HISTORY_LIMIT,float(configured_delay))
	if not _buffer.is_configured():
		SdkLog.error("sync", "[move_sync] snapshot buffer rejected tick_rate=%s; snapshot mode is disabled"
			% NetworkTime.tickrate)
		return
	# Typed owns its own adapter; native rollback keeps its existing clock path.
	if _ms._typed == null and _ms.mode() == "snapshot":
		if _clock_recovery.start(get_tree()) != OK:
			SdkLog.error("sync", "[move_sync] snapshot clock recovery could not bind NetworkTime")
			return
	_receiving = true
	if _ms.mode() == "snapshot" or _ms._typed != null: NetworkTime.on_tick.connect(_on_tick)
	else: NetworkTime.after_tick.connect(_queue_server_tick)


## Rollback completes at after_tick_loop. Bodies run after it, once for each
## fresh network tick, never for a re-simulated tick.
func _queue_server_tick(delta: float, tick: int) -> void:
	if multiplayer.is_server(): _server_ticks.append([delta, tick])


func flush_server_ticks() -> void:
	var pending := _server_ticks
	_server_ticks = []
	for item: Array in pending: _on_tick(item[0], item[1])


func _rpc_ready() -> bool:
	# Consumers start at peer installation, before the connection handshake.
	# RPCs additionally require a connected peer and a known authority route.
	if not MoveSync.has_live_peer(multiplayer):
		return false
	if multiplayer.multiplayer_peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return false
	return multiplayer.is_server() or 1 in multiplayer.get_peers()


func _on_tick(delta: float, tick: int) -> void:
	if not _rpc_ready():
		return
	if _ms._typed != null:
		var owner := _ms
		var driver: RefCounted = owner._typed
		var api := multiplayer
		var peer := api.multiplayer_peer
		var authority := api.is_server()
		driver.on_tick(delta, tick)
		# A catch-up loop can commit several expensive ticks before the engine's
		# next frame poll. Service native ACKs between complete transactions;
		# SceneMultiplayer still owns application-packet dispatch. A callback may
		# have stopped or replaced the session, so never poll its retired peer.
		if authority and is_instance_valid(owner) and _ms == owner and owner._typed == driver \
				and not driver._stopped and not driver._committing \
				and multiplayer == api and api.multiplayer_peer == peer and peer != null \
				and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
			if peer is MultiplayerPeerExtension and peer.has_method("_service_native_transports"):
				peer.call("_service_native_transports")
			else: peer.poll()
		return
	if multiplayer.is_server():
		var perf_tick := ServerPerf.begin()
		# Only the authority simulates movement. Each map's state goes to that
		# map's members only, tagged with the map's epoch (design section 4), and
		# each member's batch holds the entities it sees, each with the member's
		# view period (move_sync/README.md, "Area of interest").
		var states: Dictionary[String, Dictionary] = {}
		# Rollback diagnoses before its loop and remembers after resimulation.
		# With server entities this publisher also runs in rollback mode, after
		# netfox has mutated Character data but before that baseline is renewed.
		if _ms.mode() == "snapshot": _ms.check_external_data_writes()
		for entity in _ms.entities():
			if entity.kind != &"character" or _ms.mode() != "snapshot": continue
			var node: Node = entity.node
			var input := node.get_node_or_null(^"Input")
			if input != null and (_ms.can_simulate(entity.peer_id) if _ms.has_method("can_simulate") else _ms.is_peer_admitted(entity.peer_id)):
				_ms.apply_pending_data_writes(entity.peer_id, node)
				_ms._dispatch_move_tick(node, delta, input.values(), tick)
			if _snapshot_interval_us == 0:
				if not states.has(entity.map_name): states[entity.map_name] = {}
				states[entity.map_name][entity.peer_id] = _ms.read_state(node)
		# Server bodies run exactly once after Character simulation, outside rollback.
		for entity in _ms.entities():
			if entity.kind == &"character": continue
			entity.node.call("_server_tick", delta)
			if _snapshot_interval_us == 0:
				if not states.has(entity.map_name): states[entity.map_name] = {}
				states[entity.map_name][entity.peer_id] = _ms.read_state(entity.node)
		if _ms.mode() == "snapshot": _ms.remember_data()
		if _snapshot_interval_us > 0:
			_latest_snapshot_tick = tick
		else:
			_publish_snapshot(states, tick)
		ServerPerf.elapsed(&"authority_tick_ms", perf_tick)
	elif _ms.mode() == "snapshot":
		# Clients submit input for their own entity's generation only; with no
		# entity (between maps) there is nothing to submit.
		var generation: int = _ms.entity_generation(_ms.mine)
		if generation <= 0:
			_input_gate.reset()
			return
		var input: Dictionary = _ms.pending_input().duplicate(true)
		_input_sequence += 1
		var sequence := _input_sequence
		if not _deduplicate_input or _input_gate.should_send(generation, input, Time.get_ticks_usec(), _prediction_enabled):
			_rpc_input.rpc_id(1, generation, sequence, input)
		if _prediction_enabled:
			_predict_local_tick(delta, tick, generation, sequence, input)


## Capture current entities after the runtime closes its simulation/AOI loop.
## Pending states are replaceable; reliable room/action events are not touched.
func _flush_latest_snapshot() -> void:
	if not _receiving or _snapshot_interval_us <= 0 or _latest_snapshot_tick < 0 or not _rpc_ready() or not multiplayer.is_server(): return
	var now := Time.get_ticks_usec()
	if _last_snapshot_send_us >= 0 and now - _last_snapshot_send_us < _snapshot_interval_us: return
	var tick := _latest_snapshot_tick
	_latest_snapshot_tick = -1
	_last_snapshot_send_us = now
	var perf_capture := ServerPerf.begin()
	var states: Dictionary[String, Dictionary] = {}
	for entity in _ms.entities():
		if not states.has(entity.map_name): states[entity.map_name] = {}
		states[entity.map_name][entity.peer_id] = _ms.read_state(entity.node)
	ServerPerf.elapsed(&"snapshot_capture_ms", perf_capture)
	_publish_snapshot(states, tick)


func _publish_snapshot(states: Dictionary[String, Dictionary], tick: int) -> void:
	var perf_publish := ServerPerf.begin()
	for map_name: String in states:
		var epoch: int = _ms.map_epoch(map_name)
		var map_states: Dictionary = states[map_name]
		for member: int in _ms.map_audience(map_name):
			var perf_prepare := ServerPerf.begin()
			var batch := {}
			for entity_peer: int in _ms.visible_entities(member):
				if not map_states.has(entity_peer):
					continue
				var period: int = _ms.view_period(member, entity_peer)
				if period < 0:
					continue
				var entry: Dictionary = (map_states[entity_peer] as Dictionary).duplicate()
				entry[PERIOD_FIELD] = period
				# Only the receiving client predicts its own entity. Sending this
				# acknowledgement for every visible entity wastes bandwidth and is
				# never consumed by the client.
				if entity_peer == member:
					var generation := int(entry.get("generation", 0))
					entry[INPUT_ACK_FIELD] = int(_last_input_sequence.get(generation, -1))
				batch[entity_peer] = entry
			ServerPerf.elapsed(&"snapshot_recipient_prepare_ms", perf_prepare)
			_send_state(member, epoch, tick, batch)
	ServerPerf.elapsed(&"snapshot_publish_ms", perf_publish)


func presentation_tick() -> float:
	# Before the first render sample, reliable actions must remain queued too.
	return _presentation_clock.tick if is_finite(_presentation_clock.tick) else -INF


## Latest authoritative tick accepted into the snapshot buffer, or -1 before the
## first snapshot. Used by session health, not by interpolation.
func authority_tick() -> int:
	return -1 if _buffer == null or _buffer.is_empty() else _buffer.latest_tick()

func _has_fresh_snapshot(map_epoch: int, max_age_ms: int) -> bool:
	return map_epoch > 0 and _last_received_snapshot_epoch == map_epoch and _last_received_snapshot_ms >= 0 \
		and Time.get_ticks_msec() - _last_received_snapshot_ms < max_age_ms

func _observe_snapshot(map_epoch: int, tick: int, received_at_ms: int) -> void:
	_last_received_snapshot_epoch = map_epoch
	_last_received_snapshot_ms = received_at_ms
	# The wire contract has no server timestamp. Snapshot age is unavailable.
	snapshot_observed.emit(tick, int(NetworkTime.tick), -1.0, received_at_ms)


func _process(d: float) -> void:
	_health._poll(_ms, self)
	if _receiving and _buffer != null:
		_packets.prune(Time.get_ticks_msec(), _buffer.latest_tick())
	if _ms != null and _ms._typed != null:
		if _rpc_ready() and not multiplayer.is_server(): _update_ping(d)
		return
	# Godot caps frame delta after a suspended tab or a stalled render thread.
	# NetworkTime resumes in real time, so counting only d would strand reliable
	# actions behind the cursor while movement already samples the newest pose.
	var now_usec := Time.get_ticks_usec()
	var elapsed := float(maxi(0, now_usec - _last_process_usec)) / 1000000.0 if _last_process_usec > 0 else d
	_last_process_usec = now_usec
	if not _rpc_ready():
		return
	if multiplayer.is_server() or _buffer == null or not _buffer.is_configured():
		return
	_update_ping(d)

	# Advance once per frame. Every entity and reliable action reads this cursor;
	# a changed RTT must not rewind movement or seek an animation backwards.
	var target: float = _buffer.target_tick(float(NetworkTime.tick), NetworkTime.tick_factor, _rtt_ms)
	if not is_finite(_presentation_clock.tick):
		if _buffer.is_empty():
			return
		# A late join can receive authority state before NetworkTime converges.
		# Initialize in the authority's epoch, never from a temporary local tick 0.
		target = float(_buffer.latest_tick()) - _buffer.interpolation_delay_ticks(_rtt_ms)
	# A large synchronized-clock correction can arrive after the stalled frame.
	# Recover from accepted snapshots, never from an unconfirmed local time jump.
	# Interpolated poses and reliable Character state share the recovered cursor.
	var recovered := false
	if not _buffer.is_empty():
		var authority_target: float = float(_buffer.latest_tick()) - _buffer.interpolation_delay_ticks(_rtt_ms)
		var previous_cursor := _presentation_clock.tick
		recovered = _presentation_clock.recover_forward(
			authority_target, PRESENTATION_RECOVERY_LAG_SECONDS * _buffer.tick_rate)
		if recovered:
			SdkLog.info("sync", "presentation_recovered authority=%s local=%s target=%s before=%s after=%s extra_budget_ms=%s" % [
				_buffer.latest_tick(), NetworkTime.tick, target, previous_cursor, _presentation_clock.tick,
				PRESENTATION_RECOVERY_LAG_SECONDS * 1000.0])
	var render_tick: float = _presentation_clock.tick if recovered else _presentation_clock.advance(
		target, elapsed * _buffer.tick_rate)
	if not _buffer.is_empty():
		render_target_observed.emit(float(_buffer.latest_tick()), render_tick)
	_ms.check_external_data_writes()
	for entity in _ms.entities():
		if entity.kind == &"character" and _ms.mode() != "snapshot": continue
		# The local Character is rendered from its predicted state. Remote
		# characters keep using the authoritative interpolation buffer.
		if _prediction_enabled and entity.node == _ms.mine:
			continue
		var sampled: Dictionary = _buffer.sample(entity.peer_id, render_tick, {})
		apply_state_sample(entity.node, sampled)
	# Rebuild the debug baseline from live entities, which also forgets despawned ones.
	_ms.remember_data()


## Apply a sampled state only to the exact entity generation it belongs to.
## The buffer already prevents interpolation across two generations, but that
## alone is insufficient: while its history contains only an old generation,
## it can still return an old pose for a newly spawned node that reused the ID.
func apply_state_sample(node: Node, sampled: Dictionary) -> bool:
	if node == null or not is_instance_valid(node):
		return false
	var live_generation: int = _ms.entity_generation(node)
	var sampled_generation := int(sampled.get("generation", 0))
	var observed_peer := int(node.get_meta(&"_gamewave_move_sync_peer", 0))
	if live_generation <= 0 or sampled_generation != live_generation:
		_health._apply(observed_peer, authority_tick(), sampled_generation, int(sampled.get(PERIOD_FIELD, -1)), "generation_mismatch")
		return false
	# On a client, only within the entity's current view: before its view_begin
	# the period is -1, and a sample of an earlier view never applies. The
	# authority simulates and has no views.
	if not multiplayer.is_server():
		var peer_id := int(node.get_meta(&"_gamewave_move_sync_peer", 0))
		var live_period: int = _ms.entity_period(peer_id)
		if live_period < 0 or int(sampled.get(PERIOD_FIELD, -1)) != live_period:
			_health._apply(observed_peer, authority_tick(), sampled_generation, int(sampled.get(PERIOD_FIELD, -1)), "view_period_mismatch")
			return false
	var applied := false
	# Apply every declared state property so both drivers preserve the same state.
	# The buffer selects interpolation by property and 2D/3D type, retains finite
	# non-decomposable transforms and drops non-finite fields before this write.
	for prop: String in _ms.state_props(node):
		if sampled.has(prop):
			node.set_indexed(prop, sampled[prop])
			applied = true
	# Movement data is not interpolated: the buffer returns the following
	# sample's values, checked against the declared types before the write.
	_ms.apply_data(node, sampled)
	_health._apply(observed_peer, authority_tick(), sampled_generation, int(sampled.get(PERIOD_FIELD, -1)), "applied" if applied else "no_state_property")
	return applied


func _predict_local_tick(delta: float, tick: int, generation: int, sequence: int, input: Dictionary) -> void:
	var node: Variant = _ms.mine
	if node == null or not is_instance_valid(node):
		_reset_prediction_tracking()
		return
	var epoch: int = int(_ms.current_map_epoch())
	if generation != _prediction_generation or epoch != _prediction_map_epoch:
		_begin_prediction(generation, epoch, int(node.get_meta(&"_gamewave_move_sync_peer", 0)))
	if tick < _predicted_tick:
		# A synchronized clock can correct backwards. Re-anchor the tick cursor but
		# retain unacknowledged inputs: reconciliation is ordered by sequence.
		_predicted_tick = tick - 1
	if tick == _predicted_tick:
		return
	_predicted_tick = tick
	# A closed gameplay gate freezes the authority too. Simulating here would
	# move the local Character on its last input while the server stands still.
	_prediction_gate_open = _can_predict()
	if not _prediction_gate_open:
		_prediction_history.clear()
		return
	_prediction_history.append({
		"tick": tick,
		"sequence": sequence,
		"delta": delta,
		"input": input.duplicate(true),
	})
	while _prediction_history.size() > _prediction_history_limit:
		_prediction_history.pop_front()
	node.call("_move_tick", delta, input)
	_ms.remember_data_for(node)


func _reconcile_local_prediction(authority_tick: int) -> void:
	if not _prediction_enabled or multiplayer.is_server():
		return
	var node: Variant = _ms.mine
	if node == null or not is_instance_valid(node):
		_reset_prediction_tracking()
		return
	var generation: int = int(_ms.entity_generation(node))
	if generation <= 0:
		return
	if generation != _prediction_generation or _ms.current_map_epoch() != _prediction_map_epoch:
		_begin_prediction(generation, _ms.current_map_epoch(), int(node.get_meta(&"_gamewave_move_sync_peer", 0)))
	var frame: Dictionary = _buffer.frame_at_or_before(_prediction_peer_id, authority_tick)
	if frame.is_empty():
		return
	var frame_tick := int(frame.get("tick", -1))
	if frame_tick <= _last_reconciled_tick:
		return
	var authoritative: Dictionary = frame.get("state", {})
	if int(authoritative.get("generation", 0)) != generation:
		return
	# A server that does not publish an input acknowledgement cannot safely
	# reconcile prediction. Fail closed to authoritative Snapshot rendering.
	if not authoritative.has(INPUT_ACK_FIELD):
		if not _warned_missing_input_ack:
			_warned_missing_input_ack = true
			SdkLog.warn("sync", "[move_sync] Snapshot prediction disabled: server does not publish input_ack")
		_prediction_enabled = false
		_reset_prediction_tracking()
		return
	var raw_ack: Variant = authoritative[INPUT_ACK_FIELD]
	if typeof(raw_ack) != TYPE_INT or raw_ack < -1 or raw_ack >= MAX_INPUT_SEQUENCE:
		return
	var acknowledged_sequence: int = raw_ack
	var position_before: Variant = _node_position(node)
	if not apply_state_sample(node, authoritative):
		return
	_last_reconciled_tick = frame_tick
	var replay: Array[Dictionary] = []
	for record: Dictionary in _prediction_history:
		if int(record.get("sequence", -1)) > acknowledged_sequence:
			replay.append(record)
	_prediction_history = replay
	# While the gate is closed the authoritative frame is the whole truth:
	# replaying pending inputs would move the Character away from it again.
	_prediction_gate_open = _can_predict()
	if not _prediction_gate_open:
		_prediction_history.clear()
	var replay_started_us := Time.get_ticks_usec()
	for record: Dictionary in _prediction_history:
		node.call("_move_tick", float(record.get("delta", 0.0)), (record.get("input", {}) as Dictionary).duplicate(true))
	var replay_duration_us := Time.get_ticks_usec() - replay_started_us
	_ms.remember_data_for(node)
	_emit_prediction_correction(position_before, node)
	if not _prediction_history.is_empty():
		prediction_replayed.emit(_prediction_history.size())
		prediction_replay_measured.emit(replay_duration_us)


## The same gate the authority and the rollback driver apply to simulation.
func _can_predict() -> bool:
	return not _ms.has_method("can_simulate") or bool(_ms.can_simulate(_prediction_peer_id))


func _node_position(node: Node) -> Variant:
	if node is Node3D:
		return node.global_position
	if node is Node2D:
		return node.global_position
	return null


func _emit_prediction_correction(position_before: Variant, node: Node) -> void:
	var position_after: Variant = _node_position(node)
	if position_before == null or position_after == null or typeof(position_before) != typeof(position_after):
		return
	var error: float = (position_after - position_before).length()
	if is_finite(error) and error > 0.000001:
		prediction_corrected.emit(error)




func _begin_prediction(generation: int, epoch: int, peer_id: int) -> void:
	_prediction_gate_open = false
	_prediction_generation = generation
	_prediction_map_epoch = epoch
	_prediction_peer_id = peer_id
	_predicted_tick = -1
	_last_reconciled_tick = -1
	_prediction_history.clear()


func _reset_prediction_tracking() -> void:
	_prediction_gate_open = false
	_prediction_generation = 0
	_prediction_map_epoch = 0
	_prediction_peer_id = 0
	_predicted_tick = -1
	_last_reconciled_tick = -1
	_prediction_history.clear()


## Called by runtime.stop(). Disconnect ticks to prevent duplicate simulation
## and callbacks into retired instances after a restart.
func stop() -> void:
	_health._poll(_ms, self, true)
	_health._stop()
	_clock_recovery.stop()
	_receiving = false
	_input_gate.reset()
	_latest_snapshot_tick = -1
	_last_snapshot_send_us = -1
	_last_received_snapshot_ms = -1
	if NetworkTime.after_tick_loop.is_connected(_flush_latest_snapshot):
		NetworkTime.after_tick_loop.disconnect(_flush_latest_snapshot)
	_packets.clear()
	_pending_ping_nonce = 0
	_presentation_clock.reset()
	_last_process_usec = 0
	if NetworkTime.on_tick.is_connected(_on_tick): NetworkTime.on_tick.disconnect(_on_tick)
	if NetworkTime.after_tick.is_connected(_queue_server_tick):
		NetworkTime.after_tick.disconnect(_queue_server_tick)
	_server_ticks.clear()
	set_process(false)
	if _buffer != null:
		_buffer.clear()
	_last_input_sequence.clear()
	_invalid_input_reported.clear()
	_reset_prediction_tracking()


func _exit_tree() -> void:
	stop()


func rtt_ms() -> float:
	return _rtt_ms


# Both endpoints construct this node at /root/MoveSync/Snapshot, which stays for
# the whole session, so a late packet always has a receiver.

## Ordered unreliable state: stale retransmissions are unnecessary, and the
## buffer requires increasing ticks.
@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_state(map_epoch: int, tick: int, states: Dictionary) -> void:
	accept_state(map_epoch, tick, states)


func _send_state(member: int, map_epoch: int, tick: int, states: Dictionary) -> void:
	var perf_serialize := ServerPerf.begin()
	var raw := var_to_bytes(states)
	ServerPerf.elapsed(&"snapshot_serialize_ms", perf_serialize)
	var perf_size := ServerPerf.begin()
	var argument_size := Packets.argument_size(map_epoch, tick, raw)
	ServerPerf.elapsed(&"snapshot_size_check_ms", perf_size)
	if argument_size <= Packets.MAX_ARGUMENT_BYTES:
		var perf_send := ServerPerf.begin()
		var send_error: Error = rpc_id(member, &"_rpc_state", map_epoch, tick, states)
		_health._send(member, map_epoch, tick, states, send_error)
		ServerPerf.elapsed(&"snapshot_rpc_send_ms", perf_send)
		return
	var encoded := Packets.encode_raw(raw)
	if encoded.is_empty():
		_health._send(member, map_epoch, tick, states, ERR_OUT_OF_MEMORY, "frame_limit_rejected")
		if not _oversized_reported:
			_oversized_reported = true
			SdkLog.error("sync", "[move_sync] Snapshot exceeds the bounded frame limit (2 MiB decoded, %d bytes encoded); reduce declared movement state or map audience" % Packets.MAX_ENCODED_BYTES)
		return
	var perf_send := ServerPerf.begin()
	var count := ceili(float(encoded.size()) / Packets.PIECE_BYTES)
	var first_send_error: Error = OK
	for index: int in range(count):
		var piece := encoded.slice(index * Packets.PIECE_BYTES,
			mini((index + 1) * Packets.PIECE_BYTES, encoded.size()))
		var send_error: Error = rpc_id(member, &"_rpc_state_piece", map_epoch, tick, index, count, piece)
		if first_send_error == OK and send_error != OK: first_send_error = send_error
	_health._send(member, map_epoch, tick, states, first_send_error, "rpc_piece_submit")
	ServerPerf.elapsed(&"snapshot_rpc_send_ms", perf_send)


## Pieces must be unordered: receiving a later piece first must not cause ENet
## to discard the earlier piece. Publication still requires increasing ticks.
@rpc("authority", "call_remote", "unreliable")
func _rpc_state_piece(map_epoch: int, tick: int, index: int, count: int,
		payload: PackedByteArray) -> void:
	accept_piece(map_epoch, tick, index, count, payload)


func accept_piece(map_epoch: int, tick: int, index: int, count: int,
		payload: PackedByteArray) -> bool:
	if not _receiving or _buffer == null or map_epoch <= 0 or map_epoch != _ms.current_map_epoch():
		_health._receive(map_epoch, tick, {}, "piece_map_or_receiver_rejected")
		return false
	var states: Variant = _packets.accept(map_epoch, tick, index, count, payload,
		Time.get_ticks_msec(), _buffer.latest_tick())
	if not states is Dictionary: _health._receive(map_epoch, tick, {}, "piece_pending_or_rejected")
	return accept_state(map_epoch, tick, states) if states is Dictionary else false


## A batch for any map other than the local player's current one is dropped
## before it touches the buffer; entries are still checked by generation when
## sampled (apply_state_sample).
func accept_state(map_epoch: int, tick: int, states: Dictionary) -> bool:
	if not _receiving or _buffer == null or map_epoch <= 0 or map_epoch != _ms.current_map_epoch():
		_health._receive(map_epoch, tick, states, "not_receiving_or_map_epoch_mismatch")
		return false
	var received_at_ms := Time.get_ticks_msec()
	var accepted: bool = _buffer.push(tick, states)
	_health._receive(map_epoch, tick, states, "accepted" if accepted else "buffer_rejected")
	if accepted:
		# Only an ordered snapshot in the current map may anchor server time.
		# This repairs the scheduler, not just the presentation cursor; it does
		# not acknowledge inputs or manufacture authoritative state.
		if not multiplayer.is_server(): _clock_recovery.observe_authority(tick)
		_packets.prune(received_at_ms, tick)
		_observe_snapshot(map_epoch, tick, received_at_ms)
		if _prediction_enabled and not multiplayer.is_server():
			_reconcile_local_prediction(tick)
	return accepted

## Unreliable input: the server does not need late retransmissions.
@rpc("any_peer", "call_remote", "unreliable")
func _rpc_input(generation: int, sequence: int, values: Dictionary) -> void:
	var perf_input := ServerPerf.begin()
	var accepted := apply_input_from_peer(multiplayer.get_remote_sender_id(), generation, sequence, values)
	ServerPerf.elapsed(&"input_handler_ms", perf_input)
	ServerPerf.sample(&"input_accepted", 1.0 if accepted else 0.0)

## Kept separate from the RPC wrapper so the admission boundary can be tested
## deterministically without forging SceneMultiplayer's remote sender id.
## Input applies only to the sender's live entity of exactly that generation.
func apply_input_from_peer(peer_id: int, generation: int, sequence: int, values: Dictionary) -> bool:
	if not _receiving or not multiplayer.is_server() or not _ms.is_peer_admitted(peer_id) or (_ms.has_method("can_simulate") and not _ms.can_simulate(peer_id)):
		return false
	var node: Node = _ms.of(peer_id)
	if node == null or not is_instance_valid(node) or generation <= 0 \
			or _ms.entity_generation(node) != generation:
		return false
	if sequence < 0 or sequence >= MAX_INPUT_SEQUENCE or sequence <= int(_last_input_sequence.get(generation, -1)):
		return false
	var input := node.get_node_or_null(^"Input")
	if input != null and input.apply(values):
		_last_input_sequence[generation] = sequence
		return true
	if input != null and not _invalid_input_reported.has(peer_id):
		_invalid_input_reported[peer_id] = true
		SdkLog.warn("sync", "[move_sync] rejected invalid input from peer %d: %s"
			% [peer_id, input.last_validation_error()])
	return false


func forget_entity(peer_id: int, generation: int) -> void:
	_health._forget(peer_id)
	_last_input_sequence.erase(generation)
	_invalid_input_reported.erase(peer_id)
	if peer_id == _prediction_peer_id and generation == _prediction_generation:
		_reset_prediction_tracking()


## A transfer to another map: nothing buffered for the previous map may be
## sampled again.
func clear_buffer() -> void:
	_clock_recovery.leave_map()
	_packets.clear()
	if _buffer != null:
		_buffer.clear()
	_reset_prediction_tracking()

@rpc("any_peer", "call_remote", "unreliable")
func _rpc_ping(nonce: int) -> void:
	if not multiplayer.is_server() or nonce <= 0:
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender > 1:
		_rpc_pong.rpc_id(sender, nonce)

@rpc("any_peer", "call_remote", "unreliable")
func _rpc_pong(nonce: int) -> void:
	if not multiplayer.is_server():
		_accept_pong(nonce, multiplayer.get_remote_sender_id(), Time.get_ticks_msec())

## Keep the correlation check separate from the RPC sender lookup so delayed,
## duplicate and foreign replies can be replayed deterministically in tests.
func _accept_pong(nonce: int, sender: int, now_ms: int) -> bool:
	if sender != 1 or nonce <= 0 or nonce != _pending_ping_nonce or now_ms < _ping_stamp:
		return false
	_rtt_ms = float(now_ms - _ping_stamp)
	_accepted_pongs += 1
	_health._pong(now_ms)
	_pending_ping_nonce = 0
	return true


func _update_ping(d: float) -> void:
	_ping_clock += d
	if _ping_clock >= PING_INTERVAL:
		_ping_clock = 0.0
		# A process-wide monotonic nonce also fences a late pong after this node
		# is replaced at the same RPC path.
		_ping_nonce = maxi(_ping_nonce + 1, Time.get_ticks_usec())
		_pending_ping_nonce = _ping_nonce
		_ping_stamp = Time.get_ticks_msec()
		_rpc_ping.rpc_id(1, _pending_ping_nonce)


func _monitoring_sync_clock(clock: RefCounted) -> void:
	clock.prediction_enabled = _prediction_enabled
	clock.prediction_status = "no_authority"
	if not _receiving or _buffer == null: return
	var node: Variant = _ms.mine
	if not is_instance_valid(node) or node.is_queued_for_deletion():
		clock.authority_tick = authority_tick()
		clock.prediction_status = "no_owner"
		return
	var epoch: int = _ms.current_map_epoch()
	var generation: int = _ms.entity_generation(node)
	var peer_id := int(node.get_meta(&"_gamewave_move_sync_peer", 0))
	if int(node.get_meta(&"_gamewave_move_sync_map_epoch", 0)) != epoch: return
	var frame: Dictionary = _buffer.frame_at_or_before(peer_id, _buffer.latest_tick())
	if frame.is_empty() or int(frame.state.get("generation", 0)) != generation: return
	clock.authority_tick = int(frame.tick)
	clock.prediction_status = "not_ready"
	if _prediction_enabled and _prediction_generation == generation and _prediction_map_epoch == epoch \
			and _prediction_peer_id == peer_id and _last_reconciled_tick >= 0 and _prediction_gate_open:
		clock.predicted_tick = _predicted_tick
