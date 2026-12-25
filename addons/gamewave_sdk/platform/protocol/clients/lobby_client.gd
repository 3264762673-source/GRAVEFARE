extends RefCounted

const Codec := preload("res://addons/gamewave_sdk/platform/protocol/codec/lobby_codec.gd")
const Result := preload("res://addons/gamewave_sdk/platform/contracts/common/sdk_data_result.gd")
const Realtime := preload("res://addons/gamewave_sdk/platform/protocol/clients/realtime_client.gd")
const Fields := preload("res://addons/gamewave_sdk/platform/contracts/common/wire_fields.gd")
const SessionSnapshot := preload("res://addons/gamewave_sdk/platform/contracts/lobby/control_session_snapshot.gd")
const MAX_SNAPSHOT_BYTES := 256 * 1024
const MAX_BUFFER_EVENTS := 256
const MAX_BUFFER_BYTES := 1024 * 1024
const WorldEntryResult := preload("res://addons/gamewave_sdk/platform/contracts/world/world_entry_result.gd")
const EntryTarget := preload("res://addons/gamewave_sdk/platform/contracts/world/world_entry_target.gd")

## The service treats an absent release as "local". Both the published-range
## lookup and the room command resolve the release through `_release_id()`, so the
## two requests can never name different releases: a profile read for one release
## with the room opened in another would silently apply the wrong player range.
const DEFAULT_RELEASE_ID := "local"

signal room_received(room: Dictionary)
signal control_room_received(room: Dictionary)
signal party_received(party: Dictionary)
signal chat_received(message: Dictionary)
signal presence_received(event: Dictionary)

var realtime: RefCounted
var _http: PlatformClient
var _restoring := false
var _buffer: Array[Dictionary] = []
var _buffer_bytes := 0
var _gap_serial := 0
var _buffer_overflow := false

func _init(http: PlatformClient, transport: Variant = null) -> void:
	_http = http
	realtime = Realtime.new(http, transport)
	realtime.message_received.connect(_receive)
	realtime.recovery_required.connect(_on_gap)

func _on_gap() -> void:
	_gap_serial += 1

func cancel_restore() -> void:
	_restoring = false
	_buffer.clear()
	_buffer_bytes = 0

