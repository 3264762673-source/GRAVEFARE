extends Node
## Opt-in typed messages on the existing SceneMultiplayer byte channel.
## Old games neither subscribe nor emit these frames. No new RPC is addressed
## to a peer before capability negotiation; a legacy peer can ignore raw bytes.
const MAGIC := "GWTS1\n"
const BINARY_MAGIC := "GWTV2\n"
const ZSTD_MAGIC := "GWTZ3\n"
const RAW_MAGIC := "GWTR4\n"
const Packets := preload("typed_packets.gd")
const MAX_PACKET_BYTES := 24576
const BACKLOG_PROGRESS_INTERVAL_MS := 150
# An event lives for 120 authority ticks. Permit at most 20 extra ordered
# watermarks while its receipts are missing, independent of render frame rate.
const EVENT_PROGRESS_TICKS := 6
const NEGOTIATION_MS := 10000
const HELLO_INTERVAL_MS := 500
# This fixed revision describes the limits, codec and delivery guarantees, not
# an SDK/game/release equality gate. Any profile change requires negotiation.
# Keep the legacy lead6 token: newer authorities accept a superset (300 ticks),
# without changing encoding or what older authorities promise to accept.
const LEGACY_PROFILE := "state64-controls32-command16-event16-record16384-actions64-resolve8-expire30-queue256-admit64-output1024-waves4-events120x256-history120-lease8-lead6-json1-variant1-fastlz1-native-record1-batch32-channel0-max24576-viewnonce1-lifecycle32x128x16x5000-revision1-collisionbarrier1-actionknown1-eventvisit1-umtu1200-piece1134-pending4-window64-expire250-v1"
# Profile 4 retains input feedback and adds bounded unreliable recovery/ACKs.
# Profile 3 remains a preceding-peer contract. Keep the complete probe bounded.
const OLD_PROFILE := LEGACY_PROFILE + "-state-set3"
const PROFILE := "state64-controls32-command16-event16-record16384-actions64-resolve8-expire30-queue256-admit64-output1024-waves4-events120x256-history120-lease8-lead6-json1-variant1-fastlz1-native-record1-batch32-channel0-max24576-viewnonce1-lifecycle32x128x16x5000-revision1-collisionbarrier1-actionknown1-eventvisit1-mtu1-window32-expire1500-v3-state-set10-channel-codecs3-native-reliable2-compact-probe1"
const RecoveryLedger := preload("recovery_ledger.gd")
const PROBE_BYTES := 24000
const COMPACT_PROBE_BYTES := 32

# Internal semantic frontier, retained before encoding or reliable submission.
class LifecycleProgress extends RefCounted:
	var map_epoch: int
	var visit: int
	var revision: int
	var tick: int
	var sending := false

# Reserve one alternate until native submission. Count remaining sequence
# slots, not queued payloads: coalescing also consumes a sequence number.
class StateTurn extends RefCounted:
	var batch: int
	var slots: int
	var protect_until: int

# One scoped input report per recipient. Delivery owns the bytes and decides
# whether this batch is still eligible for replacement.
class TimingCarrier extends RefCounted:
	var batch: int
	var coverage: PackedByteArray
	var report: Dictionary
	var key_bytes: int
	var expires_ms: int

class Peer extends RefCounted:
	var nonce: String
	var diagnostic_id := ""
	var started_ms: int
	var negotiated: bool = false
	var welcome_retried := false
	var next_welcome_ms := 0
	var refused_ms := -1
	var refused: bool:
		get: return refused_ms >= 0
	var refusal_code := "SYNC_SCHEMA_MISMATCH"
	var state_sets: bool = false
	var latest_recovery := false
	var remote_birth_repair := false
	var state_turn: StateTurn
	var timing: TimingCarrier
	var character_offer: Callable
	var offer_expires_ms: int
	var profile := ""
	var progress: LifecycleProgress
	var next_progress_ms := 0
	var event_epoch := -1
	var event_visit := -1
	var event_until := -1
	var next_event_tick := -1

	func note_event(value: Dictionary) -> void:
		if not value.has_all(["map_epoch", "visit", "tick", "expires"]): return
		if value.map_epoch != event_epoch or value.visit != event_visit or value.tick > event_until:
			event_epoch = value.map_epoch
			event_visit = value.visit
			next_event_tick = value.tick + EVENT_PROGRESS_TICKS
			event_until = value.expires
		else:
			# Retransmitting the same event must not postpone the next watermark.
			event_until = maxi(event_until, value.expires)

	func event_progress_due() -> bool:
		return progress.map_epoch == event_epoch and progress.visit == event_visit \
			and progress.tick >= next_event_tick and progress.tick <= event_until

var _runtime: Node
var _api: SceneMultiplayer
var _catalog: SimulationCatalog
var _nonce := ""
var _diagnostic_id := ""
var _server_scope := ""
var _peers: Dictionary[int, Peer] = {}
var _last_hello := -1000
var _started_ms := 0
var _connected_ms := -1
var _client_peer: MultiplayerPeer
var _stopped := false
var _state_pipeline := preload("../monitoring/state_pipeline_metrics.gd").new()
var _client_ready := false
var _packets := Packets.new()
var _recovery_ledger := RecoveryLedger.new()
var _delivery: SessionTransport
const PacketBridge := preload("../transport/engine_packet_bridge.gd")
var _packet_bridge: RefCounted
var _channels: Dictionary[String, TransportChannel] = {}
# Only semantic correlation metadata; no transport payload cache or ACK state.
class RecoverySubmission extends RefCounted:
	var entries: Array = []
	var tick: int
	var view: String
	var map_epoch: int
	var visit: int
	var expires: int
var _recovery_submissions: Dictionary[int, Dictionary] = {}

class DeliveryScope extends RefCounted:
	var nonce: String
	var map_epoch: int
	var visit: int
	var periods: Dictionary[String, int]
	var encoded: PackedByteArray

var _delivery_scopes: Dictionary[int, DeliveryScope] = {}
var _window_requested := false
var _offered_profile := ""
var _client_latest := false
var _client_remote_birth_announced := false
var _last_recovery_staged := 0
var _trace_counts: Dictionary[String, int] = {}


