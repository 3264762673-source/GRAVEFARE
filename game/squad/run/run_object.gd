class_name SquadRunObject
extends Node3D
## Shared base of map objects heroes interact with (chest, shrines, supply station, teleporter).
## Joins group `squad_interactable`; SquadInteraction calls can_interact / interact.

## Horizontal metres within which a hero can use this object.
@export var interact_radius: float = 2.5
## World icon visibility distance (HUD reads it; design §2: 25 m, large chests 40 m).
@export var icon_distance: float = 25.0


func _enter_tree() -> void:
	add_to_group(&"squad_interactable")


func can_interact(_hero: Node3D) -> bool:
	return false


func interact(_hero: Node3D) -> bool:
	return false


func prompt_text() -> String:
	return ""


## Price shown on the world icon; 0 when free or used up.
func price() -> int:
	return 0


func economy() -> SquadRunEconomy:
	return get_tree().get_first_node_in_group(&"run_economy") as SquadRunEconomy if is_inside_tree() else null


func run_flow() -> Node:
	return get_tree().get_first_node_in_group(&"run_flow") if is_inside_tree() else null


func _set_lid_open(path: NodePath, open: bool) -> void:
	var lid: Node3D = get_node_or_null(path) as Node3D
	if lid != null:
		lid.rotation_degrees.x = -70.0 if open else 0.0
