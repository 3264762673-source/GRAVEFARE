class_name PlatformGameConfigSync
extends Node

## SDK-owned read distribution. Editor permissions and drafts are independent.
signal changed(snapshot: GameConfigSnapshot)

var _protocol: PlatformRuntimeProtocol
var _runtime: Node
var _reader: GameConfigReader
var _subscribers: Dictionary[int, String] = {}
var _peer: MultiplayerPeer
var _token := ""
var _primed_token := ""
var _snapshot: GameConfigSnapshot
var _loaded := false
var _elapsed := 1.0
var _generation := 0
var _gameplay_owner: Node
var _pending_admission_owner_id := 0

func configure(protocol: PlatformRuntimeProtocol, runtime: Node) -> void:
	# Retain the concrete authority check only when binding a server. A client
	# binds null and must not parse server implementation through this type.
	if runtime != null and not is_instance_of(runtime, load("res://addons/gamewave_sdk/platform/server/server_runtime.gd")):
		push_error("GameConfigSync requires the SDK server runtime")
		return
	_protocol = protocol
	_runtime = runtime
	_protocol.game_config_requested.connect(_requested)
	_protocol.game_config_received.connect(_received)
	_protocol.admission_preparing.connect(_prepare_admission)
	_protocol.admission_sent.connect(_admission_sent)
	multiplayer.server_disconnected.connect(clear)
	multiplayer.connection_failed.connect(clear)
	if _runtime != null:
		_reader = _runtime.game_config
		_reader.changed.connect(_publish)
		_reader.stopped.connect(_retire_reader)
		_runtime.player_joined.connect(_player_joined)
		_runtime.player_left.connect(_player_left)

func _bind_gameplay(owner: Node) -> void:
	if _gameplay_owner == owner: return
	if is_instance_valid(_gameplay_owner):
		_gameplay_owner.disconnect("on_authenticated", _gameplay_admitted)
		_gameplay_owner.disconnect("on_ready", _gameplay_admitted)
	_gameplay_owner = owner
	owner.connect("on_authenticated", _gameplay_admitted)
	# Recovery on the same gameplay owner can reach READY without repeating AUTH_OK.
	owner.connect("on_ready", _gameplay_admitted)

func _gameplay_admitted(_context: RefCounted) -> void:
	if _pending_admission_owner_id == _gameplay_owner.get_instance_id() and _connection_current():
		_pending_admission_owner_id = 0

func get_value(key: String, default_value: Variant = null) -> Variant:
	if _reader != null:
		return _reader.get_value(key, default_value)
	return _snapshot.values.get(key, default_value) if _connection_current() and _snapshot != null else default_value

func snapshot() -> GameConfigSnapshot:
	return _reader.snapshot() if _reader != null else _snapshot.copy() if _connection_current() and _snapshot != null else null

func _connection_current() -> bool:
	return not _token.is_empty() and _peer != null and _peer == multiplayer.multiplayer_peer and _peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED and not multiplayer.is_server() and 1 in multiplayer.get_peers()

func _process(delta: float) -> void:
	if _runtime != null: return
	if _token.is_empty(): return
	var peer := multiplayer.multiplayer_peer
	if peer != _peer or peer == null or peer is OfflineMultiplayerPeer or peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED or multiplayer.is_server():
		clear()
		return
	if _loaded or _pending_admission_owner_id != 0: return
	_elapsed += delta
	if _elapsed >= 1.0 and _connection_current():
		_elapsed = 0.0
		_protocol.request_game_config(_token)

func _prepare_admission(_peer_value: MultiplayerPeer, options: Dictionary) -> void:
	_primed_token = Crypto.new().generate_random_bytes(16).hex_encode()
	options["parameters"] = _primed_token

func _admission_sent(peer: MultiplayerPeer) -> void:
	# A borrowed/custom game protocol need not implement Platform Runtime RPCs.
	# Activate only for an admission dispatched through that protocol.
	var generation := _generation + 1
	var token := _primed_token
	clear()
	if generation != _generation or peer == null or peer != multiplayer.multiplayer_peer: return
	_peer = peer
	_token = token if not token.is_empty() else Crypto.new().generate_random_bytes(16).hex_encode()
	# The server cannot answer a pull before admitting this peer. The gameplay
	# owner arms fallback when it observes authority for the current connection.
	# Plain Runtime adapters without a gameplay owner retain their existing timer.
	if is_instance_valid(_gameplay_owner) and not _gameplay_owner.is_terminal():
		_pending_admission_owner_id = _gameplay_owner.get_instance_id()
	_elapsed = 0.0 if not token.is_empty() else 1.0

func clear() -> void:
	_generation += 1
	var had_snapshot := _snapshot != null
	_peer = null
	_token = ""
	_primed_token = ""
	_snapshot = null
	_loaded = false
	_pending_admission_owner_id = 0
	_elapsed = 1.0
	if had_snapshot: changed.emit(null)

func _requested(peer_id: int, token: String) -> void:
	if _runtime == null or token.length() != 32 or not _runtime.is_peer_admitted(peer_id) or _runtime.is_transport_retired(): return
	_subscribers[peer_id] = token
	_send(peer_id, token)

func _player_joined(player: PlatformPlayer) -> void:
	var token: String = _runtime._take_admission_option(player.peer_id, "parameters")
	if not token.is_empty(): _requested(player.peer_id, token)

func _send(peer_id: int, token: String) -> void:
	if _runtime.is_peer_admitted(peer_id) and not _runtime.is_transport_retired() and peer_id in multiplayer.get_peers():
		_protocol.send_game_config(peer_id, token, _reader.snapshot())

func _publish(value: GameConfigSnapshot) -> void:
	changed.emit(value.copy())
	# Signal observers may retire the runtime or cause another revision to arrive.
	for peer_id: int in _subscribers.keys():
		if _subscribers.has(peer_id): _send(peer_id, _subscribers[peer_id])

func _received(token: String, value: GameConfigSnapshot) -> void:
	if not _connection_current() or token != _token: return
	if value == null:
		_loaded = true
		return
	if _snapshot != null and (value.contract_version != _snapshot.contract_version or not GameConfigSnapshot.newer(value.revision, _snapshot.revision)): return
	_snapshot = value.copy()
	_loaded = true
	changed.emit(value.copy())

func _player_left(player: PlatformPlayer) -> void:
	_subscribers.erase(player.peer_id)

func _retire_reader() -> void:
	# A reader can restart in the same admitted transport. Keep its subscriptions
	# until departure; retired runtime incarnations cannot retain them.
	if _runtime.is_transport_retired(): _subscribers.clear()
	changed.emit(null)

func _exit_tree() -> void:
	clear()