func setup(runtime: Node, catalog: SimulationCatalog) -> Error:
	stop()
	_runtime = runtime
	_catalog = catalog
	_delivery = SessionTransport._ensure(runtime)
	if _delivery == null: return ERR_UNAVAILABLE
	_window_requested = _delivery.is_enabled()
	if _window_requested and not _delivery._transport_valid(): return ERR_INVALID_PARAMETER
	_offered_profile = ""
	_client_latest = false
	_client_remote_birth_announced = false
	if _window_requested:
		for stream: String in ["sdk.reliable", "sdk.state", "sdk.recovery", "sdk.controls", "sdk.installation"]:
			var policy := DeliveryPolicy.new()
			policy._pace_latest_snapshots = stream == "sdk.state"
			policy.mode = DeliveryPolicy.Mode.RELIABLE if stream == "sdk.reliable" else DeliveryPolicy.Mode.UNRELIABLE if stream == "sdk.controls" else DeliveryPolicy.Mode.WINDOW_ACK
			if stream != "sdk.reliable":
				policy.time_window_ms = int(ProjectSettings.get_setting("gamewave_sdk/delivery/state/time_window_ms", policy.time_window_ms))
				policy.batch_window = int(ProjectSettings.get_setting("gamewave_sdk/delivery/state/batch_window", policy.batch_window))
				policy.retry_ms = mini(policy.retry_ms, policy.time_window_ms)
			var channel := _delivery.register_channel(stream, policy)
			if channel == null:
				_unbind_channels()
				return _delivery.registration_error
			_channels[stream] = channel
			channel.received.connect(_receive_channel.bind(stream))
			channel.submitted.connect(_channel_submitted.bind(stream))
	_api = runtime.multiplayer as SceneMultiplayer
	if _api == null:
		_unbind_channels()
		return ERR_UNAVAILABLE
	if not _transport_supported(_api.multiplayer_peer):
		_unbind_channels()
		_api = null
		return ERR_UNAVAILABLE
	_stopped = false
	_server_scope = ""
	_last_hello = -1000
	set_process(true)
	_nonce = Crypto.new().generate_random_bytes(16).hex_encode()
	_diagnostic_id = _nonce.sha256_text()
	_started_ms = Time.get_ticks_msec()
	_trace_counts.clear()
	_trace(0, "setup")
	if _api.is_server(): _server_scope = _nonce
	if _window_requested and _api.is_server():
		_delivery._before_window_pump.connect(_flush_character_offer)
	_packet_bridge = PacketBridge.ensure(_api)
	_packet_bridge.unclaimed.connect(_receive)
	if not _api.is_server():
		_client_peer = _api.multiplayer_peer
		_api.connected_to_server.connect(_on_client_connected)
		_on_client_connected()
	return OK


func scope() -> String:
	return _server_scope


func is_ready(peer: int) -> bool:
	if _stopped: return false
	if peer == 1 and _api.is_server(): return true
	if not _api.is_server(): return _client_ready
	return _peers.has(peer) and _peers[peer].negotiated and not _peers[peer].refused


func _publication_paused(peer: int) -> bool:
	return is_instance_valid(_delivery) and _delivery._publication_paused(peer)


func _transport_recovering(peer: int) -> bool:
	return is_instance_valid(_delivery) and _delivery._transport_recovering(peer)


func _transport_route_bound_ms(peer: int) -> int:
	return _delivery._transport_route_bound_ms(peer) if is_instance_valid(_delivery) else -1


func _recovery_batch_window(_peer: int) -> int:
	return _channels["sdk.recovery"]._batch_window() if _channels.has("sdk.recovery") else 0


func _take_recovery_staged() -> int:
	var count := _last_recovery_staged
	_last_recovery_staged = 0
	return count


# Negotiated payload layout; legacy observers retain their original delivery.
func _uses_state_sets(peer: int) -> bool:
	if _api == null: return false
	if not _api.is_server(): return _client_ready
	return _peers.has(peer) and _peers[peer].negotiated and _peers[peer].state_sets


func _uses_latest_recovery(peer: int) -> bool:
	if _api == null or not _window_requested: return false
	if not _api.is_server(): return _client_ready and _client_latest
	return is_ready(peer) and _peers.has(peer) and _peers[peer].latest_recovery


func _uses_remote_birth_repair(peer: int) -> bool:
	if _api == null or not _window_requested: return false
	if not _api.is_server(): return _client_ready and _client_latest
	return is_ready(peer) and _peers.has(peer) and _peers[peer].latest_recovery and _peers[peer].remote_birth_repair


func wait_for_peer(peer: int) -> void:
	if peer == 1 or _peers.has(peer): return
	var entry := Peer.new()
	entry.started_ms = Time.get_ticks_msec()
	_peers[peer] = entry


func forget(peer: int) -> void:
	_state_pipeline.forget(peer)
	var metrics := SessionMetrics.instance()
	if metrics != null: metrics.monitoring().retire_stream("sdk_player:%d" % peer)
	_peers.erase(peer)
	for key: String in _trace_counts.keys():
		if key.begins_with(str(peer) + ":"): _trace_counts.erase(key)
	_delivery_scopes.erase(peer)
	_packets.forget(peer)
	_recovery_ledger.forget(peer)
	_recovery_submissions.erase(peer)
	if is_instance_valid(_delivery):
		for stream: String in ["sdk.state", "sdk.recovery", "sdk.controls", "sdk.installation"]: _channels[stream].cancel_pending(peer) if _channels.has(stream) else ERR_UNAVAILABLE


func recipient_scope(peer: int) -> String:
	if _api != null and not _api.is_server(): return _nonce if _client_ready else ""
	return _peers[peer].nonce if is_ready(peer) and _peers.has(peer) else ""


func stop() -> void:
	if _stopped: return
	_stopped = true
	if _api != null and _api.connected_to_server.is_connected(_on_client_connected):
		_api.connected_to_server.disconnect(_on_client_connected)
	_connected_ms = -1
	_client_peer = null
	if is_instance_valid(_delivery):
		for peer: int in _peers:
			for stream: String in ["sdk.state", "sdk.recovery", "sdk.controls", "sdk.installation"]: _channels[stream].cancel_pending(peer) if _channels.has(stream) else ERR_UNAVAILABLE
	_state_pipeline.clear()
	_peers.clear()
	_delivery_scopes.clear()
	_packets.clear()
	_recovery_ledger.clear()
	_recovery_submissions.clear()
	_unbind_channels()
	_client_ready = false
	_client_remote_birth_announced = false
	if _packet_bridge != null and _packet_bridge.unclaimed.is_connected(_receive):
		_packet_bridge.unclaimed.disconnect(_receive)
	_packet_bridge = null
	_api = null
	set_process(false)


func send(peer: int, kind: String, payload: Dictionary, reliable: bool = true) -> Error:
	if _api == null or not is_ready(peer): return ERR_UNAVAILABLE
	var target: Peer = _peers[peer] if _api.is_server() else null
	var receiver_nonce := target.nonce if target != null else _nonce
	if _window_requested and reliable and _api.is_server() \
			and not (kind == "state_set" and payload.get("baseline", false) and _uses_latest_recovery(peer)):
		if kind == "lifecycle_progress": return _stage_progress(peer, payload)
		# Every other native-reliable message is an ordering boundary. Never accept it
		# ahead of a pending frontier; genuine barrier congestion stays explicit.
		var pending_status := _flush_progress(peer)
		if pending_status != OK: return pending_status
	var collector := SessionMetrics.instance()
	if collector != null and not _api.is_server(): collector._bind_sync_connection(_diagnostic_id)
	var status := _write(peer, {"type": kind, "run": _server_scope, "recipient": receiver_nonce,
		"data": payload}, reliable)
	# An intentionally skipped snapshot made no transport attempt.
	if status == ERR_SKIP: return status
	if status == OK and kind == "event" and reliable and _window_requested and target != null and _peers.get(peer) == target:
		target.note_event(payload)
	var metrics := SessionMetrics.instance()
	if metrics != null and is_instance_valid(_runtime) and _api != null and _api.is_server() and kind in ["state", "state_set"]:
		if _peers.has(peer):
			metrics.monitoring()._lag.bind("sdk_player:%d" % peer, _peers[peer].diagnostic_id,
				int(payload.get("map_epoch", _runtime.current_map_epoch())))
		metrics.monitoring().record_stream_sent("sdk_player:%d" % peer, int(payload.get("tick", -1)),
			int(payload.get("tick", -1)), int(payload.get("map_epoch", _runtime.current_map_epoch())), status)
	return status


