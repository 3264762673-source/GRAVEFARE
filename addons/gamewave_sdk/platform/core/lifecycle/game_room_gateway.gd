extends RefCounted

const Protocol := preload("res://addons/gamewave_sdk/platform/protocol/clients/game_room_client.gd")
const Fields := preload("res://addons/gamewave_sdk/platform/contracts/common/wire_fields.gd")

signal room_changed(room: GameRoomInfo)
signal _prepared()

var game_id := ""
var release_id := ""
var region_id := ""
var runtime_kind := ""
var capacity := 0
var _room_data_protocol := 0
var _player_room_protocol := 0
var _platform: Node
var _identity := -1
var _user_id := ""
var _url := ""
var _client: PlatformClient
var _auth: Variant = null
var _online: Variant = null
var _provider: Variant = null
var _lifecycle_generation := -1
var _identity_generation := -1
var _provider_generation := -1
var _controlled_host: Variant = null
var _active_bootstrap_current: Callable = Callable()
var _owned_lobby := ""
var _retired := false
var _preparing := false
var _control_rebootstrap_pending := false
var _prepare_result: GameRoomResult

## Internal, detached selection plus the live control owner that accepted it.
# Only this room operation may supersede the initial host placement.
class EntryIntent extends RefCounted:
	var _owner: WeakRef
	var _target: WorldEntryTarget
	func _init(owner: RefCounted, target: WorldEntryTarget) -> void:
		_owner = weakref(owner)
		_target = target.copy()
	func current(platform: Node, release: String, options: Dictionary) -> bool:
		var owner: RefCounted = _owner.get_ref()
		return owner != null and owner._platform == platform and owner.current() \
			and _target.game_id == owner.game_id and _target.release_id == owner.release_id and release == owner.release_id \
			and str(options.get("session_id", "")).is_empty() \
			and options.get("world_shard_id") == _target.world_shard_id \
			and options.get("expected_runtime_epoch") == _target.expected_runtime_epoch \
			and options.get("wake_if_dormant") == _target.wake_if_dormant \
			and options.get("map_routing") == _target.map_routing

func entry_intent(room: GameRoomInfo) -> EntryIntent:
	if not current() or room == null or room._target == null or room.region_id != region_id \
		or room.game_id != game_id or room.release_id != release_id or room._target.game_id != game_id \
		or room._target.release_id != release_id or room._target.world_shard_id != room.id \
		or room.id.is_empty() or room._target.expected_runtime_epoch <= 0:
		return null
	return EntryIntent.new(self, room._target)

func _init(platform: Node) -> void:
	_platform = platform

func prepare(allow_control_reset: bool = true) -> GameRoomResult:
	if _preparing:
		await _prepared
		return _prepare_result.copy()
	_preparing = true
	_prepare_result = await _prepare(allow_control_reset)
	_preparing = false
	_prepared.emit()
	return _prepare_result.copy()

func _current_user_id() -> String:
	if not is_instance_valid(_platform) or not is_instance_valid(_platform.auth):
		return ""
	var principal: Variant = _platform.auth.get("principal")
	return str(principal.get("user_id", "")) if principal is Dictionary else ""

func _capture_recovery_scope() -> void:
	_auth = _platform.auth
	_online = _platform.get("online")
	_provider = _online.get("provider") if is_instance_valid(_online) else null
	var lifecycle_gen: Variant = _platform.get("_generation")
	_lifecycle_generation = int(lifecycle_gen) if lifecycle_gen is int else -1
	var identity_gen: Variant = _platform.get("identity_generation")
	_identity_generation = int(identity_gen) if identity_gen is int else -1
	var provider_gen: Variant = _online.get("_provider_generation") if is_instance_valid(_online) else null
	_provider_generation = int(provider_gen) if provider_gen is int else -1
	_controlled_host = _auth.get("_controlled_host") if is_instance_valid(_auth) and _auth.has_method("has_controlled_host") and _auth.has_controlled_host() else null

