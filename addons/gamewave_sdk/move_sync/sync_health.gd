extends RefCounted

## Internal, bounded observations of Snapshot send/accept/apply boundaries and
## registered entities. No gameplay payload or input values are retained.
const SdkLog := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")
const Metrics := preload("res://addons/gamewave_sdk/monitoring/session_metrics.gd")
const EVENT := "gamewave.sync_health"
const LIMIT := 64
const INTERVAL_MS := 10000
var _enabled := bool(ProjectSettings.get_setting("gamewave_sdk/connection_diagnostics", false))
var _last_report_ms := Time.get_ticks_msec()
var _sent: Dictionary[int, Dictionary] = {}
var _applied: Dictionary[int, Dictionary] = {}
var _received: Dictionary = {}
var _last_pong_ms := -1
var _accepted_pongs := 0
var _omitted_observations := 0
var _runtime: WeakRef
var _events: Array[Dictionary] = []
var _event_sequence := 0
var _dropped_events := 0


func _attach(runtime: Node) -> void:
	if not _enabled: return
	_runtime = weakref(runtime)
	if runtime.has_signal("entity_added"): runtime.connect("entity_added", _added)
	if runtime.has_signal("entity_removed"): runtime.connect("entity_removed", _removed)


func _lifecycle(id: int, kind: StringName, event: String, node: Node = null) -> void:
	_event_sequence += 1
	if _events.size() >= 16:
		_events.pop_front()
		_dropped_events += 1
	_events.append({"sequence": _event_sequence, "peer_id": id, "kind": str(kind).substr(0, 32),
		"event": event, "monotonic_ms": Time.get_ticks_msec(),
		"node_incarnation": str(node.get_instance_id()) if is_instance_valid(node) else "unavailable"})


func _added(id: int, node: Node, kind: StringName) -> void:
	_lifecycle(id, kind, "entity_added", node)


func _removed(id: int, kind: StringName) -> void:
	_lifecycle(id, kind, "entity_removed")


func _stop() -> void:
	var runtime: Object = _runtime.get_ref() if _runtime != null else null
	if is_instance_valid(runtime):
		if runtime.has_signal("entity_added") and runtime.is_connected("entity_added", _added): runtime.disconnect("entity_added", _added)
		if runtime.has_signal("entity_removed") and runtime.is_connected("entity_removed", _removed): runtime.disconnect("entity_removed", _removed)
	_runtime = null
	_enabled = false


func _observe(table: Dictionary, id: int, tick: int, reason: String, extra: Dictionary = {}) -> void:
	if not _enabled: return
	if not table.has(id) and table.size() >= LIMIT:
		_omitted_observations += 1
		return
	var value: Dictionary = table.get(id, {"count": 0, "outcomes": {}})
	value.count += 1
	value.outcomes[reason] = int(value.outcomes.get(reason, 0)) + 1
	value["last_tick"] = tick
	value["last_observed_ms"] = Time.get_ticks_msec()
	value["last_reason"] = reason
	value.merge(extra)
	table[id] = value


func _send(peer_id: int, epoch: int, tick: int, states: Dictionary, error: Error, stage := "rpc_submit") -> void:
	if not _enabled: return
	# IDs are observed after audience filtering; success denotes local RPC
	# submission only and must never be interpreted as remote delivery.
	var ids: Array[int] = []
	for id: Variant in states:
		if ids.size() >= LIMIT: break
		if id is int: ids.append(id)
	ids.sort()
	_observe(_sent, peer_id, tick, stage, {"map_epoch": epoch, "rpc_error": error,
		"entity_ids": ids, "entity_count": states.size(), "omitted_entity_ids": maxi(0, states.size() - ids.size())})
	if _sent.has(peer_id):
		var value: Dictionary = _sent[peer_id]
		value["send_errors"] = int(value.get("send_errors", 0)) + (1 if error != OK else 0)
		if error != OK:
			value["last_send_error"] = error
			value["last_send_error_at_ms"] = Time.get_ticks_msec()


