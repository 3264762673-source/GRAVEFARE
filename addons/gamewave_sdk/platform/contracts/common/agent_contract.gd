extends RefCounted

## Stable gameplay errors. Never expose backend messages, details or connection credentials.
const ERRORS := {
 "WORLD_CONTROL_REENTER_REQUIRED": ["Game connection was interrupted. Please re-enter the game.", false],
 "MEMBERSHIP_OWNER_CONFLICT": ["This account is playing in another client.", false],
 "WORLD_MEMBERSHIP_OWNER_CONFLICT": ["This account is playing in another client.", false],
 "GAME_CLIENT_OWNER_CONFLICT": ["This account is playing in another client.", false],
 "USER_ACTIVE_GAME_CONFLICT": ["This account is already playing another game.", false],
 "CLIENT_REPLACED": ["This game continued in another client.", false],
	"AUTH_EXPIRED": ["Session expired. Sign in again.", true],
	"AUTH_REQUIRED": ["Platform sign-in required.", true],
	"ROOM_NOT_FOUND": ["Room is unavailable.", false],
	"JOIN_TICKET_EXPIRED": ["Connection ticket expired.", true],
	"JOIN_TICKET_CONSUMED": ["Connection ticket already used.", false],
	"CONNECTION_CANCELLED": ["Connection cancelled.", false],
	"TRANSPORT_FAILED": ["Connection failed.", true],
	"TRANSPORT_UNSUPPORTED": ["Connection method is not supported.", false],
	"INTERNAL_UNAVAILABLE": ["Platform is temporarily unavailable.", true],
	"MATCH_CLEANUP_TIMEOUT": ["The previous match is still being cleaned up. Try again shortly.", true],
	"MATCH_ALLOCATION_TIMEOUT": ["Game allocation timed out.", true],
	"MATCH_WAIT_TIMEOUT": ["Not enough ready players or host control within sixty seconds.", true],
	"MATCH_PLAYER_RANGE_UNAVAILABLE": ["Published game player settings are unavailable.", true],
	"MATCH_ROOM_INVALID": ["Room membership is invalid. Try again.", true],
	"MATCH_ASSIGNMENT_REQUIRED": ["This entry requires a Match release.", false],
	"MATCH_ENTRY_CONFIG_INVALID": ["Room capacity is outside the published player range.", false],
	"MATCH_ENTRY_IN_PROGRESS": ["Another Match entry is already active.", false],
	"RELEASE_NOT_FOUND": ["No active game release is available.", true],
	"RELEASE_AMBIGUOUS": ["The game release configuration is invalid.", false],
	"RELEASE_PROFILE_INVALID": ["Published game settings are invalid.", false],
	"GAME_ID_MISMATCH": ["Launch game ID does not match this project.", false],
	"GAME_ID_NOT_BOUND": ["This project has no game ID.", false],
}
const ALIASES := {
	"AUTH_TOKEN_REQUIRED": "AUTH_REQUIRED", "AUTH_PRINCIPAL_MISSING": "AUTH_REQUIRED",
	"REALTIME_AUTH_REQUIRED": "AUTH_REQUIRED", "TOKEN_REQUIRED": "AUTH_REQUIRED",
	"AUTH_REJECTED": "AUTH_EXPIRED", "TOKEN_EXPIRED": "AUTH_EXPIRED",
	"ROOM_NOT_READY": "ROOM_NOT_FOUND", "GAME_SESSION_CLOSED": "ROOM_NOT_FOUND",
	"GAME_SESSION_NOT_FOUND": "ROOM_NOT_FOUND", "NOT_FOUND": "ROOM_NOT_FOUND",
	"TICKET_EXPIRED": "JOIN_TICKET_EXPIRED", "TICKET_CONSUMED": "JOIN_TICKET_CONSUMED",
	"LIFECYCLE_CANCELLED": "CONNECTION_CANCELLED", "AUTH_CANCELLED": "CONNECTION_CANCELLED",
	"TRANSPORT_CANCELLED": "CONNECTION_CANCELLED",
	"CONNECTION_INVALIDATED": "CONNECTION_CANCELLED",
	"PROTOCOL_UNSUPPORTED": "TRANSPORT_UNSUPPORTED",
	"TRANSPORT_KIND_UNSUPPORTED": "TRANSPORT_UNSUPPORTED",
	"TRANSPORT_SCRIPT_REQUIRED": "TRANSPORT_UNSUPPORTED",
	"TRANSPORT_PROTOCOL_UNSUPPORTED": "TRANSPORT_UNSUPPORTED",
	"SIGNALING_DESCRIPTOR_UNSUPPORTED": "TRANSPORT_UNSUPPORTED",
	"SIGNALING_VERSION_UNSUPPORTED": "TRANSPORT_UNSUPPORTED",
	"WEBSOCKET_TRANSPORT_UNAVAILABLE": "TRANSPORT_UNSUPPORTED",
	"TRANSPORT_CONNECT_FAILED": "TRANSPORT_FAILED", "TRANSPORT_DISCONNECTED": "TRANSPORT_FAILED",
	"MULTIPLAYER_DISCONNECTED": "TRANSPORT_FAILED", "MULTIPLAYER_PEER_MISSING": "TRANSPORT_FAILED",
	"WEBSOCKET_CONNECT_FAILED": "TRANSPORT_FAILED",
	"WEBSOCKET_CONNECT_TIMEOUT": "TRANSPORT_FAILED",
	"TRANSPORT_SCRIPT_INVALID": "TRANSPORT_UNSUPPORTED", "TRANSPORT_SCRIPT_MISMATCH": "TRANSPORT_UNSUPPORTED",
	"TRANSPORT_CONNECT_TIMEOUT": "TRANSPORT_FAILED", "TRANSPORT_TIMEOUT": "TRANSPORT_FAILED",
	"TRANSPORT_ENDPOINT_INVALID": "TRANSPORT_UNSUPPORTED",
	"JOIN_TICKET_UNAVAILABLE": "INTERNAL_UNAVAILABLE", "RUNTIME_NOT_READY": "INTERNAL_UNAVAILABLE",
}

