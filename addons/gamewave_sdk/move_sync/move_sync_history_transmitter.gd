extends _RollbackHistoryTransmitter
## Internal MoveSync rollback publication and reliable baseline recovery.
## The stable router owns entity generations, view periods and input admission.

const ResumePeer := preload("../transport/enet_resume_peer.gd")

var _has_confirmed_state := false
var _pending_state_tick: int = -1
const FULL_STATE_REQUEST_INTERVAL_USEC := 250000
var _next_full_state_request_usec: int = 0
var _full_state_requests: Dictionary[int, bool] = {}
var _stale_state_drops: int = 0

# One outstanding full baseline per Character, independent of input ownership.
const FULL_ACK_INTERVAL := 4
var _ack_link_id := 0
var _last_full_ack := -1
var _last_full_ack_at := -1
var _pending_full_ack := -1

# Extend only existing packets, within the same Character and physical link.
# Leave room for the RPC and ENet headers even on a 1200-byte path.
const MAX_INPUT_TICKS := 40
const INPUT_VALUE_BYTES := 800
const STATE_LAG_TICKS := 8
# Nine lost commands and their first survivor. This limits competition
# between changes, never the reach of an isolated turn or local repair.
const SHORT_GAP_WIDTH := 10
# Reserve a short burst, then average at most two extra Vector2 samples
# per input tick. Count only history added because of stale state.
const LAG_REFILL_BYTES := 24
var _lag_credit := INPUT_VALUE_BYTES
var _lag_reserved := 0
var _lag_saved := 0
var _deferred_lag_first := -1
var _trimmed_lag_first := -1
var _input_link_id := 0
var _first_input_tick := -1
var _last_input_tick := -1
var _input_at_state_progress := -1
var _throttled_inputs := 0
var _repair_first := -1
var _repair_until := -1
var _can_repair_input: Callable

func reset() -> void:
	super()
	_pending_state_tick = -1
	_has_confirmed_state = false
	_next_full_state_request_usec = 0
	_full_state_requests.clear()
	_stale_state_drops = 0
	_reset_full_ack()
	_reset_input_window()

func _reset_input_window() -> void:
	_lag_saved = 0
	_lag_credit = INPUT_VALUE_BYTES
	_lag_reserved = 0
	_deferred_lag_first = -1
	_trimmed_lag_first = -1
	_input_link_id = 0
	_first_input_tick = -1
	_last_input_tick = -1
	_input_at_state_progress = -1
	_throttled_inputs = 0
	_repair_first = -1
	_repair_until = -1

func transmit_input(tick: int) -> void:
	if _get_owned_input_props().is_empty():
		_reset_input_window()
		return
	var link := _input_link()
	if link == null:
		_reset_input_window()
		super(tick)
		return
	var input_tick := tick + NetworkRollback.input_delay
	_begin_input(link.get_instance_id(), input_tick)
	var counter := int(link.get_statistic(ENetPacketPeer.PEER_PACKET_THROTTLE_COUNTER))
	var normal := _input_encoder.redundancy
	_input_encoder.redundancy = _input_width(input_tick, normal)
	super(tick)
	_input_encoder.redundancy = normal
	# Godot flushes the native peer synchronously. A changed counter above
	# the throttle is a local drop hint, never a delivery acknowledgement.
	if not link.is_active() or link.get_state() != ENetPacketPeer.STATE_CONNECTED:
		_reset_input_window()
		return
	if _input_link_id == link.get_instance_id() and _last_input_tick == input_tick:
		_observe_input_send(counter, int(link.get_statistic(ENetPacketPeer.PEER_PACKET_THROTTLE_COUNTER)),
			int(link.get_statistic(ENetPacketPeer.PEER_PACKET_THROTTLE)))

func _input_link(world_only := false) -> ENetPacketPeer:
	# netfox also records ticks while a room is waiting for other Players.
	# Neither ordinary packets nor recovery requests may extend across that gap.
	if not _can_repair_input.is_valid() or not _can_repair_input.call():
		return null
	return _authority_link(world_only)

