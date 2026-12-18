extends Node3D
## D40-RANGE firing-line rail (docs/execution/D40-RANGE.md; playtest PT-D40B): a waist-high iron
## rail across the training hall just in front of the step-1 ring. During the shooting and reload
## lessons it keeps the marine ~9 m from the drill targets (all three inside about +-25 degrees of
## the view); the controller calls lower() when the melee lesson starts: the blocking body goes
## away at once and the rail sinks into the floor over `lower_time` seconds.
## The rail sits outside the navigation region, so it never cuts the baked navmesh.

signal lowered()

@export var sink_depth: float = 1.3
@export var lower_time: float = 0.8

var is_lowered: bool = false
var _k: float = 0.0

@onready var _rails: Node3D = $Rails
@onready var _body: StaticBody3D = $Blocker


func _ready() -> void:
	add_to_group(&"training_rail")
	set_process(false)


func lower() -> void:
	if is_lowered:
		return
	is_lowered = true
	_body.collision_layer = 0
	var director := get_tree().get_first_node_in_group(&"audio_director")
	if director != null and director.has_method(&"play_cue"):
		director.call(&"play_cue", &"door_open", global_position + Vector3(0, 1.0, 0))
	set_process(true)
	lowered.emit()


## True while the rail still blocks the marine.
func blocking() -> bool:
	return _body.collision_layer != 0


func _process(delta: float) -> void:
	_k = minf(1.0, _k + delta / maxf(lower_time, 0.05))
	var s := _k * _k * (3.0 - 2.0 * _k)
	_rails.position = Vector3(0.0, -sink_depth * s, 0.0)
	if _k >= 1.0:
		_rails.visible = false
		set_process(false)
