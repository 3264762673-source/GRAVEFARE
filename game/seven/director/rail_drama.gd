extends Node3D
## The quay and the squad are a single set. The visor camera belongs to
## Orders and keeps its position through every subtitle change.

@onready var _quay: Node3D = $Quay
@onready var _walk: Node3D = $Quay/MaintenanceWalk
@onready var _weather: Node3D = $Quay/Weather
@onready var _city: MeshInstance3D = $Quay/Infinity


func _ready() -> void:
	var border: float = _city.material_override.get_shader_parameter(&"overscan")
	_city.hide()
	_city.scale = Vector3(2.18 * border, 2.15 * border, 1.0)
	_city.position = Vector3(5.0, 4.9, 20.0)
	$Defence.transform = Transform3D(Basis(Vector3.UP, PI), _quay.position + Vector3(0, 0, -3.9))
	reset()


func reset() -> void:
	$Defence.stop()
	_quay.hide()


func front_line(t: float) -> void:
	_quay.show()
	_walk.hide()
	_weather.show()
	_weather.frame(&"call", t, false)
