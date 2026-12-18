extends Node3D

const Model := preload("door_model.gd")

func _process(_delta: float) -> void:
	var state := $EntitySync.presented_state() as Model.State
	if state != null:
		# Visual animation never changes the SDK-owned canonical query collider.
		$Mesh.position.y = 2.5 if state.open else 0.0