func _stage_progress(peer: int, value: Dictionary) -> Error:
	if value.size() != 4: return ERR_INVALID_PARAMETER
	for field: String in ["tick", "map_epoch", "visit", "revision"]:
		if not value.get(field) is int or value[field] < 0: return ERR_INVALID_PARAMETER
	if value.revision < 1: return ERR_INVALID_PARAMETER
	var entry: Peer = _peers.get(peer)
	if entry == null: return ERR_UNAVAILABLE
	var pending := entry.progress
	if pending != null and (pending.map_epoch != value.map_epoch or pending.visit != value.visit or pending.revision != value.revision):
		var status := _flush_progress(peer)
		if status != OK: return status
		pending = null
	if _stopped or _peers.get(peer) != entry or not is_ready(peer) or peer not in _api.get_peers(): return ERR_UNAVAILABLE
	if pending == null:
		pending = LifecycleProgress.new()
		pending.map_epoch = value.map_epoch
		pending.visit = value.visit
		pending.revision = value.revision
		pending.tick = value.tick
		entry.progress = pending
	else: pending.tick = maxi(pending.tick, value.tick)
	return OK


func _flush_progress(peer: int) -> Error:
	var entry: Peer = _peers.get(peer)
	var pending: LifecycleProgress = entry.progress if entry != null else null
	if pending == null: return OK
	if pending.sending: return ERR_BUSY
	if _stopped or _api == null or not is_ready(peer) or peer not in _api.get_peers():
		entry.progress = null
		return OK
	var tick := pending.tick
	pending.sending = true
	var status := _write(peer, {"type": "lifecycle_progress", "run": _server_scope, "recipient": entry.nonce,
		"data": {"tick": tick, "map_epoch": pending.map_epoch, "visit": pending.visit, "revision": pending.revision}})
	pending.sending = false
	if _peers.get(peer) != entry: return ERR_UNAVAILABLE
	# A reentrant producer may advance this frontier during submission. Keep
	# that newer value; accepted bytes in the transport are never replaced.
	if status == OK:
		if entry.progress != pending: return ERR_UNAVAILABLE
		entry.next_progress_ms = Time.get_ticks_msec() + BACKLOG_PROGRESS_INTERVAL_MS
		if pending.map_epoch == entry.event_epoch and pending.visit == entry.event_visit:
			entry.next_event_tick = maxi(entry.next_event_tick, tick + EVENT_PROGRESS_TICKS)
		if pending.tick != tick: return ERR_BUSY
		entry.progress = null
	return status


func _pending_timing_bytes(peer: int) -> int:
	var target: Peer = _peers.get(peer)
	if target == null or target.timing == null: return 0
	# Eviction and cancellation do not produce a submission callback. A stale
	# header reservation can split the next ordinary State and evict it again.
	if Time.get_ticks_msec() >= target.timing.expires_ms \
			or not _channels["sdk.state"]._has_pending_coverage(peer, target.timing.coverage, target.timing.batch):
		target.timing = null
		return 0
	return target.timing.key_bytes


func _inherit_input_timing(peer: int, envelope: Dictionary) -> void:
	var payload: Dictionary = envelope.data
	if _pending_timing_bytes(peer) == 0 or payload.get("baseline", false) \
			or not payload.has("entries") or payload.entries.is_empty(): return
	var timing := _peers[peer].timing
	var fresh: Dictionary = payload.get("input_timing", {})
	if not fresh.is_empty() and (fresh.entity != timing.report.entity or fresh.sequence > timing.report.sequence): return
	# Only the same view, Visit, epoch, revision and exact entity periods.
	if timing.coverage != _state_coverage(payload): return
	envelope.data = payload.duplicate()
	envelope.data.input_timing = timing.report


func _write(peer: int, envelope: Dictionary, reliable: bool = true) -> Error:
	if _stopped or _api == null or peer not in _api.get_peers(): return ERR_UNAVAILABLE
	if not reliable and envelope.type == "state_set" and _uses_latest_recovery(peer):
		_inherit_input_timing(peer, envelope)
	var codec := -1 if _window_requested else FileAccess.COMPRESSION_FASTLZ
	var bytes := _encode_packet(envelope, codec)
	if bytes.is_empty() or bytes.size() > MAX_PACKET_BYTES: return ERR_INVALID_DATA
	if envelope.type == "state_set" and envelope.data.get("baseline", false) and _uses_latest_recovery(peer):
		# Both streams use WINDOW_ACK. A paced alternate copy keeps the explicit
		# baseline flag, the exact single-entry proof and the same receiver checks.
		var stream := "sdk.recovery" if reliable else "sdk.state"
		if stream == "sdk.recovery": _last_recovery_staged = 0
		for entry: Array in envelope.data.entries:
			var single: Dictionary = envelope.duplicate()
			single.data = envelope.data.duplicate()
			single.data.entries = [entry]
			var status := _stage_state(peer, stream, _encode_packet(single, codec), single.data)
			if status == ERR_SKIP and stream == "sdk.recovery": return OK
			if status != OK: return status
		return OK
	if reliable:
		var status: Error = _channels["sdk.reliable"].send(peer, bytes) if _window_requested else _packet_bridge.send(bytes, peer, MultiplayerPeer.TRANSFER_MODE_RELIABLE, 0)
		if envelope.type in ["hello", "welcome", "ready", "refused"]: _trace(peer, "send_" + str(envelope.type), "", bytes.size(), status)
		return status
	if _uses_latest_recovery(peer):
		var stream := "sdk.state" if envelope.type in ["state", "state_set"] else "sdk.installation" if envelope.type == "state_installed" else "sdk.controls"
		if stream == "sdk.state": return _stage_state(peer, stream, bytes, envelope.data)
		return _channels[stream].send(peer, bytes)
	var pieces := _packets.split(peer, envelope.run, envelope.recipient, bytes, 900 if _uses_latest_recovery(peer) else 1200)
	if pieces.is_empty(): return ERR_INVALID_DATA
	var owner := _api
	var nonce := _nonce
	for piece: PackedByteArray in pieces:
		if _stopped or _api != owner or _nonce != nonce or not is_ready(peer) \
				or recipient_scope(peer) != envelope.recipient: return ERR_UNAVAILABLE
		# Unordered delivery retains earlier pieces when a later one arrives first.
		# Existing entity ticks/Control sequences still decide application order.
		var status: Error = _packet_bridge.send(piece, peer, MultiplayerPeer.TRANSFER_MODE_UNRELIABLE, 0)
		if status != OK: return status
	return OK


