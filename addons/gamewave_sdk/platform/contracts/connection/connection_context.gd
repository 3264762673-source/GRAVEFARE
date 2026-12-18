class_name ConnectionContext
extends RefCounted

const PlayerIdentity := preload("res://addons/gamewave_sdk/platform/contracts/common/game_player_identity.gd")
## Validated game identity; undeclared legacy records have declared=false.
var identity: PlayerIdentity.Record

## SDK-owned connection material. Nullable endpoints are absent capabilities;
## transport-specific validation is owned by NetSession, not by this record.
var game_session_id: String = ""
var player_id: String = ""
var connection_attempt_id: String = ""
var connection_grant_id: String = ""
var runtime_id: String = ""
## Optional display-only runtime catalog metadata, never admission authority.
var server_release_id: String = ""
var server_game_version: String = ""
var server_sdk_version: String = ""
var runtime_epoch: int = 0
var lifecycle_generation: int = -1
var ticket_generation: int = -1
var join_ticket: JoinTicket
var client_endpoint: ConnectionEndpoint
var endpoints: Array[ConnectionEndpoint] = []
var signaling: Dictionary = {}
var ice: Dictionary = {}
var game_context: Dictionary = {}
var ticket_state: String = ""
var consumed: bool = false

## Required managed scope. Bare tickets for custom connect_session() adapters
## do not establish this scope and cannot enter either SDK transport path.
func is_complete() -> bool:
	return not game_session_id.strip_edges().is_empty() and not player_id.strip_edges().is_empty() \
		and not connection_attempt_id.strip_edges().is_empty() and not runtime_id.strip_edges().is_empty() \
		and runtime_epoch > 0 and lifecycle_generation >= 0 and ticket_generation > 0 \
		and join_ticket != null and not join_ticket.ticket_id.strip_edges().is_empty() \
		and not join_ticket.token.strip_edges().is_empty() and join_ticket.generation == ticket_generation

func endpoint(requested_kind: String = "") -> ConnectionEndpoint:
	var candidates: Array[ConnectionEndpoint] = []
	if client_endpoint != null: candidates.append(client_endpoint)
	candidates.append_array(endpoints)
	for candidate: ConnectionEndpoint in candidates:
		if requested_kind.is_empty() or candidate.kind() == requested_kind:
			return candidate
	return null

func same_grant(other: ConnectionContext) -> bool:
	if other == null: return false
	var current := to_wire()
	var candidate := other.to_wire()
	current.erase("server_version")
	candidate.erase("server_version")
	return current == candidate

func connection_key() -> String:
	if not is_complete():
		return ""
	return "%s:%d:%s:%d" % [game_session_id, lifecycle_generation, connection_attempt_id, ticket_generation]

func to_wire() -> Dictionary:
	var listed: Array[Dictionary] = []
	for candidate: ConnectionEndpoint in endpoints: listed.append(candidate.to_wire())
	var wire := {"game_session_id": game_session_id, "session_id": game_session_id,
		"player_id": player_id, "connection_attempt_id": connection_attempt_id,
		"connection_grant_id": connection_grant_id, "runtime_id": runtime_id,
		"server_version": {"release_id": server_release_id, "game_version": server_game_version, "gamewave_sdk": server_sdk_version},
		"runtime_epoch": runtime_epoch, "lifecycle_generation": lifecycle_generation,
		"ticket_generation": ticket_generation, "join_ticket": join_ticket.to_wire() if join_ticket != null else {},
		"client_endpoint": client_endpoint.to_wire() if client_endpoint != null else {},
		"endpoints": listed, "signaling": signaling.duplicate(true), "ice": ice.duplicate(true),
		"game_context": game_context.duplicate(true), "ticket_state": ticket_state, "consumed": consumed}

	if identity != null: wire.merge(identity.fields(), true)
	return wire

func copy() -> ConnectionContext:
	var record := ConnectionContext.new()
	record.game_session_id = game_session_id
	record.player_id = player_id
	record.identity = PlayerIdentity.decode(identity.fields()) if identity != null else null
	record.connection_attempt_id = connection_attempt_id
	record.connection_grant_id = connection_grant_id
	record.runtime_id = runtime_id
	record.server_release_id = server_release_id
	record.server_game_version = server_game_version
	record.server_sdk_version = server_sdk_version
	record.runtime_epoch = runtime_epoch
	record.lifecycle_generation = lifecycle_generation
	record.ticket_generation = ticket_generation
	record.ticket_state = ticket_state
	record.consumed = consumed
	record.join_ticket = join_ticket.copy() if join_ticket != null else null
	record.client_endpoint = client_endpoint.copy() if client_endpoint != null else null
	record.signaling = signaling.duplicate(true)
	record.ice = ice.duplicate(true)
	record.game_context = game_context.duplicate(true)
	for endpoint: ConnectionEndpoint in endpoints: record.endpoints.append(endpoint.copy())
	return record
