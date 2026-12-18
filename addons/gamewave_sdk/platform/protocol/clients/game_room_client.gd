extends RefCounted

const RoomData := preload("res://addons/gamewave_sdk/platform/contracts/game_room/room_data.gd")
const Fields := preload("res://addons/gamewave_sdk/platform/contracts/common/wire_fields.gd")

# Internal decoder for the existing Lobby and World directory contracts.
static func lobby(value: Dictionary, game: String, release: String, region: String) -> GameRoomInfo:
	if not Fields.strings(value, ["name", "phase", "host_user_id", "game_session_id", "game_id", "release_id"], ["room_id"]) \
		or not Fields.unsigned(value.get("revision")) or not Fields.unsigned(value.get("max_size"), 1) \
		or not Fields.unsigned(value.get("size")) or not value.get("members") is Array:
		return null
	if value.get("game_id", game) != game or value.get("release_id", release) != release: return null
	var room := GameRoomInfo.new()
	room.id = value.room_id
	room.name = value.get("name", room.id)
	room.game_id = game
	room.release_id = release
	room.region_id = region
	room.phase = value.get("phase", "")
	room.revision = int(value.revision)
	room.capacity = int(value.max_size)
	room.player_count = int(value.size)
	room.host_id = value.get("host_user_id", "")
	room._session_id = value.get("game_session_id", "")
	room.can_join = room.phase.to_upper() == "LOBBY" and room.player_count < room.capacity
	room.can_ready = room.phase.to_upper() == "LOBBY"
	if value.has("can_start") and not value.can_start is bool: return null
	room.can_start = value.get("can_start", false)
	for raw: Variant in value.members:
		if not raw is Dictionary or not Fields.strings(raw, ["display_name", "username"], ["user_id"]) \
			or not raw.get("online") is bool or not raw.get("ready") is bool: return null
		var member := GameRoomMember.new()
		member.id = raw.user_id
		member.display_name = raw.get("display_name", raw.get("username", ""))
		member.online = raw.online
		member.ready = raw.ready
		room.players.append(member)
	return room

static func world(value: Dictionary, game: String, release: String, region: String) -> GameRoomInfo:
	if not Fields.strings(value, ["network_region_id", "status"], ["world_shard_id", "game_id", "release_id"]) \
		or value.game_id != game or not Fields.unsigned(value.get("runtime_epoch"), 1) \
		or not Fields.unsigned(value.get("revision")) or not Fields.unsigned(value.get("online_players")) \
		or not Fields.unsigned(value.get("max_players"), 1) or not value.get("joinable") is bool \
		or not value.get("players") is Array: return null
	if value.get("network_region_id", region) != region: return null
	if value.has("map_routing") and not value.map_routing is bool: return null
	var room := GameRoomInfo.new()
	room.kind = GameRoomInfo.Kind.CONTINUOUS
	room.id = value.world_shard_id
	room.name = room.id
	room.game_id = game
	room.release_id = release
	room.region_id = region
	room.phase = value.get("status", "")
	room.revision = int(value.revision)
	room.player_count = int(value.online_players)
	room.capacity = int(value.max_players)
	room.can_join = value.joinable and value.release_id == release
	if value.has("room_data"):
		var settings: RefCounted = RoomData.decode(value.room_data)
		if settings == null: return null
		room._data_required = true
		room.data_available = settings.status == "CONFIRMED"
		if room.data_available: room.data = settings.data.duplicate(true)
	room._target = WorldEntryTarget.new(game, release, room.id)
	room._target.expected_runtime_epoch = int(value.runtime_epoch)
	room._target.wake_if_dormant = room.phase == "DORMANT"
	room._target.map_routing = value.get("map_routing", false)
	for raw: Variant in value.players:
		if not raw is Dictionary or not Fields.strings(raw, ["display_name"], ["user_id"]): return null
		var member := GameRoomMember.new()
		member.id = raw.user_id
		member.display_name = raw.get("display_name", "")
		member.online = true
		room.players.append(member)
	return room

static func list_worlds(client: PlatformClient, game: String, release: String, region: String, query: GameRoomQuery, settings: bool = false) -> GameRoomResult:
	var path := "/v1/games/%s/game-servers?release_id=%s&persistent=true&limit=%d" % [game.uri_encode(), release.uri_encode(), query.limit]
	if settings: path += "&room_data_protocol_version=1"
	if not query.cursor.is_empty(): path += "&cursor=" + query.cursor.uri_encode()
	var response := await client.request(HTTPClient.METHOD_GET, path)
	if not response.ok: return GameRoomResult.from_result(response)
	if settings and response.data.get("room_data_protocol_version") != 1: return invalid()
	if not response.data.get("items") is Array or not response.data.get("has_more") is bool \
		or not response.data.get("next_cursor") is String: return invalid()
	var result := GameRoomResult.new()
	result.has_more = response.data.has_more
	result.next_cursor = response.data.next_cursor
	if result.has_more and (result.next_cursor.is_empty() or result.next_cursor == query.cursor): return invalid()
	if response.data.items.size() > query.limit: return invalid()
	for raw: Variant in response.data.items:
		if not raw is Dictionary: return invalid()
		var room := world(raw, game, release, region)
		if room == null: return invalid()
		result.items.append(room)
	return result

static func create_world(client: PlatformClient, game: String, release: String, region: String, key: String, capacity: int, data: Dictionary = {}) -> GameRoomResult:
	var payload := {"release_id": release, "room_data_protocol_version": 1, "data": data.duplicate(true)}
	if client.network_region != null:
		await client.refresh_network_region({})
		if client.network_region == null or client.network_region.id != region: return invalid()
		payload.merge(client.network_region.to_wire())
	var response := await client.request(HTTPClient.METHOD_POST, "/v1/games/%s/player-rooms" % game.uri_encode(), payload, {"idempotency_key": key})
	if not response.ok: return GameRoomResult.from_result(response)
	var value := response.data
	if value.get("room_data_protocol_version") != 1 or RoomData.decode(value.get("room_data"), true) == null: return invalid()
	if not Fields.strings(value, ["network_region_id"], ["game_id", "release_id", "world_shard_id"]) \
		or value.game_id != game or value.release_id != release or not Fields.unsigned(value.get("runtime_epoch"), 1) \
		or value.get("network_region_id", region) != region: return invalid()
	if value.has("map_routing") and not value.map_routing is bool: return invalid()
	var result := GameRoomResult.new()
	var room := GameRoomInfo.new()
	room.kind = GameRoomInfo.Kind.CONTINUOUS
	room.id = value.world_shard_id
	room.name = room.id
	room.game_id = game
	room.release_id = release
	room.region_id = region
	room._data_required = true
	room.phase = "DORMANT"
	room.capacity = capacity
	room.can_join = true
	room._target = WorldEntryTarget.new(game, release, room.id)
	room._target.expected_runtime_epoch = int(value.runtime_epoch)
	room._target.map_routing = value.get("map_routing", false)
	# Never-run Worlds accept their creation epoch without a wake flag.
	result.room = room
	return result

static func invalid() -> GameRoomResult:
	return GameRoomResult.failure("GAME_ROOM_RESPONSE_INVALID", "Platform room response is malformed or outside the selected scope", 502)