# A confirmed Delivery echo proves a round trip, never admission. Anchor
# both intervals to the original start so retries cannot extend the cap.
func _deadline(peer: int, started: int, refused_ms := -1) -> int:
	var first := started + NEGOTIATION_MS
	# A refusal closes admission immediately. Keep only the remainder of
	# the current interval so the queued refusal can reach the client.
	if refused_ms >= 0 and refused_ms < first: return first
	if _window_requested and _delivery._confirmed_before(peer, first):
		return first + NEGOTIATION_MS
	return first


func _welcome(peer: int, entry: Peer) -> Error:
	return _write(peer, {"type": "welcome", "nonce": entry.nonce,
		"run": _server_scope, "catalog": _catalog.fingerprint,
		"profile": entry.profile, "probe": _probe_for_profile(entry.profile)})


func _process(_delta: float) -> void:
	if _stopped: return
	var now := Time.get_ticks_msec()
	_packets.prune(now)
	if _api == null or not MoveSync.has_live_peer(_api): return
	if _api.is_server():
		for peer: int in _peers.keys():
			if _stopped or _api == null: return
			var entry: Peer = _peers.get(peer)
			if entry == null: continue
			var pending := entry.progress
			var state_channel: TransportChannel = _channels.get("sdk.state")
			var reliable_channel: TransportChannel = _channels.get("sdk.reliable")
			# An event receipt proves arrival, not presentation. Its observer may
			# skip the event tick while State continues past a missing byte ACK.
			if pending != null and (reliable_channel == null or reliable_channel._can_stage_progress(peer, entry.event_progress_due())) \
					and (now >= entry.next_progress_ms or state_channel == null or not state_channel._snapshot_backlogged(peer)):
				var status := _flush_progress(peer)
				if _stopped or _api == null: return
				if _peers.get(peer) != entry: continue
				if status not in [OK, ERR_BUSY]:
					if entry.progress != pending: continue
					entry.progress = null
					if is_ready(peer) and peer in _api.get_peers():
						_runtime.remove_player(peer, "SYNC_LIFECYCLE_FAILED", "Could not publish the committed lifecycle frontier")
						if _stopped or _api == null: return
					continue
			if entry.negotiated or now - entry.started_ms < NEGOTIATION_MS: continue
			if now < _deadline(peer, entry.started_ms, entry.refused_ms):
				# A client stops sending HELLO after WELCOME. Repeat a validated
				# offer once to recover a missing READY on that same scope.
				if entry.refused or entry.welcome_retried or entry.profile.is_empty(): continue
				if entry.next_welcome_ms < 0 or now < entry.next_welcome_ms or not _runtime.is_peer_present(peer): continue
				var status := _welcome(peer, entry)
				# ERR_BUSY owns no queue slot. Pace another attempt within the
				# same deadline. Other errors are not transient backpressure.
				entry.welcome_retried = status == OK
				entry.next_welcome_ms = now + HELLO_INTERVAL_MS if status == ERR_BUSY else -1
				continue
			var waiting := "READY" if not entry.profile.is_empty() else ("HELLO" if entry.nonce.is_empty() else "Delivery")
			_trace(peer, "timeout", "server_waiting_" + waiting.to_lower())
			_peers.erase(peer)
			if entry.refused:
				_runtime.remove_player(peer, entry.refusal_code, "Typed configuration or catalog mismatch; rebuild matching client and server exports")
			else:
				_runtime.remove_player(peer, "SYNC_NEGOTIATION_TIMEOUT", "Typed simulation negotiation timed out waiting for " + waiting)
	elif not _client_ready:
		if not _client_connection_current(): return
		if now >= _deadline(1, _connected_ms):
			_trace(1, "timeout", "client_waiting_welcome")
			_runtime._typed_fail("SYNC_NEGOTIATION_TIMEOUT", "Timed out waiting for typed simulation negotiation")
			return
		if now - _last_hello >= HELLO_INTERVAL_MS and 1 in _api.get_peers():
			if _offered_profile.is_empty():
				# Configuration fixes the mode. Shared Delivery readiness gates admission,
				# never downgrades State while World waits for the same connection.
				_offered_profile = PROFILE if _window_requested else OLD_PROFILE
			_last_hello = now
			_write(1, {"type": "hello", "nonce": _nonce,
				"version": SimulationCatalog.PROTOCOL_VERSION, "catalog": _catalog.fingerprint,
				"profile": _offered_profile, "probe": _probe_for_profile(_offered_profile)})


