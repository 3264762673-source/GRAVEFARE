class_name SimulationStep
extends RefCounted

## @experimental: Opt-in typed simulation API. Default games use MoveSync _move_* callbacks.
## Borrowed callback context. Every operation fails after the callback returns.

var tick: int:
	get: return _tick
var delta: float:
	get: return _delta
var is_authority: bool:
	get: return _authority
var entity: EntityRef:
	get: return _entity.copy() if _entity != null else null
var physics: SimulationPhysics:
	get:
		if _physics == null:
			_physics = _physics_factory.call() if _active and _physics_factory.is_valid() else SimulationPhysics.new()
			_physics_factory = Callable()
			if not _active: _physics._close()
		return _physics
var history: SimulationHistory:
	get:
		if _history == null:
			_history = _history_factory.call() if _active and _history_factory.is_valid() else SimulationHistory.new()
			_history_factory = Callable()
			if not _active: _history._close()
		return _history

var _tick: int
var _delta: float
var _authority: bool
var _entity: EntityRef
var _physics: SimulationPhysics
var _physics_factory: Callable
var _history: SimulationHistory
var _history_factory: Callable
var _active: bool = true
var _output: Callable


func command(target: EntityRef, value: SimCommand) -> Error:
	return _emit(&"command", target, value)


func spawn(scene: PackedScene, state: SimState) -> Error:
	return _emit(&"spawn", scene, state)


func despawn(target: EntityRef) -> Error:
	return _emit(&"despawn", target, null)


func emit_event(value: SimEvent) -> Error:
	return _emit(&"event", null, value)


func mark_discontinuity() -> void:
	if _active and _output.is_valid(): _output.call(&"discontinuity", null, null)


func _emit(kind: StringName, target: Variant, value: RefCounted) -> Error:
	if not _active: return ERR_UNAVAILABLE
	if not _authority: return ERR_UNAUTHORIZED
	return _output.call(kind, target, value) if _output.is_valid() else ERR_UNCONFIGURED


func _close() -> void:
	_active = false
	_output = Callable()
	_physics_factory = Callable()
	if _physics != null: _physics._close()
	_history_factory = Callable()
	if _history != null: _history._close()