static func _is_true(value: Variant) -> bool:
	return value is bool and value

func _core_recovery_scope_intact() -> bool:
	if _retired or not is_instance_valid(_platform) or not is_instance_valid(_client) \
			or not is_instance_valid(_platform.auth) or _platform.client != _client \
			or _client.base_url != _url:
		return false
	if _auth != null and (not is_instance_valid(_auth) or _platform.auth != _auth):
		return false
	if _is_true(_platform.get("_shutdown_started")) or _is_true(_platform.get("_client_replaced")) \
			or _is_true(_platform.get("_changing_identity")) or _is_true(_platform.get("_control_reauth_required")) \
			or _platform.get("_lobby_cleanup") != null:
		return false
	if _lifecycle_generation >= 0:
		var lifecycle_gen: Variant = _platform.get("_generation")
		if not (lifecycle_gen is int) or int(lifecycle_gen) != _lifecycle_generation:
			return false
	if _identity_generation >= 0:
		var identity_gen: Variant = _platform.get("identity_generation")
		if not (identity_gen is int) or int(identity_gen) != _identity_generation:
			return false
	if _online != null:
		var current_online: Variant = _platform.get("online")
		if not is_instance_valid(_online) or current_online != _online:
			return false
		if _provider != null and (not is_instance_valid(_provider) or current_online.get("provider") != _provider):
			return false
		if _provider == null and current_online.get("provider") != null:
			return false
		if _provider_generation >= 0:
			var provider_gen: Variant = current_online.get("_provider_generation")
			if not (provider_gen is int) or int(provider_gen) != _provider_generation:
				return false
	return true

func _foreign_platform_owner_active() -> bool:
	if not is_instance_valid(_platform):
		return true
	if _is_true(_platform.get("_client_conflict")):
		return true
	var current_lobby: Variant = _platform.get("lobby")
	if is_instance_valid(current_lobby):
		var room: Variant = current_lobby.get("current_room")
		if room is Dictionary and not room.is_empty():
			return true
	var current_world: Variant = _platform.get("world")
	if is_instance_valid(current_world) and current_world.get("current_snapshot") != null:
		return true
	var ns: Variant = _platform.get("net_session")
	if is_instance_valid(ns):
		var sid: Variant = ns.get("session_id")
		if sid is String and not sid.is_empty():
			return true
	if _platform.get("_world_control_owner") != null or _platform.get("_world_control_pause") != null:
		return true
	var opts: Variant = _platform.get("_game_options")
	if opts is Dictionary and not opts.is_empty():
		var prior_current: Variant = opts.get("_world_profile_current")
		if prior_current is Callable and prior_current.is_valid() and prior_current != _active_bootstrap_current and _is_true(prior_current.call()):
			return true
		var entry_mode := str(opts.get("entry_mode", ""))
		var no_session: bool = str(opts.get("session_id", "")).is_empty() and str(opts.get("game_session_id", "")).is_empty()
		var is_world_entry: bool = entry_mode == "session" and _is_true(opts.get("_world_entry", false)) and no_session
		var is_bootstrap: bool = entry_mode == "session" and _is_true(opts.get("_game_room_bootstrap", false)) \
			and str(opts.get("connection_profile", "")) == "advanced_materials_only" and no_session
		if not is_world_entry and not is_bootstrap:
			return true
	return false

