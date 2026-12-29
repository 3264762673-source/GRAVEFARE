extends RefCounted
## Internal owner-prediction adapter over netfox's existing history and scheduler.
## It owns no clock, entity registry, network endpoint or session lifecycle.

const MAX_INPUT_FUTURE_TICKS := SimulationEntity.MAX_INPUT_FUTURE_TICKS
const CONTROLS_LEASE_TICKS := 8
const PresentationBuffer := preload("../interpolation/snapshot_interpolation/snapshot_buffer.gd")
const OwnerMotionMetrics := preload("../monitoring/owner_motion_metrics.gd")
const CorrectionSmoother := preload("../interpolation/snapshot_interpolation/exponential_smoother.gd")
const CORRECTION_RESPONSE_RATE := 10.0
# Yield between model steps so delayed authority cannot monopolize polling and
# rendering. A single game callback is atomic and can exceed this soft budget.
const REPLAY_FRAME_BUDGET_USEC := 8000

class SampledInput extends _PropertySnapshot:
	var captured_tick: int

	func _init(values: Dictionary, tick: int) -> void:
		super(values)
		captured_tick = tick

class ReplayDriver extends RefCounted:
	var callback: Callable
	var result: Error = OK

	func _rollback_tick(delta: float, tick: int, _fresh: bool) -> void:
		var returned: Variant = callback.call(delta, tick)
		result = returned as Error if returned is int else ERR_INVALID_DATA

var controls_ack: int = 0
var actions_ack: int = 0
var last_error: Error = OK
var was_rebased: bool = false
var metrics: OwnerMotionMetrics

var _rollback: Node
const DisplayGuard := preload("owner_prediction_guard.gd")
const OwnerHistory := preload("owner_prediction_history.gd")
var _owner_history: OwnerHistory
var _display_guard: DisplayGuard
var _history_limit: int:
	get: return _owner_history.limit(_rollback.history_limit, _time.tickrate) if _owner_history != null else _rollback.history_limit
var _time: Node
var _adapter: WeakRef
var _input: WeakRef
var _state_fields: Array[String] = []
var _input_fields: Array[String] = []
var _state_paths: Dictionary[String, String] = {}
var _input_paths: Dictionary[String, String] = {}
var _neutral_input: _PropertySnapshot
var _input_sequences: Dictionary[int, int] = {}
var _states := _PropertyHistoryBuffer.new()
var _inputs := _PropertyHistoryBuffer.new()
# Per-pass input projection; immutable captured frames remain in _inputs.
var _playback_inputs := _PropertyHistoryBuffer.new()
var _cache: PropertyCache
var _state_config := _PropertyConfig.new()
var _input_config := _PropertyConfig.new()
var _recorder := _RollbackHistoryRecorder.new()
var _skipset := _Set.new()
var _driver := ReplayDriver.new()
var _after_replay: Callable
var _authority_tick: int = -1
var _predicted_tick: int = -1
var _requested_tick: int = -1
var _sampled_timeline := false
var _sampled_frontier := -1
var _loop_from: int = -1
var _loop_to: int = -1
var _prepared_tick: int = -1
var _batch_history := false
var _incremental := false
var _incremental_guard: Callable
var _dirty_from := -1
var _configured := false
var _baseline := false
var _failed := false
var _paused := false
var _presentation_pending := false
var _presentation_frontier := -1
var _completed_authority_tick := -1
var _presentation_started_tick := -1
var _presentation_fraction := 0.0
var _response_input_tick := -1
var _response_bias := 0.0
var _response_strength := 0.0
# The shared interpolator retains the completed motion pair; this snapshot
# retains exact discrete State while reconciliation replaces scratch history.
var _interpolator: TickInterpolator
var _presentation_after: _PropertySnapshot
var _motion_fields: Dictionary[String, String] = {}
var _replay_started_usec := 0
var _replay_work := 0
var _replay_sequence := -1
var _replay_budget_exhausted := false
var _history_expirations := 0
var _history_expired_at_ms := -1
var _history_recovery_ms := -1


