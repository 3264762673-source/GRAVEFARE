## Internal server-only owner of admitted Player inactivity deadlines.
## The shared endpoint deliberately does not load GamePlayer or SessionServer.
extends Node

const Policy := preload("./inactivity_policy.gd")
const REPORT_INTERVAL_MS := 1000
const DELIVERY_GRACE_MS := 2000
const REMOVE_GRACE_MS := 2000
var server: Node
var channel: Node
var _enforces_timeout: Callable
var _next_scan := 0
var _records: Dictionary[int, Record] = {}

## Internal record bound to one admitted Player, never just a reused peer ID.
class Record extends RefCounted:
	var player: GamePlayer
	var token := ""
	var request_token := ""
	var clock: Policy
	var timeout_ms := 0
	var remove_at := 0
	var background_since := -1
	var background_total := 0
	var background: bool:
		get: return background_since >= 0
	var last_configure_ms := -1000

	func background_ms(now: int) -> int:
		return background_total + (now - background_since if background else 0)

# Character loading can start before the first inactivity scan. Only a
# record still bound to this admitted Player can supply background time.
func entry_clock(peer: int) -> Record:
	var record: Record = _records.get(peer)
	if record == null or not is_instance_valid(server) or server.player_for_peer(peer) != record.player: return null
	return record

func setup(owner: Node, endpoint: Node, enforces_timeout := Callable()) -> void:
	_enforces_timeout = enforces_timeout
	process_mode = Node.PROCESS_MODE_ALWAYS
	server = owner
	channel = endpoint
	channel.service = self

func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if is_instance_valid(server) and now >= _next_scan:
		_next_scan = now + 250
		_scan(now)

func _scan(now: int) -> void:
	var current: Dictionary[int, bool] = {}
	for player: GamePlayer in server.players():
		var peer: int = server._player_peer(player)
		if peer <= 1 or (_enforces_timeout.is_valid() and not _enforces_timeout.call(peer)): continue
		current[peer] = true
		var record: Record = _records.get(peer)
		if record == null or record.player != player:
			if record != null and record.background: server.transport._set_peer_background(peer, false)
			var request_token := record.request_token if record != null else ""
			record = Record.new()
			record.request_token = request_token
			record.player = player
			record.token = Crypto.new().generate_random_bytes(16).hex_encode()
			record.clock = Policy.new()
			record.timeout_ms = record.clock.timeout_ms
			record.clock.timeout_ms += DELIVERY_GRACE_MS
			record.clock.start(now)
			_records[peer] = record
			if not record.request_token.is_empty():
				channel.publish_policy(peer, record.request_token, record.token, record.timeout_ms, mini(record.clock.warning_ms, record.timeout_ms))
		if record.clock.due(now) and not record.clock.expired:
			record.clock.expired = true
			record.remove_at = now + REMOVE_GRACE_MS
			channel.expire_peer(peer, record.token)
		if record.remove_at > 0 and now >= record.remove_at:
			# Removal rechecks the current verified binding and uses normal World closure.
			server._remove_inactive_player(record.player, peer)
	for peer: int in _records.keys():
		if not current.has(peer):
			if _records[peer].background: server.transport._set_peer_background(peer, false)
			_records.erase(peer)

func hello(peer: int, request_token: String) -> void:
	if not is_instance_valid(server): return
	var record: Record = _records.get(peer)
	if record == null or request_token.length() != 32 or server.player_for_peer(peer) != record.player: return
	var now := Time.get_ticks_msec()
	if now - record.last_configure_ms < REPORT_INTERVAL_MS: return
	record.last_configure_ms = now
	record.request_token = request_token
	# Repeated hello messages never renew the server deadline.
	channel.publish_policy(peer, request_token, record.token, record.timeout_ms, mini(record.clock.warning_ms, record.timeout_ms))

func accept_background(peer: int, token: String, value: bool) -> void:
	var record: Record = _records.get(peer)
	if record == null or record.token != token or server.player_for_peer(peer) != record.player: return
	var now := Time.get_ticks_msec()
	if record.clock.expired or record.clock.due(now) or record.background == value: return
	# Accepted background time belongs to the Player even without Delivery.
	# Neither transition refreshes the authoritative inactivity deadline.
	if value:
		record.background_since = now
	else:
		record.background_total = record.background_ms(now)
		record.background_since = -1
	server.transport._set_peer_background(peer, value)

func accept_activity(peer: int, token: String) -> void:
	var record: Record = _records.get(peer)
	if record == null or record.token != token or server.player_for_peer(peer) != record.player: return
	if not record.background: record.clock.touch(Time.get_ticks_msec())

func _exit_tree() -> void:
	if is_instance_valid(channel) and channel.service == self: channel.service = null
	_records.clear()
