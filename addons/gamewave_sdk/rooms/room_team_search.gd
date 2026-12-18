## Incremental whole-party packing used by [RoomService]. No game callbacks or authority writes here.
## A round is bounded; RoomService rotates the candidate order between rounds.
extends RefCounted

class Selection extends RefCounted:
	var slots: Array[int] = [] # Zero is not selected; positive values are team IDs.

const ROUND_STEPS := 8192
var exhausted := false
var steps_used := 0
var _sizes: Array[int] = []
var _suffix: Array[int] = []
var _slots: Array[int] = []
var _choices: Array[int] = []
var _counts: Array[int] = []
var _team_count := 0
var _team_size := 0
var _target := 0
var _depth := 0
var _total := 0
var _steps := 0

func _init(sizes: Array[int], count: int, size: int) -> void:
	_sizes.assign(sizes)
	_team_count = count
	_team_size = size
	_target = count * size
	_slots.resize(sizes.size())
	_slots.fill(0)
	_choices.resize(sizes.size() + 1)
	_choices.fill(1)
	_counts.resize(count)
	_counts.fill(0)
	_suffix.resize(sizes.size() + 1)
	_suffix[sizes.size()] = 0
	for i in range(sizes.size() - 1, -1, -1): _suffix[i] = _suffix[i + 1] + sizes[i]

## Returns the next selection that packs whole parties into the configured teams, spending at most [param budget] steps. Returns [code]null[/code] when the budget is used up or the round is exhausted (see [member exhausted]).
func next(budget: int) -> Selection:
	steps_used = 0
	while not exhausted and steps_used < budget:
		steps_used += 1
		_steps += 1
		if _depth < 0 or _steps > ROUND_STEPS:
			exhausted = true
			return null
		if _total == _target:
			var selected := Selection.new()
			selected.slots.assign(_slots)
			_backtrack()
			return selected
		if _depth == _sizes.size() or _total + _suffix[_depth] < _target:
			_backtrack()
			continue
		var choice := _choices[_depth]
		_choices[_depth] += 1
		if choice > _team_count + 1:
			_backtrack()
			continue
		if choice <= _team_count:
			if _counts[choice - 1] + _sizes[_depth] > _team_size: continue
			_slots[_depth] = choice
			_counts[choice - 1] += _sizes[_depth]
			_total += _sizes[_depth]
		_depth += 1
		_choices[_depth] = 1
	return null

func _backtrack() -> void:
	_depth -= 1
	if _depth >= 0 and _slots[_depth] > 0:
		_counts[_slots[_depth] - 1] -= _sizes[_depth]
		_total -= _sizes[_depth]
		_slots[_depth] = 0
