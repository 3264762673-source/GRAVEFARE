extends MultiMeshInstance3D
## A single draw for the survey miniature. The transport owns all motion.
## Dimensions follow TransportCart, with wider trim for the 186 px receiver.
const STEEL := Color("263d50")
const BRASS := Color("e39645")
const RIM := Color("ffdb8a")
const GLASS := Color("74e6eb")

var source: D54TransportCart
var _lamp: int
var _aspect: Color
var _parts: Array[Transform3D] = []
var _paint: Array[Color] = []


func _piece(at: Vector3, size: Vector3, paint: Color) -> void:
	_parts.append(Transform3D(Basis.from_scale(size), at))
	_paint.append(Color(0.0, paint.r, paint.g, paint.b))


func fit(cart: D54TransportCart, prism: Mesh) -> void:
	source = cart
	visible = false
	if source == null:
		return
	_parts.clear()
	_paint.clear()
	_aspect = Color.TRANSPARENT
	_piece(Vector3(0, 0.46, 0), Vector3(2.88, 0.64, 6.9), STEEL)
	_piece(Vector3(0, 0.93, 0), Vector3(2.68, 0.38, 6.66), BRASS)
	_piece(Vector3(0, 1.55, -2.16), Vector3(2.53, 1.26, 2.28), STEEL)
	_piece(Vector3(0, 2.24, -2.16), Vector3(2.48, 0.46, 2.26), GLASS)
	_piece(Vector3(0, 2.65, -2.06), Vector3(2.76, 0.42, 2.18), BRASS)
	_piece(Vector3(0, 2.91, -2.06), Vector3(2.16, 0.14, 1.58), RIM)
	_piece(Vector3(0, 0.86, -3.52), Vector3(3.0, 0.56, 0.44), BRASS)
	for side: float in [-1.0, 1.0]:
		_piece(Vector3(side * 1.17, 1.42, 1.14), Vector3(0.21, 0.62, 4.1), RIM)
		_piece(Vector3(side * 0.94, 1.36, -3.43), Vector3(0.58, 0.48, 0.42), Color("fffee4"))
		for axle: float in [-2.35, -0.85, 0.85, 2.35]:
			_piece(Vector3(side * 1.4, 0.48, axle), Vector3(0.42, 0.88, 0.86), STEEL)
	# The post van has a strapped brass letter press. The departure car
	# leaves the rear platform open so the boarding position stays visible.
	_piece(Vector3(0, 1.15, 1.13), Vector3(2.05, 0.14, 4.04), STEEL)
	if cart.has_node("LetterBox"):
		_piece(Vector3(0, 1.72, 1.11), Vector3(1.84, 1.08, 3.34), BRASS)
		for z: float in [0.18, 2.04]:
			_piece(Vector3(0, 1.78, z), Vector3(1.96, 1.22, 0.28), STEEL)
	else:
		for z: float in [0.0, 0.86, 1.72, 2.58]:
			_piece(Vector3(0, 1.25, z), Vector3(1.88, 0.09, 0.16), GLASS)
	_lamp = _parts.size()
	_piece(Vector3(0, 3.09, -2.46), Vector3(1.54, 0.26, 0.64), GLASS)
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = prism
	multimesh.instance_count = _parts.size()
	for i in _parts.size():
		multimesh.set_instance_transform(i, _parts[i])
		multimesh.set_instance_custom_data(i, _paint[i])
	sync_pose()


func sync_pose() -> bool:
	if not is_instance_valid(source) or source.is_queued_for_deletion():
		var was_visible := visible
		hide()
		return was_visible
	var aspect := GLASS if source.is_moving() else BRASS
	if source.is_disabled():
		aspect = Color("ff5443")
	var dirty := not visible or not transform.is_equal_approx(source.global_transform)
	if dirty:
		transform = source.global_transform
		show()
	if aspect != _aspect:
		_aspect = aspect
		multimesh.set_instance_custom_data(_lamp, Color(0.0, aspect.r, aspect.g, aspect.b))
		dirty = true
	return dirty