func _binding_conflict() -> bool:
	if is_instance_valid(_client) and _client.network_region != null:
		var current_region: String = str(_client.network_region.id)
		if not current_region.is_empty() and current_region != region_id:
			return true
		var region_game: String = str(_client.network_region.game_id)
		if not game_id.is_empty() and not region_game.is_empty() and region_game != game_id:
			return true
		var region_release: String = str(_client.network_region.release_id)
		if not release_id.is_empty() and not region_release.is_empty() and region_release != release_id:
			return true
	if is_instance_valid(_platform):
		var launch_ctx: Variant = _platform.get("launch_context")
		if launch_ctx is Dictionary:
			var launch_region: Variant = launch_ctx.get("network_region_id", "")
			if launch_region is String and not launch_region.strip_edges().is_empty() and launch_region.strip_edges() != region_id:
				return true
	if not release_id.is_empty() and is_instance_valid(_platform):
		var current_game: Variant = _platform.get("game")
		if is_instance_valid(current_game):
			var cfg: Variant = current_game.get("_config")
			if cfg is Dictionary:
				for key: String in ["_resolved_client_release_id", "release_id"]:
					var val: Variant = cfg.get(key, "")
					if val is String and not val.strip_edges().is_empty() and val.strip_edges() != release_id:
						return true
		var ctx: Variant = _platform.get("launch_context")
		if ctx is Dictionary:
			var launch_rel: Variant = ctx.get("release_id", "")
			if launch_rel is String and not launch_rel.strip_edges().is_empty() and launch_rel.strip_edges() != release_id:
				return true
		var current_lobby: Variant = _platform.get("lobby")
		if is_instance_valid(current_lobby):
			var lobby_rel: Variant = current_lobby.get("release_id")
			if lobby_rel is String and not lobby_rel.strip_edges().is_empty() and lobby_rel.strip_edges() != release_id:
				return true
		var opts: Variant = _platform.get("_game_options")
		if opts is Dictionary:
			var opt_rel: Variant = opts.get("release_id", "")
			if opt_rel is String and not opt_rel.strip_edges().is_empty() and opt_rel.strip_edges() != release_id:
				return true
	return false

func _identity_scope_intact() -> bool:
	if not _core_recovery_scope_intact():
		return false
	if _binding_conflict():
		return false
	if _controlled_host != null:
		if not is_instance_valid(_controlled_host) or _platform.auth.get("_controlled_host") != _controlled_host \
				or not _controlled_host.has_method("is_active") or not bool(_controlled_host.is_active()):
			return false
	elif _auth != null and _platform.auth.get("_controlled_host") != null:
		return false
	var active_user := _current_user_id()
	if not _user_id.is_empty() and active_user != _user_id:
		return false
	return true

func _recovery_scope_intact() -> bool:
	return _identity_scope_intact() and not _foreign_platform_owner_active()

func _retire_scope_loss() -> GameRoomResult:
	_control_rebootstrap_pending = false
	retire()
	return cancelled()

func _bootstrap_control(pinned_release: String = "", allow_control_reset: bool = true) -> SdkDataResult:
	# Session bootstrap authenticates control only; it does not enter a World,
	# restore a Lobby room or start a gameplay peer.
	var gateway_owner := weakref(self)
	var active := [true]
	var bootstrap_current := func() -> bool:
		var owner: RefCounted = gateway_owner.get_ref()
		return active[0] and owner != null and not owner._retired and is_instance_valid(owner._platform)
	var init_options := {
		"entry_mode": "session",
		"connection_profile": "advanced_materials_only",
		"_world_profile_current": bootstrap_current,
	}
	if allow_control_reset or _platform.get("_control_recovery_terminal") == null:
		init_options["_game_room_bootstrap"] = true
	if not pinned_release.is_empty():
		init_options["release_id"] = pinned_release
	_active_bootstrap_current = bootstrap_current
	var initialized: SdkDataResult = await _platform.initialize_game(init_options)
	active[0] = false
	if _active_bootstrap_current == bootstrap_current:
		_active_bootstrap_current = Callable()
	if is_instance_valid(_platform) and _platform.has_method("_retire_session_options"):
		_platform._retire_session_options(bootstrap_current)
	return initialized