## Restore the same lobby resources with the negotiated bundle or the v1
## sequence. Increments wait behind the snapshots and service revisions.
## A malformed bundle returns RESYNC_RESPONSE_INVALID. A changed game/release
## returns RELEASE_BINDING_CHANGED before applying recovery state. RESYNC_REQUIRED
## retries the barrier when the stream or the Match play owner changes.
func restore_control(room_id: String, party_id: String, session_id: String, channel_id: String, options: Dictionary) -> SdkDataResult:
	# A World entry can lose control before admission. The server capability
	# does not grant this principal permission to restore a Lobby.
	var world_only: bool = options.get("_world_entry", false) and room_id.is_empty() \
		and party_id.is_empty() and session_id.is_empty() and channel_id.is_empty()
	# Even an empty World cannot replay outstanding receipts on a legacy socket.
	if realtime.lobby_recovery_version != 1 and (not world_only or not realtime._recovery_commands.is_empty()):
		return Result.failure("LOBBY_RECOVERY_UNSUPPORTED", "Server does not advertise native JSON Lobby recovery v1", 501)
	var generation: int = realtime.generation
	var gap := _gap_serial
	var cancelled: Callable = options.cancelled
	var owns_match_play: Callable = options.get("_owns_match_play", Callable())
	var confirm_match_play_room: Callable = options.get("_confirm_match_play_room", Callable())
	_restoring = true
	_buffer.clear()
	_buffer_bytes = 0
	_buffer_overflow = false
	var recovered: SdkDataResult = await realtime.recover_unknown()
	if cancelled.call():
		return Result.failure("CONNECTION_CANCELLED", "Command recovery was cancelled", 409)
	if realtime._is_terminal_transport_close(recovered):
		return recovered
	if generation != realtime.generation:
		return Result.failure("CONNECTION_CANCELLED", "Command recovery was cancelled", 409)
	if not recovered.ok:
		return recovered
	var recovered_match_play := ""
	for response in recovered.data.responses:
		if response.get("lobby_snapshot") is Dictionary:
			var room := Codec.normalize_room(response.lobby_snapshot)
			if response.get("match_play_id") is String:
				if not _valid_match_play_room(room, options):
					return Result.failure("RESYNC_RESPONSE_INVALID", "Recovered Match play room scope is invalid", 502)
				if owns_match_play.is_valid() and not owns_match_play.call(response.match_play_id):
					var settled := await _settle_cancelled_match_play(room, response.match_play_id, options)
					if cancelled.call():
						return Result.failure("CONNECTION_CANCELLED", "Cancelled Match settlement was superseded", 409)
					if realtime._is_terminal_transport_close(settled):
						return settled
					if generation != realtime.generation:
						return Result.failure("CONNECTION_CANCELLED", "Cancelled Match settlement was superseded", 409)
					if not settled.ok:
						return settled
					realtime._retire_recovered_match_play(response.match_play_id)
					continue
				recovered_match_play = response.match_play_id
			room_id = str(room.room_id)
			session_id = str(room.game_session_id)
		if response.get("lobby_started") is Dictionary:
			session_id = str(response.lobby_started.get("game_session_id", response.lobby_started.get("id", session_id)))
	# A recovered command can attach a room or Match to the original request.
	world_only = world_only and room_id.is_empty() and session_id.is_empty()
	var batch: bool = not world_only and realtime.lobby_restore_version == 1
	var frames: Array[Dictionary] = []
	var deferred_channel := ""
	if batch:
		var result := await _request_lobby_restore(room_id, party_id, session_id, channel_id, options, frames)
		if cancelled.call():
			return Result.failure("CONNECTION_CANCELLED", "Control restoration was cancelled", 409)
		if realtime._is_terminal_transport_close(result):
			return result
		if generation != realtime.generation:
			return Result.failure("CONNECTION_CANCELLED", "Control restoration was cancelled", 409)
		if not result.ok:
			return _profile_failure(result, options, true)
		deferred_channel = str(result.data.lobby_restore_result.get("deferred_history_channel_id", ""))
	var resources: Array[Dictionary] = []
	for subscription in [["lobby_join", "lobby_id", room_id, "lobby"], ["party_join", "party_id", party_id, "party"], ["channel_join", "target", channel_id, "channel"]]:
		if str(subscription[2]).is_empty() or (subscription[3] == "channel" and not deferred_channel.is_empty()):
			continue
		if not batch:
			var payload: Dictionary = {subscription[1]: subscription[2]}
			if subscription[3] == "channel":
				payload["type"] = 1
			var joined: SdkDataResult = await realtime.send_command(subscription[0], payload, "", true)
			if cancelled.call():
				return Result.failure("CONNECTION_CANCELLED", "Control subscriptions were cancelled", 409)
			if realtime._is_terminal_transport_close(joined):
				return joined
			if generation != realtime.generation:
				return Result.failure("CONNECTION_CANCELLED", "Control subscriptions were cancelled", 409)
			if not joined.ok:
				return joined
		resources.append({"resource_type": subscription[3], "resource_id": subscription[2]})
	if not session_id.is_empty():
		resources.append({"resource_type": "game_session", "resource_id": session_id})
	var snapshots: Array[Dictionary] = []
	var session_snapshot: LobbyGameSessionSnapshot
	var runtime_release := ""
	var resource_index := 0
	while resource_index < resources.size():
		var resource: Dictionary = resources[resource_index]
		var envelope: Dictionary
		if batch:
			if resource_index >= frames.size():
				return Result.failure("RESYNC_RESPONSE_INVALID", "Control restoration omitted a resource", 502)
			envelope = frames[resource_index]
		else:
			var result: SdkDataResult = await realtime.send_command("resync_request", resource, "resync_response", true)
			if cancelled.call():
				return Result.failure("CONNECTION_CANCELLED", "Control snapshot was cancelled", 409)
			if realtime._is_terminal_transport_close(result):
				return result
			if generation != realtime.generation:
				return Result.failure("CONNECTION_CANCELLED", "Control snapshot was cancelled", 409)
			if not result.ok:
				return result
			envelope = result.data
		resource_index += 1
		var response: Variant = envelope.get("resync_response")
		if not response is Dictionary or not Fields.unsigned(response.get("snapshot_revision")) or not Fields.unsigned(response.get("as_of_seq")) or int(response.as_of_seq) <= 0 or response.get("as_of_seq") != envelope.get("seq") or response.get("resource_type") != resource.resource_type or response.get("resource_id") != resource.resource_id or not response.get("snapshot") is Dictionary:
			return Result.failure("RESYNC_RESPONSE_INVALID", "Invalid resource snapshot or sequence barrier", 502)
		if int(envelope.get("_snapshot_wire_bytes", -1)) < 0:
			return Result.failure("RESYNC_RESPONSE_INVALID", "Snapshot wire size is unavailable", 502)
		if int(envelope._snapshot_wire_bytes) > MAX_SNAPSHOT_BYTES:
			return Result.failure("RESYNC_SNAPSHOT_TOO_LARGE", "Recovery snapshot exceeds 256 KiB", 413)
		if resource.resource_type != "channel" and response.snapshot.get("revision") != response.snapshot_revision:
			return Result.failure("RESYNC_RESPONSE_INVALID", "Snapshot revision does not match the resource", 502)
		if resource.resource_type == "lobby":
			var room := Codec.normalize_room(response.snapshot)
			runtime_release = room.release_id
			if room.game_id != str(options.game_id):
				return Result.failure("RELEASE_BINDING_CHANGED", "Restored room differs from the loaded game or release", 409)
			if session_id.is_empty() and not str(room.game_session_id).is_empty():
				session_id = str(room.game_session_id)
				resources.append({"resource_type": "game_session", "resource_id": session_id})
		elif resource.resource_type == "game_session":
			session_snapshot = SessionSnapshot.from_wire(response.snapshot)
			if session_snapshot == null or session_snapshot.session_id != session_id or session_snapshot.lobby_id != room_id:
				return Result.failure("RESYNC_RESPONSE_INVALID", "Invalid control GameSession snapshot", 502)
			if session_snapshot.game_id != str(options.game_id) or (not runtime_release.is_empty() and session_snapshot.release_id != runtime_release):
				return Result.failure("RELEASE_BINDING_CHANGED", "Control GameSession differs from the loaded game or release", 409)
		snapshots.append(response)
	var restored := {"session_snapshot": session_snapshot}
	if not recovered_match_play.is_empty():
		restored["match_play_id"] = recovered_match_play
	if not deferred_channel.is_empty():
		restored["deferred_history_channel_id"] = deferred_channel
	if batch:
		if resource_index != frames.size():
			return Result.failure("RESYNC_RESPONSE_INVALID", "Control restoration returned an unexpected resource", 502)
	else:
		var profile: SdkDataResult = await multiplayer_profile(options)
		if not profile.ok:
			return profile
		if profile.data.game_id != str(options.get("game_id")) or profile.data.release_id != _release_id(options):
			return Result.failure("RELEASE_BINDING_CHANGED", "Recovery cannot switch the loaded game or release", 409)
		if world_only:
			restored["world_only"] = true
		else:
			var listed: SdkDataResult = await list_rooms(options)
			if not listed.ok:
				return listed
			restored["rooms"] = listed.data.rooms
	if generation != realtime.generation:
		return Result.failure("CONNECTION_CANCELLED", "Control reads were cancelled", 409)
	if cancelled.call() or Time.get_ticks_msec() >= int(options.deadline_msec):
		return Result.failure("RECOVERY_DEADLINE_MISSED", "Control restoration exceeded its recovery window", 504)
	if gap != _gap_serial or _buffer_overflow:
		return Result.failure("RESYNC_REQUIRED", "Control stream changed while restoring; reread required", 503)
	for response in snapshots:
		if generation != realtime.generation or cancelled.call():
			return Result.failure("CONNECTION_CANCELLED", "Snapshot application was cancelled", 409)
		if not recovered_match_play.is_empty() and owns_match_play.is_valid() and not owns_match_play.call(recovered_match_play):
			return Result.failure("RESYNC_REQUIRED", "Match play owner changed during control restoration", 503)
		match response.resource_type:
			"lobby":
				var room := Codec.normalize_room(response.snapshot)
				if not recovered_match_play.is_empty() and confirm_match_play_room.is_valid():
					confirm_match_play_room.call(room.room_id)
				control_room_received.emit(room)
			"party": party_received.emit(Codec.normalize_party(response.snapshot))
			"channel":
				for message in response.snapshot.get("messages", []):
					if message is Dictionary:
						chat_received.emit(Codec.normalize_chat_message(message))
	# Channel revision is a history count, never an ordering gate.
	var buffered := _buffer.duplicate(true)
	cancel_restore()
	for message in buffered:
		if generation != realtime.generation or cancelled.call():
			return Result.failure("CONNECTION_CANCELLED", "Increment application was cancelled", 409)
		_receive(message)
	if cancelled.call() or not realtime.commit_recovered_commands(generation, recovered_match_play):
		return Result.failure("CONNECTION_CANCELLED", "Control barrier commit was cancelled", 409)
	return Result.success(restored)

