extends Node3D
## Training pen gate (D-38 step 4): the same iron bars as the V2 siege gate, but it rises instead of
## bursting, so releasing the drill xenos never fires an explosion (no FeedbackDirector slow motion).
## `open()` drops the blocking body at once and lifts the bars over `rise_time` seconds.

signal opened()

@export var rise_height: float = 3.3
@export var rise_time: float = 1.1
@export var warn_color: Color = Color(1.0, 0.3, 0.12)

var is_open: bool = false
var _t: float = 0.0
var _rise: float = 0.0

@onready var _bars: Node3D = $Bars
@onready var _body: StaticBody3D = $Blocker
@onready var _light: OmniLight3D = get_node_or_null("WarnLight") as OmniLight3D


func _ready() -> void:
	add_to_group(&"training_gate")


func open() -> void:
	if is_open:
		return
	is_open = true
	_body.collision_layer = 0
	var director := get_tree().get_first_node_in_group(&"audio_director")
	if director != null and director.has_method(&"play_cue"):
		director.call(&"play_cue", &"door_open", global_position + Vector3(0, 1.5, 0))
	opened.emit()


func aim_point() -> Vector3:
	return global_position + Vector3(0, 1.8, 0)


func _process(delta: float) -> void:
	_t += delta
	if is_open and _rise < 1.0:
		_rise = minf(1.0, _rise + delta / maxf(rise_time, 0.05))
		var k := _rise * _rise * (3.0 - 2.0 * _rise)
		_bars.position = Vector3(sin(_t * 60.0) * 0.02 * (1.0 - k), rise_height * k, 0.0)
	if _light != null:
		_light.light_color = warn_color
		var energy := 0.0
		if is_open:
			energy = (1.6 + sin(_t * 10.0) * 1.0) if _rise < 1.0 else 0.5
		_light.light_energy = energy