func _prepare(allow_control_reset: bool = true) -> GameRoomResult:
	if _retired or not is_instance_valid(_platform): return cancelled()
	if _identity >= 0:
		var needs_rebootstrap: bool = _control_rebootstrap_pending \
			or (allow_control_reset and _owned_lobby.is_empty() and _platform.get("_control_recovery_terminal") != null)
		if not needs_rebootstrap:
			return GameRoomResult.new() if current() else cancelled()
		if not allow_control_reset or not _owned_lobby.is_empty():
			return cancelled()
		if not (_recovery_scope_intact() if _control_rebootstrap_pending else (_binding_current() and _identity_scope_intact())):
			return _retire_scope_loss()
		var was_pending := _control_rebootstrap_pending
		var had_initialized := _platform.get("_initialized") != null
		var had_terminal := _platform.get("_control_recovery_terminal") != null
		var pre_init_seq: Variant = _platform.get("_init_attempt_seq")
		if _auth == null:
			_capture_recovery_scope()
		_control_rebootstrap_pending = true
		var recovered: SdkDataResult = await _bootstrap_control(release_id, true)
		if not is_instance_valid(_platform):
			return _retire_scope_loss()
		var post_terminal: Variant = _platform.get("_control_recovery_terminal")
		var post_init_seq: Variant = _platform.get("_init_attempt_seq")
		var init_started: bool = pre_init_seq is int and post_init_seq is int and int(post_init_seq) != int(pre_init_seq)
		var latch_unreset: bool = had_terminal and not init_started \
			and (not had_initialized or _platform.get("_initialized") != null)
		var terminal_non_resettable: bool = post_terminal is SdkDataResult \
			and (post_terminal.status_code != 400 or post_terminal.error == null \
				or str(post_terminal.error.code) != "WEBSOCKET_CLOSED" \
				or post_terminal.error._requires_client_relaunch())
		var identity_ok := _identity_scope_intact()
		var foreign_active := _foreign_platform_owner_active()
		if identity_ok and not recovered.ok and post_terminal != null \
				and (latch_unreset or terminal_non_resettable) \
				and (not was_pending or not foreign_active):
			_control_rebootstrap_pending = false
			if not _binding_current():
				retire()
			return GameRoomResult.from_result(recovered)
		if not identity_ok or foreign_active:
			var controlled_closed: bool = _controlled_host != null and _core_recovery_scope_intact() \
				and not _binding_conflict() and not foreign_active \
				and _current_user_id().is_empty() \
				and is_instance_valid(_controlled_host) \
				and _platform.auth.get("_controlled_host") == _controlled_host \
				and (not _controlled_host.has_method("is_active") or not bool(_controlled_host.is_active()))
			_control_rebootstrap_pending = false
			retire()
			if controlled_closed and not recovered.ok and recovered.error != null \
					and recovered.error.code not in ["LIFECYCLE_CANCELLED", "AUTH_CANCELLED", "NETWORK_REGION_CANCELLED", "HOST_CLOSED"]:
				return GameRoomResult.from_result(recovered)
			return cancelled()
		if not recovered.ok:
			return GameRoomResult.from_result(recovered)
		if recovered.data.get("status") == "waiting_identity":
			return GameRoomResult.failure("GAME_ROOM_IDENTITY_REQUIRED", "The platform host must supply identity before room commands", 401)
		var recovered_region: String = _client.network_region.id if _client.network_region != null else ""
		var resolved_release: String = str(_platform.game._config.get("_resolved_client_release_id", _platform.game._config.get("release_id", "")))
		var recovered_user := _current_user_id()
		if recovered_region != region_id \
				or (not release_id.is_empty() and not resolved_release.is_empty() and resolved_release != release_id) \
				or (not _user_id.is_empty() and recovered_user != _user_id):
			return _retire_scope_loss()
		_identity = int(_platform.auth.generation)
		_control_rebootstrap_pending = false
		return GameRoomResult.new()
	var initialized: SdkDataResult = await _bootstrap_control("", allow_control_reset)
	if _retired or not is_instance_valid(_platform): return cancelled()
	if not initialized.ok: return GameRoomResult.from_result(initialized)
	if initialized.data.get("status") == "waiting_identity":
		return GameRoomResult.failure("GAME_ROOM_IDENTITY_REQUIRED", "The platform host must supply identity before room commands", 401)
	_identity = int(_platform.auth.generation)
	_user_id = _current_user_id()
	_client = _platform.client
	_url = _client.base_url
	_capture_recovery_scope()
	# Bind the selected region before the awaited policy read checks its scope.
	region_id = _client.network_region.id if _client.network_region != null else ""
	game_id = _platform.sdk_config.game_id
	var options := {"game_id": game_id, "resolve_active_release": true, "room_data_protocol_version": 1}
	var configured: String = str(_platform.game._config.get("_resolved_client_release_id", _platform.game._config.get("release_id", "")))
	if not configured.is_empty(): options.release_id = configured
	var response: SdkDataResult = await _platform.online.provider.multiplayer_profile(options)
	if not current(): return cancelled()
	if not response.ok:
		_identity = -1
		return GameRoomResult.from_result(response)
	var value := response.data
	for capability: String in ["room_data_protocol_version", "player_room_protocol_version"]:
		if value.has(capability) and not Fields.unsigned(value[capability]):
			_identity = -1
			return Protocol.invalid()
	if value.has("player_rooms_enabled") and not value.player_rooms_enabled is bool:
		_identity = -1
		return Protocol.invalid()
	if not Fields.strings(value, [], ["game_id", "release_id", "runtime_kind"]) or value.game_id != game_id \
		or value.runtime_kind not in ["match", "world"] or not Fields.unsigned(value.get("max_players"), 1):
		_identity = -1
		return Protocol.invalid()
	release_id = value.release_id
	if not configured.is_empty() and release_id != configured:
		_identity = -1
		return Protocol.invalid()
	runtime_kind = value.runtime_kind
	capacity = int(value.max_players)
	_room_data_protocol = int(value.get("room_data_protocol_version", 0))
	_player_room_protocol = int(value.get("player_room_protocol_version", 0))
	if not _platform.lobby.room_changed.is_connected(_on_room): _platform.lobby.room_changed.connect(_on_room)
	return GameRoomResult.new()