func _request_lobby_restore(room_id: String, party_id: String, session_id: String, channel_id: String, options: Dictionary, frames: Array[Dictionary]) -> SdkDataResult:
	var restore_id: String = realtime._new_command_id()
	var collect := func(message: Dictionary) -> void:
		if message.get("lobby_restore_id") == restore_id and frames.size() < 5:
			frames.append(message)
	var payload := {"lobby_id": room_id, "party_id": party_id, "game_session_id": session_id, "channel_id": channel_id,
		"game_id": str(options.game_id), "release_id": _release_id(options), "defer_chat_history": not channel_id.is_empty()}
	realtime.message_received.connect(collect)
	var result: SdkDataResult = await realtime.send_command("lobby_restore", payload, "lobby_restore_result", true, -1.0, int(options.deadline_msec), restore_id)
	realtime.message_received.disconnect(collect)
	if not result.ok:
		return result
	var final: Variant = result.data.get("lobby_restore_result")
	if not final is Dictionary or not Fields.unsigned(final.get("snapshot_count")) or int(final.snapshot_count) != frames.size() or frames.size() > 4:
		return Result.failure("RESYNC_RESPONSE_INVALID", "Control restoration completion does not match the snapshots", 502)
	if final.get("game_id") != payload.game_id or final.get("release_id") != payload.release_id:
		return Result.failure("RELEASE_BINDING_CHANGED", "Recovery cannot switch the loaded game or release", 409)
	if final.has("deferred_history_channel_id") and (channel_id.is_empty() or final.deferred_history_channel_id != channel_id):
		return Result.failure("RESYNC_RESPONSE_INVALID", "Restored chat subscription does not match the requested channel", 502)
	return result

func configure(http: PlatformClient) -> void:
	_http = http
	realtime.configure(http)

## Resolve a published World release without borrowing the lobby's local default.
## The profile read also refreshes the backend's published-release cache before
## a subsequent world_enter command. Resolution does not create membership.
func resolve_world_entry(game_id: String, release_id: String = "") -> SdkWorldEntryResult:
	return await _resolve_world_entry(game_id, release_id, {}, false)

func _prefetch_world_entry(game_id: String, release_id: String, options: Dictionary) -> SdkWorldEntryResult:
	if release_id.strip_edges().is_empty():
		return WorldEntryResult.failure("WORLD_RELEASE_REQUIRED", "Initial World profile requires a fixed release", 409)
	return await _resolve_world_entry(game_id, release_id, options, true)

func _resolve_world_entry_guarded(game_id: String, release_id: String = "", deadline_msec: int = 0, cancelled: Callable = Callable()) -> SdkWorldEntryResult:
	var options := {}
	if deadline_msec > 0:
		options["deadline_msec"] = deadline_msec
	if cancelled.is_valid():
		options["cancelled"] = cancelled
	return await _resolve_world_entry(game_id, release_id, options, false)