func _authority_link(world_only := false) -> ENetPacketPeer:
	if not rpc_dispatcher.is_valid() or not multiplayer.has_multiplayer_peer() or multiplayer.is_server():
		return null
	var peer := multiplayer.multiplayer_peer
	if peer is MultiTransportPeer:
		peer = peer._delivery_backend(1)
	var link: ENetPacketPeer
	if peer is ResumePeer:
		link = peer._bound_authority_link()
	elif not world_only and peer is ENetMultiplayerPeer and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		link = peer.get_peer(1)
	else:
		return null
	if link == null or not link.is_active() or link.get_state() != ENetPacketPeer.STATE_CONNECTED:
		return null
	return link

func _begin_input(link_id: int, tick: int) -> void:
	if _input_link_id != link_id or tick != _last_input_tick + 1:
		_reset_input_window()
		_first_input_tick = tick
	else:
		# Bank at most one lag-detection window of otherwise discarded
		# refills. The initial tick earns no refill.
		var balance := _lag_credit + LAG_REFILL_BYTES
		_lag_saved = mini(STATE_LAG_TICKS * LAG_REFILL_BYTES, _lag_saved + maxi(0, balance - INPUT_VALUE_BYTES))
		_lag_credit = mini(INPUT_VALUE_BYTES, balance)
	if _lag_reserved > 0 and _throttled_inputs == 0:
		# Keep the selection through same-tick requests and known local drops.
		_deferred_lag_first = -1
	# Held samples can be missing too. Once state catches up, retry the
	# trimmed prefix through the same budget without delaying a transition.
	if _trimmed_lag_first >= 0 and tick - NetworkRollback.input_delay - _latest_state_tick < STATE_LAG_TICKS:
		if _deferred_lag_first < 0 or _trimmed_lag_first < _deferred_lag_first:
			_deferred_lag_first = _trimmed_lag_first
		_trimmed_lag_first = -1
	_lag_reserved = 0
	_input_link_id = link_id
	_last_input_tick = tick

func _observe_input_send(before: int, after: int, throttle: int) -> void:
	if after == before or after <= throttle:
		_throttled_inputs = 0
		return
	_throttled_inputs = mini(_throttled_inputs + 1, MAX_INPUT_TICKS)
	# The preceding send may also have been lost on the network. Three
	# local drops after that loss already exhaust a four-sample packet.
	if _throttled_inputs + 1 >= _input_encoder.redundancy:
		# A newer packet can arrive and confirm state before the first repair.
		# Preserve the missing suffix for one ordinary redundancy window.
		var first := maxi(_first_input_tick, _last_input_tick - _throttled_inputs)
		# A second burst may start before the preceding repair has arrived.
		if _last_input_tick <= _repair_until:
			first = mini(first, _repair_first)
		_repair_first = first
		_repair_until = _last_input_tick + _input_encoder.redundancy