func _receive(peer: int, packet: PackedByteArray) -> void:
	if _stopped or _api == null or packet.size() > MAX_PACKET_BYTES or packet.size() < MAGIC.length(): return
	if packet.slice(0, 6).get_string_from_utf8() == Packets.MAGIC:
		if not is_ready(peer) or (not _api.is_server() and peer != 1): return
		if _api.is_server() and (not _peers.has(peer) or not _runtime.is_peer_present(peer)): return
		var recipient := _peers[peer].nonce if _api.is_server() else _nonce
		packet = _packets.accept(peer, packet, _server_scope, recipient, Time.get_ticks_msec(), 900 if _uses_latest_recovery(peer) else 1200, 1500 if _uses_latest_recovery(peer) else 250)
		if packet.is_empty(): return
	if packet.slice(0, 6).get_string_from_ascii() == ZSTD_MAGIC and not _uses_latest_recovery(peer): return
	var parsed: Variant = _decode_packet(packet)
	if not parsed is Dictionary or not parsed.get("type") is String:
		if packet.slice(0, 6).get_string_from_ascii() in [MAGIC, BINARY_MAGIC, ZSTD_MAGIC]: _trace(peer, "reject_decode", "invalid_envelope", packet.size())
		return
	var envelope: Dictionary = parsed
	if envelope.type in ["hello", "welcome", "ready", "refused", "controls", "state_set"]: _trace(peer, "receive_" + str(envelope.type), "", packet.size())
	var received_ms := -1
	if _api.is_server() and envelope.type in ["hello", "ready"]:
		received_ms = Time.get_ticks_msec()
		var waiting: Peer = _peers.get(peer)
		if waiting != null and not waiting.negotiated and received_ms >= _deadline(peer, waiting.started_ms, waiting.refused_ms):
			return
	if _api.is_server() and envelope.type == "ready":
		if envelope.size() != 4 or not _peers.has(peer) or envelope.get("run") != _server_scope \
				or envelope.get("recipient") != _peers[peer].nonce or envelope.get("data") != {} \
				or _peers[peer].nonce.is_empty() or _peers[peer].profile.is_empty() or _peers[peer].refused \
				or not _runtime.is_peer_present(peer):
			_trace(peer, "reject_ready", _ready_rejection(peer, envelope))
			return
		_trace(peer, "accept_ready")
		var first := not _peers[peer].negotiated
		_peers[peer].negotiated = true
		if first: _runtime._begin_entry(peer)
		return
	if _api.is_server() and envelope.type == "hello":
		if envelope.size() != 6 or not envelope.get("nonce") is String or not Packets.valid_nonce(envelope.nonce) \
				or envelope.get("probe") != _probe_for_profile(str(envelope.get("profile", ""))): return
		if not _runtime.is_peer_present(peer): return
		wait_for_peer(peer)
		var entry := _peers[peer]
		if entry.negotiated: return
		if not entry.nonce.is_empty() and entry.nonce != envelope.nonce: return
		entry.nonce = envelope.nonce
		entry.diagnostic_id = entry.nonce.sha256_text()
		var profile_matches: bool = envelope.get("profile") == PROFILE if _window_requested else envelope.get("profile") in [OLD_PROFILE, LEGACY_PROFILE]
		if entry.refused or envelope.get("version") != SimulationCatalog.PROTOCOL_VERSION \
				or envelope.get("catalog") != _catalog.fingerprint or not profile_matches:
			# Keep admission closed until refusal delivery or the connection deadline.
			if not entry.refused:
				entry.refusal_code = "SYNC_SCHEMA_MISMATCH" if profile_matches else "SYNC_PROTOCOL_UNSUPPORTED"
				entry.refused_ms = received_ms
			_trace(peer, "reject_hello", entry.refusal_code)
			_write(peer, {"type": "refused", "nonce": entry.nonce, "code": entry.refusal_code})
			return
		if not entry.profile.is_empty() and entry.profile != envelope.profile: return
		if envelope.profile == PROFILE and (not _window_requested or not _delivery.is_ready(peer)):
			_trace(peer, "wait_delivery", "before_welcome")
			return
		# During recovery the process step owns the one repeated offer.
		# Duplicate HELLOs must not bypass backpressure or stage it twice.
		if not entry.profile.is_empty() and received_ms >= entry.started_ms + NEGOTIATION_MS: return
		entry.profile = envelope.profile
		entry.state_sets = envelope.profile in [PROFILE, OLD_PROFILE]
		entry.latest_recovery = envelope.profile == PROFILE
		var status := _welcome(peer, entry)
		if received_ms >= entry.started_ms + NEGOTIATION_MS:
			entry.next_welcome_ms = received_ms + HELLO_INTERVAL_MS if status in [OK, ERR_BUSY] else -1
		return
	if not _api.is_server() and peer == 1:
		# A queued reply cannot revive an expired or replaced connection.
		if not _client_connection_current() or (not _client_ready and Time.get_ticks_msec() >= _deadline(1, _connected_ms)): return
		if envelope.type == "refused":
			if _client_ready or envelope.size() != 3 or envelope.get("nonce") != _nonce \
					or envelope.get("code") not in ["SYNC_SCHEMA_MISMATCH", "SYNC_PROTOCOL_UNSUPPORTED"]: return
			_runtime._typed_fail(envelope.code, "Typed configuration or catalog mismatch; rebuild matching client and server exports")
			return
		if envelope.type == "welcome":
			if _window_requested and not _delivery.is_ready(1):
				_trace(peer, "wait_delivery", "received_welcome")
				return
			if _offered_profile.is_empty() or envelope.size() != 6 or envelope.get("nonce") != _nonce or envelope.get("catalog") != _catalog.fingerprint or envelope.get("profile") != _offered_profile \
					or envelope.get("probe") != _probe_for_profile(_offered_profile) \
					or not envelope.get("run") is String or not Packets.valid_nonce(envelope.run):
				_trace(peer, "reject_welcome", "fields_scope_catalog_profile_or_probe")
				return
			if _client_ready and _server_scope != envelope.run: return
			_server_scope = envelope.run
			_client_latest = _offered_profile == PROFILE
			_client_ready = true
			if send(1, "ready", {}) != OK:
				_runtime._typed_fail("SYNC_PROTOCOL_UNSUPPORTED", "Typed transport confirmation could not be sent")
			return
	if envelope.size() != 4 or not is_ready(peer) or envelope.get("run") != _server_scope \
			or not envelope.get("data") is Dictionary:
		_trace(peer, "reject_message", "fields_readiness_or_run_scope")
		return
	var expected := _peers[peer].nonce if _api.is_server() else _nonce
	if envelope.get("recipient") != expected:
		_trace(peer, "reject_message", "recipient_scope")
		return
	if _api.is_server() and envelope.type == "remote_birth_repair":
		if envelope.data.is_empty() and _peers.has(peer) and _peers[peer].latest_recovery:
			_peers[peer].remote_birth_repair = true
		return
	if not _api.is_server() and peer == 1 and _client_latest and not _client_remote_birth_announced \
			and envelope.type in ["lifecycle", "lifecycle_progress"]:
		if send(1, "remote_birth_repair", {}, true) == OK:
			_client_remote_birth_announced = true
	var metrics := SessionMetrics.instance()
	if metrics != null and not _api.is_server(): metrics._bind_sync_connection(_diagnostic_id)
	if envelope.type in ["state", "baseline", "state_set"] and envelope.data.get("tick") is int and envelope.data.get("map_epoch") is int:
		_state_pipeline.record(peer, "received", envelope.data.tick, envelope.data.map_epoch, _pipeline_local_tick(), Time.get_ticks_msec(), "", -1, "", -1, _state_pipeline.fingerprint(packet))
	_runtime._typed_receive(peer, envelope.type, envelope.data)


static func _probe_for_profile(profile: String) -> String:
	# Legacy peers retain their near-limit probe; opt-in delivery already fragments.
	return "p".repeat(COMPACT_PROBE_BYTES if profile == PROFILE else PROBE_BYTES)


static func _encode_packet(envelope: Dictionary, codec: int = FileAccess.COMPRESSION_FASTLZ) -> PackedByteArray:
	# Handshake JSON stays codec-independent. Legacy profiles retain the large
	# transport probe; the opt-in profile uses a compact fragmented-delivery check.
	if envelope.get("type") in ["hello", "welcome", "refused"]:
		return (MAGIC + JSON.stringify(envelope)).to_utf8_buffer()
	var raw := var_to_bytes(envelope)
	if raw.size() + BINARY_MAGIC.length() + 4 > MAX_PACKET_BYTES: return PackedByteArray()
	if codec == -1:
		return RAW_MAGIC.to_utf8_buffer() + raw
	if codec not in [FileAccess.COMPRESSION_FASTLZ, FileAccess.COMPRESSION_ZSTD]: return PackedByteArray()
	var bytes := (ZSTD_MAGIC if codec == FileAccess.COMPRESSION_ZSTD else BINARY_MAGIC).to_utf8_buffer()
	bytes.resize(BINARY_MAGIC.length() + 4)
	bytes.encode_u32(BINARY_MAGIC.length(), raw.size())
	bytes.append_array(raw.compress(codec as FileAccess.CompressionMode))
	return bytes


