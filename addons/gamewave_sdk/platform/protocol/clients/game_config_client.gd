extends RefCounted

var _client: PlatformClient

func _init(client: PlatformClient) -> void:
	_client = client

func editor(game: String, release: String) -> SdkGameConfigEditorResult:
	var path := "/v1/games/%s/game-config" % game.uri_encode()
	if not release.is_empty(): path += "?release_id=" + release.uri_encode()
	var response := await _client.request(HTTPClient.METHOD_GET, path)
	if not response.ok: return SdkGameConfigEditorResult.new(null, response.status_code, response.error)
	var decoded := GameConfigEditorState.from_wire(response.data)
	return SdkGameConfigEditorResult.new(decoded)

func save(game: String, release: String, revision: String, operation: String, values: Dictionary, definition: GameConfigDefinition) -> SdkGameConfigResult:
	var response := await _client.request(HTTPClient.METHOD_POST, "/v1/games/%s/game-config" % game.uri_encode(), {
		"release_id": release, "expected_revision": revision,
		"operation_id": operation, "values": values.duplicate(true),
	})
	if not response.ok: return SdkGameConfigResult.new(null, response.status_code, response.error)
	return SdkGameConfigResult.new(GameConfigSnapshot.from_wire(response.data, definition))

func history(game: String, release: String, definition: GameConfigDefinition) -> SdkGameConfigHistoryResult:
	var response := await _client.request(HTTPClient.METHOD_GET, "/v1/games/%s/game-config/history?release_id=%s" % [game.uri_encode(), release.uri_encode()])
	if not response.ok: return SdkGameConfigHistoryResult.new([],response.status_code,response.error)
	if not response.data.get("items") is Array: return SdkGameConfigHistoryResult.failure("GAME_CONFIG_RESPONSE_INVALID","History must contain items",502)
	var items: Array[GameConfigEditorState.History] = []
	for raw: Variant in response.data.items:
		if not raw is Dictionary or not raw.get("actor_id") is String or not raw.get("created_at") is String: return SdkGameConfigHistoryResult.failure("GAME_CONFIG_RESPONSE_INVALID","Invalid history record",502)
		var item := GameConfigEditorState.History.new()
		item.snapshot = GameConfigSnapshot.from_wire({"contract_version":definition.contract_version,"revision":raw.get("revision"),"values":raw.get("values")},definition)
		if item.snapshot == null: return SdkGameConfigHistoryResult.failure("GAME_CONFIG_RESPONSE_INVALID","Invalid history values",502)
		item.actor_id = raw.actor_id
		item.created_at = raw.created_at
		items.append(item)
	return SdkGameConfigHistoryResult.new(items)
