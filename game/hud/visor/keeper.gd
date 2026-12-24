extends "res://game/greyline/dials/keeper_bar.gd"
## The keeper keeps its target and hit timing. Show the same crossed blades
## as the melee control only while a finisher is possible.

const Ink = preload("res://game/hud/visor/visor_ink.gd")
const Face = preload("res://game/hud/visor/touch_face.gd")


## A two-line transmission can put the health track level with Swap.
## Keep its normal centre unless the current touch layout needs that space.
func place_below(edge: float) -> void:
	super(edge)
	var width: float = get_parent_control().size.x
	var at: float = (width - size.x) * 0.5
	var pad: Control = _hud._field_pad
	if pad != null and pad.is_visible_in_tree() and _hud.is_touch_mode():
		var safe: Vector4 = pad.safe_insets()
		var left: float = safe.x
		var right: float = width - safe.z - size.x
		for action: StringName in pad.SLOTS:
			var button: Button = pad.button(action)
			if not button.is_visible_in_tree():
				continue
			var bounds: Rect2 = button.get_global_rect().grow(6.0)
			if bounds.end.y <= position.y or bounds.position.y >= position.y + size.y:
				continue
			if bounds.get_center().x < width * 0.5:
				left = maxf(left, bounds.end.x)
			else:
				right = minf(right, bounds.position.x - size.x)
		if left <= right:
			at = clampf(at, left, right)
	if not is_equal_approx(position.x, roundf(at)):
		position.x = roundf(at)


func _press_stamps() -> void:
	var scale_now := 0.60 + 0.12 * _strike / strike_seconds
	var lines := Face.Batch.new()
	lines.scale = scale_now
	for x: float in [39.0, _mark.size.x - 39.0]:
		lines.origin = Vector2(x, _mark.size.y * 0.5)
		Face.glyph(_mark, lines, &"wpn_chainsaw", Ink.AMBER, false, null)
	lines.submit(_mark)
