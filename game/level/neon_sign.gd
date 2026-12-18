extends Node3D
## Wall neon sign with a persistent variant chosen by LevelBuilder (0 Hot, 1 Follow, 2 Like).

@export_range(0, 2) var variant: int = 0

const NAMES: Array[String] = ["Hot", "Follow", "Like"]
const COLORS: Array[Color] = [Color(1, 0.22, 0.85), Color(0.2, 0.88, 1), Color(0.45, 0.55, 1)]


func _ready() -> void:
	apply_variant()


func apply_variant() -> void:
	var v := clampi(variant, 0, 2)
	for i in NAMES.size():
		var part := get_node_or_null("Sign/Model/" + NAMES[i]) as Node3D
		if part != null:
			part.visible = i == v
	var glow := get_node_or_null("Sign/Glow") as Light3D
	if glow != null:
		glow.light_color = COLORS[v]


func visible_variant() -> String:
	return NAMES[clampi(variant, 0, 2)]
