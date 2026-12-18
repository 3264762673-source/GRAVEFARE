class_name SessionPlayerProgress
extends RefCounted

## Game-owned Storage value. Positions are world coordinates, not client input.
var visits: int = 0
var position: Vector2 = Vector2.ZERO

static func from_wire(value: Variant) -> SessionPlayerProgress:
	if not value is Dictionary or not (value.get("version") is int or value.get("version") is float) or value.version != 1:
		return null
	var count: Variant = value.get("visits")
	var point: Variant = value.get("position")
	if not (count is int or count is float) or not is_finite(float(count)) or float(count) != floor(float(count)) or count < 0 or count > 2147483647:
		return null
	if not point is Dictionary or not (point.get("x") is int or point.get("x") is float) or not (point.get("y") is int or point.get("y") is float):
		return null
	if not is_finite(float(point.x)) or not is_finite(float(point.y)):
		return null
	var progress := SessionPlayerProgress.new()
	progress.visits = int(count)
	progress.position = Vector2(float(point.x), float(point.y))
	if not progress.position.is_finite(): return null
	return progress

func to_wire() -> Dictionary:
	return {"version": 1, "visits": visits, "position": {"x": position.x, "y": position.y}}
