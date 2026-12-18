extends RoomMatchRules

## Example game condition: balance the number of originating parties, including
## solo tickets, instead of always placing the first two premades together.
var max_party_gap := 1
var blocked := false
var _reported_rejection := false

func allows(teams: Array[Team]) -> bool:
	var smallest := 128
	var largest := 0
	for team: Team in teams:
		smallest = mini(smallest, team.parties.size())
		largest = maxi(largest, team.parties.size())
	var allowed := not blocked and largest - smallest <= max_party_gap
	if not allowed and not _reported_rejection:
		_reported_rejection = true
		print("TEAM_MATCH_CONDITION_REJECTED")
	return allowed
