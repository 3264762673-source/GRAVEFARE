extends Node

## Built-in Godot RPC transport. Optional transports can implement the same
## connect_transport/disconnect_transport and signal contract without becoming
## dependencies of platform_sdk.
signal transport_connected(local_peer_id: int)
signal transport_disconnected(reason: String)
signal connection_failed(code: StringName, error: Error)
## Emitted synchronously after the peer is installed into the engine, before a
## WebSocket handshake can complete.
signal peer_installed(peer: MultiplayerPeer)

var _peer: WebSocketMultiplayerPeer
var _host: Node
var _connecting := false
var _deadline_ms := 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)

func connect_transport(options: Dictionary = {}) -> Error:
	var url := str(options.get("url", ""))
	if not (url.begins_with("ws://") or url.begins_with("wss://")):
		return ERR_INVALID_PARAMETER
	var host: Variant = options.get("engine_host", get_tree().root)
	if not host is Node:
		return ERR_INVALID_PARAMETER
	var api: MultiplayerAPI = host.multiplayer
	var existing := api.multiplayer_peer
	if existing != null and not existing is OfflineMultiplayerPeer:
		return ERR_ALREADY_IN_USE
	var peer := WebSocketMultiplayerPeer.new()
	var error := peer.create_client(url)
	if error != OK:
		peer.close()
		return error
	_host = host
	_peer = peer
	_connecting = true
	_deadline_ms = Time.get_ticks_msec() + int(clampf(float(options.get("connect_timeout", 10.0)), 0.05, 60.0) * 1000.0)
	set_process(true)
	api.connected_to_server.connect(_on_connected_to_server)
	api.connection_failed.connect(_on_connection_failed)
	api.server_disconnected.connect(_on_server_disconnected)
	api.multiplayer_peer = peer
	if api.multiplayer_peer != peer:
		disconnect_transport("peer_rejected")
		return ERR_CANT_CONNECT
	peer_installed.emit(peer)
	# A synchronous listener may close or replace this connection.
	if _peer != peer or not is_instance_valid(_host):
		return ERR_SKIP
	if api.multiplayer_peer != peer:
		disconnect_transport("peer_replaced")
		return ERR_SKIP
	return OK

func disconnect_transport(_reason: String = "local_request") -> void:
	_connecting = false
	set_process(false)
	if is_instance_valid(_host):
		var api := _host.multiplayer
		if api.connected_to_server.is_connected(_on_connected_to_server):
			api.connected_to_server.disconnect(_on_connected_to_server)
		if api.connection_failed.is_connected(_on_connection_failed):
			api.connection_failed.disconnect(_on_connection_failed)
		if api.server_disconnected.is_connected(_on_server_disconnected):
			api.server_disconnected.disconnect(_on_server_disconnected)
		if api.multiplayer_peer == _peer:
			api.multiplayer_peer = null
	if _peer != null:
		_peer.close()
	_peer = null
	_host = null

func _on_connected_to_server() -> void:
	if not _connecting or not is_instance_valid(_host):
		return
	_connecting = false
	set_process(false)
	transport_connected.emit(_host.multiplayer.get_unique_id())

func _process(_delta: float) -> void:
	if _connecting and Time.get_ticks_msec() >= _deadline_ms:
		_connecting = false
		set_process(false)
		connection_failed.emit(&"WEBSOCKET_CONNECT_TIMEOUT", ERR_TIMEOUT)

func _on_connection_failed() -> void:
	if not _connecting:
		return
	_connecting = false
	set_process(false)
	connection_failed.emit(&"WEBSOCKET_CONNECT_FAILED", ERR_CANT_CONNECT)

func _on_server_disconnected() -> void:
	transport_disconnected.emit("server_disconnected")

func _exit_tree() -> void:
	disconnect_transport("tree_exit")
