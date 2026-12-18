## Internal. Resident node under MoveSync that is the stable RPC address for all [Player3D] incarnations of one MoveSync lifetime, so delayed state packets are resolved after they reach it (entity nodes may already be gone) and then checked for generation and visibility.
class_name CharacterChannel
extends Node
var _local_appearance: CharacterDescription
var _appearance_peer: MultiplayerPeer
var _transport_peer: MultiplayerPeer
var _brotli_observers: Dictionary[int, int] = {}
var _announced_brotli := false

func _ready() -> void:
	multiplayer.server_disconnected.connect(_clear_connection)
	multiplayer.connection_failed.connect(_clear_connection)
	multiplayer.peer_disconnected.connect(func(peer: int) -> void: _brotli_observers.erase(peer))
	multiplayer.connected_to_server.connect(_announce_brotli)
	_announce_brotli()

func _refresh_transport() -> void:
	if _transport_peer != multiplayer.multiplayer_peer:
		_transport_peer = multiplayer.multiplayer_peer
		_brotli_observers.clear()
		_announced_brotli = false


func _announce_brotli() -> void:
	_refresh_transport()
	if _announced_brotli or multiplayer.is_server() or _transport_peer == null \
			or _transport_peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return
	# A state request for peer 0 is ignored by older servers. The RPC address
	# and signature stay the same for both versions.
	_announced_brotli = rpc_id(1, "_request", 0, 0, -1) == OK
	if _announced_brotli:
		_announced_brotli = rpc_id(1, "_request", 0, 0, -2) == OK


## True after the currently connected observer advertises Brotli support.
func supports_brotli(observer: int) -> bool:
	_refresh_transport()
	return _brotli_observers.has(observer)


func supports_catalog_assets(observer: int) -> bool:
	_refresh_transport()
	return _brotli_observers.get(observer, 0) == 2

func _clear_appearance() -> void:
	_local_appearance = null
	_appearance_peer = null


func _clear_connection() -> void:
	_announced_brotli = false
	_clear_appearance()

func _local_owner(actor: Player3D) -> bool:
	var peer := multiplayer.multiplayer_peer
	if peer != _appearance_peer or peer == null or peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		_clear_appearance()
	return not multiplayer.is_server() and peer != null and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED \
		and get_parent() == MoveSync.instance() and MoveSync.peer_of(actor) == multiplayer.get_unique_id()

## Stores a copy of [param description], the local player's rendered and server-confirmed profile appearance, so a later body of the same local player can reuse it. Ignored unless this is a connected client, [param actor] belongs to the local peer and is still the registered body. The cache is cleared when the peer connection changes or fails.
func remember_local_appearance(actor: Player3D, description: CharacterDescription) -> void:
	if not _local_owner(actor) or MoveSync.of(MoveSync.peer_of(actor)) != actor: return
	_local_appearance = description.copy()
	_appearance_peer = multiplayer.multiplayer_peer

## Returns a copy of the remembered appearance for the local player's [param actor], or [code]null[/code] if none is stored or [param actor] is not the local player's body.
func local_appearance(actor: Player3D) -> CharacterDescription:
	if not _local_owner(actor) or _local_appearance == null: return null
	return _local_appearance.copy()

## Returns the [code]CharacterChannel[/code] child of [param sync], creating it if missing.
static func ensure(sync: Node) -> CharacterChannel:
	var existing:=sync.get_node_or_null("CharacterChannel") as CharacterChannel
	if existing!=null:return existing
	var channel:=CharacterChannel.new()
	channel.name="CharacterChannel"
	sync.add_child(channel)
	return channel
## Client side. Asks the server (peer 1) to send the replicated state of [param peer]'s character for [param generation] and [param period].
func request_state(peer: int, generation: int, period: int) -> void:
	_announce_brotli()
	_request.rpc_id(1,peer,generation,period)
## Server side. Sends the replicated [param state] of [param peer]'s character to [param observer].
func send_state(observer: int, peer: int, state: Dictionary) -> void:
	_receive.rpc_id(observer,peer,state)

func report_entry(generation: int, period: int, epoch: int, key: String, fallback: bool) -> void:
	_entry_ready.rpc_id(1, generation, period, epoch, key, fallback)

@rpc("any_peer", "call_remote", "reliable")
func _entry_ready(generation: int, period: int, epoch: int, key: String, fallback: bool) -> void:
	if not multiplayer.is_server() or key.length() > 64: return
	var sender := multiplayer.get_remote_sender_id()
	var sync := MoveSync.instance()
	var actor := (MoveSync.of(sender) as Player3D)
	if sync == null or actor == null or actor._entry == null: return
	if generation != sync.entity_generation(actor) or period != sync.view_period(sender, sender) \
		or epoch != sync.map_epoch(sync.member_map(sender)): return
	# This is the same current-owner storage used by SessionServer. Its small
	# contract does not pull the server implementation into client metadata.
	var server: Node = SessionServerOwner.current
	if server != null:
		var player: RefCounted = server.player_for_peer(sender)
		if player == null or server.character(player) != actor: return
	actor._entry.confirm(key, fallback)
@rpc("any_peer","call_remote","reliable")
func _request(peer: int, generation: int, period: int) -> void:
	if not multiplayer.is_server():return
	if peer == 0 and generation == 0 and period in [-1, -2]:
		_refresh_transport()
		var sender := multiplayer.get_remote_sender_id()
		if sender in multiplayer.get_peers() and -period > int(_brotli_observers.get(sender, 0)):
			_brotli_observers[sender] = -period
			if period == -2:
				var sync := MoveSync.instance()
				if sync != null:
					for visible: int in sync.visible_entities(sender):
						var player := MoveSync.of(visible) as Player3D
						if player != null and player._replication != null:
							player._replication.send_catalog_baseline(sender)
		return
	var actor:=(MoveSync.of(peer) as Player3D)
	if actor!=null:actor._replication.request_state(multiplayer.get_remote_sender_id(),generation,period)
@rpc("authority","call_remote","reliable")
func _receive(peer: int, state: Dictionary) -> void:
	if multiplayer.is_server() or multiplayer.get_remote_sender_id()!=1:return
	if state.get("version")!=CharacterState.VERSION:
		var session:=GameSession.instance()
		if session!=null:session.call_deferred("_fail_from",{"code":"CHARACTER_PROTOCOL_MISMATCH","message":"Character protocol differs from the server; update this game client."})
		return
	var actor:=(MoveSync.of(peer) as Player3D)
	if actor!=null:actor._replication.receive_state(state)