func _resolve_world_entry(game_id: String, release_id: String, options: Dictionary, initial_fixed_release: bool) -> SdkWorldEntryResult:
	if game_id.strip_edges().is_empty():
		return WorldEntryResult.failure("WORLD_GAME_ID_REQUIRED", "World entry requires a game ID")
	if not release_id.is_empty() and release_id.strip_edges().is_empty():
		return WorldEntryResult.failure("WORLD_PROFILE_INVALID", "World release ID must not be blank")
	if not is_instance_valid(_http):
		return WorldEntryResult.failure("MULTIPLAYER_CLIENT_NOT_CONFIGURED", "Multiplayer HTTP client is not configured")
	var owner := _http
	var generation: int = realtime.generation
	var auth_generation := int(owner.realtime_auth_generation.call()) if owner.realtime_auth_generation.is_valid() else -1
	var deadline_msec := int(options.get("deadline_msec", 0))
	var caller_cancelled: Callable = options.get("cancelled", Callable())
	var cancelled := func() -> bool:
		if not _profile_request_current(owner, generation, initial_fixed_release):
			return true
		var auth_changed := auth_generation >= 0 and (not owner.realtime_auth_generation.is_valid() or int(owner.realtime_auth_generation.call()) != auth_generation)
		return auth_changed or (caller_cancelled.is_valid() and caller_cancelled.call())
	if cancelled.call():
		return _world_cancelled()
	if deadline_msec > 0 and Time.get_ticks_msec() >= deadline_msec:
		return WorldEntryResult.failure("WORLD_PLACEMENT_TIMEOUT", "Placement did not bind before the deadline", 504)
	var selection := await _select_published_release(game_id, release_id)
	if cancelled.call():
		return _world_cancelled()
	if deadline_msec > 0 and Time.get_ticks_msec() >= deadline_msec:
		return WorldEntryResult.failure("WORLD_PLACEMENT_TIMEOUT", "Placement did not bind before the deadline", 504)
	if not selection.ok:
		var issue := selection.error.copy()
		issue.code = {"RELEASE_NOT_FOUND": "WORLD_RELEASE_NOT_FOUND", "RELEASE_AMBIGUOUS": "WORLD_RELEASE_AMBIGUOUS", "RELEASE_PROFILE_INVALID": "WORLD_PROFILE_INVALID"}.get(issue.code, issue.code)
		return WorldEntryResult.new(null, selection.status_code, issue)
	var selected_release := selection.id
	var path := "/v1/games/%s/multiplayer-profile?release_id=%s" % [game_id.uri_encode(), selected_release.uri_encode()]
	var read_options := options.duplicate()
	read_options["cancelled"] = cancelled
	var current := func() -> bool: return _profile_request_current(owner, generation, initial_fixed_release)
	var profile: SdkDataResult = await _initial_world_read(owner, path, current, read_options)
	if cancelled.call(): return _world_cancelled()
	if deadline_msec > 0 and Time.get_ticks_msec() >= deadline_msec:
		return WorldEntryResult.failure("WORLD_PLACEMENT_TIMEOUT", "Placement did not bind before the deadline", 504)
	if not profile.ok:
		var failure := _profile_failure(profile, options)
		return WorldEntryResult.new(null, failure.status_code, failure.error)
	var data := profile.data
	if data.get("game_id") != game_id or data.get("release_id") != selected_release:
		return WorldEntryResult.failure("WORLD_PROFILE_INVALID", "Profile does not identify the requested game and release", 502)
	if not data.get("runtime_kind") is String:
		return WorldEntryResult.failure("WORLD_PROFILE_INVALID", "Profile runtime kind is missing", 502)
	if data.runtime_kind != "world":
		return WorldEntryResult.failure("WORLD_RUNTIME_REQUIRED", "Default World entry requires a World release", 409)
	if not _valid_world_profile(data):
		return WorldEntryResult.failure("WORLD_PROFILE_INVALID", "Profile requires a World definition and valid map catalog", 502)
	var source_worlds: Array[String] = []
	var previous: Variant = data.get("player_upgrade_source_worlds", [])
	if not previous is Array or previous.size() > 128: return WorldEntryResult.failure("WORLD_PROFILE_INVALID", "Account World history is invalid", 502)
	for world: Variant in previous:
		if not world is String or world.is_empty() or world.length() > 128: return WorldEntryResult.failure("WORLD_PROFILE_INVALID", "Account World identity is invalid", 502)
		if world not in source_worlds: source_worlds.append(world)
	var upgrade_required := false
	if data.get("player_upgrade_required", false) == true:
		if data.get("player_upgrade_protocol") != 1 or not data.get("default_world_shard_id") is String: return WorldEntryResult.failure("PLAYER_UPGRADE_UNSUPPORTED", "This client requires a supported save handoff", 409)
		if data.default_world_shard_id not in source_worlds: source_worlds.append(data.default_world_shard_id)
		if initial_fixed_release:
			# Speculative prefetch stays strictly read-only; formal entry submits save upgrade.
			upgrade_required = true
		else:
			var upgraded := await _advance_player_world_upgrade(owner, generation, game_id, selected_release, deadline_msec, caller_cancelled, auth_generation)
			if not upgraded.ok: return WorldEntryResult.new(null, upgraded.status_code, upgraded.error)
			data = data.duplicate(true)
			data.default_world_shard_id = str(upgraded.data.world_shard_id)
	if data.has("default_world_shard_id"):
		if not data.default_world_shard_id is String or data.default_world_shard_id.strip_edges().is_empty():
			return WorldEntryResult.failure("WORLD_PROFILE_INVALID", "Persistent World identity is invalid", 502)
		var target := EntryTarget.new(game_id, selected_release, data.default_world_shard_id)
		target.upgrade_source_worlds = source_worlds.duplicate()
		target._player_upgrade_required = upgrade_required
		if data.get("world_map_routing", "") not in ["", "map"]:
			return WorldEntryResult.failure("WORLD_PROFILE_INVALID", "Unknown World routing policy", 502)
		target.map_routing = data.get("world_map_routing", "") == "map"
		return WorldEntryResult.new(target, profile.status_code)
	return WorldEntryResult.new(EntryTarget.legacy_default_for(game_id, selected_release), profile.status_code)

func _complete_world_entry_upgrade(target: WorldEntryTarget, deadline_msec: int = 0, cancelled: Callable = Callable()) -> SdkWorldEntryResult:
	if target == null or target.game_id.strip_edges().is_empty() or target.release_id.strip_edges().is_empty():
		return WorldEntryResult.failure("WORLD_PROFILE_INVALID", "World save upgrade requires a resolved target", 502)
	if not is_instance_valid(_http):
		return WorldEntryResult.failure("MULTIPLAYER_CLIENT_NOT_CONFIGURED", "Multiplayer HTTP client is not configured")
	var owner := _http
	var generation: int = realtime.generation
	var upgraded := await _advance_player_world_upgrade(owner, generation, target.game_id, target.release_id, deadline_msec, cancelled)
	if not upgraded.ok:
		return WorldEntryResult.new(null, upgraded.status_code, upgraded.error)
	var upgraded_shard := str(upgraded.data.world_shard_id)
	if upgraded_shard.strip_edges().is_empty():
		return WorldEntryResult.failure("PLAYER_UPGRADE_RESPONSE_INVALID", "Save handoff does not match this entry", 502)
	var completed := target.copy()
	if not completed.world_shard_id.is_empty() and completed.world_shard_id not in completed.upgrade_source_worlds:
		completed.upgrade_source_worlds.append(completed.world_shard_id)
	completed.world_shard_id = upgraded_shard
	completed._player_upgrade_required = false
	return WorldEntryResult.new(completed, upgraded.status_code)

