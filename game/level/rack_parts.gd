extends Node3D
## Server debris with a persistent variant chosen by LevelBuilder (0 rack, 1 drives, 2 cables).

@export_range(0, 2) var variant: int = 0

const NAMES: Array[String] = ["FallenRack", "DrivePile", "CablePile"]


func _ready() -> void:
	apply_variant()


func apply_variant() -> void:
	var v := clampi(variant, 0, 2)
	for i in NAMES.size():
		var part := get_node_or_null("Parts/Model/" + NAMES[i]) as Node3D
		if part != null:
			part.visible = i == v
	var rack_body := get_node_or_null("Parts/Model/FallenRack/Body") as StaticBody3D
	if rack_body != null:
		for shape in rack_body.find_children("*", "CollisionShape3D", true, false):
			(shape as CollisionShape3D).disabled = v != 0


func visible_variant() -> String:
	return NAMES[clampi(variant, 0, 2)]
