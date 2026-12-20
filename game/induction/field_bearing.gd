extends RefCounted
## Damage bearings on the existing HUD canvas. A white split tooth means
## armor is gone. A blue bridge means armor remained after the contact.

const Thumb = preload("res://game/induction/touch/thumb_overlay.gd")
const DANGER := Color("ff5739")
const SHIELD := Color("88f1ff")
const CORE := Color("fff3cd")
const GROUND := Color("160d15")
const SAME_SECTOR: float = 0.9063078 # 25 degrees.
const LIMIT: int = 3
const FRACTURE_TIME: float = 0.26


static func register(
		arcs: Array[Dictionary],
		direction: Vector3,
		life: float,
		plated: bool,
		fractured: bool = false
) -> void:
	var horizontal := Vector3(direction.x, 0.0, direction.z)
	if horizontal.is_zero_approx() or life <= 0.0:
		return
	horizontal = horizontal.normalized()
	var crack: float = FRACTURE_TIME if fractured else 0.0
	for i: int in range(arcs.size() - 1, -1, -1):
		if horizontal.dot(arcs[i].dir) >= SAME_SECTOR:
			# A following body hit can refresh its direction but never renew the fracture.
			if not plated:
				crack = maxf(crack, arcs[i].crack)
			arcs.remove_at(i)
	while arcs.size() >= LIMIT:
		arcs.pop_front()
	arcs.append(
			{
				"dir": horizontal,
				"left": life,
				"duration": life,
				"plated": plated,
				"crack": crack,
				"thumb_limit": INF,
				"spread": 0.0,
			}
	)


static func bearing(back: Vector3, source: Vector3) -> float:
	# Ignore pitch and kick roll so a cue behind stays behind even looking up.
	var heading := Vector2(back.x, back.z).normalized()
	var contact := Vector2(source.x, source.z)
	return atan2(heading.dot(contact), contact.cross(heading))


static func radius_for(
		view: Vector2,
		angle: float,
		clearance: float,
		stick_clearance: float = INF
) -> float:
	var reach: float = minf(view.x, view.y) * 0.29
	# Rear contacts share a bearing with the bottom-centred magazine and
	# the lesson above it. Ease inward only along the lower part of the arc.
	reach *= 1.0 - 0.32 * smoothstep(0.45, 0.97, sin(angle))
	# On a tall tablet the rear-left notch reaches the stick first. Include
	# the grip margin plus the complete outer stroke before turning right.
	var left: float = clampf(stick_clearance - 32.0, 76.0, reach)
	var reserved: float = clampf(clearance - 30.0, 64.0, reach)
	return lerpf(left, reserved, smoothstep(-0.8, -0.31, cos(angle)))


## Pull a covered cue along its true bearing. Reserve the split ends (36
## plus the outline) and rear tooth (24 plus the outline). Only pull inward
## if that increases clearance. Leave room for the sight and inner stroke.
static func _clear_thumb(
		arc: Dictionary,
		center: Vector2,
		direction: Vector2,
		radius: float,
		contacts: Dictionary[int, Vector2]
) -> void:
	var inner: float = minf(center.x, center.y) * 0.18 + 12.0
	if radius <= inner:
		return
	for index: int in contacts:
		var hand: Vector2 = contacts[index] - center
		var along: float = hand.dot(direction)
		var across: float = maxf(0.0, absf(hand.cross(direction)) - 40.0)
		if across >= Thumb.OCCLUSION:
			continue
		var depth: float = sqrt(Thumb.OCCLUSION * Thumb.OCCLUSION - across * across)
		var edge: float = along - depth - 28.0
		if along < (radius + maxf(inner, edge)) * 0.5:
			continue
		if edge < minf(radius, arc.thumb_limit):
			# Keep the adjustment until this cue fades so lifting the
			# finger cannot throw the indicator back out across the scene.
			arc.thumb_limit = minf(arc.thumb_limit, maxf(inner, edge))
			arc.spread = maxf(arc.spread, smoothstep(0.0, 30.0, inner - edge))


static func paint(
		layer: Control,
		center: Vector2,
		angle: float,
		radius: float,
		arc: Dictionary,
		motion: float,
		pad: Control
) -> void:
	var life: float = arc.left / arc.duration
	var plated: bool = arc.plated
	var crack: float = arc.crack
	var alpha: float = smoothstep(0.0, 0.66, life)
	var impact: float = smoothstep(0.73, 1.0, life)
	var r: float = radius - (13.0 * impact if plated else 18.0 * (1.0 - life)) * motion
	var direction := Vector2.from_angle(angle)
	if pad != null and pad.visible:
		_clear_thumb(arc, center, direction, r, pad._contacts)
		r = minf(r, arc.thumb_limit)
	# If the thumb reaches the sight, expose the ends of the same arc.
	var half_width: float = 35.0 + 23.0 * arc.spread
	var span: float = maxf(
			0.235 + 0.058 * impact, minf(0.51 + 0.25 * arc.spread, half_width / maxf(r, 1.0))
	)
	var side := direction.orthogonal()
	var tip: Vector2 = center + direction * r
	var base := Color(GROUND, alpha * 0.85)
	var rim := Color(DANGER.lerp(CORE, 0.37 * impact), alpha)
	var face := Color(SHIELD if plated else CORE, alpha)
	layer.draw_arc(center, r, angle - span, angle + span, 18, base, 14.0, true)
	layer.draw_arc(center, r, angle - span, angle + span, 18, rim, 7.0, true)
	var tooth := PackedVector2Array([tip - side * 14.0, tip + direction * 16.0, tip + side * 14.0])
	layer.draw_polyline(tooth, base, 12.0, true)
	layer.draw_polyline(tooth, face, 6.0, true)
	if plated:
		layer.draw_line(tip - side * 15.0, tip + side * 15.0, face, 4.0, true)
	else:
		layer.draw_line(tip - direction * 8.0, tip + direction * 3.0, rim, 4.0, true)
	if direction.y > 0.2:
		# A second, shorter point marks the rear hemisphere without text.
		var back := PackedVector2Array(
				[
					tip - side * 9.0 + direction * 16.0,
					tip + direction * 24.0,
					tip + side * 9.0 + direction * 16.0,
				]
		)
		layer.draw_polyline(back, base, 7.0, true)
		layer.draw_polyline(back, rim, 4.0, true)
	if crack > 0.0:
		# Stay inside the same clearance as the rear notch, on the source side.
		var opacity: float = smoothstep(0.0, 0.13, crack)
		for flank: float in [-1.0, 1.0]:
			var edge: Vector2 = side * flank
			var split := PackedVector2Array([
				tip + edge * 14.0 + direction * 2.0,
				tip + edge * 20.0 + direction * 13.0,
				tip + edge * 24.0 + direction * 7.0,
				tip + edge * 36.0 + direction * 14.0,
			])
			layer.draw_polyline(split, Color(GROUND, opacity), 8.0, true)
			layer.draw_polyline(split, Color(SHIELD, opacity), 3.5, true)
