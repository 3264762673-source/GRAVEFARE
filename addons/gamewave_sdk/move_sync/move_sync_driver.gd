extends Node

## Bridge netfox's _rollback_tick to the game's _move_tick without requiring
## a game-node base class. MoveSync sets this child's owner explicitly because
## RollbackSynchronizer discovers owned descendants only.

## Ticks before the entity's spawn tick belong to no simulation of it (design
## section 6): netfox resimulates from the earliest tick of any rewindable, and an
## entity spawned later must not be simulated from before it existed.
const SPAWN_TICK_META := &"_gamewave_move_sync_spawn_tick"
var _runtime: Node
var _peer_id := 0
var _excluded_layers := 0

func _ready() -> void:
	var body := get_parent()
	if multiplayer.is_server() or not (body is CharacterBody3D or body is CharacterBody2D): return
	var configured: Variant = body.get(&"client_prediction_excluded_layers") if "client_prediction_excluded_layers" in body else ProjectSettings.get_setting("platform_sdk/move_sync/client_prediction_excluded_layers", 0)
	if configured is int and configured >= 0 and configured <= 0xffffffff:
		_excluded_layers = configured

func setup(runtime: Node, peer_id: int) -> void:
	_runtime = runtime
	_peer_id = peer_id

func _rollback_tick(delta: float, tick: int, _is_fresh: bool) -> void:
	if is_instance_valid(_runtime):
		if _runtime.has_method("can_simulate") and not _runtime.can_simulate(_peer_id): return
		if multiplayer.is_server() and not _runtime.is_peer_admitted(_peer_id): return
	var c := get_parent()
	if c == null or tick < int(c.get_meta(SPAWN_TICK_META, 0)):
		return
	var input := c.get_node_or_null(^"Input")
	if input == null:
		return
	if multiplayer.is_server() and is_instance_valid(_runtime):
		_runtime.apply_data_writes(_peer_id, tick, c)
	if _excluded_layers == 0:
		_move(c, delta, input, tick)
		return
	var original_mask: int = c.get(&"collision_mask")
	var motion_mask := original_mask & ~_excluded_layers
	c.set(&"collision_mask", motion_mask)
	_move(c, delta, input, tick)
	# A callback can despawn or disable its Character.
	if is_instance_valid(c) and c.get(&"collision_mask") == motion_mask:
		c.set(&"collision_mask", original_mask)

func _move(c: Node, delta: float, input: Node, tick: int) -> void:
	if is_instance_valid(_runtime) and _runtime.has_method("_dispatch_move_tick"):
		_runtime._dispatch_move_tick(c, delta, input.values(), tick)
	else:
		c.call("_move_tick", delta, input.values())
