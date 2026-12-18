class_name BastionEvac
extends Node3D
## M3 evac zone (docs/design_v2.md §15.4 segment 5): a highlighted ring on the plaza floor. Hidden
## until the hold starts, amber while the evac countdown runs, green when the lander is in; walking
## into the green ring ends the mission (`reached`, once). The origin is the ring centre.

signal reached()

@export var standby_color: Color = Color(1.0, 0.55, 0.15)
@export var open_color: Color = Color(0.3, 1.0, 0.45)

## &"hidden" -> &"standby" (hold running) -> &"open" (enter to win).
var state: StringName = &"hidden"
var _done: bool = false
var _t: float = 0.0

@onready var _ring: MeshInstance3D = $Ring
@onready var _disc: MeshInstance3D = $Disc
@onready var _column: MeshInstance3D = $Column
@onready var _light: OmniLight3D = $Light
@onready var _trigger: Area3D = $Trigger


func _ready() -> void:
	add_to_group(&"v2b_evac")
	_apply()


func set_state(next: StringName) -> void:
	state = next
	if next != &"open":
		_done = false
	_apply()


func is_open() -> bool:
	return state == &"open"


func current_color() -> Color:
	return open_color if state == &"open" else standby_color


func aim_point() -> Vector3:
	return global_position + Vector3(0, 1.2, 0)


func _apply() -> void:
	if not is_node_ready():
		return
	var shown := state != &"hidden"
	for node: Node3D in [_ring, _disc, _column, _light]:
		node.visible = shown
	_column.visible = state == &"open"
	var color := current_color()
	for mesh: MeshInstance3D in [_ring, _disc, _column]:
		var mat := mesh.material_override as StandardMaterial3D
		mat.albedo_color = Color(color, mat.albedo_color.a)
		mat.emission = color
	_light.light_color = color


func _process(delta: float) -> void:
	if state == &"hidden":
		return
	_t += delta
	var pulse := 0.5 + 0.5 * sin(_t * (5.0 if state == &"open" else 2.5))
	_light.light_energy = 1.4 + pulse * 1.2


func _physics_process(_delta: float) -> void:
	if state != &"open" or _done:
		return
	for body in _trigger.get_overlapping_bodies():
		if body is FpsPlayer and (body as FpsPlayer).alive:
			_done = true
			reached.emit()
			return