func _advance_player_world_upgrade(owner: PlatformClient, generation: int, game_id: String, selected_release: String, deadline_msec: int = 0, extra_cancelled: Callable = Callable(), initial_auth_generation: int = -1) -> SdkDataResult:
	var deadline := Time.get_ticks_msec() + 120000
	if deadline_msec > 0:
		deadline = mini(deadline, deadline_msec)
	var auth_generation := initial_auth_generation
	if auth_generation < 0 and owner.realtime_auth_generation.is_valid():
		auth_generation = int(owner.realtime_auth_generation.call())
	var cancelled := func() -> bool:
		if not _release_request_current(owner, generation):
			return true
		var auth_changed := auth_generation >= 0 and (not owner.realtime_auth_generation.is_valid() or int(owner.realtime_auth_generation.call()) != auth_generation)
		return auth_changed or (extra_cancelled.is_valid() and extra_cancelled.call())
	while true:
		if cancelled.call():
			return Result.failure("CONNECTION_CANCELLED", "World target resolution was cancelled", 409)
		if deadline_msec > 0 and Time.get_ticks_msec() >= deadline_msec:
			return Result.failure("WORLD_PLACEMENT_TIMEOUT", "Placement did not bind before the deadline", 504)
		var request_options := {"cancelled": cancelled}
		if deadline_msec > 0:
			request_options["deadline_msec"] = deadline_msec
		var upgraded: SdkDataResult = await owner.request(HTTPClient.METHOD_POST, "/v1/games/%s/player-world-upgrade" % game_id.uri_encode(), {"release_id": selected_release}, request_options)
		if cancelled.call():
			return Result.failure("CONNECTION_CANCELLED", "World target resolution was cancelled", 409)
		if deadline_msec > 0 and Time.get_ticks_msec() >= deadline_msec:
			return Result.failure("WORLD_PLACEMENT_TIMEOUT", "Placement did not bind before the deadline", 504)
		if not upgraded.ok:
			return upgraded
		var receipt: Variant = upgraded.data
		if not receipt is Dictionary or receipt.get("protocol_version") != 1 or receipt.get("game_id") != game_id or receipt.get("release_id") != selected_release or not receipt.get("world_shard_id") is String or receipt.world_shard_id.strip_edges().is_empty():
			return Result.failure("PLAYER_UPGRADE_RESPONSE_INVALID", "Save handoff does not match this entry", 502)
		if receipt.get("state") == "READY":
			return Result.success({"world_shard_id": receipt.world_shard_id}, upgraded.status_code)
		if receipt.get("state") != "SAVE_PENDING":
			return Result.failure("PLAYER_UPGRADE_RESPONSE_INVALID", "Unknown save handoff phase", 502)
		var now := Time.get_ticks_msec()
		if now >= deadline:
			if deadline_msec > 0 and now >= deadline_msec:
				return Result.failure("WORLD_PLACEMENT_TIMEOUT", "Placement did not bind before the deadline", 504)
			return Result.failure("PLAYER_UPGRADE_SAVE_PENDING", "Original progress is still being saved. Retry to continue this handoff.", 409)
		var wait_msec := mini(500, deadline - now)
		if deadline_msec > 0 and now + wait_msec >= deadline_msec:
			return Result.failure("WORLD_PLACEMENT_TIMEOUT", "Placement did not bind before the deadline", 504)
		await (Engine.get_main_loop() as SceneTree).create_timer(float(wait_msec) / 1000.0, true, false, true).timeout
	return Result.failure("PLAYER_UPGRADE_SAVE_PENDING", "Original progress is still being saved. Retry to continue this handoff.", 409)

class ReleaseSelection extends SdkResult:
	var id: String
	func _init(value: String = "", status: int = 200, issue: SdkError = null) -> void:
		super(status, issue)
		id = value
	func copy() -> ReleaseSelection:
		return ReleaseSelection.new(id, status_code, error.copy() if error != null else null)

## Shared active-release selection; manual room APIs retain their local default.
func _select_published_release(game_id: String, release_id: String) -> ReleaseSelection:
	var owner := _http
	var generation: int = realtime.generation
	var selected_release := release_id
	if selected_release.is_empty():
		var current := func() -> bool: return _release_request_current(owner, generation)
		var catalog: SdkDataResult = await _initial_world_read(owner, "/v1/games", current)
		if not _release_request_current(owner, generation): return ReleaseSelection.new("", 409, SdkError.new("CONNECTION_CANCELLED", "Release resolution was cancelled"))
		if not catalog.ok: return ReleaseSelection.new("", catalog.status_code, catalog.error)
		# The published catalog serializes its empty Go slice as JSON null.
		if catalog.data.has("items") and catalog.data.items == null:
			return ReleaseSelection.new("", 404, SdkError.new("RELEASE_NOT_FOUND", "Game has no active published release"))
		if not catalog.data.get("items") is Array:
			return ReleaseSelection.new("", 502, SdkError.new("RELEASE_PROFILE_INVALID", "Game catalog must contain release items"))
		if (catalog.data.has("has_more") and catalog.data.has_more != false) \
				or (catalog.data.has("next_cursor") and catalog.data.next_cursor != ""):
			return ReleaseSelection.new("", 502, SdkError.new("RELEASE_PROFILE_INVALID", "Release resolution requires a complete game catalog"))
		var matches: Array[String] = []
		for item: Variant in catalog.data.items:
			if not item is Dictionary or not item.get("game_id") is String \
					or not item.get("release_id") is String or not item.get("active") is bool:
				return ReleaseSelection.new("", 502, SdkError.new("RELEASE_PROFILE_INVALID", "Game catalog contains an invalid release"))
			if item.game_id == game_id and item.active:
				if item.release_id.strip_edges().is_empty():
					return ReleaseSelection.new("", 502, SdkError.new("RELEASE_PROFILE_INVALID", "Active release ID is missing"))
				matches.append(item.release_id)
		if matches.is_empty():
			return ReleaseSelection.new("", 404, SdkError.new("RELEASE_NOT_FOUND", "Game has no active published release"))
		if matches.size() != 1:
			return ReleaseSelection.new("", 409, SdkError.new("RELEASE_AMBIGUOUS", "Game has more than one active release"))
		selected_release = matches[0]
	return ReleaseSelection.new(selected_release)

## Internal published-release/World-target GETs. Only a proven local processing
## gap permits one fresh read, never a World command or save-upgrade replay.
func _initial_world_read(owner: PlatformClient, path: String, current: Callable, options: Dictionary = {}) -> SdkDataResult:
	var token := owner.realtime_access_token
	var base := owner.base_url
	var cancelled: Callable = options.get("cancelled", Callable())
	for attempt in 2:
		if not current.call() or owner.base_url != base or (attempt > 0 and owner.realtime_access_token != token) or (cancelled.is_valid() and cancelled.call()):
			return Result.failure("CONNECTION_CANCELLED", "Initial World read owner changed", 409)
		var result: SdkDataResult = await owner.request(HTTPClient.METHOD_GET, path, null, options)
		if not current.call() or owner.base_url != base or (cancelled.is_valid() and cancelled.call()):
			return Result.failure("CONNECTION_CANCELLED", "Initial World read was cancelled", 409)
		if attempt == 1 or result.ok or result.error == null or result.error.code != "RECOVERY_DEADLINE_MISSED" \
				or int(result.error.details.get("local_processing_gap_msec", 0)) < 10000 \
				or options.has("deadline_msec") or options.has("timeout_seconds") or owner.realtime_access_token != token:
			return result
		await owner.get_tree().process_frame
	return Result.failure("CONNECTION_CANCELLED", "Initial World read was retired", 409)

func _release_request_current(owner: PlatformClient, generation: int) -> bool:
	return is_instance_valid(owner) and owner == _http and generation == realtime.generation

func _world_cancelled() -> SdkWorldEntryResult:
	return WorldEntryResult.failure("CONNECTION_CANCELLED", "World target resolution was cancelled", 409)

