extends Node3D
## The outer split flange and the low return's narrow bypass are both visible
## beside the dial. Use the regulator's clock and valve order on every seek.

const PressureWalk = preload("res://game/seven/furnace/pressure_walk.gd")

@export_range(0.0, 1.0) var steam_opacity: float = 0.87
@export_range(1, 256) var fleck_count: int = 56
@onready var _high: MultiMeshInstance3D = $Regulator/High
@onready var _low: MultiMeshInstance3D = $Regulator/Low
@onready var _flecks: MultiMeshInstance3D = $Regulator/Flecks


func _ready() -> void:
	_pair(_high, $Regulator/HighBypass)
	_pair(_low, $Regulator/LowReturn)
	var batch: MultiMesh = _flecks.multimesh
	batch.instance_count = fleck_count
	for i: int in batch.instance_count:
		batch.set_instance_transform(i, Transform3D.IDENTITY)
	var specks: ShaderMaterial = _flecks.material_override
	specks.set_shader_parameter(&"high_port", _high.position)
	specks.set_shader_parameter(&"low_port", _low.position)


# The second, smaller leak stays in frame when a narrow viewport crops the
# outside of the machine. Both leaks on one line stop on the same frame.
func _pair(port: MultiMeshInstance3D, joint: Marker3D) -> void:
	# Allocate both named outlets on the private batch after scene instancing.
	port.multimesh.instance_count = 2
	port.multimesh.set_instance_transform(0, Transform3D.IDENTITY)
	port.multimesh.set_instance_transform(1, port.transform.affine_inverse() * joint.transform)


func frame(id: StringName, t: float) -> void:
	var flow: Vector3 = PressureWalk.flow_at(id, clampf(t, 0.0, 1.0))
	_vent(_high, flow.x, flow.y)
	_vent(_low, flow.x, flow.z)
	var specks: ShaderMaterial = _flecks.material_override
	specks.set_shader_parameter(&"flow", flow)


func _vent(port: MultiMeshInstance3D, seconds: float, fill: float) -> void:
	port.visible = fill < 1.0 and steam_opacity > 0.0
	var mat: ShaderMaterial = port.material_override
	mat.set_shader_parameter(&"flow", Vector3(seconds, fill, steam_opacity))
