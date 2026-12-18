extends Node3D
## Register train in the lower lift recess. The car supplies the only clock.
## Reading displacement keeps the gears in phase across recalls and saves.

@export_node_path("AnimatableBody3D") var car_path: NodePath = ^"../Machines/LiftCar"
@export_range(0.05, 1.5, 0.005) var pitch_radius: float = 0.45
@export_range(1.0, 10.0, 0.1) var travel: float = 5.0

var _last: float = -1.0

@onready var _car: AnimatableBody3D = get_node(car_path)
@onready var _wheel: Node3D = $Wheel
@onready var _pinion: Node3D = $Pinion
@onready var _needle: Node3D = $Needle
@onready var _lights: ShaderMaterial = _car.get_node(^"ArchiveCage/Glass").material_override


func _ready() -> void:
	_follow_car()


func _process(_delta: float) -> void:
	_follow_car()


func _follow_car() -> void:
	var position_m: float = clampf(_car.global_position.y - global_position.y, 0.0, travel)
	if is_equal_approx(_last, position_m):
		return
	_last = position_m
	var turn: float = position_m / pitch_radius
	var fraction: float = position_m / travel
	_wheel.rotation.z = turn
	_pinion.rotation.z = -2.0 * turn
	_needle.rotation.z = deg_to_rad(116.0 - 232.4 * fraction)
	_lights.set_shader_parameter(&"fraction", fraction)
