class_name HistoricalQuery
extends RefCounted

## @experimental: Opt-in typed simulation API. Default games use MoveSync _move_* callbacks.
## Read-only authority view, valid only in its originating action callback.
## Queries restore current canonical collision before returning to game code.
var available: bool:
	get: return _valid()
var code: StringName:
	get:
		_valid()
		return StringName(_code)
var requested_tick: int:
	get: return _requested_tick
var received_tick: int:
	get: return _received_tick
var accepted_tick: float:
	get: return _accepted_tick
var sample_tick: float:
	get: return _sample_tick
var execution_tick: int:
	get: return _execution_tick
var received_seconds: float:
	get: return _received_tick * _delta
var accepted_seconds: float:
	get: return _accepted_tick * _delta
var sample_seconds: float:
	get: return _sample_tick * _delta
var age_seconds: float:
	get: return (_execution_tick - _sample_tick) * _delta
var clamp_reason: StringName:
	get: return _clamp_reason

var _active := true
var _code := ""
var _requested_tick := -1
var _received_tick := -1
var _accepted_tick := -1.0
var _sample_tick := -1.0
var _execution_tick := -1
var _delta := 0.0
var _clamp_reason: StringName
var _current: Callable
var _failed: Callable
var _samples: Callable
var _query: Callable
var _entities: Array[EntityRef] = []

func entities() -> Array[EntityRef]:
	var result: Array[EntityRef] = []
	if _valid():
		for reference: EntityRef in _entities: result.append(reference.copy())
	return result

func samples(reference: EntityRef) -> HistorySamples:
	if not _valid(): return null
	if reference == null or not reference._valid():
		_refuse("SYNC_HISTORY_ENTITY_UNAVAILABLE")
		return null
	return _samples.call(reference) if _samples.is_valid() else null

func trace_3d(from: Vector3, to: Vector3, profile: int = -1) -> PhysicsTrace3D:
	return _call_query(&"trace_3d", [from, to, profile]) as PhysicsTrace3D

func trace_box_3d(from: Vector3, to: Vector3, minimum: Vector3, maximum: Vector3) -> PhysicsTrace3D:
	return _call_query(&"trace_box_3d", [from, to, minimum, maximum]) as PhysicsTrace3D

func trace_2d(from: Vector2, to: Vector2, profile: int = -1) -> PhysicsTrace2D:
	return _call_query(&"trace_2d", [from, to, profile]) as PhysicsTrace2D

func trace_box_2d(from: Vector2, to: Vector2, minimum: Vector2, maximum: Vector2) -> PhysicsTrace2D:
	return _call_query(&"trace_box_2d", [from, to, minimum, maximum]) as PhysicsTrace2D

func sweep_3d(from: Vector3, to: Vector3, radius: float) -> SweepHit3D:
	return _call_query(&"sweep_3d", [from, to, radius]) as SweepHit3D

func sweep_2d(from: Vector2, to: Vector2, radius: float) -> SweepHit2D:
	return _call_query(&"sweep_2d", [from, to, radius]) as SweepHit2D

func overlap_3d(position: Vector3, profile: int = -1) -> PhysicsOverlap3D:
	return _call_query(&"overlap_3d", [position, profile]) as PhysicsOverlap3D

func overlap_box_3d(position: Vector3, minimum: Vector3, maximum: Vector3) -> PhysicsOverlap3D:
	return _call_query(&"overlap_box_3d", [position, minimum, maximum]) as PhysicsOverlap3D

func overlap_2d(position: Vector2, profile: int = -1) -> PhysicsOverlap2D:
	return _call_query(&"overlap_2d", [position, profile]) as PhysicsOverlap2D

func overlap_box_2d(position: Vector2, minimum: Vector2, maximum: Vector2) -> PhysicsOverlap2D:
	return _call_query(&"overlap_box_2d", [position, minimum, maximum]) as PhysicsOverlap2D

func contents_3d(position: Vector3) -> int:
	var result: Variant = _call_query(&"contents_3d", [position])
	return result if result is int else -1

func contents_2d(position: Vector2) -> int:
	var result: Variant = _call_query(&"contents_2d", [position])
	return result if result is int else -1

func _call_query(method: StringName, arguments: Array) -> Variant:
	if not _valid() or not _query.is_valid(): return null
	return _query.call(method, arguments)

func _valid() -> bool:
	if not _active:
		_code = "SYNC_HISTORY_RETIRED"
		return false
	if not _code.is_empty(): return false
	if not _current.is_valid() or not _current.call():
		_refuse("SYNC_HISTORY_RETIRED")
		return false
	return true

func _refuse(reason: String) -> void:
	if _code.is_empty(): _code = reason
	if _active and _failed.is_valid(): _failed.call(_code)

func _close() -> void:
	_active = false
	_current = Callable()
	_failed = Callable()
	_samples = Callable()
	_query = Callable()
	_entities.clear()
