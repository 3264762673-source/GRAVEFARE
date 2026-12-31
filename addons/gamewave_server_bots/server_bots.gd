class_name ServerBots
extends Node
## Private server-side Bot leases bound to a public SessionServer.

enum {
	## The game can extend the lease before it expires.
	LEASED,
	## The SDK extends the lease while a human remains in this runtime.
	WORLD_SESSION,
}

const ManagedAccounts := preload("res://addons/gamewave_server_bots/managed_accounts.gd")
const FIRST_RENEW_RETRY_MS := 5000
const MAX_RENEW_RETRY_MS := 60000
const VISIT_CLOSE_WAIT_MS := 10000
const EXPIRY_VISIT_CLOSE_WAIT_MS := 4500
const Endpoint := preload("./protocol_endpoint.gd")

class Bot extends RefCounted:
	signal expired()
	var user_id: String:
		get: return _identity.user_id
	var profile: Dictionary:
		get: return _identity.profile.duplicate(true)
	var entity: EntityRef:
		get: return _entity
	var expires_at: float:
		get: return float(_identity.get("expires_unix", INF))
	var active: bool:
		get:
			if not _active or Time.get_ticks_msec() >= _deadline_ms:
				return false
			if _spawning:
				return not is_instance_valid(_endpoint) or not _endpoint.failed
			return is_instance_valid(_endpoint) and not _endpoint.failed
	var _identity: Dictionary
	var _entity: EntityRef
	var _endpoint: Node
	var _player: GamePlayer
	var _appearance_actor := 0

	func set_controls(value: SimInput) -> Error:
		return _endpoint.set_controls(value) if active and is_instance_valid(_endpoint) else ERR_UNAVAILABLE
	## Queue a typed one-shot intent through the admitted Bot controller.
	## Uses the same authoritative validation/history path as a player action.
	## OK means queued, not committed; unavailable after entry retirement or lease expiry.
	func queue_action(value: SimAction) -> Error:
		return _endpoint.queue_action(value) if active and is_instance_valid(_endpoint) else ERR_UNAVAILABLE
	var _deadline_ms: int
	var _lifetime := LEASED
	var _renew_at_ms := 0
	var _renew_retry_ms := FIRST_RENEW_RETRY_MS
	var _renewing := false
	var _renewal_generation := 1
	var _active := true
	var _spawning := true
	var _retiring := false
	var _removed := false
	var _returned := false
	var _return_attempts := 0
	var _retry_at := 0
	var _visit_wait_deadline_ms := -1
	var _visit_closed_observed := false
	var _cleanup_owner: WeakRef

var _server: SessionServer
var _accounts: RefCounted
var _bots: Array[Bot] = []
var _closed := false
var _drain_only := false
var _borrowing := false
## Seconds an admitted Bot may remain after the last human leaves.
var empty_grace_seconds := 3.0
var _empty_since_ms := -1
var _next_roster_check_ms := 0
var _visit_runtime: Node


static func attach(session_server: SessionServer, accounts: RefCounted = null) -> ServerBots:
	if not is_instance_valid(session_server) or not session_server.is_inside_tree():
		return null
	if session_server.has_meta(&"gamewave_server_bots"):
		var existing: Variant = session_server.get_meta(&"gamewave_server_bots")
		if is_instance_valid(existing) and existing is ServerBots:
			return existing as ServerBots
		session_server.remove_meta(&"gamewave_server_bots")
	var manager := ServerBots.new()
	manager._server = session_server
	manager.process_mode = Node.PROCESS_MODE_ALWAYS
	if accounts == null and "--local-direct" in OS.get_cmdline_user_args() and not _has_managed_context():
		accounts = preload("./mock_accounts.gd").new()
	if accounts == null:
		var managed := ManagedAccounts.new()
		if not managed.setup(session_server):
			manager.free()
			return null
		accounts = managed
	manager._accounts = accounts
	session_server.add_child(manager)
	session_server.set_meta(&"gamewave_server_bots", manager)
	session_server.quiescing.connect(manager.close)
	session_server.closed.connect(manager._on_server_closed)
	return manager


