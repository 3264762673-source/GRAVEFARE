class_name PlatformRuntimeProtocol
extends Node

const SdkLog := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")

signal admission_requested(peer_id: int, display_name: String, credential: String)
## Internal collection of optional subscription tokens before the admission RPC.
signal admission_preparing(peer: MultiplayerPeer, options: Dictionary)
signal admission_sent(peer: MultiplayerPeer)
signal game_config_requested(peer_id: int, token: String)
signal game_config_received(token: String, snapshot: GameConfigSnapshot)

func request_game_config(token: String) -> void:
	_request_game_config.rpc_id(1, token)

func send_game_config(peer_id: int, token: String, snapshot: GameConfigSnapshot) -> void:
	_receive_game_config.rpc_id(peer_id, token,
		snapshot.definition.to_wire() if snapshot != null else {},
		snapshot.to_wire() if snapshot != null else {})

@rpc("any_peer", "call_remote", "reliable")
func _request_game_config(token: String) -> void:
	if multiplayer.is_server() and token.length() == 32:
		game_config_requested.emit(multiplayer.get_remote_sender_id(), token)

@rpc("authority", "call_remote", "reliable")
func _receive_game_config(token: String, definition: Dictionary, values: Dictionary) -> void:
	if definition.is_empty() and values.is_empty():
		game_config_received.emit(token, null)
		return
	var snapshot := GameConfigSnapshot.from_wire(values, GameConfigDefinition.from_wire(definition))
	if snapshot != null:
		game_config_received.emit(token, snapshot)

func request_admission(display_name: String, credential: String) -> void:
	if multiplayer.multiplayer_peer == null or multiplayer.is_server():
		SdkLog.debug("admission", "PLATFORM_RUNTIME_ADMISSION_SKIPPED peer_ready=%s is_server=%s" % [multiplayer.multiplayer_peer != null, multiplayer.is_server()])
		return
	SdkLog.debug("admission", "PLATFORM_RUNTIME_ADMISSION_REQUEST display_name_present=%s credential_present=%s" % [not display_name.is_empty(), not credential.is_empty()])
	var options := {}
	var peer := multiplayer.multiplayer_peer
	admission_preparing.emit(peer, options)
	if multiplayer.multiplayer_peer != peer: return
	if peer.has_method("_install_candidate"): options["udp_resume_v1"] = true
	if not options.is_empty() and (credential.is_empty() or credential.begins_with("{")):
		var fields: Variant = {} if credential.is_empty() else JSON.parse_string(credential)
		# Keep opaque legacy credentials intact. The existing RPCs remain the
		# recovery path if the peer does not implement admission options.
		if fields is Dictionary:
			fields["sdk_admission"] = options
			credential = JSON.stringify(fields)
	if rpc_id(1, &"_request_admission", display_name, credential) == OK:
		admission_sent.emit(multiplayer.multiplayer_peer)

## Internal optional presentation tokens. Admission ignores these fields when
## validating a ticket and never sends them to the control plane.
static func admission_options(credential: String) -> Dictionary[String, String]:
	var result: Dictionary[String, String] = {}
	if credential.length() > 32768 or not credential.contains('"sdk_admission"'):
		return result
	var fields: Variant = JSON.parse_string(credential)
	if not fields is Dictionary or not fields.get("sdk_admission") is Dictionary:
		return result
	if fields.sdk_admission.get("udp_resume_v1") == true: result["udp_resume_v1"] = "1"
	for key: String in ["parameters", "interactions"]:
		var token: Variant = fields.sdk_admission.get(key)
		if token is String and token.length() == 32 and token.is_valid_hex_number(false):
			result[key] = token
	return result

@rpc("any_peer", "call_remote", "reliable")
func _request_admission(display_name: String, credential: String = "") -> void:
	if multiplayer.is_server():
		SdkLog.debug("admission", "PLATFORM_RUNTIME_ADMISSION_RECEIVED peer=%d credential_present=%s" % [multiplayer.get_remote_sender_id(), not credential.is_empty()])
		admission_requested.emit(multiplayer.get_remote_sender_id(), display_name, credential)
