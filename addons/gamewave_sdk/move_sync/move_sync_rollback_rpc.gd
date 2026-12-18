extends Node
## Keep rollback RPC endpoints alive when an individual character despawns.
## Entity generations make late packets harmless even after a peer id is reused.
##
## On the authority, every message for an entity goes only to the entity's
## observers: the members of its map (move_sync/README.md, "Area of interest")
## narrowed by AOI (move_sync/README.md, "Area of interest"). netfox's broadcast and
## exclusion targets are expanded against that list instead of every connected
## peer, and each packet carries the receiver's view period.
##
## Input health: the authority acknowledges, per entity incarnation, the newest
## input tick it handed to netfox. Input that netfox would reject whole (older
## than the rollback history) is dropped here with one sampled WARN record. The
## owner measures how long its sent input has gone without an advancing
## acknowledgement; GameSession turns that age into STALLED with reason `input`.

const ClockRecovery := preload("move_sync_clock_recovery.gd")
const SdkLog := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")
const InputAck := preload("res://addons/gamewave_sdk/transport/webrtc_input_ack.gd")
## Interval between authority input acknowledgements to each owner.
const INPUT_ACK_INTERVAL_MSEC := 200
## Minimum interval between sampled rejection records for one entity.
const INPUT_REJECT_WARNING_MSEC := 5000

var _entities: Dictionary = {}
var _runtime: Node = null
var _stopped := false
var _next_input_ack_msec := 0
## Client-side watch of this peer's own input. One incarnation at a time; a new
## entity generation starts a fresh window, and older acknowledgements are ignored.
var _own_input := OwnInputWatch.new()

## Internal client record of the owner's sent input and its acknowledgements.
class OwnInputWatch extends RefCounted:
	## Internal entity id of the watched own entity, or 0 before the first send.
	var id := 0
	## Internal generation of the watched own entity.
	var generation := 0
	## Internal newest input tick handed to the transport for the authority.
	var sent_tick := -1
	## Internal newest input tick the authority acknowledged.
	var ack_tick := -1
	## Internal first successful send time of this incarnation, in milliseconds.
	var first_send_msec := 0
	## Internal time of the last advancing acknowledgement or health reset.
	var progress_msec := 0
## Typed owns the clock adapter when present, Snapshot owns it in snapshot mode;
## an untyped native rollback session owns it here. The Snapshot driver is not
## always created in rollback mode, so it cannot own this one.
var _clock_recovery := ClockRecovery.new()

func setup(runtime: Node) -> void:
	_runtime = runtime
	if runtime != null and runtime.get("_typed") == null and is_inside_tree():
		if _clock_recovery.start(get_tree()) != OK:
			SdkLog.error("sync", "[move_sync] rollback clock recovery could not bind NetworkTime")

func register_entity(id: int, generation: int, transmitter: Node, spawn_tick: int = 0) -> void:
	if _stopped: return
	_entities[id] = {"generation": generation, "transmitter": weakref(transmitter), "spawn_tick": spawn_tick,
		"input_tick": -1, "acked_tick": -1, "reject_warning_msec": 0}

func forget_entity(id: int) -> void:
	_entities.erase(id)

func stop() -> void:
	_stopped = true
	_entities.clear()
	_own_input = OwnInputWatch.new()
	_clock_recovery.stop()

## Internal health input for the owner: milliseconds its sent input has waited
## without an advancing authority acknowledgement, or -1 without an active watch
## (no input sent yet, everything acknowledged, or the watched entity retired).
func input_progress_age(now: int) -> int:
	var watch := _own_input
	if _stopped or watch.id == 0 or watch.first_send_msec == 0 or watch.sent_tick <= watch.ack_tick:
		return -1
	if _entities.get(watch.id, {}).get("generation", 0) != watch.generation:
		return -1
	return maxi(0, now - maxi(watch.first_send_msec, watch.progress_msec))

## Internal: a legitimate pause starts a fresh watch window.
func reset_input_health(now: int) -> void:
	_own_input.progress_msec = now

## Internal diagnostics sampled on a health transition. Contains no input values.
func input_diagnostics() -> Dictionary:
	var watch := _own_input
	var time := get_node_or_null(^"/root/NetworkTime")
	return {"local_tick": int(time.tick) if time != null else -1,
		"entity_id": watch.id, "entity_generation": watch.generation,
		"sent_input_tick": watch.sent_tick, "ack_input_tick": watch.ack_tick}

