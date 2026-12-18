## Internal resident endpoint for account preference synchronization. It is present
## on both roles, including servers that have not enabled preference Storage.
extends Node

const NODE_NAME := "GameWavePreferences"
const SCRIPT_PATH := "res://addons/gamewave_sdk/preferences/preferences_channel.gd"
const MAX_SERIAL := 1000000000
const Json := preload("res://addons/gamewave_sdk/platform/contracts/storage/storage_json.gd")
const Wire := preload("./preferences_wire.gd")
static var _pending: Node
var service: Node
var client: Node

static func ensure(host: Node) -> Node:
	if not is_instance_valid(host) or not host.is_inside_tree(): return null
	var existing := host.get_tree().root.get_node_or_null(NodePath(NODE_NAME))
	if existing != null: return existing if existing.get_script() == load(SCRIPT_PATH) else null
	if is_instance_valid(_pending) and not _pending.is_queued_for_deletion(): return _pending
	_pending = load(SCRIPT_PATH).new()
	_pending.name = NODE_NAME
	host.get_tree().root.add_child.call_deferred(_pending)
	return _pending

static func valid_request(token: String, serial: int, operation: String, payload: Dictionary) -> bool:
	return RegEx.create_from_string("^[0-9a-f]{32}$").search(token) != null \
		and serial >= 1 and serial <= MAX_SERIAL and operation in ["read", "write"] \
		and Json.encode(payload, Wire.MAX_BYTES).ok \
		and ((operation == "read" and payload.is_empty()) or (operation == "write" and not Wire.patch(payload).is_empty()))

func connected() -> bool:
	return is_inside_tree() and multiplayer.multiplayer_peer != null and not multiplayer.multiplayer_peer is OfflineMultiplayerPeer \
		and multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED

func request(token: String, serial: int, operation: String, payload: Dictionary) -> void:
	if connected() and not multiplayer.is_server() and valid_request(token, serial, operation, payload):
		_request.rpc_id(1, token, serial, operation, payload)

func publish(peer: int, token: String, serial: int, response: Dictionary) -> void:
	if connected() and multiplayer.is_server() and peer in multiplayer.get_peers():
		_receive.rpc_id(peer, token, serial, response)

@rpc("any_peer", "call_remote", "reliable")
func _request(token: String, serial: int, operation: String, payload: Dictionary) -> void:
	if not multiplayer.is_server() or not valid_request(token, serial, operation, payload): return
	var peer := multiplayer.get_remote_sender_id()
	if is_instance_valid(service): service.request(peer, token, serial, operation, payload)
	else: publish(peer, token, serial, {"ok": false, "code": "PREFERENCES_UNAVAILABLE", "scope": "", "found": false, "value": {}})

@rpc("authority", "call_remote", "reliable")
func _receive(token: String, serial: int, response: Dictionary) -> void:
	if is_instance_valid(client): client.accept(token, serial, response)

func _exit_tree() -> void:
	service = null
	client = null
	if _pending == self: _pending = null