static func _valid_world_profile(data: Dictionary) -> bool:
	if not data.get("world_definition_id") is String or data.world_definition_id.strip_edges().is_empty() \
			or not data.get("world_initial_map_id") is String or data.world_initial_map_id.strip_edges().is_empty() \
			or not data.get("world_maps") is Array or data.world_maps.is_empty(): return false
	var map_ids: Dictionary[String, bool] = {}
	for map: Variant in data.world_maps:
		if not map is Dictionary or not map.get("id") is String or map.id.strip_edges().is_empty(): return false
		if map.has("entry") and not map.entry is String: return false
		if map_ids.has(map.id): return false
		map_ids[map.id] = true
	return map_ids.has(data.world_initial_map_id)

func list_rooms(options: Dictionary) -> SdkDataResult:
	if _http == null:
		return Result.failure("MULTIPLAYER_CLIENT_NOT_CONFIGURED", "Multiplayer HTTP client is not configured")
	var path := "/v1/games/%s/lobbies" % str(options.get("game_id", "forest-tour")).uri_encode()
	var result: SdkDataResult = await _http.request(HTTPClient.METHOD_GET, path, null, options)
	if not result.ok:
		return result
	var data: Dictionary = result.data
	var rooms: Array = []
	var items: Variant = data.get("items", data.get("rooms", []))
	if items is Array:
		for item in items:
			if item is Dictionary:
				rooms.append(Codec.normalize_room(item))
	return _with_data(result, {"rooms": rooms, "next_cursor": str(data.get("next_cursor", "")), "has_more": bool(data.get("has_more", false))})

func room(room_id: String) -> SdkDataResult:
	if _http == null:
		return Result.failure("MULTIPLAYER_CLIENT_NOT_CONFIGURED", "Multiplayer HTTP client is not configured")
	var result: SdkDataResult = await _http.request(HTTPClient.METHOD_GET, "/v1/lobbies/%s" % room_id.uri_encode())
	return _with_data(result, {"room": Codec.normalize_room(result.data)}) if result.ok else result

## Read the published release's multiplayer contract and accepted player range.
func multiplayer_profile(options: Dictionary, initial_fixed_release: bool = false) -> SdkDataResult:
	if _http == null:
		return Result.failure("MULTIPLAYER_CLIENT_NOT_CONFIGURED", "Multiplayer HTTP client is not configured")
	var owner := _http
	var generation: int = realtime.generation
	var game_id := str(options.get("game_id", "forest-tour"))
	var release_id := _release_id(options)
	if initial_fixed_release and str(options.get("release_id", "")).is_empty():
		return Result.failure("RELEASE_PROFILE_INVALID", "Initial profile prefetch requires a fixed release", 409)
	if options.get("resolve_active_release", false):
		var selection := await _select_published_release(game_id, str(options.get("release_id", "")))
		if not _profile_request_current(owner, generation, initial_fixed_release): return Result.failure("CONNECTION_CANCELLED", "Room profile selection was cancelled", 409)
		if not selection.ok: return Result.new({}, selection.status_code, selection.error)
		release_id = selection.id
	var path := "/v1/games/%s/multiplayer-profile?release_id=%s" % [game_id.uri_encode(), release_id.uri_encode()]
	if options.get("room_data_protocol_version") == 1: path += "&room_data_protocol_version=1"
	var result: SdkDataResult = await owner.request(HTTPClient.METHOD_GET, path, null, options)
	if options.get("resolve_active_release", false) and not _profile_request_current(owner, generation, initial_fixed_release):
		return Result.failure("CONNECTION_CANCELLED", "Room profile read was cancelled", 409)
	if not result.ok:
		var failure := _profile_failure(result, options)
		if failure.error._requires_client_relaunch():
			var cancelled: Callable = options.get("cancelled", Callable())
			if not _profile_request_current(owner, generation, initial_fixed_release) or (cancelled.is_valid() and cancelled.call()):
				return Result.failure("CONNECTION_CANCELLED", "Room profile read was cancelled", 409)
		return failure
	var data: Variant = result.data
	if not (data is Dictionary):
		return Result.failure("MULTIPLAYER_RESPONSE_INVALID", "Server did not return a multiplayer profile", 502, {})
	var normalized := {
		"game_id": str(data.get("game_id", game_id)),
		"release_id": str(data.get("release_id", release_id)),
		"min_players": int(data.get("min_players", 0)),
		"max_players": int(data.get("max_players", 0)),
		"transport": str(data.get("transport", "")),
	}
	if options.get("resolve_active_release", false):
		if data.get("game_id") != game_id or data.get("release_id") != release_id or not data.get("runtime_kind") is String \
				or not Fields.unsigned(data.get("min_players")) or not Fields.unsigned(data.get("max_players")):
			return Result.failure("MATCH_PLAYER_RANGE_UNAVAILABLE", "Published profile identity or player range is invalid", 502)
		normalized["runtime_kind"] = data.runtime_kind
	for key: String in ["room_data_protocol_version", "player_room_protocol_version", "player_rooms_enabled"]:
		if data.has(key): normalized[key] = data[key]
	return _with_data(result, normalized)

# A timed-out read cannot retire a package even if its reply won the
# race with the transport timeout callback.
func _profile_failure(result: SdkDataResult, options: Dictionary, lobby_restore := false) -> SdkDataResult:
	var failure := Codec.profile_result(result, lobby_restore)
	var deadline := int(options.get("deadline_msec", 0))
	if failure.error._requires_client_relaunch() and deadline > 0 and Time.get_ticks_msec() >= deadline:
		return Result.failure("RECOVERY_DEADLINE_MISSED", "Profile read exceeded its recovery window", 504)
	return failure

func _profile_request_current(owner: PlatformClient, generation: int, initial_fixed_release: bool) -> bool:
	# Initial socket attempts intentionally change the socket generation while
	# this fixed-release GET runs. HTTP client and auth ownership still apply.
	return is_instance_valid(owner) and owner == _http and (initial_fixed_release or generation == realtime.generation)