func _input_width(tick: int, normal: int, early := false) -> int:
	if _first_input_tick < 0 or tick != _last_input_tick:
		return normal
	var local_first := _repair_first if tick <= _repair_until else -1
	var first := local_first
	# A newer state can arrive while saving credit for the first retry.
	# It does not prove the receiver has the inputs inside that gap.
	if _deferred_lag_first >= 0:
		first = _deferred_lag_first if first < 0 else mini(first, _deferred_lag_first)
	# Confirmed state is only a lag hint. It cannot retire a local repair
	# or acknowledge any input. Exclude configured input delay from lag.
	var lagging := _has_confirmed_state and tick - NetworkRollback.input_delay - _latest_state_tick >= STATE_LAG_TICKS
	if lagging:
		var anchor := maxi(_first_input_tick, _latest_state_tick)
		first = anchor if first < 0 else mini(first, anchor)
	# The last survivor may have been a reliable request just before a
	# turn. Cover the intervening inputs even if the ordinary sender spent
	# its lag credit. Early requests have a separate payload and time cap.
	if early:
		var earliest := maxi(_first_input_tick, tick + 1 - SHORT_GAP_WIDTH)
		first = mini(earliest, local_first) if local_first >= 0 else earliest
	if first < 0 or tick - first < normal or not _input_history.has(tick):
		return normal
	var fields := _get_owned_input_props()
	# Even the smallest encoded value occupies a four-byte type header.
	if fields.size() * 4 * (normal + 1) > INPUT_VALUE_BYTES:
		return normal
	var bytes := 0
	var current := _input_history.get_snapshot(tick)
	for field in fields:
		var value: Variant = current.get_value(field.to_string())
		if value == null:
			return normal
		# Integers and floats may need 64 bits at another tick. Vector size
		# depends on engine precision. Each field has a fixed declared type.
		bytes += 12 if typeof(value) in [TYPE_INT, TYPE_FLOAT] else var_to_bytes(value).size()
	if bytes == 0:
		return normal
	@warning_ignore("integer_division")
	var width := mini(mini(tick - first + 1, MAX_INPUT_TICKS), INPUT_VALUE_BYTES / bytes)
	# netfox encodes offsets, so never extend across a missing snapshot.
	var protected_width := maxi(normal, tick - local_first + 1) if local_first >= 0 else normal
	var available := _lag_credit + _lag_reserved
	# Only short actions on wide schemas may use banked refills. A
	# 52-byte sample costs 1092 bytes over widths 5..10, with just five
	# intervening refills. Never spend these savings on a held prefix.
	var savings := _lag_saved if lagging and bytes >= LAG_REFILL_BYTES else 0
	var change_width := 0
	var recent_width := 0
	var newer := current
	for offset in range(width):
		var at := tick - offset
		if at < NetworkRollback.history_start or not _input_history.has(at):
			width = offset
			break
		var snapshot := _input_history.get_snapshot(at)
		if snapshot.size() != fields.size():
			width = offset
			break
		if not snapshot.equals(newer):
			change_width = offset
			if offset <= SHORT_GAP_WIDTH and (offset - protected_width) * bytes <= available + savings:
				recent_width = offset
		newer = snapshot
	width = maxi(normal, width)
	if early:
		return width
	# Never ration the normal suffix or a known local repair. Save credit
	# for a complete lag repair instead of repeating a short prefix forever.
	if width <= protected_width:
		_deferred_lag_first = -1
		return width
	# If one extra sample already needs a whole refill, hold the
	# repeated prefix until catch-up. Keep a short outage affordable.
	var omitted := tick - width + 1
	if lagging and protected_width == normal and bytes >= LAG_REFILL_BYTES and change_width == 0 and omitted > _first_input_tick:
		_remember_trimmed(omitted)
		return protected_width
	# Paying for a much older change during a new outage can consume the
	# survivor's credit even when that earlier packet is affordable now.
	# Prefer every funded change within the outage. Keep older inputs for
	# catch-up, without shortening an isolated change or a local repair.
	var competing := lagging and recent_width > 0 and recent_width < change_width
	# The third drop can arm a local window between send and request.
	# It only extends past normal on the following tick.
	var retry := _deferred_lag_first >= 0 or protected_width > normal
	var fits := (width - protected_width) * bytes <= available
	var prefer_recent := competing and protected_width == normal
	if change_width > 0 and (prefer_recent or not retry or (lagging and not fits)):
		var compact := maxi(protected_width, recent_width if competing else change_width)
		if compact < width and ((compact - protected_width) * bytes <= available or compact == recent_width):
			_remember_trimmed(omitted)
			width = compact
	# An existing state request may overtake this tick's ordinary send.
	# Share that selection without refilling or charging the same tick twice.
	var extra := (width - protected_width) * bytes
	var cost := maxi(0, extra - _lag_reserved)
	var saved := maxi(0, cost - _lag_credit)
	if saved > 0 and (width != recent_width or saved > savings):
		_deferred_lag_first = tick - width + 1
		return protected_width
	_lag_credit -= cost - saved
	_lag_saved -= saved
	_lag_reserved += cost
	return width

func _remember_trimmed(first: int) -> void:
	if _trimmed_lag_first < 0 or first < _trimmed_lag_first:
		_trimmed_lag_first = first