func _on_server_closed(_result: SessionResult) -> void:
	close()


static func _has_managed_context() -> bool:
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--game-context-file="): return true
	return false

## The game callback receives verified identity and supplies only its initial state.
func borrow_bot(map_id: String, scene: PackedScene, initial_state: Callable, lifetime: int = LEASED) -> Bot:
	if lifetime not in [LEASED, WORLD_SESSION]: return null
	if lifetime == WORLD_SESSION and not _accounts.has_method("renew"): return null
	if _closed or _borrowing or not initial_state.is_valid() or human_players().is_empty():
		return null
	_empty_since_ms = -1
	_borrowing = true
	var identity: Dictionary
	if _accounts is ManagedAccounts:
		identity = await _accounts.claim(lifetime == WORLD_SESSION)
	else:
		identity = await _accounts.claim()
	if identity.is_empty():
		_borrowing = false
		return null
	var bot := Bot.new()
	bot._identity = identity.duplicate(true)
	bot._lifetime = lifetime
	var remaining := int(identity.get("remaining_ms", 20 * 60 * 1000))
	bot._deadline_ms = Time.get_ticks_msec() + maxi(0, remaining)
	bot._renew_at_ms = Time.get_ticks_msec() + (remaining >> 1)
	if not bot._identity.has("expires_unix"):
		bot._identity.expires_unix = Time.get_unix_time_from_system() + remaining / 1000.0
	_bots.append(bot)
	if _closed or not bot.active or human_players().is_empty():
		bot._spawning = false
		bot._active = false
		_borrowing = false
		_retire(bot)
		return null
	var public_identity := _sanitized_identity(bot._identity)
	var state: SimState = initial_state.call(public_identity)
	if state == null or not bot.active or _closed or human_players().is_empty():
		bot._spawning = false
		return_bot(bot)
		_borrowing = false
		return null
	var authenticated := true
	if _accounts.has_method("admit"):
		authenticated = await _accounts.admit(bot._identity)
	if not authenticated or not bot.active or _closed or not is_inside_tree() or human_players().is_empty():
		bot._spawning = false
		return_bot(bot)
		_borrowing = false
		return null
	bot._endpoint = Endpoint.new()
	add_child(bot._endpoint)
	var started: int = bot._endpoint.start(_server, bot._identity, bot._deadline_ms, scene)
	var actor: Node
	if started == OK:
		actor = await _await_character(bot)
	if actor != null:
		var catalog := SimulationCatalog.load_packaged()
		var kind := catalog.for_scene(scene) if catalog != null else null
		if kind == null or kind.state_schema == null or not is_instance_valid(bot._endpoint) or not is_instance_valid(_server):
			actor = null
		else:
			var values := {}
			for field: SimulationField in kind.state_schema.fields:
				values[field.field_name] = state.get(field.field_name)
			var transferred := await _server.transfer(bot._endpoint.peer_id, map_id, values).wait_for_result()
			actor = await _await_character(bot) if transferred.ok else null
	bot._spawning = false
	_borrowing = false
	if actor == null or not bot.active or _closed or human_players().is_empty():
		return_bot(bot)
		return null
	bot._identity.profile.character = actor.description.to_wire()
	return bot


static func _sanitized_identity(source: Dictionary) -> Dictionary:
	var copy: Dictionary = source.duplicate(true)
	copy.erase("admission")
	_freeze_value(copy)
	return copy


static func _freeze_value(value: Variant) -> void:
	if value is Dictionary:
		for key: Variant in value:
			_freeze_value(value[key])
		value.make_read_only()
	elif value is Array:
		for item: Variant in value:
			_freeze_value(item)
		value.make_read_only()


