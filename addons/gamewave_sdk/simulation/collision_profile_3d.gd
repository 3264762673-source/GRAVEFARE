@tool
class_name CollisionProfile3D
extends Resource

## @experimental: Opt-in typed simulation API. Default games use MoveSync _move_* callbacks.
## An authored convex collider. Select its index from restored model State.
@export var shape: Shape3D
@export var transform: Transform3D = Transform3D.IDENTITY


func copy() -> CollisionProfile3D:
	var result := CollisionProfile3D.new()
	result.shape = shape.duplicate() if shape != null else null
	result.transform = transform
	return result


func is_valid() -> bool:
	return _supported(shape) and transform.origin.is_finite() \
		and transform.basis.is_finite() and not is_zero_approx(transform.basis.determinant())


static func _supported(value: Shape3D) -> bool:
	if value == null or not is_finite(value.margin) or value.margin < 0.0: return false
	if value is BoxShape3D:
		return value.size.is_finite() and value.size.x > 0.0 and value.size.y > 0.0 and value.size.z > 0.0
	if value is SphereShape3D: return is_finite(value.radius) and value.radius > 0.0
	if value is CapsuleShape3D or value is CylinderShape3D:
		return is_finite(value.radius) and value.radius > 0.0 and is_finite(value.height) and value.height > 0.0
	if value is ConvexPolygonShape3D:
		var points: PackedVector3Array = value.points
		if points.size() < 4: return false
		for point: Vector3 in points:
			if not point.is_finite(): return false
		return true
	return false
