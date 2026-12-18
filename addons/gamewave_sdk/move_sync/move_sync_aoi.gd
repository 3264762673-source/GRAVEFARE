extends Node

const SdkLog := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")
## AOI endpoint at /root/MoveSync/Aoi (move_sync/README.md, "Area of interest").
##
## Resident like the other MoveSync endpoints, so a late packet always has a
## receiver and is judged by generation and view period, never by a missing node.
##
## Server: announces a view period with view_begin when a pair enters the
## relation, and owns the queue of entity events, flushed at step 5 of each tick
## boundary to the observers fixed at step 4.
##
## Client: a remote entity applies no movement until its view_begin; entity
## events are delivered only for the live generation and period, deduplicated
## by event_seq, and held briefly if they arrive before their view_begin.

const HOLD_SECONDS := 5.0
const HOLD_LIMIT := 64
const EVENT_SEQ_LIMIT := 9223372036854775807
const _PAYLOAD_DEPTH := 8

## Process-wide, like generations and periods: never reused, never wrapped.
static var _event_seq := 0

var _ms: Node = null

## Server: [entity_id, generation, event_seq, event, payload] in publish order.
var _queue: Array[Array] = []
## Server: events dropped at send because their generation had ended.
var dropped_events := 0

## Client: view_begin that arrived before its entity, id -> [generation, period, tick, state, msec].
var _pending_views: Dictionary[int, Array] = {}
## Client: events waiting for their view_begin, "id:generation:period" -> [msec, events].
var _holds: Dictionary[String, Array] = {}
## Client: last delivered event_seq per "id:generation:period" of a live view.
var _last_seq: Dictionary[String, int] = {}
## Client: the last ended view per entity id, [generation, period]. Generations
## and periods only grow, so anything at or below it is stale, not early.
var _ended: Dictionary[int, Array] = {}
var event_hold_expired := 0
var event_hold_overflow := 0


func setup(move_sync: Node) -> void:
	_ms = move_sync


func stop() -> void:
	_queue.clear()
	_pending_views.clear()
	_holds.clear()
	_last_seq.clear()
	_ended.clear()


func diagnostics() -> Dictionary:
	return {"dropped_events": dropped_events, "event_hold_expired": event_hold_expired,
		"event_hold_overflow": event_hold_overflow, "held": _holds.size()}


# ── Server ──────────────────────────────────────────────────────────────────

## Queue an event about `entity_peer`'s live entity. Rejected inside a rollback
## loop (a replay could publish it again, or contradict it after it was sent),
## for a peer without a live entity, and for a payload that is not wire-safe.
## The payload is copied, so later changes by the caller do not reach it.
func publish(entity_peer: int, event: StringName, payload: Dictionary) -> Error:
	if _ms == null or not multiplayer.is_server():
		return ERR_UNAVAILABLE
	# Looked up, not referenced: this endpoint must load without the netfox
	# autoloads (MoveSync checks them itself at start).
	var rollback := get_node_or_null(^"/root/NetworkRollback")
	if rollback != null and rollback.is_rollback():
		SdkLog.error("sync", "[move_sync] MapAoi.publish() called inside a rollback loop; publish from "
			+ "logic outside the loop that reads confirmed state (docs/aoi-design.md section 8)")
		return ERR_UNAVAILABLE
	var entity: RefCounted = _ms.entity_of(entity_peer)
	if entity == null or entity.generation <= 0:
		return ERR_DOES_NOT_EXIST
	if String(event).is_empty() or not wire_safe(payload):
		return ERR_INVALID_DATA
	if _event_seq >= EVENT_SEQ_LIMIT:
		SdkLog.error("sync", "[move_sync] AOI event_seq exhausted; no further event can be published")
		return ERR_UNAVAILABLE
	_event_seq += 1
	_queue.append([entity_peer, entity.generation, _event_seq, event, payload.duplicate(true)])
	return OK


