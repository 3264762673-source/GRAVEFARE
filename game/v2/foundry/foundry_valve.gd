class_name FoundryValve
extends StaticBody3D
## M4 furnace valve (docs/design_v2.md §18.1, SM2 "start the machine"). E engages the valve (shared
## prompt / proximity interact like the M1 relay); the mission then turns it while the marine stays
## within `hold_radius` and pauses it when he leaves. This node presents the state: the wheel turns
## with progress, the gauge lamp goes amber (turning) / red (paused) / cyan (open), and the steam
## vent bursts when the valve opens. Group `interactable` / `proximity_interactable`.

signal engaged()

@export var room_id: StringName = &"west"
@export var display_name: String = "West"
@export var interact_radius: float = 3.2
## Progress only advances while the marine is this close (metres, flat).
@export var hold_radius: float = 4.0
@export var idle_color: Color = Color(1.0, 0.5, 0.15)
@export var paused_color: Color = Color(1.0, 0.15, 0.1)
@export var open_color: Color = Color(0.35, 0.85, 1.0)

var started: bool = false
var opened: bool = false
var progress: float = 0.0
var paused: bool = false

@onready var _wheel: Node3D = $Wheel
@onready var _lamp: OmniLight3D = $GaugeLight
@onready var _gauge: MeshInstance3D = $Gauge
@onready var _steam: CPUParticles3D = $Steam


func _ready() -> void:
	add_to_group(&"interactable")
	add_to_group(&"proximity_interactable")
	add_to_group(&"v2f_valve")
	reset_valve()


## Fresh valve: closed, not engaged.
func reset_valve() -> void:
	started = false
	opened = false
	progress = 0.0
	paused = false
	_refresh()


func interact(actor: Node) -> bool:
	if started or opened or not actor is FpsPlayer:
		return false
	started = true
	_refresh()
	engaged.emit()
	return true


func interact_prompt() -> String:
	if started or opened:
		return ""
	return GameText.text("v2.m4.prompt.valve", "Turn the forge valve", {})


func aim_point() -> Vector3:
	return global_position + Vector3(0, 1.9, 0)


func in_hold_range(body: Node3D) -> bool:
	var to := global_position - body.global_position
	return Vector2(to.x, to.z).length() <= hold_radius and absf(to.y) < 2.5


func set_state(new_progress: float, is_paused: bool) -> void:
	progress = clampf(new_progress, 0.0, 1.0)
	paused = is_paused
	_refresh()


func mark_open() -> void:
	opened = true
	progress = 1.0
	paused = false
	_steam.restart()
	_steam.emitting = true
	_refresh()


func _refresh() -> void:
	if not is_node_ready():
		return
	_wheel.rotation.z = -progress * TAU * 3.0
	var color := idle_color
	if opened:
		color = open_color
	elif started and paused:
		color = paused_color
	_lamp.light_color = color
	_lamp.light_energy = 2.4 if started or opened else 1.0
	var mat := _gauge.material_override as StandardMaterial3D
	mat.albedo_color = color
	mat.emission = color


func room_label() -> String:
	match room_id:
		&"west": return GameText.text("v2.m4.room.west", "west")
		&"north": return GameText.text("v2.m4.room.north", "north")
		&"east": return GameText.text("v2.m4.room.east", "east")
	return display_name
