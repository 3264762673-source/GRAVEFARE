class_name SimEvent
extends RefCounted

## @experimental: Opt-in typed simulation API. Default games use MoveSync _move_* callbacks.

## Base of a transient committed fact. SDK metadata is not part of its payload.
var event_id: String:
	get:
		return _event_id
var tick: int:
	get:
		return _tick
var source: EntityRef:
	get:
		return _source.copy() if _source != null else null

var _event_id: String = ""
var _tick: int = -1
var _source: EntityRef = null


func _stamp(value_id: String, value_tick: int, value_source: EntityRef) -> void:
	_event_id = value_id
	_tick = value_tick
	_source = value_source.copy() if value_source != null else null