func _binding_current() -> bool:
	return not _retired and is_instance_valid(_platform) and is_instance_valid(_client) and is_instance_valid(_platform.auth) and _platform.client == _client \
		and int(_platform.auth.generation) == _identity and _client.base_url == _url \
		and ((_client.network_region == null and region_id.is_empty()) or (_client.network_region != null and _client.network_region.id == region_id))

func current() -> bool:
	return not _control_rebootstrap_pending and _binding_current()

func list_rooms(query: GameRoomQuery) -> GameRoomResult:
	if not current(): return cancelled()
	if not query.region_id.is_empty() and query.region_id != region_id:
		return unsupported("Region switching requires a host selection; this service uses the current SDK region")
	if runtime_kind == "world":
		return await Protocol.list_worlds(_client, game_id, release_id, region_id, query, _room_data_protocol == 1)
	if not query.cursor.is_empty() or query.limit != 100: return unsupported("Lobby pagination and custom page sizes are unavailable")
	var response: SdkDataResult = await _platform.lobby.list_rooms({"game_id": game_id, "release_id": release_id})
	if not current(): return cancelled()
	if not response.ok: return GameRoomResult.from_result(response)
	if not response.data.get("rooms") is Array: return Protocol.invalid()
	var result := GameRoomResult.new()
	for raw: Variant in response.data.rooms:
		if not raw is Dictionary: return Protocol.invalid()
		# The existing game-scoped Lobby read may include older releases.
		if raw.get("release_id") is String and raw.release_id != release_id: continue
		var room := Protocol.lobby(raw, game_id, release_id, region_id)
		if room == null: return Protocol.invalid()
		result.items.append(room)
	return result

