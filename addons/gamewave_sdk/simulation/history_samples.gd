class_name HistorySamples
extends RefCounted

## @experimental: Opt-in typed simulation API. Default games use MoveSync _move_* callbacks.
## Detached canonical brackets. The game owns weapon-specific interpolation.
var entity: EntityRef:
	get: return _entity.copy()
var before: SimState:
	get: return SimulationCodec.copy_record(_before, _schema, false) as SimState
var after: SimState:
	get: return SimulationCodec.copy_record(_after, _schema, false) as SimState
var before_tick: int:
	get: return _before_tick
var after_tick: int:
	get: return _after_tick
var sample_tick: float:
	get: return _sample_tick
var before_seconds: float:
	get: return _before_tick * _delta
var after_seconds: float:
	get: return _after_tick * _delta
var sample_seconds: float:
	get: return _sample_tick * _delta
var weight: float:
	get: return 0.0 if _before_tick == _after_tick else (_sample_tick - _before_tick) / float(_after_tick - _before_tick)
var _entity: EntityRef
var _before: SimState
var _after: SimState
var _schema: SimulationSchema
var _before_tick: int
var _after_tick: int
var _sample_tick: float
var _delta: float