static func _decode_packet(packet: PackedByteArray) -> Variant:
	if packet.size() > MAX_PACKET_BYTES or packet.size() < MAGIC.length(): return null
	var prefix := packet.slice(0, MAGIC.length()).get_string_from_utf8()
	if prefix == MAGIC:
		return JSON.parse_string(packet.slice(MAGIC.length()).get_string_from_utf8())
	if prefix == RAW_MAGIC:
		var raw := packet.slice(RAW_MAGIC.length())
		return bytes_to_var(raw) if raw.size() >= 8 and raw.decode_u32(0) == TYPE_DICTIONARY else null
	if prefix not in [BINARY_MAGIC, ZSTD_MAGIC] or packet.size() < BINARY_MAGIC.length() + 5: return null
	var size := packet.decode_u32(BINARY_MAGIC.length())
	if size < 8 or size + BINARY_MAGIC.length() + 4 > MAX_PACKET_BYTES: return null
	var raw := packet.slice(BINARY_MAGIC.length() + 4).decompress(size, FileAccess.COMPRESSION_ZSTD if prefix == ZSTD_MAGIC else FileAccess.COMPRESSION_FASTLZ)
	# Full object decoding/resource loading is disabled. Owning decoders reject
	# object-ID wrappers and validate each bounded record against local metadata.
	if raw.size() != size or raw.decode_u32(0) != TYPE_DICTIONARY: return null
	return bytes_to_var(raw)


func _exit_tree() -> void:
	stop()


static func _transport_supported(peer: MultiplayerPeer) -> bool:
	# Channel zero's three delivery streams are part of these existing Godot
	# peers. Unknown adapters must first provide a verified transport contract.
	# Godot does not expose native _get_max_packet_size() to GDScript. The
	# legacy near-limit probe and the opt-in bounded-fragment handshake establish
	# compatibility without guessing an MTU from a nonexistent reflection getter.
	return preload("res://addons/gamewave_sdk/transport/enet_backend.gd").is_enet(peer) or peer is WebRTCMultiplayerPeer or peer is MultiTransportPeer


func _fits_small_message(peer: int, kind: String, payload: Dictionary) -> bool:
	return _encode_packet({"type": kind, "run": _server_scope, "recipient": recipient_scope(peer), "data": payload}).size() <= 834


func _unbind_channels() -> void:
	if is_instance_valid(_delivery) and _delivery._before_window_pump.is_connected(_flush_character_offer):
		_delivery._before_window_pump.disconnect(_flush_character_offer)
	for stream: String in _channels:
		var channel := _channels[stream]
		var receive := _receive_channel.bind(stream)
		var submit := _channel_submitted.bind(stream)
		if channel.received.is_connected(receive): channel.received.disconnect(receive)
		if channel.submitted.is_connected(submit): channel.submitted.disconnect(submit)
	_channels.clear()

func _receive_channel(peer: int, bytes: PackedByteArray, stream: String) -> void:
	if stream == "sdk.reliable" and _window_requested:
		_receive(peer, bytes)
		return
	if not _uses_latest_recovery(peer): return
	_receive(peer, bytes)


func _prune_delivery(peer: int, manifest: RefCounted, observer: RefCounted) -> void:
	var previous: DeliveryScope = _delivery_scopes.get(peer)
	if previous != null and previous.nonce == observer.nonce and previous.map_epoch == manifest.map_epoch \
			and previous.visit == manifest.visit and is_same(previous.periods, manifest.periods):
		return
	# A lifecycle may be rebuilt with identical permissions. Keep byte equality
	# as the cancellation rule and freeze a snapshot when periods are mutable.
	var scope := DeliveryScope.new()
	scope.nonce = observer.nonce
	scope.map_epoch = manifest.map_epoch
	scope.visit = manifest.visit
	scope.periods = manifest.periods if manifest.periods.is_read_only() else manifest.periods.duplicate()
	scope.encoded = var_to_bytes([scope.nonce, scope.map_epoch, scope.visit, scope.periods])
	_delivery_scopes[peer] = scope
	if previous != null and previous.encoded == scope.encoded: return
	if _peers.has(peer): _peers[peer].timing = null
	var same_visit := previous != null and previous.nonce == scope.nonce \
		and previous.map_epoch == scope.map_epoch and previous.visit == scope.visit
	if same_visit:
		if _peers.has(peer):
			_peers[peer].character_offer = Callable()
		var superset := true
		for key: String in previous.periods:
			if scope.periods.get(key, -1) != previous.periods[key]:
				superset = false
				break
		if superset:
			# Pure visibility additions leave every in-flight baseline authorized
			# for the exact same (nonce, map_epoch, visit, key, period). Discard only
			# ordinary multi-entity snapshots on sdk.state whose old revision coverage
			# would otherwise prevent DeliveryWindow coalescing across additions.
			var state_ch: TransportChannel = _channels.get("sdk.state")
			if state_ch != null:
				state_ch._cancel_pending_matching(peer, func(coverage_bytes: PackedByteArray) -> bool:
					return _is_ordinary_state_coverage(coverage_bytes))
			return
		# Some existing entity left or changed period in the same Visit: discard
		# obsolete ordinary sdk.state snapshots and only revoked single-entity
		# baselines on both sdk.state and sdk.recovery so surviving entities keep
		# their in-flight window batches, retransmissions and submission proofs.
		for stream: String in ["sdk.state", "sdk.recovery"]:
			var ch: TransportChannel = _channels.get(stream)
			if ch == null: continue
			var selective := ch._cancel_pending_matching(peer, func(coverage_bytes: PackedByteArray) -> bool:
				return (stream == "sdk.state" and _is_ordinary_state_coverage(coverage_bytes)) \
					or _coverage_revoked(coverage_bytes, scope))
			if selective != OK:
				ch.cancel_pending(peer)
				if _recovery_submissions.has(peer): _recovery_submissions[peer].erase(stream)
				if stream == "sdk.state" and _peers.has(peer): _peers[peer].state_turn = null
			elif _recovery_submissions.has(peer) and _recovery_submissions[peer].has(stream):
				var pending: Dictionary = _recovery_submissions[peer][stream]
				for sequence: int in pending.keys():
					var item: RecoverySubmission = pending[sequence]
					var revoked := item == null or item.view != scope.nonce or item.map_epoch != scope.map_epoch or item.visit != scope.visit
					if not revoked:
						for entry: Array in item.entries:
							if scope.periods.get(entry[0], -1) != entry[1]:
								revoked = true
								break
					if revoked:
						pending.erase(sequence)
						if stream == "sdk.state" and _peers.has(peer) and _peers[peer].state_turn != null \
								and _peers[peer].state_turn.batch == sequence:
							_peers[peer].state_turn = null
		return
	_recovery_submissions.erase(peer)
	if _peers.has(peer):
		_peers[peer].state_turn = null
		_peers[peer].character_offer = Callable()
	for stream: String in ["sdk.state", "sdk.recovery"]:
		if _channels.has(stream): _channels[stream].cancel_pending(peer)


static func _is_ordinary_state_coverage(coverage_bytes: PackedByteArray) -> bool:
	if coverage_bytes.is_empty(): return false
	var decoded: Variant = bytes_to_var(coverage_bytes)
	return decoded is Array and decoded.size() >= 5 and decoded[4] == false


static func _coverage_matches_entity(coverage_bytes: PackedByteArray, key: String, period: int) -> bool:
	if coverage_bytes.is_empty(): return false
	var decoded: Variant = bytes_to_var(coverage_bytes)
	if not decoded is Array or decoded.size() < 6 or decoded[4] != true: return false
	for index: int in range(5, decoded.size()):
		var entry: Variant = decoded[index]
		if entry is Array and entry.size() == 2 and entry[0] == key and entry[1] == period:
			return true
	return false


