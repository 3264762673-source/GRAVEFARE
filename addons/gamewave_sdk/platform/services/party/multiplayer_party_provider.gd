extends RefCounted

const Result := preload("res://addons/gamewave_sdk/platform/contracts/common/sdk_data_result.gd")
signal party_changed(party: Dictionary)
var _protocol: RefCounted
var _snapshots: Dictionary = {}

func _init(protocol: RefCounted) -> void:
	_protocol = protocol
	_protocol.party_received.connect(_record_snapshot)

func reset() -> void:
	_snapshots.clear()

func create_party(open: bool, max_size: int) -> SdkDataResult:
	return await _protocol.create_party(open, max_size)

func join_party(party_id: String) -> SdkDataResult:
	_snapshots.erase(party_id)
	var result: SdkDataResult = await _protocol.join_party(party_id)
	if not result.ok:
		return result
	var generation: int = _protocol.realtime.generation
	var deadline := Time.get_ticks_msec() + int(_protocol.realtime.request_timeout_seconds * 1000.0)
	while not _snapshots.has(party_id) and Time.get_ticks_msec() <= deadline:
		if not _protocol.realtime.is_connected_to_service() or generation != _protocol.realtime.generation:
			return Result.failure("WEBSOCKET_CLOSED", "Party snapshot wait was cancelled", 409)
		await (Engine.get_main_loop() as SceneTree).process_frame
	var snapshot: Dictionary = _snapshots.get(party_id, {})
	if snapshot.is_empty():
		return Result.failure("MULTIPLAYER_RESPONSE_INVALID", "Server did not return party snapshot", 502, result.data)
	result = result.copy()
	result.data = {"party": snapshot, "party_snapshot": snapshot}
	return result

func leave_party(party_id: String) -> SdkDataResult:
	var result: SdkDataResult = await _protocol.leave_party(party_id)
	if result.ok:
		_snapshots.erase(party_id)
	return result

func _record_snapshot(party: Dictionary) -> void:
	var party_id := str(party.get("party_id", ""))
	if party_id != "":
		_snapshots[party_id] = party
	party_changed.emit(party)
