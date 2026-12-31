extends MultiplayerPeerExtension
var own_id := 1
var other: MultiplayerPeerExtension
var packets: Array[Dictionary] = []
var announce := true
var closed := false
var target := 0
var channel := 0
var mode := MultiplayerPeer.TRANSFER_MODE_RELIABLE
var refusing := false
var _server_paths: Dictionary[int, String] = {}
const MAX_PACKETS := 256
const MAX_BYTES := 2 * 1024 * 1024
var _queued_bytes := 0
const RPC_PATHS := ["Platform/RuntimeProtocol", "MoveSync/Transfer", "MoveSync/CharacterChannel", "NetworkTime"]

# Godot SceneMultiplayer command framing (4.7). The protocol-only client has
# no scene replica. Discard renderer/world RPCs before they reach SceneMultiplayer.
# Transport identity, admission and all simulation input checks remain intact.
func _accept_server_packet(data: PackedByteArray) -> bool:
	if data.is_empty(): return false
	var command := data[0] & 7
	# Protocol endpoints communicate only with the authority, never with relayed
	# client RPCs (time sync and other peer-to-peer display messages).
	if command == 7 and data.size() > 1 and data[1] == 3: return false
	if command == 1:
		if data.size() < 39: return false
		var path := _path_at(data, 38)
		var node_id := data.decode_u32(34)
		if path not in RPC_PATHS:
			_server_paths.erase(node_id)
			return false
		return true
	if command == 0:
		var compression := (data[0] >> 4) & 3
		var size := 1 << compression
		if compression > 2 or data.size() < 1 + size: return false
		var node_id := int(data[1]) if size == 1 else (int(data.decode_u16(1)) if size == 2 else int(data.decode_u32(1)))
		var path := str(_server_paths.get(node_id, ""))
		if node_id & 0x80000000:
			var offset := node_id & 0x7fffffff
			if offset >= data.size(): return false
			path = _path_at(data,offset)
		return path in RPC_PATHS
	return command in [2, 3, 7]

func _is_server() -> bool: return own_id == 1
func _is_server_relay_supported() -> bool: return true
func _get_unique_id() -> int: return own_id
func _get_connection_status() -> MultiplayerPeer.ConnectionStatus: return MultiplayerPeer.CONNECTION_DISCONNECTED if closed else MultiplayerPeer.CONNECTION_CONNECTED
func _get_max_packet_size() -> int: return 65535
func _get_available_packet_count() -> int: return packets.size()
func _get_packet_peer() -> int: return int(packets[0].peer) if not packets.is_empty() else 0
func _get_packet_channel() -> int: return int(packets[0].channel) if not packets.is_empty() else 0
func _get_packet_mode() -> MultiplayerPeer.TransferMode: return packets[0].mode if not packets.is_empty() else MultiplayerPeer.TRANSFER_MODE_RELIABLE
func _get_packet_script() -> PackedByteArray:
	if packets.is_empty(): return PackedByteArray()
	var bytes: PackedByteArray = packets.pop_front().data
	_queued_bytes -= bytes.size()
	return bytes
func _set_target_peer(value: int) -> void: target = value
func _set_transfer_channel(value: int) -> void: channel = value
func _get_transfer_channel() -> int: return channel
func _set_transfer_mode(value: MultiplayerPeer.TransferMode) -> void: mode = value
func _get_transfer_mode() -> MultiplayerPeer.TransferMode: return mode
func _record_server_packet(data: PackedByteArray) -> void:
	if data.size() >= 39 and (data[0] & 7) == 1:
		var path := _path_at(data, 38)
		if path in RPC_PATHS:
			_server_paths[data.decode_u32(34)] = path

func _put_packet_script(data: PackedByteArray) -> Error:
	if closed or other == null or other.closed: return ERR_UNAVAILABLE
	if target > 0 and target != other.own_id: return ERR_INVALID_PARAMETER
	if target < 0 and -target == other.own_id: return OK
	if own_id == 1 and not other._accept_server_packet(data): return OK
	if other.packets.size() >= MAX_PACKETS or other._queued_bytes + data.size() > MAX_BYTES:
		if own_id == 1:
			if mode == MultiplayerPeer.TRANSFER_MODE_RELIABLE:
				var peer_id: int = other.own_id
				_close()
				peer_disconnected.emit(peer_id)
			return OK
		return ERR_OUT_OF_MEMORY
	other.packets.append({"peer":own_id,"channel":channel,"mode":mode,"data":data.duplicate()})
	other._queued_bytes += data.size()
	if own_id == 1:
		other._record_server_packet(data)
	return OK
func _poll() -> void:
	if announce and not closed:
		announce = false
		peer_connected.emit(other.own_id)
func _disconnect_peer(_id: int, _force: bool) -> void: _close()
func _close() -> void:
	if closed: return
	closed = true
	var peer := other
	packets.clear()
	_queued_bytes = 0
	_server_paths.clear()
	if peer != null and not peer.closed:
		peer._close()
		peer.peer_disconnected.emit(own_id)
func _is_refusing_new_connections() -> bool: return refusing
func _set_refuse_new_connections(value: bool) -> void: refusing = value


func _path_at(data: PackedByteArray, offset: int) -> String:
	var end := data.find(0,offset)
	return data.slice(offset,end if end >= 0 else data.size()).get_string_from_utf8()
