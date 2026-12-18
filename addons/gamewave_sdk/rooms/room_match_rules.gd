## Optional exact-size team matching, set as [member RoomRules.matchmaking] (server side). Configure before [method SessionServer.start].
## The synchronous predicate [method allows] receives detached plans and must not mutate rooms.
class_name RoomMatchRules
extends RefCounted

## A whole party (or a solo player) that matchmaking never splits.
class Party extends RefCounted:
	## The party's current verified players.
	var players: Array[GamePlayer] = []
	## How long the party has been queued.
	var waiting_seconds := 0.0

## One proposed team: a one-based [member id] and the parties assigned to it.
class Team extends RefCounted:
	## One-based team ID.
	var id := 0
	## Parties assigned to this team.
	var parties: Array[Party] = []
	## All players of the team's parties.
	func players() -> Array[GamePlayer]:
		var result: Array[GamePlayer] = []
		for party: Party in parties: result.append_array(party.players)
		return result

## Number of teams per run.
##
## The team dimensions set the exact run size; [member RoomRules.min_players] and [member RoomRules.max_players] apply only when [member RoomRules.matchmaking] is [code]null[/code].
var team_count := 2
## Players per team.
var team_size := 5

## Creates rules for [param count] teams of [param size] players.
func _init(count := 2, size := 5) -> void:
	team_count = count
	team_size = size

## Returns true if both dimensions are positive, at most 64, and their product is at most 64.
func valid() -> bool:
	return team_count > 0 and team_size > 0 and team_count <= 64 and team_size <= 64 and team_count * team_size <= 64

## Override for game-owned conditions using verified players/cached server data.
## False keeps every ticket queued while the SDK tries another whole-party plan.
##
## Keep it synchronous, fast and read-only; use cached ratings or roles and never fetch Storage or wait. The SDK re-checks current tickets, admission, expiry, source-room capacity and [method RoomRules.can_start] before committing. The search is bounded, best-effort whole-party packing; it does not guarantee finding every feasible combination before a ticket expires. Parties never split. Team IDs are 1..[member team_count]. They are discrete state, not movement properties: publish them with a game-owned reliable RPC scoped to current run participants. After a match, normal completion keeps the combined room and its teams; re-enqueuing it requires the whole room to fit one team.
func allows(_teams: Array[Team]) -> bool:
	return true