func configure(adapter: Node, input_adapter: Node, state_fields: Array[String],
		input_fields: Array[String], simulate: Callable, neutral_values: Dictionary = {},
		after_replay: Callable = Callable(), motion_fields: Dictionary[String, String] = {},
		incremental: bool = false, incremental_guard: Callable = Callable()) -> Error:
	clear()
	if not is_instance_valid(adapter) or not is_instance_valid(input_adapter) \
			or not adapter.is_inside_tree() or not input_adapter.is_inside_tree() \
			or not simulate.is_valid() or state_fields.is_empty():
		return ERR_INVALID_PARAMETER
	_rollback = adapter.get_tree().root.get_node_or_null("NetworkRollback")
	_time = adapter.get_tree().root.get_node_or_null("NetworkTime")
	if _rollback == null or _time == null:
		return ERR_UNCONFIGURED
	var api := adapter.get_multiplayer()
	if api == null or not api.has_multiplayer_peer() or api.is_server() \
			or (input_adapter != adapter and input_adapter.get_multiplayer_authority() != api.get_unique_id()) \
			or adapter.get_multiplayer_authority() != 1:
		return ERR_UNAUTHORIZED
	_adapter = weakref(adapter)
	_input = weakref(input_adapter)
	_state_fields.assign(state_fields)
	_input_fields.assign(input_fields)
	_motion_fields.assign(motion_fields)
	for field: String in _motion_fields:
		if field not in _state_fields or StringName(_motion_fields[field]) not in PresentationBuffer.INTERPOLATED_FIELDS:
			clear()
			return ERR_INVALID_PARAMETER
	# Batch history reads the same field maps that EntitySync exposes to Godot.
	# Only the per-property recorder needs to resolve every path through Netfox.
	_batch_history = input_adapter == adapter and _can_use_batch_history(adapter)
	_cache = PropertyCache.new(adapter)
	_state_config.local_peer_id = api.get_unique_id()
	_input_config.local_peer_id = api.get_unique_id()
	var neutral := {}
	for field: String in _state_fields:
		var path := PropertyEntry.make_path(adapter, adapter, field)
		if _state_paths.has(field) or (not _batch_history and not _cache.get_entry(path).is_valid()):
			clear()
			return ERR_INVALID_PARAMETER
		_state_paths[field] = path
	for field: String in _input_fields:
		var path := PropertyEntry.make_path(adapter, input_adapter, field)
		if _input_paths.has(field) or (not _batch_history and not _cache.get_entry(path).is_valid()):
			clear()
			return ERR_INVALID_PARAMETER
		_input_paths[field] = path
		neutral[field] = input_adapter.get_indexed(field)
	if not _batch_history:
		_state_config.set_properties_from_paths(_state_paths.values(), _cache)
		_input_config.set_properties_from_paths(_input_paths.values(), _cache)
	# Plain value fields are immutable across apply_tick: share one private,
	# validated neutral snapshot instead of allocating it for each replay step.
	_neutral_input = _snapshot(neutral_values if not neutral_values.is_empty() else neutral, _input_paths)
	if _neutral_input == null:
		clear()
		return ERR_INVALID_DATA
	# MoveSync's existing interpolator owns continuous-field sampling. It
	# stays outside the tree because typed State and the displayed node differ.
	_interpolator = TickInterpolator.new()
	_interpolator.root = adapter
	for field: String in _motion_fields: _interpolator.properties.append(_state_paths[field])
	for field: String in _motion_fields:
		if _motion_fields[field] == "position": _interpolator.correction_properties.append(_state_paths[field])
	_interpolator.process_settings()
	for field: String in _motion_fields:
		var name := StringName(_motion_fields[field])
		_interpolator._interpolators[_state_paths[field]] = func(a: Variant, b: Variant, f: float) -> Variant:
			return PresentationBuffer._interpolate_field(name, a, b, f)
	_recorder.configure(_states, _playback_inputs, _state_config, _input_config, _cache, _skipset)
	_incremental = incremental and _batch_history
	_incremental_guard = incremental_guard
	_driver.callback = simulate
	_after_replay = after_replay
	_configured = true
	_rollback.before_loop.connect(_before_loop)
	_rollback.after_loop.connect(_after_loop)
	return OK


## Complete authoritative state S(tick), already decoded by the typed boundary.
## Validation and copying finish before any history, cursor or live property write.
## actions_unchanged 要求调用方已对后续动作计划的变化标记失效；默认仍保守处理 ACK 变化。
func install_checkpoint(tick: int, flat_state: Dictionary,
		control_cursor: int = 0, action_cursor: int = 0, actions_unchanged: bool = false) -> Error:
	if not _current():
		return ERR_UNCONFIGURED
	if _rollback.is_rollback():
		return ERR_BUSY
	if tick < 0 or tick < _authority_tick or control_cursor < controls_ack or action_cursor < actions_ack:
		return ERR_INVALID_PARAMETER
	if tick == _authority_tick and _baseline:
		return ERR_ALREADY_EXISTS
	var expired_history: bool = tick < int(_time.tick) - _history_limit
	var snapshot := _snapshot(flat_state, _state_paths)
	if snapshot == null:
		return ERR_INVALID_DATA
	var restored: SimState
	if _batch_history:
		restored = (_adapter.get_ref() as EntitySync)._state_from_values(flat_state)
		if restored == null: return ERR_INVALID_DATA
	if metrics != null and _states.has(tick):
		for field: String in _motion_fields:
			if _motion_fields[field] != "position": continue
			var previous: Variant = _states.get_snapshot(tick).get_value(_state_paths[field])
			var current: Variant = flat_state[field]
			if (previous is Vector2 and current is Vector2) or (previous is Vector3 and current is Vector3):
				metrics.corrected(previous.distance_to(current))
	was_rebased = expired_history or (_authority_tick >= 0 and tick - _authority_tick > _history_limit)
	if was_rebased:
		if metrics != null: metrics.reset_owner()
		_clear_presentation()
		_inputs.clear()
		_sampled_frontier = -1
		_input_sequences.clear()
		_requested_tick = tick
	# 比较的是同一步完整冻结状态；输入退休后还要验证未来选择是否变化。
	_check_incremental_dependencies()
	var reusable: bool = _incremental and _batch_history and _baseline and not was_rebased \
		and not _failed and not _paused and tick <= _predicted_tick and _states.has(tick) \
		and (_dirty_from < 0 or _dirty_from >= tick) and (action_cursor == actions_ack or actions_unchanged) \
		and _states.get_snapshot(tick).equals(snapshot)
	var selections: Array[_PropertySnapshot] = []
	if reusable: selections = _input_selections(tick)
	_retire_acked_inputs(tick, control_cursor)
	if reusable:
		_invalidate_changed_inputs(tick, selections)
		_authority_tick = tick
		controls_ack = control_cursor
		actions_ack = action_cursor
		# A matching checkpoint can reuse a partial replay. It does not
		# replace the interpolator's completed interval or end its wait.
		if metrics != null: metrics.acknowledged(control_cursor)
		_recorder.set_latest_state_tick(_predicted_tick)
		_apply_state_history(_predicted_tick)
		_trim(_predicted_tick)
		return OK
	# Keep the completed display interval while this correction is scratch.
	# Entry/reset and hard rebase stay immediate.
	_presentation_pending = _baseline and not was_rebased
	_dirty_from = -1
	_states.clear()
	_states.set_snapshot(tick, snapshot)
	_authority_tick = tick
	_predicted_tick = tick
	_requested_tick = maxi(_requested_tick, tick)
	controls_ack = control_cursor
	actions_ack = action_cursor
	if metrics != null: metrics.acknowledged(control_cursor)
	_baseline = true
	_failed = false
	last_error = OK
	_recorder.set_latest_state_tick(tick)
	if _batch_history: (_adapter.get_ref() as EntitySync)._state = restored
	else: _recorder.apply_state(tick)
	if not _presentation_pending or _presentation_after == null:
		_interpolator.clear_state()
		_interpolator.teleport()
	_trim(tick)
	return OK


