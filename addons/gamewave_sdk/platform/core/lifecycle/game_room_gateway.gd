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
var _url := ""
var _client: PlatformClient
var _owned_lobby := ""
var _retired := false
var _preparing := false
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

func prepare() -> GameRoomResult:
	if _preparing:
		await _prepared
		return _prepare_result.copy()
	_preparing = true
	_prepare_result = await _prepare()
	_preparing = false
	_prepared.emit()
	return _prepare_result.copy()

func _prepare() -> GameRoomResult:
	if _retired or not is_instance_valid(_platform): return cancelled()
	if _identity >= 0:
		return GameRoomResult.new() if current() else cancelled()
	# Session bootstrap authenticates control only; it does not enter a World,
	# restore a Lobby room or start a gameplay peer.
	var initialized: SdkDataResult = await _platform.initialize_game({"entry_mode": "session", "connection_profile": "advanced_materials_only"})
	if _retired or not is_instance_valid(_platform): return cancelled()
	if not initialized.ok: return GameRoomResult.from_result(initialized)
	if initialized.data.get("status") == "waiting_identity":
		return GameRoomResult.failure("GAME_ROOM_IDENTITY_REQUIRED", "The platform host must supply identity before room commands", 401)
	_identity = int(_platform.auth.generation)
	_client = _platform.client
	_url = _client.base_url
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

func current() -> bool:
	return not _retired and is_instance_valid(_platform) and is_instance_valid(_client) and is_instance_valid(_platform.auth) and _platform.client == _client \
		and int(_platform.auth.generation) == _identity and _client.base_url == _url \
		and ((_client.network_region == null and region_id.is_empty()) or (_client.network_region != null and _client.network_region.id == region_id))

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

func public_leaderboard(board: String, ascending: bool, limit: int) -> SdkLeaderboardResult:
	if not current(): return SdkLeaderboardResult.new(409,SdkError.new("CONNECTION_CANCELLED","Ranking owner changed"))
	var result: SdkDataResult=await _platform.online.provider.public_leaderboard(game_id,release_id,board,ascending,limit)
	if not current(): return SdkLeaderboardResult.new(409,SdkError.new("CONNECTION_CANCELLED","Ranking owner changed"))
	return SdkLeaderboardResult.from_data(result)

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
	if not current(): return cancelled()
	if _owned_lobby.is_empty(): return GameRoomResult.new()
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
