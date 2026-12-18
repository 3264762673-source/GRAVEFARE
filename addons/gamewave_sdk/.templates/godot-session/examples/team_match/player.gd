extends "res://examples/rooms/player.gd"

var authoritative_input_distance := 0.0

func _move_tick(delta: float, input: Dictionary) -> void:
	var before := position
	super._move_tick(delta, input)
	if multiplayer.is_server() and input.move.length_squared() > 0.0:
		authoritative_input_distance += before.distance_to(position)

func _process(_delta: float) -> void:
	queue_redraw()
func _draw() -> void:
	var controller := get_tree().get_first_node_in_group("team_match_server")
	var team: int = controller.team_for_peer(MoveSync.peer_of(self)) if controller != null else 0
	var color := Color(0.2, 0.65, 1.0) if team == 1 else Color(1.0, 0.3, 0.35) if team == 2 else Color(0.8, 0.8, 0.85)
	draw_circle(Vector2.ZERO, 12.0, color)
	draw_arc(Vector2.ZERO, 15.0, 0.0, TAU, 24, color.lightened(0.3), 2.0)