func _await_character(bot: Bot) -> Node:
	var deadline := mini(bot._deadline_ms, Time.get_ticks_msec() + 24000)
	while bot.active and not _closed and is_inside_tree() and is_instance_valid(_server) and is_instance_valid(bot._endpoint) and Time.get_ticks_msec() < deadline:
		var player := _server.player(bot.user_id)
		if player != null and player.online and player.connection_id == bot._endpoint.peer_id:
			var actor := _server.character(player) as Player3D
			var binding := EntitySync.find_on(actor) if actor != null else null
			if binding != null and binding.reference != null:
				bot._player = player
				bot._entity = binding.reference
				bot._endpoint.bind_entity(bot._entity)
				_prepare_fixture(bot,actor)
				if actor.is_gameplay_ready():
					return actor
		var tree := get_tree()
		if tree == null:
			return null
		await tree.process_frame
	return null


## Admitted players other than this server manager's borrowed accounts.
func human_players() -> Array[GamePlayer]:
	var humans: Array[GamePlayer] = []
	for player in _server.players():
		if not owns_player(player.id):
			humans.append(player)
	return humans


func owns_player(account: String) -> bool:
	for bot: Bot in _bots:
		if bot.user_id == account: return true
	return false


## Extends the active lease on the same account and character.
func extend_lease(bot: Bot) -> bool:
	if bot == null or _closed or not _bots.has(bot) or not bot.active or bot._spawning or bot._renewing or not is_instance_valid(bot._endpoint):
		return false
	if not _accounts.has_method("renew") or human_players().is_empty():
		return false
	bot._renewing = true
	var reply: Dictionary = await _accounts.renew(bot._identity, bot._renewal_generation)
	bot._renewing = false
	if not bot.active or _closed or not _bots.has(bot) or not is_instance_valid(bot._endpoint):
		return false
	var remaining := int(reply.get("remaining_ms", 0))
	var now := Time.get_ticks_msec()
	if remaining <= 0:
		if reply.get("retryable", false):
			bot._renew_at_ms = now + bot._renew_retry_ms
			bot._renew_retry_ms = mini(bot._renew_retry_ms * 2, MAX_RENEW_RETRY_MS)
		else:
			# Expiry runs before automatic renewal. Keep the current lease until then.
			bot._renew_at_ms = bot._deadline_ms
		return false
	bot._renewal_generation += 1
	bot._renew_retry_ms = FIRST_RENEW_RETRY_MS
	bot._deadline_ms = now + remaining
	bot._renew_at_ms = now + (remaining >> 1)
	bot._identity.expires_unix = float(reply.expires_unix)
	bot._endpoint.extend_deadline(bot._deadline_ms)
	return true


## Invalidates immediately. Network cleanup is retried independently.
func return_bot(bot: Bot) -> void:
	if bot == null or not _bots.has(bot):
		return
	var expired_now := bot._active and Time.get_ticks_msec() >= bot._deadline_ms
	bot._active = false
	# A game may observe active=false before this node's idle frame runs.
	# Claim the terminal transition before callbacks can re-enter return_bot.
	if expired_now:
		bot.expired.emit()
	_retire(bot)


func close() -> void:
	if _closed:
		return
	_closed = true
	for bot: Bot in _bots.duplicate():
		return_bot(bot)


func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if _drain_only:
		for bot: Bot in _bots.duplicate():
			if bot._removed and (bot._returned or (not bot._retiring and bot._return_attempts > 0 and now >= bot._deadline_ms)):
				_bots.erase(bot)
			elif not bot._active and _ready_to_retire(bot, now):
				_retire(bot)
		if _bots.is_empty():
			queue_free()
		return
	if not _closed and not _bots.is_empty() and now >= _next_roster_check_ms:
		_next_roster_check_ms = now + 250
		_check_empty_world(now)
	for bot: Bot in _bots.duplicate():
		if bot._active and Time.get_ticks_msec() >= bot._deadline_ms:
			return_bot(bot)
		elif bot._active and not bot._spawning and (not is_instance_valid(bot._endpoint) or bot._endpoint.failed or bot._player == null or not bot._player.online):
			return_bot(bot)
		elif not bot._active and _ready_to_retire(bot, now):
			_retire(bot)
		elif bot._active and not bot._spawning:
			if bot._lifetime == WORLD_SESSION and not bot._renewing and _empty_since_ms < 0 and now >= bot._renew_at_ms:
				extend_lease(bot)
			var actor := _server.character(bot._player) as Player3D
			var binding := EntitySync.find_on(actor) if actor != null else null
			if binding != null and binding.reference != null:
				if bot._entity == null or not bot._entity.equals(binding.reference):
					bot._entity = binding.reference
					bot._endpoint.bind_entity(bot._entity)
				_prepare_fixture(bot,actor)