func _prepare_initial_lobby(value: Variant, options: Dictionary) -> SdkDataResult:
	if not value is Dictionary or not Fields.unsigned(value.get("version"), 1) or value.version != 1 \
			or not value.get("game_id") is String or value.game_id != options.get("game_id") \
			or not value.get("release_id") is String or value.release_id != options.get("release_id") \
			or value.get("runtime_kind") != "match" or not Fields.unsigned(value.get("min_players"), 1) \
			or not Fields.unsigned(value.get("max_players"), 1) or value.max_players < value.min_players or value.max_players > 64:
		return Result.failure("INITIAL_LOBBY_UNAVAILABLE", "Optional initial lobby profile is unavailable", 409)
	for key in options:
		if key not in ["game_id", "release_id"]: return Result.failure("INITIAL_LOBBY_UNAVAILABLE", "Custom room options retain normal dispatch", 409)
	var requested := options.merged({"max_players": int(value.max_players), "name": "Auto game"}, true)
	if not realtime._prepare_initial_lobby_create(_create_room_payload(requested)):
		return Result.failure("INITIAL_LOBBY_UNAVAILABLE", "Initial command owner is unavailable", 409)
	return Result.success({"game_id": value.game_id, "release_id": value.release_id, "runtime_kind": value.runtime_kind, "min_players": int(value.min_players), "max_players": int(value.max_players), "_initial_command_id": realtime._initial_create.command.command_id})

func _play_solo_match(options: Dictionary, command_id: String, can_send: Callable) -> SdkDataResult:
	var payload := {"game_id": str(options.game_id), "release_id": str(options.release_id)}
	var result: SdkDataResult = await realtime.send_command("match_play", payload, "lobby_snapshot", false, -1.0, 0, command_id, can_send)
	if not result.ok:
		return result
	if result.data.get("match_play_id") != command_id:
		return Result.failure("MULTIPLAYER_RESPONSE_INVALID", "Match play receipt does not belong to the request", 502)
	var room_result := _room_result(result)
	var room: Dictionary = room_result.data.get("room", {})
	if not _valid_match_play_room(room, payload):
		return Result.failure("MULTIPLAYER_RESPONSE_INVALID", "Match play room scope is invalid", 502)
	return room_result

func _valid_match_play_room(room: Dictionary, scope: Dictionary) -> bool:
	return room.get("game_id") == scope.get("game_id") and room.get("release_id") == _release_id(scope) \
		and not str(room.get("room_id", "")).is_empty() and not str(room.get("game_session_id", "")).is_empty()

func _settle_cancelled_match_play(room: Dictionary, command_id: String, options: Dictionary, returning_to_lobby: bool = false) -> SdkDataResult:
	var cancelled: Callable = options.cancelled
	var deadline := int(options.deadline_msec)
	var generation: int = realtime.generation
	var stopped := await cancel_match(room.game_session_id, options, room.room_id)
	if cancelled.call() or (not returning_to_lobby and generation != realtime.generation):
		return Result.failure("CONNECTION_CANCELLED", "Cancelled Match settlement was superseded", 409)
	if not stopped.ok:
		if stopped.error.code != "MATCH_ALREADY_ADMITTED":
			return stopped
		# The host endpoint protects a match whose admission won. Only the
		# explicit lobby return still leaves that room through its normal path.
		if not returning_to_lobby:
			return Result.success({})
	elif stopped.data is Dictionary and stopped.data.has("left_lobby_id"):
		if stopped.data.get("game_session_id") != room.game_session_id or stopped.data.left_lobby_id != room.room_id:
			return Result.failure("MULTIPLAYER_RESPONSE_INVALID", "Match cancellation receipt does not match the room", 502)
		return stopped
	if returning_to_lobby:
		var connected: SdkDataResult = await realtime.connect_socket(10, deadline)
		if not connected.ok:
			return connected
		if cancelled.call():
			return Result.failure("CONNECTION_CANCELLED", "Cancelled Match settlement was superseded", 409)
		generation = realtime.generation
	var read: SdkDataResult = await realtime.send_command("resync_request", {
		"resource_type": "lobby", "resource_id": room.room_id,
	}, "resync_response", true, -1.0, deadline)
	if cancelled.call():
		return Result.failure("CONNECTION_CANCELLED", "Cancelled Match settlement was superseded", 409)
	if realtime._is_terminal_transport_close(read):
		return read
	if generation != realtime.generation:
		return Result.failure("CONNECTION_CANCELLED", "Cancelled Match settlement was superseded", 409)
	if not read.ok:
		return read
	var current: Variant = read.data.get("resync_response")
	if not current is Dictionary or current.get("resource_type") != "lobby" or current.get("resource_id") != room.room_id \
			or not current.get("snapshot") is Dictionary or not Fields.unsigned(current.get("snapshot_revision"), 1) \
			or current.snapshot.get("revision") != current.snapshot_revision:
		return Result.failure("RESYNC_RESPONSE_INVALID", "Cancelled Match room revision is invalid", 502)
	var observed := Codec.normalize_room(current.snapshot)
	if observed.room_id != room.room_id or observed.game_session_id != room.game_session_id or not _valid_match_play_room(observed, options):
		return Result.failure("RESYNC_RESPONSE_INVALID", "Cancelled Match room scope changed", 502)
	var revision := int(current.snapshot_revision)
	var leave_id := "cancel-" + ("%s:%d" % [command_id, revision]).sha256_text()
	return await realtime.send_command("lobby_leave", {
		"lobby_id": room.room_id, "expected_revision": revision,
	}, "", true, -1.0, deadline, leave_id)

func create_room(options: Dictionary) -> SdkDataResult:
	return _room_result(await realtime.send_command("lobby_create", _create_room_payload(options), "lobby_snapshot"))

func _create_room_payload(options: Dictionary) -> Dictionary:
	var payload := {
		"game_id": str(options.get("game_id", "forest-tour")),
		"release_id": _release_id(options),
		"party_id": str(options.get("party_id", "")),
		"name": str(options.get("name", options.get("room_name", ""))),
	}
	# A capacity is only sent when the caller picked one. Guessing rejects the
	# room on any release with a smaller limit, while an omitted field lets the
	# service fall back to the published release's own limit, which is the only
	# authoritative source before the room exists.
	if options.has("max_players") or options.has("max_size"):
		payload["max_players"] = int(options.get("max_players", options.get("max_size", 0)))
	return payload

## The one place that decides which release a lobby command talks about. An empty
## or missing value means the service default, and it is sent explicitly so the
## server never has to fill in a second default of its own.
static func _release_id(options: Dictionary) -> String:
	var value := str(options.get("release_id", "")).strip_edges()
	return value if value != "" else DEFAULT_RELEASE_ID

