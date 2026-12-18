extends _RollbackHistoryTransmitter
## Internal MoveSync rollback publication and reliable baseline recovery.
## The stable router owns entity generations, view periods and input admission.

var _has_confirmed_state := false
var _pending_state_tick: int = -1
const FULL_STATE_REQUEST_INTERVAL_USEC := 250000
var _next_full_state_request_usec: int = 0
var _full_state_requests: Dictionary[int, bool] = {}
var _stale_state_drops: int = 0

func reset() -> void:
	super()
	_pending_state_tick = -1
	_has_confirmed_state = false
	_next_full_state_request_usec = 0
	_full_state_requests.clear()
	_stale_state_drops = 0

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
		_send_rpc(&"_ack_full_state", sender, [tick])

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
	_latest_state_tick = maxi(_latest_state_tick, tick) if _has_confirmed_state else tick
	_has_confirmed_state = true

func forget_peer_ack(peer: int) -> void:
	super(peer)
	_full_state_requests.erase(peer)

func _poll_state_recovery() -> void:
	if not rpc_dispatcher.is_valid() or not _is_initialized or not _get_owned_state_props().is_empty(): return
	if NetworkTime.tick - _latest_state_tick >= maxi(1, NetworkRollback.history_limit / 2):
		_request_full_state(root.get_multiplayer_authority())

func _discard_stale_state(tick: int, sender: int) -> bool:
	if not rpc_dispatcher.is_valid() or tick >= NetworkRollback.history_start: return false
	_stale_state_drops += 1
	if not _has_confirmed_state or _latest_state_tick < NetworkRollback.history_start:
		_request_full_state(sender)
	return true

func _request_full_state(peer: int) -> void:
	if not rpc_dispatcher.is_valid() or _state_property_config.get_properties_owned_by(peer).is_empty(): return
	var now := Time.get_ticks_usec()
	if now < _next_full_state_request_usec: return
	_next_full_state_request_usec = now + FULL_STATE_REQUEST_INTERVAL_USEC
	var input_tick := -1
	var input_data: Array = []
	var owned_input := _get_owned_input_props()
	if not owned_input.is_empty() and not _input_history.is_empty():
		input_tick = _input_history.get_latest_tick()
		input_data = _input_encoder.encode(input_tick, owned_input)
	_send_rpc(&"_request_full_state", peer, [input_tick, input_data])

func receive_full_state_request(input_tick: int, input_data: Array, sender: int) -> void:
	if not _is_initialized or not rpc_dispatcher.is_valid() or _get_owned_state_props().is_empty(): return
	if input_tick >= 0 and not input_data.is_empty():
		receive_input(input_tick, input_data, sender)
	_full_state_requests[sender] = true