func _check_empty_world(now: int) -> void:
	if not human_players().is_empty():
		_empty_since_ms = -1
		return
	if _empty_since_ms < 0:
		_empty_since_ms = now
	if now - _empty_since_ms >= maxf(0.0, empty_grace_seconds) * 1000.0:
		for bot: Bot in _bots.duplicate():
			if bot._active:
				return_bot(bot)


func _ready_to_retire(bot: Bot, now: int) -> bool:
	var wait_until := bot._retry_at
	if bot._return_attempts == 0 and bot._visit_wait_deadline_ms >= 0:
		wait_until = mini(wait_until, bot._visit_wait_deadline_ms)
	return now >= wait_until


func _retire(bot: Bot) -> void:
	var now := Time.get_ticks_msec()
	if not _bots.has(bot) or bot._retiring or bot._spawning or not _ready_to_retire(bot, now):
		return
	if bot._removed and bot._returned:
		_bots.erase(bot)
		if _drain_only and _bots.is_empty():
			queue_free()
		return
	bot._retiring = true
	if not bot._removed:
		if is_instance_valid(bot._endpoint):
			bot._endpoint.shutdown()
		# Removing the transport synchronously retires standard admission; the SDK
		# owns character departure and persistence. Never despawn a remote actor.
		bot._removed = true
	var lease_id := str(bot._identity.get("lease_id", ""))
	_watch_visit_runtime()
	now = Time.get_ticks_msec()
	if bot._removed and not bot._returned and bot._return_attempts == 0 and _visit_pending_close(lease_id):
		if bot._visit_wait_deadline_ms < 0:
			bot._visit_wait_deadline_ms = mini(now + VISIT_CLOSE_WAIT_MS, maxi(bot._deadline_ms, now) + EXPIRY_VISIT_CLOSE_WAIT_MS)
		if now < bot._visit_wait_deadline_ms:
			bot._retry_at = bot._visit_wait_deadline_ms
			bot._retiring = false
			return
	# Natural expiry still gets its first return; backoff must not start a later
	# retry after the playable deadline. Expiry never proves a return receipt.
	if bot._removed and not bot._returned and (bot._return_attempts == 0 or Time.get_ticks_msec() < bot._deadline_ms):
		bot._cleanup_owner = weakref(self)
		await _run_release(bot, _accounts, lease_id)
		return
	bot._retiring = false
	bot._retry_at = Time.get_ticks_msec() + mini(30000, 2000 * maxi(1, bot._return_attempts))
	_finish_retire(bot)


static func _run_release(bot: Bot, accounts: RefCounted, lease_id: String) -> void:
	bot._visit_closed_observed = false
	bot._return_attempts += 1
	bot._returned = await accounts.release(bot.user_id, lease_id) != false
	if not bot._returned and bot._visit_closed_observed and Time.get_ticks_msec() < bot._deadline_ms:
		bot._visit_closed_observed = false
		bot._return_attempts += 1
		bot._returned = await accounts.release(bot.user_id, lease_id) != false
	bot._retiring = false
	bot._retry_at = Time.get_ticks_msec() + mini(30000, 2000 * maxi(1, bot._return_attempts))
	var owner: ServerBots = bot._cleanup_owner.get_ref() as ServerBots if bot._cleanup_owner != null else null
	if is_instance_valid(owner):
		owner._finish_retire(bot)


func _finish_retire(bot: Bot) -> void:
	if not _bots.has(bot):
		return
	if bot._removed and (bot._returned or Time.get_ticks_msec() >= bot._deadline_ms):
		if not bot._returned:
			push_warning("Bot account return remains unconfirmed at its lease deadline")
		_bots.erase(bot)
	if _drain_only and _bots.is_empty():
		queue_free()


