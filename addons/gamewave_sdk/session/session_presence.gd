## SDK-owned admitted-player projection used by [GameSession] and [SessionServer];
## games read it through [method GameSession.members] and the session signals.
## Runtime retains the sole authoritative roster; this node stores detached public
## snapshots and their subscriptions. Both endpoints install the same SDK-owned RPC
## path (`/root/GameSessionPresence`) before connecting.
class_name SessionPresence
extends Node

## Emitted with the number of admitted players after each accepted roster revision (even if the count is unchanged), and with 0 on activation or deactivation.
signal count_changed(count: int)
## Emitted when a member appears in an accepted roster revision after the silent first snapshot (client side). A reused peer ID with a changed join time emits departure, then arrival.
signal member_joined(member: SessionMember)
## Emitted when a member disappears from an accepted roster revision (client side).
signal member_left(member: SessionMember)

class Subscription extends RefCounted:
	var token: String
	var members: bool
	func _init(value: String, include_members: bool) -> void:
		token = value
		members = include_members

const NODE_NAME := "GameSessionPresence"
static var _pending: SessionPresence

## Number of admitted players known to this node, including self; 0 when inactive.
var online_count: int:
	get: return _online_count

var _online_count := 0
var _revision := -1
var _token := ""
var _runtime: Node
var _subscriptions: Dictionary[int, Subscription] = {}
var _members: Dictionary[int, SessionMember] = {}


## Detached current public snapshot, including the silent initial baseline.
## Callers may edit or retain the result without changing presence ownership.
func members() -> Array[SessionMember]:
	var result: Array[SessionMember] = []
	for member: SessionMember in _members.values():
		result.append(member.copy())
	return result


# Read the one public string needed by an in-world nameplate without copying the roster.
func _display_name_for_peer(peer: int) -> String:
	var member: SessionMember = _members.get(peer)
	return member.display_name if member != null else ""


## Return the shared presence node, scheduling its installation under the tree root
## if needed. Returns null if [param host] is invalid or not in the tree.
static func ensure(host: Node) -> SessionPresence:
	if not is_instance_valid(host) or not host.is_inside_tree():
		return null
	var existing := host.get_tree().root.get_node_or_null(NodePath(NODE_NAME))
	if existing != null:
		return existing as SessionPresence
	if is_instance_valid(_pending) and not _pending.is_queued_for_deletion():
		return _pending
	_pending = SessionPresence.new()
	_pending.name = NODE_NAME
	host.get_tree().root.add_child.call_deferred(_pending)
	return _pending


## Server: follow the roster of [param runtime] (its [code]roster_changed[/code] signal).
func bind_runtime(runtime: Node) -> void:
	unbind_runtime()
	_runtime = runtime
	_revision = 0
	_runtime.connect("roster_changed", _roster_changed)
	multiplayer.peer_disconnected.connect(_peer_disconnected)


## Server: stop following the runtime and drop all client subscriptions.
func unbind_runtime() -> void:
	if is_instance_valid(_runtime) and _runtime.is_connected("roster_changed", _roster_changed):
		_runtime.disconnect("roster_changed", _roster_changed)
	if is_inside_tree() and multiplayer.peer_disconnected.is_connected(_peer_disconnected):
		multiplayer.peer_disconnected.disconnect(_peer_disconnected)
	_runtime = null
	_subscriptions.clear()


## Called only after the gameplay owner reaches READY. Every activation creates
## a fresh request incarnation, so queued replies cannot cross leave/rejoin.
func activate() -> void:
	var token := Crypto.new().generate_random_bytes(16).hex_encode()
	_token = token
	_revision = -1
	_online_count = 0
	_members.clear()
	# Publish only after ownership is installed. A reset observer may retire this
	# activation or create its replacement; do not write state after that callback.
	count_changed.emit(0)
	# ensure() may still be installing the stable root path in this frame.
	_send_snapshot_request.call_deferred(token)


func _send_snapshot_request(token: String) -> void:
	if token == _token and not token.is_empty() and _can_send():
		_request_roster.rpc_id(1, token)