# These entry overrides reuse netfox's configurations and encoders. Compare
# their native recording/wire steps with netfox when upgrading the dependency.
func transmit_state(tick: int) -> void:
	if _get_owned_state_props().is_empty():
		# We don't own state, don't transmit anything
		return

	if _is_predicted_tick and not _input_property_config.get_properties().is_empty():
		# Don't transmit anything if we're predicting
		# EXCEPT when we're running inputless
		return

	# Include properties we own
	var full_state := _PropertySnapshot.new()

	for property in _get_owned_state_props():
		if _should_broadcast(property, tick):
			full_state.set_value(property.to_string(), property.get_value())

	_on_transmit_state.emit(full_state, tick)

	# No properties to send?
	if full_state.is_empty():
		return

	_confirm_state_tick(tick)
	if rpc_dispatcher.is_valid():
		_pending_state_tick = _latest_state_tick
	else:
		_transmit_recorded_state(tick)

func conclude_tick_loop() -> void:
	if _pending_state_tick >= 0:
		var pending := _pending_state_tick
		_pending_state_tick = -1
		_transmit_recorded_state(pending)
	if _pending_full_ack >= 0:
		_flush_full_ack(NetworkTime.tick)
	_poll_state_recovery()
	super()

func _transmit_recorded_state(tick: int) -> void:
	var is_sending_diffs := NetworkRollback.enable_diff_states
	var is_full_state_tick := not is_sending_diffs or (full_state_interval > 0 and tick > _next_full_state_tick)

	if is_full_state_tick or not _full_state_requests.is_empty():
		var requests := _full_state_requests.duplicate()
		_full_state_requests.clear()
		var audience := _visibility_filter.get_rpc_target_peers() if requests.is_empty() \
			else _visibility_filter.get_visible_peers()
		for peer in audience:
			if requests.has(peer):
				_send_recovery_state(tick, peer)
			else:
				_send_full_state(tick, peer)

		# Recovery does not postpone the normal periodic full-state cadence.
		if is_sending_diffs and is_full_state_tick:
			_next_full_state_tick = tick + full_state_interval
	else:
		# Send diffs to each peer
		for peer in _visibility_filter.get_visible_peers():
			if not _has_connected_peer(peer):
				_ackd_state.erase(peer)
				continue
			var reference_tick := _ackd_state.get(peer, -1) as int
			if reference_tick < 0 or not _state_history.has(reference_tick):
				# Peer hasn't ack'd any tick, or we don't have the ack'd tick
				# Send full state
				_send_full_state(tick, peer)
				continue

			# Prepare diff
			var diff_state_data := _diff_state_encoder.encode(tick, reference_tick, _get_owned_state_props())

			if _diff_state_encoder.get_full_snapshot().size() == _diff_state_encoder.get_encoded_snapshot().size():
				# State is completely different, send full state
				_send_full_state(tick, peer)
			else:
				# Send only diff
				_send_rpc(&"_submit_diff_state", peer, [diff_state_data, tick, reference_tick])

				# Push metrics
				NetworkPerformance.push_full_state(_diff_state_encoder.get_full_snapshot())
				NetworkPerformance.push_sent_state(_diff_state_encoder.get_encoded_snapshot())

func _send_recovery_state(tick: int, peer: int) -> void:
	if not _has_connected_peer(peer):
		_ackd_state.erase(peer)
		return
	var snapshot := _state_history.get_snapshot(tick).as_dictionary()
	var data := _full_state_encoder.encode(tick, _get_owned_state_props())
	_send_rpc(&"_submit_recovery_state", peer, [data, tick])
	NetworkPerformance.push_full_state(snapshot)
	NetworkPerformance.push_sent_state(snapshot)

# Full state uses the existing netfox snapshot wire format.
@rpc("any_peer", "unreliable_ordered", "call_remote")
func _submit_full_state(data: Array, tick: int) -> void:
	if not _is_initialized:
		# Settings not processed yet
		return

	var sender := multiplayer.get_remote_sender_id()
	if not _accept_state(tick, sender): return
	var snapshot := _full_state_encoder.decode(data, _state_property_config.get_properties_owned_by(sender))
	if not _full_state_encoder.apply(tick, snapshot, sender):
		# Invalid data
		return

	_confirm_state_tick(tick)
	if NetworkRollback.enable_diff_states:
		_acknowledge_full_state(sender, tick)

