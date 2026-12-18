class_name RosterStatus
extends RefCounted

var expected_count: int = 0
var joined_count: int = 0
var all_arrived: bool = false
var expected_players: Array[PlatformPlayer] = []
var joined_players: Array[PlatformPlayer] = []
var missing_players: Array[PlatformPlayer] = []

func to_wire() -> Dictionary:
	return {
		"schema_version": 1,
		"expected_count": expected_count,
		"joined_count": joined_count,
		"all_arrived": all_arrived,
		"expected_players": _players_to_wire(expected_players),
		"joined_players": _players_to_wire(joined_players),
		"missing_players": _players_to_wire(missing_players),
	}

func _players_to_wire(players: Array[PlatformPlayer]) -> Array:
	var result: Array = []
	for player in players:
		result.append(player.to_wire())
	return result
