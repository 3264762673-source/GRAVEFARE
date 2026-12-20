extends "res://game/greyline/dials/keeper_bar.gd"
## The keeper keeps its target and hit timing. Show the same crossed blades
## as the melee control only while a finisher is possible.

const Ink = preload("res://game/hud/visor/visor_ink.gd")
const Face = preload("res://game/hud/visor/touch_face.gd")


func _press_stamps() -> void:
	var scale_now := 0.60 + 0.12 * _strike / strike_seconds
	var lines := Face.Batch.new()
	lines.scale = scale_now
	for x: float in [39.0, _mark.size.x - 39.0]:
		lines.origin = Vector2(x, _mark.size.y * 0.5)
		Face.glyph(_mark, lines, &"wpn_chainsaw", Ink.AMBER, false, null)
	lines.submit(_mark)