func _runtime_node() -> Node:
	if not is_instance_valid(_server):
		return null
	var runtime: Variant = _server.get("_runtime")
	if not (runtime is Node) or not is_instance_valid(runtime):
		return null
	return runtime as Node


func _visit_pending_close(lease_id: String) -> bool:
	if lease_id.is_empty():
		return false
	var runtime := _runtime_node()
	if runtime == null or not runtime.has_method(&"world_visit_state"):
		return false
	if runtime.has_method(&"is_transport_retired") and runtime.call(&"is_transport_retired"):
		return false
	var state := str(runtime.call(&"world_visit_state", lease_id))
	return not state.is_empty() and state not in ["CLOSED", "EXPIRED"]


func _watch_visit_runtime() -> void:
	var runtime := _runtime_node()
	if runtime == _visit_runtime:
		return
	_unwatch_visit_runtime()
	if runtime == null or not runtime.has_signal(&"world_visit_state_changed"):
		return
	_visit_runtime = runtime
	if not _visit_runtime.is_connected(&"world_visit_state_changed", _on_world_visit_state_changed):
		_visit_runtime.connect(&"world_visit_state_changed", _on_world_visit_state_changed)


func _unwatch_visit_runtime() -> void:
	if is_instance_valid(_visit_runtime) and _visit_runtime.has_signal(&"world_visit_state_changed") and _visit_runtime.is_connected(&"world_visit_state_changed", _on_world_visit_state_changed):
		_visit_runtime.disconnect(&"world_visit_state_changed", _on_world_visit_state_changed)
	_visit_runtime = null


func _on_world_visit_state_changed(visit_id: String, state: String) -> void:
	if state not in ["CLOSED", "EXPIRED"]:
		return
	for bot: Bot in _bots.duplicate():
		if not bot._active and bot._removed and not bot._returned and str(bot._identity.get("lease_id", "")) == visit_id:
			bot._visit_closed_observed = true
			bot._retry_at = 0
			_retire.call_deferred(bot)


func _exit_tree() -> void:
	close()
	_unwatch_visit_runtime()
	if is_instance_valid(_server):
		if _server.quiescing.is_connected(close):
			_server.quiescing.disconnect(close)
		if _server.closed.is_connected(_on_server_closed):
			_server.closed.disconnect(_on_server_closed)
		if _server.has_meta(&"gamewave_server_bots") and _server.get_meta(&"gamewave_server_bots") == self:
			_server.remove_meta(&"gamewave_server_bots")
	if not _drain_only and not _bots.is_empty() and is_instance_valid(_server) and _server.is_inside_tree() and not _server.is_queued_for_deletion():
		var drainer := ServerBots.new()
		drainer._drain_only = true
		drainer._closed = true
		drainer._server = _server
		drainer._accounts = _accounts
		drainer.process_mode = Node.PROCESS_MODE_ALWAYS
		drainer._bots = _bots.duplicate()
		for pending_bot: Bot in drainer._bots:
			pending_bot._cleanup_owner = weakref(drainer)
		_bots.clear()
		drainer._watch_visit_runtime()
		_attach_drainer.call_deferred(_server, drainer)


static func _attach_drainer(server: SessionServer, drainer: ServerBots) -> void:
	if is_instance_valid(server) and server.is_inside_tree() and not server.is_queued_for_deletion():
		server.add_child(drainer)
		drainer._watch_visit_runtime()
	else:
		drainer._unwatch_visit_runtime()
		drainer.free()


func _prepare_fixture(bot: Bot, actor: Player3D) -> void:
	if not bot._identity.get("local_fixture",false) or bot._appearance_actor == actor.get_instance_id(): return
	bot._appearance_actor = actor.get_instance_id()
	if actor.definition.appearance_source != CharacterDefinition.AppearanceSource.USER_PROFILE: return
	actor.definition.appearance_source = CharacterDefinition.AppearanceSource.GAME
	actor.refresh_profile()
	var description := CharacterDescription.from_wire(bot.profile.get("character"))
	actor.set_appearance(description if description != null else CharacterDescription.default_avatar())
