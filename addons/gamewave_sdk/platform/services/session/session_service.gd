class_name PlatformSession
extends RefCounted

const SdkResultScript := preload("res://addons/gamewave_sdk/platform/contracts/common/sdk_data_result.gd")
const Protocol := preload("res://addons/gamewave_sdk/platform/protocol/clients/multiplayer_client.gd")

var _protocol: RefCounted
var _control_snapshot: LobbyGameSessionSnapshot
var control_snapshot: LobbyGameSessionSnapshot:
	get: return _control_snapshot.copy() if _control_snapshot != null else null

func apply_control_snapshot(snapshot: LobbyGameSessionSnapshot) -> void:
	if snapshot == null:
		return
	if _control_snapshot != null and _control_snapshot.session_id == snapshot.session_id and _control_snapshot.revision > snapshot.revision:
		return
	_control_snapshot = snapshot.copy()

func clear_control_snapshot() -> void:
	_control_snapshot = null

func _init(client: PlatformClient) -> void:
	_protocol = Protocol.new(client)

func context(session_id: String) -> SdkDataResult:
	return await _protocol.game_session(session_id)

func create(game_id: String, mode: String = "single", region: String = "local", context: Dictionary = {}) -> SdkDataResult:
	return SdkResultScript.failure("SESSION_CREATE_UNSUPPORTED", "The current multiplayer-service does not provide a client Session creation API", 501, {
		"game_id": game_id,
		"mode": mode,
		"region": region,
		"context": context,
	})

func submit_input(session_id: String, player_id: String, input_frame: Dictionary) -> SdkDataResult:
	return SdkResultScript.failure("GAMEPLAY_INPUT_UNSUPPORTED", "The current multiplayer-service does not provide a client input submit API", 501, {
		"session_id": session_id,
		"player_id": player_id,
		"input": input_frame,
	})

func snapshot(session_id: String) -> SdkDataResult:
	return SdkResultScript.failure("SNAPSHOT_UNSUPPORTED", "The current multiplayer-service does not provide a client Snapshot API", 501, {"session_id": session_id})

func settle(session_id: String, winner_id: String, players: Array) -> SdkDataResult:
	return SdkResultScript.failure("CLIENT_SETTLEMENT_UNSUPPORTED", "Settlement results must be reported by the authoritative Runtime", 501, {
		"session_id": session_id,
		"winner_id": winner_id,
		"players": players,
	})

func begin_drain(session_id: String, reason: String = "match_complete") -> SdkDataResult:
	return SdkResultScript.failure("CLIENT_DRAIN_UNSUPPORTED", "Runtime drain is handled by the server Runtime lifecycle", 501, {
		"session_id": session_id,
		"reason": reason,
	})

## A terminal view is decoded by the protocol; ongoing sessions return null data.
func match_result(session_id: String) -> SdkMatchResult:
	return await _protocol.match_result(session_id)