## Freeze one input frame. Later calls cannot rewrite an accepted frame.
func record_input(tick: int, values: Dictionary, sequence: int = -1) -> Error:
	if not _current():
		return ERR_UNCONFIGURED
	if tick < 0 or (_baseline and tick < _authority_tick) \
			or tick > int(_time.tick) + MAX_INPUT_FUTURE_TICKS:
		return ERR_INVALID_PARAMETER
	var snapshot := _snapshot(values, _input_paths)
	if snapshot == null:
		return ERR_INVALID_DATA
	if _inputs.has(tick):
		return OK if _inputs.get_snapshot(tick).equals(snapshot) else ERR_ALREADY_EXISTS
	var selections := _input_selections(tick)
	_inputs.set_snapshot(tick, snapshot)
	_invalidate_changed_inputs(tick, selections)
	_input_sequences[tick] = sequence if sequence >= 0 else tick
	_trim(maxi(tick, _authority_tick))
	return OK


## Fresh intent selects the current uncommitted interval, not a future FIFO slot.
## Replace speculative selections, never frozen payloads or raw historical work.
func sample_input(tick: int, values: Dictionary, sequence: int) -> Error:
	if not _current(): return ERR_UNCONFIGURED
	if not _baseline:
		# The rollback loop can expire history between input samples. Report
		# the same timeout so the owner requests a fresh baseline in either order.
		return ERR_TIMEOUT if _history_expired_at_ms >= 0 else ERR_UNCONFIGURED
	if tick != int(_time.tick) or sequence <= controls_ack: return ERR_INVALID_PARAMETER
	if tick - _authority_tick > _history_limit: return predict_to(tick + 1)
	var sampled := maxi(tick, _authority_tick)
	var limit := mini(tick + MAX_INPUT_FUTURE_TICKS, _authority_tick + _history_limit - 1)
	if sampled < _authority_tick or sampled > limit: return ERR_BUSY
	var frozen := _snapshot(values, _input_paths)
	if frozen == null: return ERR_INVALID_DATA
	# Raw records remain pinned. Synthetic neutral samples have no sequence.
	if _input_sequences.has(sampled) and not _inputs.get_snapshot(sampled) is SampledInput:
		return ERR_BUSY
	var changed_motion_input: bool = _display_guard != null and _display_guard.tiered() and not _selected_input(sampled).equals(frozen)
	var superseded: Array[int] = []
	for frame: int in _inputs.ticks():
		if frame < sampled or not _inputs.get_snapshot(frame) is SampledInput: continue
		if _input_sequences[frame] >= sequence: return ERR_INVALID_PARAMETER
		superseded.append(frame)
	var selections := _input_selections(sampled)
	for frame: int in superseded:
		_inputs.erase(frame)
		_input_sequences.erase(frame)
	_inputs.set_snapshot(sampled, SampledInput.new(frozen.as_dictionary(), tick))
	_input_sequences[sampled] = sequence
	_invalidate_changed_inputs(sampled, selections)
	if changed_motion_input: _response_input_tick = sampled
	_sampled_frontier = sampled + 1
	_sampled_timeline = true
	_trim(maxi(sampled, _authority_tick))
	return predict_to(sampled + 1)


## Request a frontier, not a second tick loop. NetworkRollback remains scheduler.
func predict_to(tick: int) -> Error:
	if not _current() or not _baseline:
		return ERR_UNCONFIGURED
	if tick < _authority_tick:
		return ERR_INVALID_PARAMETER
	if tick - _authority_tick > _history_limit:
		if _history_expired_at_ms < 0:
			_history_expirations += 1
			_history_expired_at_ms = Time.get_ticks_msec()
		_baseline = false
		_clear_presentation()
		_states.clear()
		_inputs.clear()
		_sampled_frontier = -1
		_input_sequences.clear()
		last_error = ERR_TIMEOUT
		if metrics != null:
			metrics.replay(int(_time.tick), _authority_tick, _predicted_tick, tick, -1,
				0, 0.0, "history_expired", _time.tickrate)
		return ERR_TIMEOUT
	_requested_tick = maxi(_requested_tick, tick)
	return OK