func _reset_full_ack() -> void:
	_ack_link_id = 0
	_last_full_ack = -1
	_last_full_ack_at = -1
	_pending_full_ack = -1

func _acknowledge_full_state(sender: int, tick: int) -> void:
	var link := _authority_link() if sender == 1 else null
	if link == null:
		_reset_full_ack()
		_send_rpc(&"_ack_full_state", sender, [tick])
		return
	if link.get_instance_id() != _ack_link_id:
		_reset_full_ack()
		_ack_link_id = link.get_instance_id()
	if tick <= maxi(_last_full_ack, _pending_full_ack) or (_last_full_ack >= 0 and tick < _latest_state_tick):
		return
	_pending_full_ack = tick
	if _last_full_ack < 0 or tick - _last_full_ack >= FULL_ACK_INTERVAL:
		_send_full_ack(NetworkTime.tick)

func _flush_full_ack(now: int) -> void:
	# A quiet Character can stop publishing before the next interval.
	if now < _last_full_ack_at:
		_reset_full_ack()
		return
	if now - _last_full_ack_at < FULL_ACK_INTERVAL:
		return
	var link := _authority_link()
	if link == null or link.get_instance_id() != _ack_link_id or not NetworkRollback.enable_diff_states:
		_reset_full_ack()
		return
	if _pending_full_ack < NetworkRollback.history_start or not _state_history.has(_pending_full_ack):
		_pending_full_ack = -1
		return
	_send_full_ack(now)

func _send_full_ack(now: int) -> void:
	_last_full_ack = _pending_full_ack
	_pending_full_ack = -1
	_last_full_ack_at = now
	_send_rpc(&"_ack_full_state", 1, [_last_full_ack])

# The router has checked the generation and view. Reliable full ACKs and
# ordered delta ACKs can still overtake each other within that same view.
# Only retained snapshots qualify, so a future tick cannot block recovery.
func _advances_baseline(tick: int) -> bool:
	var peer := multiplayer.get_remote_sender_id()
	return _is_initialized and tick > int(_ackd_state.get(peer, -1)) and _state_history.has(tick)

@rpc("any_peer", "reliable", "call_remote")
func _ack_full_state(tick: int) -> void:
	if _advances_baseline(tick):
		super(tick)

@rpc("any_peer", "unreliable_ordered", "call_remote")
func _ack_diff_state(tick: int) -> void:
	if _advances_baseline(tick):
		super(tick)

# Diff state uses the existing netfox indexed-property wire format.
@rpc("any_peer", "unreliable_ordered", "call_remote")
func _submit_diff_state(data: PackedByteArray, tick: int, reference_tick: int) -> void:
	if not _is_initialized:
		# Settings not processed yet
		return

	var sender = multiplayer.get_remote_sender_id()
	if not _accept_diff_state(tick, reference_tick, sender): return
	var diff_snapshot := _diff_state_encoder.decode(data, _state_property_config.get_properties_owned_by(sender))
	if not _diff_state_encoder.apply(tick, diff_snapshot, reference_tick, sender):
		# Invalid data
		return
	if diff_snapshot.is_empty() and _state_history.has(reference_tick):
		# Native apply accepts unchanged state without retaining this tick. An
		# ACK may select it as the next exact delta baseline, so retain a detached
		# snapshot before confirmation/ACK. Never alias two mutable snapshots.
		_state_history.set_snapshot(tick, _state_history.get_snapshot(reference_tick).merge(diff_snapshot))

	_confirm_state_tick(tick)

	if NetworkRollback.enable_diff_states:
		if diff_ack_interval > 0 and tick > _next_diff_ack_tick:
			# A delayed full ACK must not supersede this newer baseline.
			if _pending_full_ack <= tick:
				_pending_full_ack = -1
			_send_rpc(&"_ack_diff_state", sender, [tick])
			_next_diff_ack_tick = tick + diff_ack_interval