func _cancel_entity_recovery(peer: int, key: String, period: int) -> void:
	for stream: String in ["sdk.recovery", "sdk.state"]:
		var ch: TransportChannel = _channels.get(stream)
		if ch != null:
			ch._cancel_pending_matching(peer, func(coverage_bytes: PackedByteArray) -> bool:
				return _coverage_matches_entity(coverage_bytes, key, period))
		if _recovery_submissions.has(peer) and _recovery_submissions[peer].has(stream):
			var pending: Dictionary = _recovery_submissions[peer][stream]
			for sequence: int in pending.keys():
				var item: RecoverySubmission = pending[sequence]
				if item == null:
					pending.erase(sequence)
					continue
				for entry: Array in item.entries:
					if entry[0] == key and entry[1] == period:
						pending.erase(sequence)
						if stream == "sdk.state" and _peers.has(peer) and _peers[peer].state_turn != null \
								and _peers[peer].state_turn.batch == sequence:
							_peers[peer].state_turn = null
						break


static func _coverage_revoked(coverage_bytes: PackedByteArray, scope: DeliveryScope) -> bool:
	if coverage_bytes.is_empty(): return true
	var decoded: Variant = bytes_to_var(coverage_bytes)
	if not decoded is Array or decoded.size() < 6: return true
	if decoded[0] != scope.map_epoch or decoded[1] != scope.visit or decoded[3] != scope.nonce:
		return true
	for index: int in range(5, decoded.size()):
		var entry: Variant = decoded[index]
		if not entry is Array or entry.size() != 2: return true
		if scope.periods.get(entry[0], -1) != entry[1]: return true
	return false


func _can_offer_character_repair(peer: int) -> bool:
	return _peers.has(peer) and _peers[peer].state_turn == null


# Keep just the latest publication until the transport can actually poll.
# No sequence number, send timestamp or delivery credit is consumed here.
func _queue_character_offer(peer: int, offer: Callable) -> void:
	var target := _peers[peer]
	target.character_offer = offer
	target.offer_expires_ms = Time.get_ticks_msec() + _channels["sdk.state"]._policy.time_window_ms


func _flush_character_offer(peer: int) -> void:
	var target: Peer = _peers.get(peer)
	if target == null or target.character_offer.is_null(): return
	var offer := target.character_offer
	target.character_offer = Callable()
	if target.state_turn == null and Time.get_ticks_msec() < target.offer_expires_ms and offer.is_valid():
		offer.call()


func _channel_submitted(peer: int, batch: int, stream: String) -> void:
	_state_pipeline.submitted(peer, stream, batch, _pipeline_local_tick(), Time.get_ticks_msec())
	if stream == "sdk.state" and _peers.has(peer):
		var timing := _peers[peer].timing
		if timing != null and timing.batch == batch: _peers[peer].timing = null
		var turn := _peers[peer].state_turn
		if turn != null:
			# Release ordinary traffic on submission, without waiting for an ACK.
			# Require a newer ordinary submission before another alternate.
			if batch == turn.batch: turn.protect_until = -1
			elif batch > turn.batch and Time.get_ticks_msec() >= turn.protect_until:
				_peers[peer].state_turn = null
	if not _recovery_submissions.has(peer) or not _recovery_submissions[peer].has(stream) \
			or not _uses_latest_recovery(peer): return
	var pending: Dictionary = _recovery_submissions[peer][stream]
	var item: RecoverySubmission = pending.get(batch)
	pending.erase(batch)
	if item == null: return
	for entry: Array in item.entries:
		_recovery_ledger.mark_submitted(peer, entry[0], entry[1], item.tick, item.view, item.map_epoch, item.visit)

# Selected routes, not the requested project defaults. Profile selection is
# immutable for typed messages even if the generic delivery handshake is late.
func _delivery_observation(include_details := true) -> Dictionary:
	if _stopped or _api == null or _api.multiplayer_peer == null \
			or _api.multiplayer_peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return {"enabled": false, "peers": {}}
	var result := _delivery._observation(include_details) if is_instance_valid(_delivery) else {"enabled": false, "peers": {}}
	if _api != null:
		for peer: int in _api.get_peers().slice(0, 64):
			if not result.peers.has(str(peer)): result.peers[str(peer)] = {"ready": false, "streams": {}}
	if not include_details: return result
	for key: String in result.peers:
		var peer := int(key)
		var row: Dictionary = result.peers[key]
		row["state_pipeline"] = _state_pipeline.snapshot(peer)
		row["connection_id"] = _peers[peer].diagnostic_id if _api.is_server() and _peers.has(peer) else _diagnostic_id
		row["typed_ready"] = is_ready(peer)
		row["typed_window_ack"] = _uses_latest_recovery(peer)
		var profile: String = (_offered_profile if not _api.is_server() else _peers[peer].profile) if is_ready(peer) else ""
		row["typed_profile"] = (10 if profile == PROFILE else 3 if profile == OLD_PROFILE else 1) if not profile.is_empty() else null
	return result


func _ready_rejection(peer: int, envelope: Dictionary) -> String:
	if envelope.size() != 4: return "field_count"
	if not _peers.has(peer): return "unknown_peer"
	if envelope.get("run") != _server_scope: return "server_scope"
	if envelope.get("recipient") != _peers[peer].nonce: return "recipient_scope"
	if envelope.get("data") != {}: return "nonempty_data"
	if _peers[peer].nonce.is_empty(): return "missing_hello"
	if _peers[peer].profile.is_empty(): return "missing_profile"
	if _peers[peer].refused: return "previous_refusal"
	return "peer_not_present"


func _on_client_connected() -> void:
	# Receiver installation precedes transport connection. Keep its timing only
	# for diagnostics; duplicate notifications never renew negotiation waiting.
	if _stopped or _api == null or not _client_connection_matches() or _connected_ms >= 0: return
	if _client_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		_connected_ms = Time.get_ticks_msec()
		_trace(1, "connected")


func _client_connection_matches() -> bool:
	if _api == null or _client_peer == null: return false
	var current := _api.multiplayer_peer
	if current == _client_peer: return true
	# The local weak-network tool can wrap the same installed peer between setup
	# and connected_to_server. That is still the original connection, while a
	# wrapper around a replacement peer must remain fenced out.
	if not current is MultiplayerPeerExtension or not current.has_method("unwrap"): return false
	var inner = current.unwrap()
	return inner is MultiplayerPeer and inner == _client_peer


func _client_connection_current() -> bool:
	return (_connected_ms >= 0 and _client_connection_matches()
		and _client_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED)