## netfox applies none of a redundant input packet whose newest tick precedes
## the rollback history; -1 when the rollback singleton is absent.
func _history_start() -> int:
	var rollback := get_node_or_null(^"/root/NetworkRollback")
	return int(rollback.history_start) if rollback != null else -1

func _note_own_input_sent(id: int, generation: int, tick: int) -> void:
	var watch := _own_input
	if watch.id != id or watch.generation != generation:
		watch = OwnInputWatch.new()
		watch.id = id
		watch.generation = generation
		_own_input = watch
	watch.sent_tick = maxi(watch.sent_tick, tick)
	if watch.first_send_msec == 0:
		watch.first_send_msec = Time.get_ticks_msec()

## Authority: acknowledge each owner's newest delivered input tick at a bounded
## rate. Unchanged ticks are not resent; a lost acknowledgement is superseded by
## the next advancing one.
func _process(_delta: float) -> void:
	if _stopped or not multiplayer.has_multiplayer_peer():
		return
	var now := Time.get_ticks_msec()
	var peer := multiplayer.multiplayer_peer
	if not multiplayer.is_server():
		_receive_private_input_ack(peer, now)
		return
	if now < _next_input_ack_msec:
		return
	_next_input_ack_msec = now + INPUT_ACK_INTERVAL_MSEC
	var peers := multiplayer.get_peers()
	for id: int in _entities:
		var entry: Dictionary = _entities[id]
		var tick := int(entry.input_tick)
		if tick < 0 or tick <= int(entry.acked_tick) or id not in peers:
			continue
		entry.acked_tick = tick
		var generation := int(entry.generation)
		var backend: MultiplayerPeer = peer._delivery_backend(id) if peer is MultiTransportPeer else peer
		var endpoint := InputAck._for_peer(backend, id)
		if endpoint == null or not endpoint._send(generation, tick):
			_input_ack.rpc_id(id, id, generation, tick)

func _receive_private_input_ack(peer: MultiplayerPeer, now: int) -> void:
	if _own_input.sent_tick <= _own_input.ack_tick:
		return
	var endpoint := InputAck._for_peer(peer, 1)
	if endpoint == null:
		return
	endpoint._advertise(now)
	endpoint._receive(_accept_private_input_ack)

func _accept_private_input_ack(generation: int, tick: int) -> void:
	_accept_input_ack(multiplayer.get_unique_id(), generation, tick, Time.get_ticks_msec())

@rpc("authority", "unreliable", "call_remote")
func _input_ack(id: int, generation: int, tick: int) -> void:
	if multiplayer.get_remote_sender_id() != 1:
		return
	_accept_input_ack(id, generation, tick, Time.get_ticks_msec())

## Only an advancing acknowledgement for the watched incarnation refreshes the
## window; a late one from a previous generation, a repeat, or one naming a tick
## this owner never sent cannot hide a stall.
func _accept_input_ack(id: int, generation: int, tick: int, now: int) -> void:
	var watch := _own_input
	if _stopped or id != watch.id or generation <= 0 or generation != watch.generation:
		return
	if _entities.get(id, {}).get("generation", 0) != generation or tick <= watch.ack_tick \
			or tick > watch.sent_tick:
		return
	watch.ack_tick = tick
	watch.progress_msec = now

func _warn_input_rejected(id: int, entry: Dictionary, tick: int, history_start: int) -> void:
	var now := Time.get_ticks_msec()
	if now < int(entry.reject_warning_msec):
		return
	entry.reject_warning_msec = now + INPUT_REJECT_WARNING_MSEC
	var record := {}
	if _runtime != null and is_instance_valid(_runtime):
		var provider: Variant = _runtime.get("transfer_diagnostic_context")
		var context: Variant = provider.call() if provider is Callable and provider.is_valid() else null
		if context != null:
			record = context.to_wire()
	var time := get_node_or_null(^"/root/NetworkTime")
	record.merge({"event_name": "gamewave.input_rejected", "source_role": "server",
		"timestamp_ms": int(Time.get_unix_time_from_system() * 1000), "monotonic_ms": now,
		"peer_id": id, "entity_id": id, "entity_generation": int(entry.generation),
		"kind": "input", "reason": "clock_behind", "input_tick": tick,
		"history_start": history_start, "authority_tick": int(time.tick) if time != null else -1})
	SdkLog.event(GameWaveLog.Level.WARN, "sync", record)

## The remote members that may receive messages about entity `id`. Without a
## runtime (unit tests of the router alone) every connected peer is a member.
func _audience(id: int) -> Array[int]:
	if _runtime != null and is_instance_valid(_runtime):
		return _runtime.entity_audience(id)
	var out: Array[int] = []
	out.assign(multiplayer.get_peers())
	return out

