extends RoomRules

const Teams := preload("res://examples/team_match/match_rules.gd")

func _init(key := "pvp", scene: PackedScene = null) -> void:
	super(key, scene)
	matchmaking = Teams.new(2, 5)
