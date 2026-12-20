extends RefCounted
## Retain the route solver's exact safe anchor, projection and bearing. Paint
## the glyph, distance and any active objective progress without a ticket.

const Route = preload("res://game/greyline/wayfinding/route_tag.gd")
const Ink = preload("res://game/hud/visor/visor_ink.gd")


static func paint(hud: Control, layer: Control, state: Dictionary, requested: Vector2) -> Vector2:
	var kind: StringName = Route.symbol(hud.objective.target, hud.objective.step_id)
	var at: Vector2 = Route.anchor(hud, state, requested, kind)
	if not at.is_finite():
		return at
	var compact: bool = (kind == &"wheel" and Route.compact_wheel(hud)) or Route.compact_offer(hud)
	var direction: Vector2 = at.direction_to(state.point) if state.on_screen else state.dir
	var seal := Rect2()
	var tint := Route.SIGNAL
	if kind == &"threat":
		tint = Route.THREAT
		var keeper: Control = hud.get_node_or_null(^"../V2Hud/KeeperBar")
		if keeper != null:
			seal = keeper.ticket_seal(hud.objective.target)
	var progress: float = hud.objective.progress
	var pulse: float = clampf(hud.objective_pulse_left() / 0.44, 0.0, 1.0) * hud._motion_scale
	var center := at if compact else at - Vector2(0, 10)
	# Scale the pointer around the solver's anchor, leaving the lettering crisp.
	layer.draw_set_transform(at * 0.24, 0.0, Vector2.ONE * 0.76)
	Route._pointer(layer, at, direction, tint, state, compact)
	layer.draw_set_transform(Vector2.ZERO)
	var diamond := PackedVector2Array([center + Vector2(-21, 0), center + Vector2(0, -21),
			center + Vector2(21, 0), center + Vector2(0, 21), center + Vector2(-21, 0)])
	layer.draw_colored_polygon(diamond.slice(0, 4), Color("071620a8"))
	var lines := Ink.Batch.new()
	lines.stroke(diamond, tint.lerp(Ink.LIGHT, pulse), 2.7 + pulse)
	lines.submit(layer)
	Route._glyph(layer, center, kind, tint, seal)
	if not compact:
		var caption := "%d m" % Route.ticket_metres(hud, state, kind)
		Ink.caption(layer, Ink.FIGURES, caption, at + Vector2(0, 22), 20, Ink.LIGHT, 5)
		if progress >= 0.0:
			var left := at + Vector2(-24, 36)
			layer.draw_line(left, left + Vector2(48, 0), Ink.SHADE, 5.0)
			layer.draw_line(left, left + Vector2(48 * progress, 0), tint, 3.0)
	return at