func _accept_state(tick: int, sender: int) -> bool:
	# Native empty-diff apply can succeed without property sanitization, and
	# both decoders mutate version state. Fence ownership before either decode.
	if sender <= 0 or _state_property_config.get_properties_owned_by(sender).is_empty():
		return false
	return not _discard_stale_state(tick, sender)

func _accept_diff_state(tick: int, reference_tick: int, sender: int) -> bool:
	if not _accept_state(tick, sender):
		return false
	if rpc_dispatcher.is_valid() and not _state_history.has(reference_tick) \
			and not _state_property_config.get_properties_owned_by(sender).is_empty():
		_request_full_state(sender)
		return false
	return true

func _confirm_state_tick(tick: int) -> void:
	# reset() seeds a clock fallback, not a received/recorded authority. The
	# first confirmation may legitimately precede that clock at a late join.
	if not _has_confirmed_state or tick > _latest_state_tick:
		_latest_state_tick = tick
		_has_confirmed_state = true
		_input_at_state_progress = _last_input_tick

func forget_peer_ack(peer: int) -> void:
	super(peer)
	if peer == 1:
		_reset_full_ack()
	_full_state_requests.erase(peer)

func _poll_state_recovery() -> void:
	if not rpc_dispatcher.is_valid() or not _is_initialized or not _get_owned_state_props().is_empty(): return
	var age := NetworkTime.tick - _latest_state_tick
	if age >= maxi(1, NetworkRollback.history_limit / 2):
		_request_full_state(root.get_multiplayer_authority())
		return
	# An unreliable outage can outlast the entire turn. Allow one earlier
	# request per stalled World stream, using the ordinary recovery cooldown.
	# A large but advancing RTT alone must not generate reliable traffic.
	if age < STATE_LAG_TICKS or _input_at_state_progress < 0 \
			or _last_input_tick - _input_at_state_progress < STATE_LAG_TICKS:
		return
	var link := _input_link(true)
	if link != null and link.get_instance_id() == _input_link_id:
		_request_full_state(1, true)

func _discard_stale_state(tick: int, sender: int) -> bool:
	if not rpc_dispatcher.is_valid() or tick >= NetworkRollback.history_start: return false
	_stale_state_drops += 1
	if not _has_confirmed_state or _latest_state_tick < NetworkRollback.history_start:
		_request_full_state(sender)
	return true

func _request_full_state(peer: int, early := false) -> void:
	if not rpc_dispatcher.is_valid() or _state_property_config.get_properties_owned_by(peer).is_empty(): return
	var now := Time.get_ticks_usec()
	if now < _next_full_state_request_usec: return
	var input_tick := -1
	var input_data: Array = []
	var owned_input := _get_owned_input_props()
	if not owned_input.is_empty() and not _input_history.is_empty():
		input_tick = _input_history.get_latest_tick()
		# This existing request can beat the ordinary packet to the authority.
		var normal := _input_encoder.redundancy
		if _input_link_id != 0:
			var link := _input_link()
			if link != null and link.get_instance_id() == _input_link_id:
				_input_encoder.redundancy = _input_width(input_tick, normal, early)
			else:
				_reset_input_window()
		input_data = _input_encoder.encode(input_tick, owned_input)
		_input_encoder.redundancy = normal
	_input_at_state_progress = -1
	if early and (input_tick != _last_input_tick or input_data.is_empty() or var_to_bytes(input_data).size() > INPUT_VALUE_BYTES):
		return
	_next_full_state_request_usec = now + FULL_STATE_REQUEST_INTERVAL_USEC
	_send_rpc(&"_request_full_state", peer, [input_tick, input_data])

func receive_full_state_request(input_tick: int, input_data: Array, sender: int) -> void:
	if not _is_initialized or not rpc_dispatcher.is_valid() or _get_owned_state_props().is_empty(): return
	if input_tick >= 0 and not input_data.is_empty():
		receive_input(input_tick, input_data, sender)
	_full_state_requests[sender] = true
