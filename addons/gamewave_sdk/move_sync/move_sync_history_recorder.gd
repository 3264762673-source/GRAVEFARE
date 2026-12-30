extends _RollbackHistoryRecorder
## Server-side history for input-driven MoveSync Characters. The synchronizer
## clears this same set before each step and fills it as nodes actually run.
var _simulated: _Set

func _init(simulated: _Set) -> void:
	_simulated = simulated

func record_state(tick: int) -> void:
	# A peer can rewind the shared loop before this Character's replay start.
	# apply_tick restored state[tick - 1]. If we skipped that step, copying
	# it into state[tick] would erase an existing prediction. MoveSync binds
	# all state and movement data to the Character root.
	if _simulated.is_empty() and _state_history.has(tick) \
			and not _input_history.has(tick - 1) \
			and not NetworkRollback.is_mutated(_property_cache.root, tick - 1):
		return
	super(tick)