func authority_tick() -> int:
	return _authority_tick


func predicted_tick() -> int:
	return _predicted_tick


func has_baseline() -> bool:
	return _baseline and _current()


## Exhaustion is bounded waiting, not a disconnect or permission decision.
func is_exhausted() -> bool:
	if not has_baseline() or _paused or last_error != OK:
		return false
	var limit: int = _authority_tick + _history_limit
	return _predicted_tick >= limit and maxi(_requested_tick, int(_time.tick) + _future_input_ticks()) > limit


func bind_presentation_guard(guard: DisplayGuard) -> void:
	if _display_guard != null and _display_guard != guard: _display_guard.cancel_handoff()
	_display_guard = guard
	# Retain tick interpolation. Only one layer may smooth position errors.
	if guard.tiered(): _interpolator.correction_properties.clear()


## Whether canonical scratch State is ready for direct publication.
## A pending correction may still render the preceding completed interval.
func presentation_ready() -> bool:
	return _current() and _baseline and (not _presentation_pending or _paused)


## Project a detached view through MoveSync's existing continuous-field sampler.
## MoveSync samples one completed replay interval; no second clock.
## Canonical State, ACKs and discrete fields are never interpolated.
func interpolate_presentation(values: Dictionary, delta: float = -1.0) -> bool:
	if not _current() or not _baseline: return false
	if _paused: return true
	if _presentation_pending:
		if _presentation_after == null: return false
		# All displayed fields belong to the completed result, including discrete
		# values. Scratch authority must not leak through a non-motion property.
		for field: String in _state_paths:
			values[field] = _presentation_after.get_value(_state_paths[field])
	if _presentation_started_tick < 0 or _motion_fields.is_empty(): return true
	# A stalled frontier finishes once and holds. Repeated render frames or a
	# correction of the same frontier must not restart an interpolation cycle.
	var fraction := clampf(float(int(_time.tick) - _presentation_started_tick) + _time.tick_factor, 0.0, 1.0)
	if _future_input_ticks() == 0 and _presentation_frontier == _response_input_tick + 1 and delta >= 0.0:
		if _response_bias < 0.0:
			var frames := Engine.get_frames_per_second()
			var seconds := maxf(delta, 1.0 / frames) if frames > 0 else delta
			_response_bias = minf(0.5, seconds * _time.tickrate) * _response_strength
		fraction += (1.0 - fraction) * _response_bias
	_presentation_fraction = maxf(_presentation_fraction, fraction)
	var weight := CorrectionSmoother.weight(delta, CORRECTION_RESPONSE_RATE) if delta >= 0.0 else -1.0
	var sampled := _interpolator.sample_state(_presentation_fraction, weight)
	for field: String in _motion_fields:
		var path := _state_paths[field]
		if not sampled.has(path): continue
		var candidate: Variant = sampled.get_value(path)
		if PresentationBuffer._field_value_is_writable(StringName(_motion_fields[field]), candidate):
			values[field] = candidate
	return true


func _clear_presentation() -> void:
	if _display_guard != null: _display_guard.cancel_handoff()
	_response_input_tick = -1
	_response_bias = 0.0
	_response_strength = 0.0
	if _interpolator != null: _interpolator.clear_state()
	if _display_guard != null: _display_guard.catchup_velocity = null
	_presentation_after = null
	_presentation_frontier = -1
	_completed_authority_tick = -1
	_presentation_started_tick = -1
	_presentation_fraction = 0.0


## A dependency barrier pauses the existing owner; it does not retire histories.
## True reports entry into the pause so the caller restores authority only once.
func set_paused(value: bool) -> bool:
	var entered := value and not _paused
	if entered: invalidate_from(_authority_tick)
	_paused = value
	if value:
		_clear_presentation()
		_loop_from = -1
		_loop_to = -1
		_prepared_tick = -1
	elif last_error == ERR_BUSY:
		last_error = OK
		_failed = false
	return entered


func _before_loop() -> void:
	_replay_work = 0
	_replay_budget_exhausted = false
	_replay_sequence = -1
	_loop_from = -1
	_loop_to = -1
	_prepared_tick = -1
	if _paused or not _current() or not _baseline or _requested_tick < _authority_tick:
		return
	_check_incremental_dependencies()
	if int(_time.tick) - _authority_tick > _history_limit:
		predict_to(int(_time.tick))
		return
	# on_tick captures intent before NetworkTime increments its tick. The
	# after_tick_loop scheduler sees the incremented clock. Tiered presentation
	# stops at the captured interval; compatibility callers retain the extra
	# completed interval even when authority overtakes the preceding capture.
	if _sampled_timeline and _future_input_ticks() != 0:
		_requested_tick = maxi(_requested_tick, int(_time.tick) + 1)
	_loop_from = _authority_tick
	_loop_to = mini(_requested_tick, _authority_tick + _history_limit)
	# The frontier is S(t+1), after the interval whose input is sampled at t.
	_loop_to = mini(_loop_to, _input_frontier())
	if _incremental and _batch_history:
		if _loop_to < _predicted_tick:
			# 保留已计算的目标状态；多出的未来必须丢弃，以便后续使用新输入。
			var retained: int = _loop_to if _loop_to >= _authority_tick and _states.has(_loop_to) else _authority_tick
			for tick: int in _states.ticks():
				if tick > retained: _states.erase(tick)
			_predicted_tick = retained
		_loop_from = _predicted_tick
		if _dirty_from >= 0: _loop_from = maxi(_authority_tick, mini(_loop_from, _dirty_from))
	_playback_inputs.clear()
	_failed = false
	_recorder.set_latest_state_tick(_loop_from)
	# Do not submit this retained range to the shared native window. Its own
	# synchronizers keep their original signals, history limit and cursor.