static func error(result: SdkResult) -> SdkError:
	var code := result.error.code if result.error != null else ""
	code = str(ALIASES.get(code, code))
	if not ERRORS.has(code):
		code = "AUTH_EXPIRED" if result.status_code == 401 else "INTERNAL_UNAVAILABLE"
	var issue := SdkError.new(code, ERRORS[code][0])
	issue.retryable = ERRORS[code][1]
	if code == "TRANSPORT_FAILED":
		issue.retryable = result.status_code not in [400, 403, 404, 422]
	return issue

static func connection_key(data: Dictionary) -> String:
	var session := str(data.get("game_session_id", data.get("session_id", "")))
	var generation := int(data.get("lifecycle_generation", -1))
	var attempt := str(data.get("connection_attempt_id", ""))
	var ticket_generation := int(data.get("ticket_generation", -1))
	if session == "" or attempt == "" or generation < 0 or ticket_generation < 0:
		return ""
	return "%s:%d:%s:%d" % [session, generation, attempt, ticket_generation]

static func context(data: Dictionary, game_id: String, player_id: String, room_id: String) -> Dictionary:
	var endpoint: Variant = data.get("client_endpoint", data.get("endpoint", {}))
	var transport := str(endpoint.get("transport", "")) if endpoint is Dictionary else ""
	if transport not in ["ws", "wss", "udp", "webrtc", "enet", "raw_websocket"]:
		transport = ""
	var game_context: Variant = data.get("game_context", {})
	var role := str(game_context.get("role", "player")) if game_context is Dictionary else "player"
	if role not in ["player", "host", "member", "spectator"]:
		role = "player"
	var result := {"game_id": game_id, "game_session_id": str(data.get("game_session_id", data.get("session_id", ""))),
		"player_id": player_id, "room_id": room_id, "role": role, "transport": transport}
	if game_context is Dictionary and game_context.has("room_data"): result["room_data"] = game_context.room_data.duplicate(true)
	return result