func _trace(peer: int, stage: String, reason: String = "", bytes: int = 0, status: int = OK) -> void:
	# Bounded wire diagnostics only; no nonce, credentials, payload or callbacks.
	if not GameWaveLog.is_enabled(GameWaveLog.Level.DEBUG, "typed_handshake"): return
	var key := "%d:%s:%s" % [peer, stage, reason]
	if _trace_counts.size() >= 256 and not _trace_counts.has(key): return
	var count: int = _trace_counts.get(key, 0) + 1
	_trace_counts[key] = count
	if count > 3 and stage != "timeout": return
	var entry: Peer = _peers.get(peer)
	GameWaveLog.event(GameWaveLog.Level.DEBUG, "typed_handshake", {
		"event": "typed_handshake", "stage": stage, "reason": reason, "peer": peer,
		"side": "server" if _api.is_server() else "client", "occurrence": count,
		"elapsed_ms": Time.get_ticks_msec() - (entry.started_ms if entry != null else _started_ms),
		"connected_ms": _connected_ms,
		"negotiation_deadline_ms": _deadline(peer, entry.started_ms, entry.refused_ms) if entry != null else (_deadline(1, _connected_ms) if _connected_ms >= 0 else -1),
		"connection_id": entry.diagnostic_id if entry != null else _diagnostic_id,
		"connection_status": _api.multiplayer_peer.get_connection_status(),
		"monotonic_ms": Time.get_ticks_msec(),
		"buffered_bytes": _delivery._buffered_bytes(peer) if peer in _api.get_peers() else -1,
		"delivery_ready": _delivery.is_ready(peer), "typed_ready": is_ready(peer),
		"packet_bytes": bytes, "send_result": status})


# Metadata is captured without decoding or retaining another copy of State bytes.
func _stage_state(peer: int, stream: String, bytes: PackedByteArray, payload: Dictionary) -> Error:
	var target: Peer = _peers.get(peer) if stream == "sdk.state" else null
	var baseline: bool = payload.get("baseline", false)
	if target != null and target.state_turn != null:
		var turn := target.state_turn
		if baseline or (turn.slots <= 0 and Time.get_ticks_msec() < turn.protect_until):
			return ERR_SKIP
	var coverage := _state_coverage(payload)
	# Delivery already owns this baseline's bytes, repair and submission tick.
	# Re-staging every entity each physics tick can otherwise evict an initial
	# fragmented flight through sequence-window churn before it completes.
	if baseline:
		if _channels[stream]._has_pending_coverage(peer, coverage): return OK
		if _channels[stream]._has_pending_coverage_matching(peer, func(existing: PackedByteArray) -> bool:
			return _same_baseline_entity_coverage(existing, payload)):
			return OK
	# Never evict in-flight per-entity baselines when more entities than batch_window
	# need initial recovery; remaining entities stage as in-flight batches confirm.
	if baseline and stream == "sdk.recovery" and _channels[stream]._recovery_window_full(peer): return ERR_SKIP
	var batch: int = _channels[stream].submit(peer, bytes) if coverage.is_empty() else _channels[stream]._submit_latest(peer, bytes, coverage)
	if batch >= 0 and baseline and stream == "sdk.recovery": _last_recovery_staged += 1
	if batch >= 0 and target != null:
		if not baseline and payload.has("input_timing") and not coverage.is_empty() and not payload.entries.is_empty():
			# A replacement advances the batch identity without renewing the sample.
			if target.timing == null or not is_same(target.timing.report, payload.input_timing):
				target.timing = TimingCarrier.new()
				target.timing.coverage = coverage
				target.timing.report = payload.input_timing.duplicate()
				target.timing.key_bytes = String(payload.input_timing.entity).to_utf8_buffer().size()
				target.timing.expires_ms = Time.get_ticks_msec() + _channels[stream]._policy.time_window_ms
			target.timing.batch = batch
		if baseline:
			var policy := _channels[stream]._policy
			var turn := StateTurn.new()
			turn.batch = batch
			turn.slots = policy.batch_window - 1
			# A stalled or cancelled batch must not freeze ordinary publication.
			turn.protect_until = Time.get_ticks_msec() + mini(500, policy.time_window_ms)
			target.state_turn = turn
		elif target.state_turn != null:
			if target.state_turn.slots > 0:
				target.state_turn.slots -= 1
			elif target.state_turn.protect_until >= 0:
				# This ordinary sequence evicted an expired, never-submitted
				# attempt. Only a real submission earns the ordinary turn.
				target.state_turn = null
	if batch >= 0 and baseline:
		var now := Time.get_ticks_msec()
		# Batch numbers are local to a stream. An ordinary State submission
		# must never attest a same-numbered, unsent recovery batch.
		if not _recovery_submissions.has(peer): _recovery_submissions[peer] = {}
		if not _recovery_submissions[peer].has(stream): _recovery_submissions[peer][stream] = {}
		var pending: Dictionary = _recovery_submissions[peer][stream]
		for sequence: int in pending.keys():
			if pending[sequence].expires <= now: pending.erase(sequence)
		# Correlation is bounded by the maximum delivery batch window, even if a batch expires unsent.
		while pending.size() >= 256: pending.erase(pending.keys()[0])
		var item := RecoverySubmission.new()
		for entry: Array in payload.entries: item.entries.append([entry[0], entry[1]])
		item.tick = payload.tick; item.view = payload.view; item.map_epoch = payload.map_epoch; item.visit = payload.visit
		item.expires = now + 30000
		pending[batch] = item
	_state_pipeline.record(peer, "staged" if batch >= 0 else "stage_failed", int(payload.get("tick", -1)),
		int(payload.get("map_epoch", -1)), _pipeline_local_tick(), Time.get_ticks_msec(), stream, batch, "", -1, _state_pipeline.fingerprint(bytes))
	return OK if batch >= 0 else -batch as Error


func _observe_state(peer: int, stage: String, tick: int, epoch: int, reason: String = "") -> void:
	_state_pipeline.record(peer, stage, tick, epoch, _pipeline_local_tick(), Time.get_ticks_msec(), "", -1, reason)


func _pipeline_local_tick() -> int:
	if not _state_pipeline.enabled: return -1
	var clock := get_node_or_null("/root/NetworkTime") if is_inside_tree() else null
	return int(clock.tick) if clock != null else -1

# A replacement is local scheduling metadata, never part of the wire format.
static func _state_coverage(payload: Dictionary) -> PackedByteArray:
	if not payload.has_all(["map_epoch", "visit", "revision", "view", "baseline", "entries"]): return PackedByteArray()
	var coverage: Array = [payload.map_epoch, payload.visit, payload.revision, payload.view, payload.baseline]
	for entry: Array in payload.entries: coverage.append([entry[0], entry[1]])
	return var_to_bytes(coverage)


# Unrelated manifest revisions must not duplicate an already in-flight baseline
# for the exact same (map_epoch, visit, view, key, period).
static func _same_baseline_entity_coverage(existing_bytes: PackedByteArray, payload: Dictionary) -> bool:
	if existing_bytes.is_empty() or not payload.get("baseline", false): return false
	if not payload.has_all(["map_epoch", "visit", "view", "entries"]): return false
	var decoded: Variant = bytes_to_var(existing_bytes)
	if not decoded is Array or decoded.size() != 5 + payload.entries.size(): return false
	if decoded[0] != payload.map_epoch or decoded[1] != payload.visit or decoded[3] != payload.view or decoded[4] != true:
		return false
	for index: int in payload.entries.size():
		var entry: Array = payload.entries[index]
		var prev: Variant = decoded[5 + index]
		if not prev is Array or prev.size() != 2 or prev[0] != entry[0] or prev[1] != entry[1]:
			return false
	return true
