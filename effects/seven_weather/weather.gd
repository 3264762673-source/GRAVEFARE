extends Node3D
## Use the walk's exposure clock so rain, puddles and the semaphore always
## agree after a skip, a freeze or a cut back to an earlier line.

const Walk = preload("res://game/seven/quay/quay.gd")

@export_range(0, 160) var dawn_count: int = 80
@export_range(1, 1024) var drop_count: int = 448
@export_range(1, 16) var spray_count: int = 6
@onready var _drops: MultiMesh = $Drizzle.multimesh
@onready var _rain: ShaderMaterial = $Drizzle.material_override
@onready var _spray: ShaderMaterial = $Spray.material_override


# Instance positions are evaluated by the two vertex shaders. Godot creates
# zero-length axes for uninitialised MultiMesh transforms on Compatibility.
func _ready() -> void:
	# Allocate after localization. The dummy backend has no GPU buffer to
	# copy when a scene-local batch is instantiated with an existing count.
	_drops.instance_count = drop_count
	$Spray.multimesh.instance_count = spray_count
	for batch: MultiMesh in [_drops, $Spray.multimesh]:
		for i: int in batch.instance_count:
			batch.set_instance_transform(i, Transform3D.IDENTITY)


func frame(id: StringName, t: float, dawn: bool) -> void:
	var cut: Vector4 = Walk.CUTS.get(id, Vector4(0.0, 1.0, 0.0, 0.0))
	var sample := Vector2(cut.x + cut.y * clampf(t, 0.0, 1.0), 1.0 if dawn else 0.0)
	_rain.set_shader_parameter(&"weather", sample)
	_spray.set_shader_parameter(&"weather", sample)
	var count: int = mini(dawn_count, _drops.instance_count) if dawn else -1
	if _drops.visible_instance_count != count:
		_drops.visible_instance_count = count