## The view period of `peer` for entity `id` (move_sync/README.md, "Area of interest"). On
## the authority it is the pair's current period, 0 for the owner; on a client it
## is the period of its live entity. Without a runtime (tests of the router
## alone) every peer sees every entity with period 0.
func _period(peer: int, id: int) -> int:
	if _runtime == null or not is_instance_valid(_runtime):
		return 0
	if multiplayer.is_server():
		return _runtime.view_period(peer, id)
	return _runtime.entity_period(id)

func send(method: StringName, target: int, args: Array, id: int, generation: int) -> void:
	if _stopped or generation <= 0 or not multiplayer.has_multiplayer_peer():
		return
	if target > 0 and target not in multiplayer.get_peers():
		return
	if not multiplayer.is_server():
		if method == &"_submit_input" and target != 1:
			# A departed client's relayed RPC can arrive after its peer cache was
			# removed. Keep the wire sender stable (server 1), while authenticating
			# the input owner at the authority before forwarding to another client.
			_relay_input.rpc_id(1, target, id, generation, args[0], args[1])
			# The authority applies broadcast (0) and exclusion (< -1) relays itself.
			if target == 0 or target < -1:
				_note_own_input_sent(id, generation, int(args[0]))
			return
		# Input for the own entity, or an acknowledgement of a seen entity: the
		# client's period of that entity goes with it.
		var period := _period(multiplayer.get_unique_id(), id)
		if period < 0:
			return
		callv("rpc_id", [target, method, id, generation, period] + args)
		if method == &"_submit_input" and target == 1:
			_note_own_input_sent(id, generation, int(args[0]))
		return
	# Authority: broadcast (0) and exclusion (negative) targets cover the entity's
	# observers only; a positive target must be one. Each packet carries the
	# receiver's own period (move_sync/README.md, "Area of interest").
	if target > 0 and _runtime != null and is_instance_valid(_runtime):
		# netfox already names a target for each snapshot. Scanning every
		# observer again for each target makes routing cubic in population.
		# view_period also checks membership and entity liveness; the connected
		# peer check above supplies the remaining audience condition.
		var period: int = _runtime.view_period(target, id)
		if period >= 0:
			callv("rpc_id", [target, method, id, generation, period] + args)
		return
	var audience := _audience(id)
	for peer: int in audience:
		if target > 0 and peer != target:
			continue
		if target < 0 and peer == -target:
			continue
		var period := _period(peer, id)
		if period < 0:
			continue
		callv("rpc_id", [peer, method, id, generation, period] + args)

@rpc("any_peer", "unreliable", "call_remote")
func _relay_input(target: int, id: int, generation: int, tick: int, data: Array) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if is_instance_valid(_runtime) and _runtime.has_method("is_peer_admitted") and not _runtime.is_peer_admitted(sender): return
	if is_instance_valid(_runtime) and _runtime.has_method("can_simulate") and not _runtime.can_simulate(sender): return
	var entry: Dictionary = _entities.get(id, {})
	if sender != id or sender not in multiplayer.get_peers() \
			or target == sender or (target > 0 and target not in multiplayer.get_peers()) \
			or generation <= 0 or entry.get("generation", 0) != generation:
		return
	# Preserve netfox's target conventions, including optimized broadcast 0
	# and negative targets (broadcast excluding one peer).
	if target == 0 or (target < 0 and target != -1):
		# netfox's redundant decoder consumes the trailing format version.
		# Authority decoding must not mutate the packet forwarded to clients.
		_deliver(&"receive_input", id, generation, 0, [tick, data.duplicate(), sender])
	for peer: int in _audience(id):
		if peer == sender or (target > 0 and peer != target) or (target < 0 and peer == -target):
			continue
		var period := _period(peer, id)
		if period < 0:
			continue
		_forward_input.rpc_id(peer, id, generation, period, tick, data, sender)

@rpc("authority", "unreliable", "call_remote")
func _forward_input(id: int, generation: int, period: int, tick: int, data: Array, sender: int) -> void:
	if multiplayer.get_remote_sender_id() != 1 or sender != id:
		return
	_deliver(&"receive_input", id, generation, period, [tick, data, sender])