func create_room(spec: GameRoomSpec, key: String) -> GameRoomResult:
	if not current(): return cancelled()
	if not spec.public:
		return unsupported("Private platform rooms are not available")
	if runtime_kind == "world":
		if not spec.name.is_empty() or spec.capacity != 0:
			return unsupported("World creation currently uses the platform identity and published capacity")
		if _room_data_protocol != 1 or _player_room_protocol != 1: return unsupported("This service does not support player-created World rooms")
		return await Protocol.create_world(_client, game_id, release_id, region_id, key, capacity, spec.data)
	if not spec.data.is_empty(): return unsupported("Preparation Lobby game settings are unavailable")
	var options := {"game_id": game_id, "release_id": release_id}
	if spec.capacity > 0: options.max_players = spec.capacity
	var response: SdkDataResult = await _platform.lobby.create_room(spec.name, options)
	if not current():
		# A known late creation can be retired only under the same identity.
		_cleanup_late_lobby(response)
		return cancelled()
	if not response.ok: return GameRoomResult.from_result(response)
	return _accept_lobby(response)

func join_room(room: GameRoomInfo) -> GameRoomResult:
	if not current(): return cancelled()
	var response: SdkDataResult = await _platform.lobby.join_room(room.id)
	if not current(): return cancelled()
	if not response.ok: return GameRoomResult.from_result(response)
	return _accept_lobby(response)

func _accept_lobby(response: SdkDataResult) -> GameRoomResult:
	if not response.data.get("room") is Dictionary: return Protocol.invalid()
	var result := GameRoomResult.new()
	result.room = Protocol.lobby(response.data.room, game_id, release_id, region_id)
	if result.room == null: return Protocol.invalid()
	_owned_lobby = result.room.id
	return result

func leave_room() -> GameRoomResult:
	if _owned_lobby.is_empty():
		if _control_rebootstrap_pending:
			return GameRoomResult.new() if _recovery_scope_intact() else _retire_scope_loss()
		return GameRoomResult.new() if current() else cancelled()
	if not current(): return cancelled()
	if str(_platform.lobby.current_room.get("room_id", "")) != _owned_lobby: return cancelled()
	var response: SdkDataResult = await _platform.lobby.leave_room()
	if not current(): return cancelled()
	if response.ok: _owned_lobby = ""
	return GameRoomResult.from_result(response)

func set_ready(value: bool) -> GameRoomResult:
	if not current() or _owned_lobby.is_empty(): return cancelled()
	var response: SdkDataResult = await _platform.lobby.set_ready(value)
	if not current(): return cancelled()
	return GameRoomResult.from_result(response)

func start_room() -> GameRoomResult:
	if not current() or _owned_lobby.is_empty(): return cancelled()
	var response: SdkDataResult = await _platform.lobby.start_game()
	if not current(): return cancelled()
	return GameRoomResult.from_result(response)

func _on_room(value: Dictionary) -> void:
	if not current() or _owned_lobby.is_empty(): return
	if value.is_empty():
		_owned_lobby = ""
		room_changed.emit(null)
	elif value.get("room_id") == _owned_lobby:
		var room := Protocol.lobby(value, game_id, release_id, region_id)
		if room != null: room_changed.emit(room)

func _cleanup_late_lobby(response: SdkDataResult) -> void:
	if not is_instance_valid(_platform) or int(_platform.auth.generation) != _identity or not response.ok: return
	var value: Variant = response.data.get("room")
	if value is Dictionary and value.get("room_id") == _platform.lobby.current_room.get("room_id"):
		await _platform.lobby.leave_room()

func retire() -> void:
	if current() and not _owned_lobby.is_empty() and _platform.lobby.current_room.get("room_id") == _owned_lobby:
		_platform.lobby.leave_room()
	if is_instance_valid(_platform) and _platform.lobby.room_changed.is_connected(_on_room):
		_platform.lobby.room_changed.disconnect(_on_room)
	_retired = true

static func unsupported(message: String) -> GameRoomResult:
	return GameRoomResult.failure("GAME_ROOM_UNSUPPORTED", message, 422)

static func cancelled() -> GameRoomResult:
	return GameRoomResult.failure("GAME_ROOM_CANCELLED", "Room owner or authenticated scope changed", 409)