## The events to send at this boundary: taken before step 2, so anything
## published during the boundary (from enter/leave handlers at step 4, or
## during step 5) waits for the next one.
func take() -> Array[Array]:
	var batch := _queue
	_queue = []
	return batch


## Step 5 of a tick boundary: send `batch` to the observers fixed at step 4.
func flush(batch: Array[Array]) -> void:
	if batch.is_empty():
		return
	var me := multiplayer.get_unique_id()
	var connected := multiplayer.get_peers()
	for item: Array in batch:
		var id: int = item[0]
		var generation: int = item[1]
		var entity: RefCounted = _ms.entity_of(id)
		if entity == null or entity.generation != generation:
			dropped_events += 1
			continue
		for observer: int in _ms.observers_of(id):
			var period: int = _ms.view_period(observer, id)
			if period < 0:
				continue
			if observer == me:
				_ms.entity_event.emit(id, item[3], (item[4] as Dictionary).duplicate(true))
			elif observer in connected:
				_entity_event.rpc_id(observer, id, generation, period, item[2], item[3], item[4])


func send_view_begin(observer: int, id: int, generation: int, period: int, tick: int, state: Dictionary) -> void:
	if observer in multiplayer.get_peers():
		_view_begin.rpc_id(observer, id, generation, period, tick, state)


## A Dictionary of plain values only: no Objects, Callables, Signals or RIDs, no
## non-finite floats, bounded depth.
static func wire_safe(value: Variant, depth: int = 0) -> bool:
	if depth > _PAYLOAD_DEPTH:
		return false
	match typeof(value):
		TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_STRING, TYPE_STRING_NAME, TYPE_NODE_PATH:
			return true
		TYPE_FLOAT:
			return is_finite(float(value))
		TYPE_VECTOR2, TYPE_VECTOR2I, TYPE_VECTOR3, TYPE_VECTOR3I, TYPE_VECTOR4, TYPE_VECTOR4I, \
		TYPE_COLOR, TYPE_QUATERNION, TYPE_RECT2, TYPE_RECT2I, TYPE_TRANSFORM2D, TYPE_BASIS, \
		TYPE_TRANSFORM3D, TYPE_PLANE, TYPE_AABB, TYPE_PROJECTION:
			return true
		TYPE_PACKED_BYTE_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT64_ARRAY, \
		TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_STRING_ARRAY, \
		TYPE_PACKED_VECTOR2_ARRAY, TYPE_PACKED_VECTOR3_ARRAY, TYPE_PACKED_COLOR_ARRAY, \
		TYPE_PACKED_VECTOR4_ARRAY:
			return true
		TYPE_ARRAY:
			for item: Variant in value:
				if not wire_safe(item, depth + 1):
					return false
			return true
		TYPE_DICTIONARY:
			for key: Variant in value:
				if not wire_safe(key, depth + 1) or not wire_safe(value[key], depth + 1):
					return false
			return true
	return false


# ── RPC ─────────────────────────────────────────────────────────────────────

@rpc("authority", "call_remote", "reliable")
func _view_begin(id: int, generation: int, period: int, tick: int, state: Dictionary) -> void:
	accept_view_begin(id, generation, period, tick, state)


@rpc("authority", "call_remote", "reliable")
func _entity_event(id: int, generation: int, period: int, seq: int, event: StringName, payload: Dictionary) -> void:
	accept_event(id, generation, period, seq, event, payload)


# ── Client ──────────────────────────────────────────────────────────────────

## Kept apart from the RPC so the rules can be tested without a remote sender.
func accept_view_begin(id: int, generation: int, period: int, tick: int, state: Dictionary) -> bool:
	if _ms == null or generation <= 0 or period <= 0:
		return false
	if not _ms.begin_view(id, generation, period, tick, state):
		# Under the ordering assumption the entity already exists; keep it briefly
		# otherwise, so a violation shows up as a delay.
		_pending_views[id] = [generation, period, tick, state, Time.get_ticks_msec()]
		return false
	_pending_views.erase(id)
	_on_view(id, generation, period)
	return true