## 动作、新输入和依赖恢复共用最早失效边界，S(tick) 本身仍然有效。
func invalidate_from(tick: int) -> void:
	if not _baseline: return
	var start := maxi(tick, _authority_tick)
	# S(start) stays valid, but a later displayed endpoint can include a
	# rejected action. Neither prefix reuse nor a newer completion stamp
	# can release the hold until a replacement interval is published.
	if _display_guard != null and start < _presentation_frontier:
		_presentation_pending = true
		_completed_authority_tick = -1
	if tick >= _predicted_tick: return
	_dirty_from = start if _dirty_from < 0 else mini(_dirty_from, start)


func _check_incremental_dependencies() -> void:
	if not _incremental or not _incremental_guard.is_valid(): return
	var available: Variant = _incremental_guard.call()
	if available is bool and available: return
	# 新的外部依赖使已有未来失效；后续维持保守路径直到重新绑定。
	invalidate_from(_authority_tick)
	_incremental = false


func _selected_input(tick: int, track_sequence: bool = false) -> _PropertySnapshot:
	if _inputs.is_empty(): return _neutral_input
	# A sample's capture tick is never later than its slot. Older slots cannot
	# be live, and the newest slot still supersedes all earlier ones on expiry.
	for offset: int in CONTROLS_LEASE_TICKS:
		var input_tick := tick - offset
		if input_tick < 0: break
		if not _inputs.has(input_tick): continue
		var selected := _inputs.get_snapshot(input_tick)
		if selected is SampledInput and tick - selected.captured_tick >= CONTROLS_LEASE_TICKS:
			return _neutral_input
		if track_sequence:
			_replay_sequence = maxi(_replay_sequence, _input_sequences.get(input_tick, -1))
		return selected
	return _neutral_input


func _input_selections(start: int) -> Array[_PropertySnapshot]:
	var result: Array[_PropertySnapshot] = []
	if _incremental and _batch_history:
		for tick: int in range(start, _predicted_tick): result.append(_selected_input(tick))
	return result


func _invalidate_changed_inputs(start: int, previous: Array) -> void:
	for index: int in previous.size():
		if not previous[index].equals(_selected_input(start + index)):
			invalidate_from(start + index)
			return


func _prepare_tick(tick: int) -> void:
	_prepared_tick = -1
	if not _in_range(tick):
		return
	var selected := _selected_input(tick, true)
	if _batch_history:
		_apply_state_history(tick)
		var binding := _adapter.get_ref() as EntitySync
		# Small schemas keep the cheaper per-property path.
		var input_count := _input_paths.size()
		if input_count > 1 and binding._kind != null and binding._kind.controls_schema != null \
				and binding._kind.controls_schema._native_layout_bounded \
				and input_count == binding._control_fields.size():
			var controls := {}
			for field: String in _input_paths: controls[field] = selected.get_value(_input_paths[field])
			var status := binding._restore_controls_values(controls, true)
			if status != OK:
				_failed = true
				last_error = status
				return
		else:
			for field: String in _input_paths: binding.set(field, selected.get_value(_input_paths[field]))
	else:
		# Only the legacy recorder reads the per-pass input projection.
		_playback_inputs.set_snapshot(tick, selected)
		_recorder.apply_tick(tick)
	_prepared_tick = tick


func _process_tick(tick: int) -> void:
	if not _in_range(tick) or _prepared_tick != tick:
		return
	_driver.result = OK
	_rollback.process_rollback(_driver, _time.ticktime, tick, tick >= _predicted_tick)
	_replay_work += 1
	if _driver.result != OK:
		_failed = true
		last_error = _driver.result


func _record_tick(tick: int) -> void:
	if not _in_range(tick - 1) or _prepared_tick != tick - 1:
		return
	if _batch_history:
		var binding := _adapter.get_ref() as EntitySync
		var flat: Dictionary = binding._schema._accessors.flat(binding._state)
		var values := {}
		for field: String in _state_paths: values[_state_paths[field]] = flat[field]
		_states.set_snapshot(tick, _PropertySnapshot.new(values))
	else:
		_recorder.record_state(tick)
	# The native recorder merges into a fresh snapshot. Admitted fields are
	# value types or serialized references, so no second container copy is needed.
	_predicted_tick = tick