func _receive(epoch: int, tick: int, states: Dictionary, reason: String) -> void:
	if not _enabled: return
	var ids: Array[int] = []
	for id: Variant in states:
		if ids.size() >= LIMIT: break
		if id is int: ids.append(id)
	ids.sort()
	_observe(_received, 0, tick, reason, {"map_epoch": epoch, "entity_count": states.size(),
		"entity_ids": ids, "omitted_entity_ids": maxi(0, states.size() - ids.size())})
	if reason == "accepted" and _received.has(0):
		_received[0]["last_accepted_tick"] = tick
		_received[0]["last_accepted_map_epoch"] = epoch
		_received[0]["last_accepted_at_ms"] = Time.get_ticks_msec()


func _apply(peer_id: int, tick: int, generation: int, period: int, reason: String) -> void:
	if not _enabled: return
	_observe(_applied, peer_id, tick, reason, {"sample_generation": generation, "sample_period": period,
		"tick_meaning": "latest_buffer_tick_not_interpolated_sample_tick"})
	if reason == "applied" and _applied.has(peer_id):
		_applied[peer_id]["last_applied_at_ms"] = Time.get_ticks_msec()


func _pong(now_ms: int) -> void:
	if not _enabled: return
	_last_pong_ms = now_ms
	_accepted_pongs += 1


func _node_view(node: Node) -> Dictionary:
	var value := {"node_incarnation": str(node.get_instance_id()), "inside_tree": node.is_inside_tree()}
	if not node.is_inside_tree(): return value
	if node is Node3D:
		var position: Vector3 = node.global_position
		value["visible_in_tree"] = node.is_visible_in_tree()
		if position.is_finite(): value["position"] = [position.x, position.y, position.z]
		var viewport := node.get_viewport()
		var camera: Camera3D = viewport.get_camera_3d() if viewport != null else null
		value["camera_available"] = camera != null
		if camera != null and position.is_finite(): value["camera_point_in_frustum"] = camera.is_position_in_frustum(position)
	elif node is Node2D:
		var position: Vector2 = node.global_position
		value["visible_in_tree"] = node.is_visible_in_tree()
		if position.is_finite(): value["position"] = [position.x, position.y]
	return value


func _poll(runtime: Node, snapshot: Node, force := false) -> void:
	if not _enabled or not is_instance_valid(runtime) or not runtime.is_inside_tree(): return
	for method: StringName in [&"entities", &"mode", &"current_map", &"current_map_epoch"]:
		if not runtime.has_method(method): return
	var now := Time.get_ticks_msec()
	if not force and now - _last_report_ms < INTERVAL_MS: return
	var entities: Array[Dictionary] = []
	var all_entities: Array = runtime.entities()
	for entity in all_entities:
		if entities.size() >= LIMIT: break
		if not is_instance_valid(entity.node): continue
		var value := {"peer_id": entity.peer_id, "generation": entity.generation,
			"period": entity.period, "announced": entity.announced,
			"map": str(entity.map_name).substr(0, 100)}
		value.merge(_node_view(entity.node))
		entities.append(value)
	var record := {"event": EVENT, "schema_version": 1,
		"sync_incarnation": str(snapshot.get_instance_id()), "process_id": OS.get_process_id(),
		"role": "server" if runtime.multiplayer.is_server() else "client",
		"local_peer_id": runtime.multiplayer.get_unique_id(), "driver": runtime.mode(),
		"map": str(runtime.current_map()).substr(0, 100), "map_epoch": runtime.current_map_epoch(),
		"monotonic_ms": now, "wall_time_unix_ms": int(Time.get_unix_time_from_system() * 1000.0),
		"interval_ms": now - _last_report_ms, "outbound": _sent.duplicate(true),
		"inbound": _received.duplicate(true), "applied": _applied.duplicate(true),
		"last_snapshot_pong_ms": _last_pong_ms, "accepted_snapshot_pongs": _accepted_pongs,
		"entities": entities, "omitted_entities": maxi(0, all_entities.size() - entities.size()),
		"lifecycle_events": _events.duplicate(true), "dropped_lifecycle_events": _dropped_events,
		"omitted_observations": _omitted_observations,
		"counter_scope": "lifetime_until_peer_retirement_or_sync_restart",
		"coverage": "snapshot_boundaries_and_registered_entities_not_custom_game_rendering"}
	_last_report_ms = now
	SdkLog.event(SdkLog.Level.INFO, "sync", record)
	var metrics := Metrics.instance()
	if metrics != null: metrics._submit_lifetime(EVENT, record)


func _forget(peer_id: int) -> void:
	_sent.erase(peer_id)
	_applied.erase(peer_id)
