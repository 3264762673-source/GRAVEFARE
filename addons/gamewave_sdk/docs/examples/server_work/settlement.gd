extends Node

## Server only. Computes a settlement in bounded batches, then commits it with one
## atomic command to a Treasury entity (treasury_model.gd).
##
## Computing may take many frames; the effect never does: nothing reaches the
## Treasury until the whole total is known. The Treasury applies a settlement
## number at most once during that entity's lifetime, so submitting the same
## command again adds nothing. This example assumes one settlement producer per
## Treasury. begin() is not a retry API: it derives a candidate number from the
## Treasury's committed state. After a successful settlement, another begin() is a
## separate payout; after stop(), an outstanding command may still consume the same
## candidate number. A business payout that must never repeat across restarts needs
## its own stable payout ID kept by the game.
##
## The limits below are demonstration values, not calibrated defaults.

const Treasury := preload("treasury_model.gd")

## Entries summed per _physics_process() call.
const ENTRIES_PER_CALL := 64
## Largest settlement accepted by begin(), which validates and copies at most this
## many entries synchronously.
const MAX_ENTRIES := 4096

## Emitted when the current run's submitted command completes, including a
## rejection. Not emitted for a run abandoned by stop().
signal settled(result: EntityResult)
## Emitted when a settlement is abandoned before submission, for example because
## its total exceeds Treasury.MAX_VALUE. Nothing reaches the Treasury.
signal failed(error: Error)

var _server: SessionServer
var _treasury: EntityRef
var _running := false
var _run := 0
var _entries: Array[int] = []
var _cursor := 0
var _total := 0
var _settlement_id := 0
var _computing := false
var _submitting := false


## Starts settling into [param treasury]. Returns ERR_ALREADY_IN_USE if running
## and ERR_INVALID_PARAMETER for a missing server or Treasury reference.
func start(server: SessionServer, treasury: EntityRef) -> Error:
	if _running:
		return ERR_ALREADY_IN_USE
	if not is_instance_valid(server) or treasury == null:
		return ERR_INVALID_PARAMETER
	_server = server
	_treasury = treasury.copy()
	_running = true
	return OK


## Stops settling. An unfinished computation is abandoned and submits nothing. A
## submission already in flight is not withdrawn and may still apply; its result
## is ignored and no signal is emitted. Read the Treasury before a new run if that
## matters.
func stop() -> void:
	_running = false
	_run += 1
	_server = null
	_entries.clear()
	_computing = false
	_submitting = false


## Starts a settlement of non-negative [param entries]. Returns ERR_UNAVAILABLE
## when stopped or the Treasury is gone, ERR_BUSY while another settlement is
## computing or being submitted, ERR_OUT_OF_MEMORY above MAX_ENTRIES and
## ERR_INVALID_PARAMETER when there are no entries (treated as a caller error) or
## an entry is negative. Entries that total zero are a valid settlement: it leaves
## the balance unchanged but still consumes a settlement number.
func begin(entries: Array[int]) -> Error:
	if not _running:
		return ERR_UNAVAILABLE
	if _computing or _submitting:
		return ERR_BUSY
	if entries.is_empty():
		return ERR_INVALID_PARAMETER
	if entries.size() > MAX_ENTRIES:
		return ERR_OUT_OF_MEMORY
	for entry in entries:
		if entry < 0:
			return ERR_INVALID_PARAMETER
	var state := _server.entity_state(_treasury) as Treasury.State
	if state == null:
		return ERR_UNAVAILABLE
	_settlement_id = state.settled_id + 1
	_entries = entries.duplicate()
	_cursor = 0
	_total = 0
	_computing = true
	return OK


## True while a settlement is being computed or submitted.
func is_busy() -> bool:
	return _computing or _submitting


func _physics_process(_delta: float) -> void:
	if not _running or not _computing:
		return
	var end := mini(_cursor + ENTRIES_PER_CALL, _entries.size())
	for index in range(_cursor, end):
		if _entries[index] > Treasury.MAX_VALUE - _total:
			_computing = false
			_entries.clear()
			failed.emit(ERR_PARAMETER_RANGE_ERROR)
			return
		_total += _entries[index]
	_cursor = end
	if _cursor < _entries.size():
		return
	_computing = false
	_commit()


func _commit() -> void:
	var run := _run
	var command := Treasury.Settle.new()
	command.settlement_id = _settlement_id
	command.amount = _total
	_submitting = true
	var result := await _server.command(_treasury, command).wait_for_result()
	if run != _run:
		return   # stopped meanwhile: this run no longer reports
	_submitting = false
	settled.emit(result)


func _exit_tree() -> void:
	stop()