func _after_loop() -> void:
	if not _current() or not _baseline:
		return
	# The existing network cycle triggers one bounded owner replay. Reuse the
	# same recorder and rollback dispatcher without extending netfox's loop or
	# exposing this owner's retained/future intervals to legacy synchronizers.
	# Held Controls do not allocate extra world time or change the native cursor.
	_replay_started_usec = Time.get_ticks_usec()
	for tick: int in range(_loop_from, _loop_to):
		if not _in_range(tick): break
		if _replay_work > 0 and Time.get_ticks_usec() - _replay_started_usec >= REPLAY_FRAME_BUDGET_USEC:
			_replay_budget_exhausted = true
			_presentation_pending = true
			break
		_prepare_tick(tick)
		_process_tick(tick)
		_record_tick(tick + 1)
	if not _current(): return
	if _failed:
		_clear_presentation()
		for tick: int in _states.ticks():
			if tick > _authority_tick:
				_states.erase(tick)
		_predicted_tick = _authority_tick
	if not _failed and _loop_from >= 0:
		_dirty_from = _predicted_tick if _replay_budget_exhausted else -1
	_apply_state_history(_predicted_tick)
	var requested := mini(_requested_tick, _authority_tick + _history_limit)
	if _future_input_ticks() == 0: requested = mini(requested, _input_frontier())
	if not _paused and (_failed or _predicted_tick >= maxi(_loop_to, requested)):
		_presentation_pending = false
	_trim(_predicted_tick)
	_prepared_tick = -1
	# Every recorded prefix ends at a complete model step. Under sustained lag,
	# publish a newer completed interval instead of holding an old pose forever.
	# A correction still behind the displayed frontier remains scratch; yielding
	# must never expose that older prefix or change authority ACKs.
	var publish_prefix := _replay_budget_exhausted and _predicted_tick > _presentation_frontier
	if not _paused and not _failed and (not _presentation_pending or publish_prefix):
		var corrected_previous: _PropertySnapshot = _states.get_snapshot(_presentation_frontier) \
			if _states.has(_presentation_frontier) else null
		var before := _states.get_snapshot(_predicted_tick - 1)
		var after := _states.get_snapshot(_predicted_tick)
		if _display_guard != null:
			if _display_guard.tiered():
				for field: String in _motion_fields:
					if _motion_fields[field] == "position":
						var path := _state_paths[field]
						_record_guard_interval(path, before, after)
						# Only a replacement at the same frontier measures error.
						if _presentation_after != null and corrected_previous != null:
							_display_guard.reconcile(_presentation_after.get_value(path), corrected_previous.get_value(path))
						elif _presentation_after != null and _presentation_frontier < _authority_tick and after.has(path):
							_display_guard.handoff()
			if _display_guard.active(): corrected_previous = null
		if _predicted_tick != _presentation_frontier: _prepare_input_response(before, after)
		_completed_authority_tick = _authority_tick
		_presentation_after = after
		_interpolator.set_state_pair(before, _presentation_after, corrected_previous)
		if _predicted_tick != _presentation_frontier:
			_presentation_frontier = _predicted_tick
			_presentation_started_tick = int(_time.tick)
			_presentation_fraction = 0.0
	if _history_expired_at_ms >= 0 and not _paused and not _failed \
			and _replay_work > 0 and _presentation_frontier > _authority_tick:
		_history_recovery_ms = Time.get_ticks_msec() - _history_expired_at_ms
		_history_expired_at_ms = -1
	if _after_replay.is_valid(): _after_replay.call()
	if metrics != null and _current():
		metrics.replay(int(_time.tick), _authority_tick, _predicted_tick, _requested_tick, _replay_sequence, _replay_work,
			float(Time.get_ticks_usec() - _replay_started_usec) / 1000.0, _hold_reason(), _time.tickrate)


# Tiered owner presentation uses the last sampled interval. No unsampled input
# can rewrite an interval that was already displayed. Other callers retain +1.
func _future_input_ticks() -> int:
	return 0 if _sampled_timeline and _display_guard != null and _display_guard.tiered() else 1


# A clock tick cannot grant an interval whose Controls capture was skipped.
# New authority remains a complete legal anchor even without fresh input.
func _input_frontier() -> int:
	return maxi(_authority_tick, mini(_sampled_frontier, int(_time.tick))) if _future_input_ticks() == 0 else int(_time.tick) + 1


# Give a changed input one prompt response within its first completed interval.
# Small steering changes receive proportionally less bias; steady motion keeps
# ordinary interpolation. The render pass freezes one frame's bounded allowance.
func _prepare_input_response(before: _PropertySnapshot, after: _PropertySnapshot) -> void:
	_response_bias = 0.0
	_response_strength = 0.0
	if _future_input_ticks() != 0 or _predicted_tick != _response_input_tick + 1: return
	for field: String in _motion_fields:
		if _motion_fields[field] != "position": continue
		var path := _state_paths[field]
		if not before.has(path) or not after.has(path): continue
		var step: Variant = after.get_value(path) - before.get_value(path)
		if not (step is Vector2 or step is Vector3): continue
		var previous: Variant = step * 0.0
		if _presentation_after != null and _interpolator._state_from.has(path):
			previous = _presentation_after.get_value(path) - _interpolator._state_from.get_value(path)
		var length: float = maxf(step.length(), previous.length())
		if length > 0.000001:
			_response_strength = minf(1.0, (step - previous).length() / length)
			_response_bias = -1.0 if _response_strength > 0.0 else 0.0
		return


