@tool
class_name CollisionProfile2D
extends Resource

## @experimental: Opt-in typed simulation API. Default games use MoveSync _move_* callbacks.
## An authored convex collider. Select its index from restored model State.
@export var shape: Shape2D
@export var transform: Transform2D = Transform2D.IDENTITY

func copy() -> CollisionProfile2D:
	var result := CollisionProfile2D.new()
	result.shape = shape.duplicate() if shape != null else null
	result.transform = transform
	return result

func is_valid() -> bool:
	return _supported(shape) and transform.is_finite() and not is_zero_approx(transform.determinant())

static func _supported(value: Shape2D) -> bool:
	if value is RectangleShape2D:
		return value.size.is_finite() and value.size.x > 0.0 and value.size.y > 0.0
	if value is CircleShape2D: return is_finite(value.radius) and value.radius > 0.0
	if value is CapsuleShape2D:
		return is_finite(value.radius) and value.radius > 0.0 and is_finite(value.height) and value.height > 0.0
	if value is ConvexPolygonShape2D:
		var points: PackedVector2Array = value.points
		if points.size() < 3: return false
		var area := 0.0
		for index: int in points.size():
			if not points[index].is_finite(): return false
			area += points[index].cross(points[(index + 1) % points.size()])
		return is_finite(area) and not is_zero_approx(area)
	return false