## Client: clear the projection and emit [signal count_changed] with 0.
func deactivate() -> void:
	_token = ""
	_revision = -1
	_online_count = 0
	_members.clear()
	count_changed.emit(0)


func _can_send() -> bool:
	return is_inside_tree() and multiplayer.multiplayer_peer != null \
		and not multiplayer.multiplayer_peer is OfflineMultiplayerPeer \
		and multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED


func _roster_changed(_status: RefCounted) -> void:
	_revision += 1
	var players: Array = _runtime.call("joined_players")
	for peer_id: int in _subscriptions.keys():
		if not _runtime.call("is_peer_admitted", peer_id):
			_subscriptions.erase(peer_id)
		elif peer_id in multiplayer.get_peers():
			_send_snapshot(peer_id, players)


func _send_snapshot(peer_id: int, players: Array) -> void:
	var subscription := _subscriptions[peer_id]
	if not subscription.members:
		_receive_count.rpc_id(peer_id, subscription.token, _revision, players.size())
		return
	var public_members: Array[Dictionary] = []
	for player: RefCounted in players:
		public_members.append({"peer_id": player.peer_id, "display_name": player.display_name,
			"joined_at_unix_ms": player.joined_at_unix_ms})
	_receive_roster.rpc_id(peer_id, subscription.token, _revision, public_members)


func _peer_disconnected(peer_id: int) -> void:
	_subscriptions.erase(peer_id)


@rpc("any_peer", "call_remote", "reliable")
func _request_count(token: String) -> void:
	if not multiplayer.is_server() or not is_instance_valid(_runtime) or token.length() != 32:
		return
	var sender := multiplayer.get_remote_sender_id()
	if not _runtime.call("is_peer_admitted", sender):
		return
	_subscriptions[sender] = Subscription.new(token, false)
	var players: Array = _runtime.call("joined_players")
	_receive_count.rpc_id(sender, token, _revision, players.size())


@rpc("any_peer", "call_remote", "reliable")
func _request_roster(token: String) -> void:
	if not multiplayer.is_server() or not is_instance_valid(_runtime) or token.length() != 32:
		return
	var sender := multiplayer.get_remote_sender_id()
	if not _runtime.call("is_peer_admitted", sender):
		return
	_subscriptions[sender] = Subscription.new(token, true)
	_send_snapshot(sender, _runtime.call("joined_players"))


@rpc("authority", "call_remote", "reliable")
func _receive_roster(token: String, revision: int, records: Array) -> void:
	if _token.is_empty() or token != _token or revision < 0 or revision <= _revision:
		return
	var next: Dictionary[int, SessionMember] = {}
	for record: Variant in records:
		var member := SessionMember.from_wire(record)
		if member == null or next.has(member.peer_id):
			return
		next[member.peer_id] = member
	var first := _revision == -1
	var previous := _members
	_members = next
	_revision = revision
	_online_count = next.size()
	count_changed.emit(_online_count)
	# The first snapshot is a baseline, not a replay of historical logins. Local
	# deactivation clears the view silently; it never announces other users leaving.
	if first or token != _token or revision != _revision:
		return
	for peer_id: int in previous:
		if not next.has(peer_id) or next[peer_id].joined_at_unix_ms != previous[peer_id].joined_at_unix_ms:
			member_left.emit(previous[peer_id].copy())
			if token != _token or revision != _revision:
				return
	for peer_id: int in next:
		if not previous.has(peer_id) or next[peer_id].joined_at_unix_ms != previous[peer_id].joined_at_unix_ms:
			member_joined.emit(next[peer_id].copy())
			if token != _token or revision != _revision:
				return


@rpc("authority", "call_remote", "reliable")
func _receive_count(token: String, revision: int, count: int) -> void:
	if _token.is_empty() or token != _token or revision < 0 or revision < _revision or count < 0:
		return
	# One revision denotes exactly one authoritative snapshot, including count.
	if revision == _revision:
		return
	_revision = revision
	_online_count = count
	count_changed.emit(count)


func _exit_tree() -> void:
	unbind_runtime()
	deactivate()
	if _pending == self:
		_pending = null