func join_room(room_id: String) -> SdkDataResult:
	return _room_result(await realtime.send_command("lobby_join", {"lobby_id": room_id}, "lobby_snapshot"))

func leave_room(room_id: String, revision: int) -> SdkDataResult:
	return await realtime.send_command("lobby_leave", {"lobby_id": room_id, "expected_revision": revision}, "")

func cancel_match(game_session_id: String, options: Dictionary = {}, leave_lobby_id: String = "") -> SdkDataResult:
	if not is_instance_valid(_http):
		return Result.failure("MULTIPLAYER_CLIENT_NOT_CONFIGURED", "Multiplayer HTTP client is not configured")
	var path := "/v1/game-sessions/%s/cancel" % game_session_id.uri_encode()
	if not leave_lobby_id.is_empty():
		path += "?leave_lobby_id=" + leave_lobby_id.uri_encode()
	return await _http.request(HTTPClient.METHOD_POST, path, {}, options)

func set_ready(room_id: String, revision: int, ready: bool) -> SdkDataResult:
	return _room_result(await realtime.send_command("lobby_set_ready", {"lobby_id": room_id, "expected_revision": revision, "ready": ready}, "lobby_snapshot"))

func start_game(room_id: String, revision: int) -> SdkDataResult:
	var result: SdkDataResult = await realtime.send_command("lobby_start", {"lobby_id": room_id, "expected_revision": revision}, "lobby_started")
	if not result.ok:
		return result
	var data: Dictionary = result.data
	return _with_data(result, data.get("lobby_started", data))

func create_party(open: bool, max_size: int) -> SdkDataResult:
	var result: SdkDataResult = await realtime.send_command("party_create", {"open": open, "max_size": max_size}, "party_snapshot")
	if not result.ok:
		return result
	var data: Dictionary = result.data
	var party: Variant = data.get("party_snapshot", data.get("party", {}))
	if not (party is Dictionary):
		return Result.failure("MULTIPLAYER_RESPONSE_INVALID", "Server did not return party snapshot", 502, data)
	return _with_data(result, {"party": Codec.normalize_party(party), "party_snapshot": party})

func join_party(party_id: String) -> SdkDataResult:
	return await realtime.send_command("party_join", {"party_id": party_id}, "")

func leave_party(party_id: String) -> SdkDataResult:
	return await realtime.send_command("party_leave", {"party_id": party_id}, "")

func join_chat(channel_id: String, channel_type: int) -> SdkDataResult:
	var result: SdkDataResult = await realtime.send_command("channel_join", {"target": channel_id, "type": channel_type}, "channel_snapshot")
	if not result.ok:
		return result
	var data: Dictionary = result.data
	var channel: Variant = data.get("channel_snapshot", data.get("channel", data))
	if not (channel is Dictionary):
		return Result.failure("MULTIPLAYER_RESPONSE_INVALID", "Server did not return channel", 502, data)
	channel = channel.duplicate(true)
	channel["channel_id"] = str(channel.get("channel_id", channel.get("id", channel_id)))
	return _with_data(result, {"channel": channel, "channel_snapshot": channel})

func send_chat(channel_id: String, content: Dictionary) -> SdkDataResult:
	var result: SdkDataResult = await realtime.send_command("channel_message_send", {"channel_id": channel_id, "content": JSON.stringify(content)}, "channel_message_ack")
	if not result.ok:
		return result
	var data: Dictionary = result.data
	var message: Variant = data.get("channel_message_ack", data)
	if message is Dictionary:
		chat_received.emit(Codec.normalize_chat_message(message))
	return result

func list_chat_history(channel_id: String, options: Dictionary) -> SdkDataResult:
	if _http == null:
		return Result.failure("MULTIPLAYER_CLIENT_NOT_CONFIGURED", "Multiplayer HTTP client is not configured")
	var request_options := {}
	var history_current: Variant = options.get("_recovery_history_current")
	if history_current is Callable and history_current.is_valid():
		request_options = {"retry_realtime_auth": false, "cancelled": func() -> bool: return not history_current.call()}
	var result: SdkDataResult = await _http.request(HTTPClient.METHOD_GET, "/v2/channel/%s?limit=%d" % [channel_id.uri_encode(), int(options.get("limit", 50))], null, request_options)
	if not result.ok:
		return result
	var messages: Array = []
	var source: Variant = result.data.get("messages", [])
	if source is Array:
		for message in source:
			if message is Dictionary:
				messages.append(Codec.normalize_chat_message(message))
	return _with_data(result, {"messages": messages})

func _receive(message: Dictionary) -> void:
	if _restoring:
		if message.has("lobby_snapshot") or message.has("party") or message.has("party_snapshot") or message.has("channel_message_event") or message.has("channel_message") or message.has("match_presence_event") or message.has("party_presence_event") or message.has("channel_presence_event"):
			var bytes := JSON.stringify(message).to_utf8_buffer().size()
			if _buffer.size() >= MAX_BUFFER_EVENTS or _buffer_bytes + bytes > MAX_BUFFER_BYTES:
				_buffer_overflow = true
			else:
				_buffer.append(message.duplicate(true))
				_buffer_bytes += bytes
		return
	if message.has("lobby_snapshot"):
		room_received.emit(Codec.normalize_room(message.lobby_snapshot))
	for key in ["party_snapshot", "party"]:
		if message.get(key) is Dictionary:
			party_received.emit(Codec.normalize_party(message[key]))
	for key in ["channel_message_event", "channel_message"]:
		if message.get(key) is Dictionary:
			chat_received.emit(Codec.normalize_chat_message(message[key]))
	for mapping in [["match_presence_event", "room_id", "match_id"], ["party_presence_event", "party_id", "party_id"], ["channel_presence_event", "channel_id", "channel_id"]]:
		var value: Variant = message.get(mapping[0])
		if value is Dictionary:
			var event: Dictionary = value.duplicate(true)
			event[mapping[1]] = str(event.get(mapping[1], event.get(mapping[2], "")))
			presence_received.emit(event)

func _room_result(result: SdkDataResult) -> SdkDataResult:
	if not result.ok:
		return result
	var data: Dictionary = result.data
	var room: Variant = data.get("lobby_snapshot", data.get("room", data))
	return _with_data(result, {"room": Codec.normalize_room(room) if room is Dictionary else {}})

func _with_data(result: SdkDataResult, data: Dictionary) -> SdkDataResult:
	var updated := result.copy()
	updated.data = data
	return updated
