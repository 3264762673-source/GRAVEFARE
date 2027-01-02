extends RefCounted
## Geometry is in canvas units, including insets from TouchControls. Only the
## texture backing a map needs a conversion to the window's drawable pixels.

## Additional space below the magazine on the touch visor.
const TOUCH_VITALS := 36.0


static func safe_rect(view: Vector2, inset: Vector4) -> Rect2:
	var room := view - Vector2(inset.x + inset.z, inset.y + inset.w)
	return Rect2(Vector2(inset.x, inset.y), room.max(Vector2.ONE))


static func picture(view: Vector2, inset: Vector4, aspect: float) -> Rect2:
	var extent := Vector2(aspect, 1.0) * minf(view.x / aspect, view.y)
	var frame := Rect2((view - extent) * 0.5, extent)
	return frame.intersection(safe_rect(view, inset))


static func fit(room: Vector2, content: Vector2, preferred: float) -> float:
	var ratios := room.max(Vector2.ONE) / content.max(Vector2.ONE)
	return minf(preferred, minf(ratios.x, ratios.y))


static func map_pixels(extent: Vector2, viewport: Viewport, mobile: bool) -> Vector2i:
	var density := viewport.get_stretch_transform().get_scale().x
	var width := clampi(ceili(extent.x * density / 16.0) * 16, 224, 512 if mobile else 640)
	return Vector2i(width, maxi(2, roundi(width * extent.y / maxf(1.0, extent.x))))


static func objective_width(view: Vector2, inset: Vector4) -> float:
	# Leave the 99-unit compass ticks and a gap of at least 12 units clear.
	return clampf(view.x * 0.5 - inset.x - 24.0 - 112.0, 300.0, 510.0)