## The runtime registered a remote entity: apply a view_begin that came first.
func entity_registered(id: int, generation: int) -> void:
	var pending: Array = _pending_views.get(id, [])
	if pending.is_empty() or int(pending[0]) != generation:
		return
	_pending_views.erase(id)
	accept_view_begin(id, generation, int(pending[1]), int(pending[2]), pending[3])


## The client lost the entity (despawn): its holds, pending view and dedup
## state end with it, and the ended view is remembered as stale.
func entity_removed(id: int, generation: int, period: int) -> void:
	_pending_views.erase(id)
	var prefix := "%d:" % id
	for key: String in _holds.keys():
		if key.begins_with(prefix):
			_holds.erase(key)
	for key: String in _last_seq.keys():
		if key.begins_with(prefix):
			_last_seq.erase(key)
	_ended[id] = [generation, maxi(period, 0)]


func _stale(id: int, generation: int, period: int) -> bool:
	var ended: Array = _ended.get(id, [])
	if not ended.is_empty() and (generation < int(ended[0])
			or (generation == int(ended[0]) and period <= int(ended[1]))):
		return true
	var entity: RefCounted = _ms.entity_of(id)
	if entity == null:
		return false
	return generation < entity.generation \
		or (generation == entity.generation and entity.period > 0 and period < entity.period)


func accept_event(id: int, generation: int, period: int, seq: int, event: StringName, payload: Dictionary) -> bool:
	if _ms == null or generation <= 0 or period < 0:
		return false
	var key := "%d:%d:%d" % [id, generation, period]
	if seq <= int(_last_seq.get(key, 0)):
		return false
	if _ms.live_view(id, generation, period):
		_deliver(key, id, seq, event, payload)
		return true
	if _stale(id, generation, period):
		return false
	var hold: Array = _holds.get(key, [])
	if hold.is_empty():
		hold = [Time.get_ticks_msec(), []]
		_holds[key] = hold
	var events: Array = hold[1]
	for held: Array in events:
		if int(held[0]) == seq:
			return false
	if events.size() >= HOLD_LIMIT:
		events.pop_front()
		event_hold_overflow += 1
	events.append([seq, event, payload])
	return false


func _on_view(id: int, generation: int, period: int) -> void:
	var key := "%d:%d:%d" % [id, generation, period]
	# Holds of the same entity for any other generation or period are stale.
	for other: String in _holds.keys():
		if other.begins_with("%d:" % id) and other != key:
			_holds.erase(other)
	var hold: Array = _holds.get(key, [])
	_holds.erase(key)
	if hold.is_empty():
		return
	var events: Array = hold[1]
	events.sort_custom(func(a: Array, b: Array) -> bool: return int(a[0]) < int(b[0]))
	for held: Array in events:
		if int(held[0]) > int(_last_seq.get(key, 0)):
			_deliver(key, id, int(held[0]), held[1], held[2])


func _deliver(key: String, id: int, seq: int, event: StringName, payload: Dictionary) -> void:
	_last_seq[key] = seq
	_ms.entity_event.emit(id, event, payload)


func _process(_delta: float) -> void:
	if _holds.is_empty() and _pending_views.is_empty():
		return
	var now := Time.get_ticks_msec()
	var limit := int(HOLD_SECONDS * 1000.0)
	for key: String in _holds.keys():
		var hold: Array = _holds[key]
		if now - int(hold[0]) >= limit:
			event_hold_expired += (hold[1] as Array).size()
			_holds.erase(key)
			SdkLog.warn("sync", "[move_sync] AOI events for %s waited %.0f s for view_begin; discarded. "
				% [key, HOLD_SECONDS] + "This means the reliable ordering assumption was violated.")
	for id: int in _pending_views.keys():
		if now - int(_pending_views[id][4]) >= limit:
			_pending_views.erase(id)