## Every message names entity, generation and view period. A client applies one
## only for its live entity of that generation in that period; the authority
## accepts an acknowledgement only for the sender's current period of a pair it
## still sees, before netfox writes it as a diff baseline.
func _deliver(method: StringName, id: int, generation: int, period: int, args: Array) -> void:
	var entry: Dictionary = _entities.get(id, {})
	if generation <= 0 or entry.get("generation", 0) != generation:
		return
	if _runtime != null and is_instance_valid(_runtime):
		if multiplayer.is_server():
			if method in [&"receive_input", &"_submit_input"]:
				if _runtime.has_method("is_peer_admitted") and not _runtime.is_peer_admitted(id): return
				if _runtime.has_method("can_simulate") and not _runtime.can_simulate(id): return
			if method in [&"_ack_full_state", &"_ack_diff_state", &"receive_full_state_request"]:
				var current: int = _runtime.view_period(multiplayer.get_remote_sender_id(), id)
				if current < 0 or current != period:
					return
		elif period < 0 or _runtime.entity_period(id) != period:
			return
	# Input for ticks before the entity existed belongs to no simulation of it
	# (design section 6).
	var is_input := method in [&"receive_input", &"_submit_input"]
	if is_input and int(args[0]) < int(entry.get("spawn_tick", 0)):
		return
	# netfox would reject every tick of this packet and log each one. Drop it
	# here instead, sample one structured record, and leave the acknowledgement
	# unchanged so the owner's input health can observe the outage.
	var authority_input := is_input and multiplayer.is_server()
	if authority_input:
		# Only the entity's owner submits its input: a direct packet names its
		# transport sender, a relayed one the owner `_relay_input` authenticated.
		# netfox decodes another sender's packet against that sender's (empty)
		# properties and applies nothing; it must not move the acknowledgement
		# cursor or produce a rejection record for the owner either.
		var submitter := int(args[2]) if method == &"receive_input" else multiplayer.get_remote_sender_id()
		if submitter != id:
			return
		var history_start := _history_start()
		if int(args[0]) < history_start:
			_warn_input_rejected(id, entry, int(args[0]), history_start)
			return
	if method == &"receive_full_state_request" and int(args[0]) < int(entry.get("spawn_tick", 0)):
		args = [-1, [], args[2]]
	if method == &"receive_full_state_request" and is_instance_valid(_runtime):
		# An observer may recover an inputless server entity. Carried input still
		# has the same admission/simulation gate as an ordinary input packet.
		if (_runtime.has_method("is_peer_admitted") and not _runtime.is_peer_admitted(id)) \
				or (_runtime.has_method("can_simulate") and not _runtime.can_simulate(id)):
			args = [-1, [], args[2]]
	var reference: WeakRef = entry.get("transmitter")
	var transmitter: Node = reference.get_ref() if reference != null else null
	if is_instance_valid(transmitter) and transmitter.is_inside_tree() \
			and not transmitter.is_queued_for_deletion():
		# SceneMultiplayer's remote sender remains available during this call;
		# netfox still validates property ownership against the original sender.
		transmitter.callv(method, args)
		if authority_input:
			entry.input_tick = maxi(int(entry.input_tick), int(args[0]))

@rpc("any_peer", "unreliable", "call_remote")
func _submit_input(id: int, generation: int, period: int, tick: int, data: Array) -> void:
	_deliver(&"_submit_input", id, generation, period, [tick, data])

@rpc("any_peer", "unreliable_ordered", "call_remote")
func _submit_full_state(id: int, generation: int, period: int, data: Array, tick: int) -> void:
	_deliver(&"_submit_full_state", id, generation, period, [data, tick])

@rpc("any_peer", "unreliable_ordered", "call_remote")
func _submit_diff_state(id: int, generation: int, period: int, data: PackedByteArray, tick: int, reference_tick: int) -> void:
	_deliver(&"_submit_diff_state", id, generation, period, [data, tick, reference_tick])

@rpc("any_peer", "reliable", "call_remote")
func _request_full_state(id: int, generation: int, period: int, input_tick: int, input_data: Array) -> void:
	if not multiplayer.is_server(): return
	_deliver(&"receive_full_state_request", id, generation, period,
		[input_tick, input_data, multiplayer.get_remote_sender_id()])

@rpc("authority", "reliable", "call_remote")
func _submit_recovery_state(id: int, generation: int, period: int, data: Array, tick: int) -> void:
	_deliver(&"_submit_full_state", id, generation, period, [data, tick])

@rpc("any_peer", "reliable", "call_remote")
func _ack_full_state(id: int, generation: int, period: int, tick: int) -> void:
	_deliver(&"_ack_full_state", id, generation, period, [tick])

@rpc("any_peer", "unreliable_ordered", "call_remote")
func _ack_diff_state(id: int, generation: int, period: int, tick: int) -> void:
	_deliver(&"_ack_diff_state", id, generation, period, [tick])
