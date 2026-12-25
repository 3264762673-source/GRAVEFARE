## Client-side Pod-local queue commands, available as [code]session.matchmaking[/code]. An existing group is submitted only by its host.
class_name RoomMatchmaking
extends RefCounted

## Emitted when [member ticket_id] changes. [param ticket_id] is the new ticket, or empty when none.
signal changed(ticket_id: String)
## The current ticket ended without a match. Only emitted on an explicit server reason.
## Older servers and local deactivation still emit only [signal changed].
signal ended(ticket_id: String, reason: String)
var _client: WeakRef
var _ticket := ""
## Identifier of this player's current queue ticket, or empty when not queued.
var ticket_id: String:
	get: return _ticket

## Created by the SDK; use [code]session.matchmaking[/code].
func _init(client: Node = null) -> void:
	_client = weakref(client) if client != null else null

## Queues this player, or the host's whole ready group, in the queue named [param queue_key]. Awaitable; inspect [member RoomResult.ok]. Returns [code]ROOMS_CLOSED[/code] if the session has retired.
##
## [param target_map_id] optionally names the release map on which the target
## RoomRun must be hosted. It is validated by the matchmaking service against the
## release's map-routing configuration. Leave it empty to let the target Runtime
## create a private room map.
##
## Batches start in FIFO order once they reach the configured minimum, up to the configured capacity. Member [code]team[/code] is a queue-origin group tag (zero when unassigned) unless [RoomMatchRules] is enabled, where it is the assigned team ID; leaving a group clears the tag. A party that does not fit one team never queues ([code]MATCH_PARTY_TOO_LARGE[/code]); an incomplete or unassigned premade cannot start directly ([code]MATCH_TEAMS_REQUIRED[/code]), queue it instead.
func enqueue(queue_key: String, target_map_id: String = "") -> RoomResult:
	var owner: Node = _client.get_ref() if _client != null else null
	if owner == null: return RoomResult.failure("ROOMS_CLOSED", "The session has retired")
	return await owner._command("enqueue", {"queue": queue_key, "target_map_id": target_map_id})

## Cancels queue ticket [param ticket] on the server. Awaitable; inspect [member RoomResult.ok]. Reports [code]MATCH_ALREADY_RESOLVED[/code] if the ticket is no longer queued.
##
## After matching, the current room snapshot identifies the formed group.
func cancel(ticket: String) -> RoomResult:
	var owner: Node = _client.get_ref() if _client != null else null
	if owner == null: return RoomResult.failure("ROOMS_CLOSED", "The session has retired")
	return await owner._command("cancel", {"ticket": ticket})

func _set_ticket(value: String) -> void:
	if value == _ticket: return
	_ticket = value
	changed.emit(value)