func _record_guard_interval(path: String, before: _PropertySnapshot, after: _PropertySnapshot) -> void:
	var position: Variant = after.get_value(path)
	var displacement: Variant = position - before.get_value(path) if before.has(path) else null
	var preceding_velocity: Variant = _display_guard.motion_velocity
	_display_guard.moving_interval = displacement != null and not displacement.is_zero_approx()
	_display_guard.motion_velocity = displacement * _time.tickrate if displacement != null else null
	if not _display_guard.retains_velocity():
		_display_guard.catchup_velocity = null
		return
	# A checkpoint with no replay step gives us a position but no new speed.
	# Keep the last completed motion until another pair or a reset replaces it.
	if displacement == null: return
	if _display_guard.moving_interval:
		_display_guard.catchup_velocity = _display_guard.motion_velocity
		return
	if _presentation_frontier <= 0 or _predicted_tick <= _presentation_frontier:
		return
	# The latest pair can be stationary after crossing a moving interval.
	# Walk only the newly crossed prefix and the previous interpolation pair.
	for tick: int in range(_predicted_tick - 2, _presentation_frontier - 2, -1):
		var prior := _states.get_snapshot(tick)
		if not prior.has(path):
			# A normal checkpoint can replace replay history while keeping the previous display pair.
			if _presentation_after != null and typeof(preceding_velocity) == typeof(position) \
					and preceding_velocity.is_finite() and not preceding_velocity.is_zero_approx():
				_display_guard.catchup_velocity = preceding_velocity
			break
		var crossed: Variant = position - prior.get_value(path)
		if not crossed.is_zero_approx():
			_display_guard.catchup_velocity = crossed * _time.tickrate
			break


# Passive telemetry: this stays live even when expiry prevents another replay.
func _monitoring_health() -> Dictionary:
	if not _current(): return {}
	var used := maxi(0, maxi(int(_time.tick), _requested_tick) - _authority_tick) if _authority_tick >= 0 else -1
	var remaining := maxi(0, _history_limit - used) if used >= 0 else -1
	return {"reason": "history_expired" if _history_expired_at_ms >= 0 and not _baseline else _hold_reason(),
		"baseline": _baseline, "paused": _paused,
		"history_limit_ticks": _history_limit,
		"history_used_ticks": used if used >= 0 else null,
		"history_remaining_ticks": remaining if remaining >= 0 else null,
		"history_remaining_ms": 1000.0 * remaining / _time.tickrate if remaining >= 0 and _time.tickrate > 0 else null,
		"history_expirations": _history_expirations,
		"history_recovery_pending": _history_expired_at_ms >= 0,
		"history_stopped_ms": Time.get_ticks_msec() - _history_expired_at_ms if _history_expired_at_ms >= 0 else null,
		"history_last_recovery_ms": _history_recovery_ms if _history_recovery_ms >= 0 else null}


func _hold_reason() -> String:
	if not _baseline: return "no_baseline"
	if _paused: return "dependency"
	if _failed: return "model_failure"
	if _replay_budget_exhausted: return "frame_budget"
	if is_exhausted(): return "history_budget"
	if _presentation_pending: return "awaiting_replay"
	if _predicted_tick >= int(_time.tick) + _future_input_ticks(): return "advancing"
	return "no_requested_interval"


## Called after EntitySync publishes the detached owner pose.
func observe_presentation(values: Dictionary) -> void:
	if metrics == null: return
	var position := Vector3.ZERO
	var speed := 0.0
	var velocity := Vector3.ZERO
	var has_position := false
	for field: String in _motion_fields:
		var value: Variant = values.get(field)
		if _motion_fields[field] == "position":
			if value is Vector3:
				position = value
				has_position = true
			elif value is Vector2:
				position = Vector3(value.x, value.y, 0.0)
				has_position = true
		elif _motion_fields[field] == "velocity" and (value is Vector2 or value is Vector3):
			speed = value.length()
			velocity = Vector3(value.x, value.y, 0.0) if value is Vector2 else value
	var focused := DisplayServer.get_name() == "headless" or DisplayServer.window_is_focused()
	metrics.presented(position, speed, has_position and focused and _baseline and not _paused and not _failed,
		-1, velocity)


func _in_range(tick: int) -> bool:
	return not _paused and _current() and _baseline and not _failed \
		and tick >= _loop_from and tick < _loop_to and _loop_from >= 0


func _apply_state_history(tick: int) -> void:
	if not _batch_history:
		_recorder.apply_state(tick)
		return
	var snapshot := _states.get_history(tick)
	var values := {}
	for field: String in _state_paths: values[field] = snapshot.get_value(_state_paths[field])
	var binding := _adapter.get_ref() as EntitySync
	if binding._restore_values(values) != OK:
		_failed = true
		last_error = ERR_INVALID_DATA


func _can_use_batch_history(adapter: Node) -> bool:
	# A subclass can override the properties exposed by the binding.
	if adapter.get_script() != EntitySync: return false
	var binding := adapter as EntitySync
	if binding._schema == null or not binding._schema.valid or binding._schema._accessors == null \
			or _state_fields.size() != binding._state_fields.size():
		return false
	for field: String in _state_fields:
		if not binding._state_fields.has(field) or not _history_field_is_plain(binding._state_fields[field]):
			return false
	for field: String in _input_fields:
		if not binding._control_fields.has(field): return false
	return true


