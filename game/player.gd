extends Node2D

## Replace this entity and its deterministic state/input contract with your game.
## Node2D is only a placeholder; the session layer does not depend on dimension.
## Server-side game rules may wait for `progress_ready`, which is set only on the
## server, when it applies the loaded progress (it is not in `_move_data()` and no
## RPC sends it). On a client it stays false: client prediction, `_move_tick` code
## that runs on both ends and presentation must not depend on it. Keep
## asynchronous persistence outside rollback callbacks.
var progress_ready: bool = false
var _restore_available := false
var _restore_position := Vector2.ZERO
var _restore_tick := 0
var _initialization_tick := -1
var _time: Node
var _rollback: Node

func _ready() -> void:
	_time = get_node(^"/root/NetworkTime")
	_rollback = get_node(^"/root/NetworkRollback")

## Capture asynchronous loading once; the immutable initialization becomes game
## state at a deterministic tick, so rollback cannot undo an out-of-band write.
func restore_position(point: Vector2) -> void:
	if _restore_available: return
	_restore_available = true
	_restore_position = point
	_restore_tick = _time.tick

func _move_state() -> Array[String]:
	return ["position"]

func _move_input() -> Dictionary:
	return {"move": Vector2.ZERO}

func _move_input_constraints() -> Dictionary:
	return {"move": {"max_length": 1.001}}

func _move_tick(_delta: float, _input: Dictionary) -> void:
	var tick: int = _rollback.tick if _rollback.is_rollback() else _time.tick
	if multiplayer.is_server() and _restore_available and tick >= _restore_tick and (_initialization_tick < 0 or tick == _initialization_tick):
		_initialization_tick = tick
		position = _restore_position
		progress_ready = true
		_rollback.mutate(self, tick)
	# Add deterministic gameplay here. The captured initialization tick and point
	# are immutable; every resimulation of that tick applies the same position.