static func _history_field_is_plain(field: SimulationField) -> bool:
	if field.element != null: return _history_field_is_plain(field.element)
	if field.record_schema != null:
		for child: SimulationField in field.record_schema.fields:
			if not _history_field_is_plain(child): return false
		return true
	return field.variant_type != TYPE_OBJECT


func _current() -> bool:
	if not _configured or _adapter == null or _input == null:
		return false
	var adapter: Node = _adapter.get_ref()
	var input_adapter: Node = _input.get_ref()
	return is_instance_valid(adapter) and is_instance_valid(input_adapter) \
		and adapter.is_inside_tree() and input_adapter.is_inside_tree() \
		and not adapter.is_queued_for_deletion() and not input_adapter.is_queued_for_deletion()


func _retire_acked_inputs(tick: int, cursor: int) -> void:
	var held: _PropertySnapshot
	var held_tick := -1
	var newer_before := false
	for frame: int in _input_sequences.keys():
		if _input_sequences[frame] > cursor:
			if frame <= tick: newer_before = true
			continue
		# A recovering server can acknowledge a sample before its local slot.
		# Retire it without substituting an older direction or inventing a lease.
		if frame < tick and _input_sequences[frame] == cursor:
			held_tick = frame
			held = _inputs.get_snapshot(frame)
		_inputs.erase(frame)
		_input_sequences.erase(frame)
	# Keep the original input tick: a later checkpoint with the same ACK must
	# never renew a held control's lease. Only a new control frame can do that.
	# The caller separately retires acknowledged SimActions before simulation.
	if held != null and not newer_before:
		_inputs.set_snapshot(held_tick, held)
		_input_sequences[held_tick] = cursor


func _trim(frontier: int) -> void:
	var earliest := maxi(0, frontier - _history_limit)
	_states.trim(earliest)
	for tick: int in _inputs.ticks():
		if tick < earliest:
			_inputs.erase(tick)
			_input_sequences.erase(tick)


func _snapshot(values: Dictionary, paths: Dictionary[String, String]) -> _PropertySnapshot:
	if values.size() != paths.size():
		return null
	var frozen := {}
	var binding := _adapter.get_ref() as EntitySync if _batch_history else null
	for field: String in paths:
		if not values.has(field) or not _plain_value(values[field]): return null
		var expected: int
		if binding != null:
			var descriptor: SimulationField = binding._state_fields[field] if is_same(paths, _state_paths) else binding._control_fields[field]
			expected = TYPE_ARRAY if descriptor.variant_type in [TYPE_OBJECT, TYPE_ARRAY] else descriptor.variant_type
		else: expected = typeof(_cache.get_entry(paths[field]).get_value())
		if typeof(values[field]) != expected: return null
		frozen[paths[field]] = values[field]
	# The dictionary was just created here, and every admitted field is a plain
	# value. No caller-owned container or mutable record reaches this snapshot.
	return _PropertySnapshot.from_dictionary(frozen)


static func _plain_value(value: Variant, depth: int = 0, budget: Array[int] = []) -> bool:
	match typeof(value):
		TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_STRING: return true
		TYPE_FLOAT: return is_finite(value)
		TYPE_VECTOR2, TYPE_VECTOR3, TYPE_VECTOR4, TYPE_BASIS, TYPE_TRANSFORM2D, TYPE_TRANSFORM3D: return value.is_finite()
		TYPE_QUATERNION: return value.is_finite()
		TYPE_ARRAY:
			if not value.is_read_only() or depth >= SimulationSchema.MAX_RECORD_DEPTH * 2 + 2:
				return false
			if depth == 0: budget = [SimulationSchema.MAX_VALUE_NODES * 6]
			budget[0] -= value.size()
			if budget[0] < 0: return false
			for item: Variant in value:
				if not _plain_value(item, depth + 1, budget): return false
			return true
	return false


func clear() -> void:
	_owner_history = null
	if metrics != null: metrics.reset_owner()
	metrics = null
	if is_instance_valid(_rollback):
		for pair: Array in [[_rollback.before_loop, _before_loop],
				[_rollback.after_loop, _after_loop]]:
			var event: Signal = pair[0]
			if event.is_connected(pair[1]):
				event.disconnect(pair[1])

	_configured = false
	_batch_history = false
	_incremental = false
	_incremental_guard = Callable()
	_dirty_from = -1
	_paused = false
	_presentation_pending = false
	# The same View can outlive its predictor. Retire speed before detaching.
	_clear_presentation()
	_display_guard = null
	_motion_fields.clear()
	if _interpolator != null: _interpolator.free()
	_interpolator = null
	_baseline = false
	was_rebased = false
	_adapter = null
	_input = null
	_driver.callback = Callable()
	_after_replay = Callable()
	_state_fields.clear()
	_input_fields.clear()
	_state_paths.clear()
	_input_paths.clear()
	_neutral_input = null
	_input_sequences.clear()
	_states.clear()
	_inputs.clear()
	_state_config.clear()
	_input_config.clear()
	_cache = null
	_history_expirations = 0
	_history_expired_at_ms = -1
	_history_recovery_ms = -1
	_authority_tick = -1
	_predicted_tick = -1
	_requested_tick = -1
	_sampled_timeline = false
	_sampled_frontier = -1
	_replay_budget_exhausted = false
	_loop_from = -1
	_loop_to = -1
	_prepared_tick = -1
	_playback_inputs.clear()
	controls_ack = 0
	actions_ack = 0
	last_error = OK
