extends RefCounted
## A roofless model of the actual level. One shared, bevelled prism per
## solid, one instanced draw for the floor plates, cut walls and machinery.
## The survey world has no physics bodies, scripts, actors or effects.

const AdaptiveFrame = preload("res://game/hud/adaptive_frame.gd")
const PITCH := 0.9075712 # 52 degrees
const MOVING: Array[NodePath] = [
	^"Belfry/Bridge", ^"Machines/MaintDeck", ^"Machines/LiftCar", ^"Machines/LastRamp", ^"Bridge/Leaf",
]
const OMIT: Array[String] = [
	"roof", "ceil", "lintel", "head_", "_top_", "wall_top", "wallw_top",
	"walls_top", "recesstop", "doortop", "a3high", "a1high", "bound",
]

const CAST := {
	"Ballast": ^"Track/Bed/Ballast", "Sleepers": ^"Track/Bed/Sleepers", "Rails": ^"Track/Bed/Rails",
	"Mound": ^"Generated/Navigation/Geometry/Platform/Mound",
}
var car: MultiMeshInstance3D
var _casts: Array[MeshInstance3D] = []
var _source: NavigationMesh
var _decks: Array[Transform3D] = []
var _types := PackedFloat32Array()
var _moving: Dictionary[int, CollisionShape3D] = {}
var _instances: MultiMesh
var _model: MultiMeshInstance3D
var _camera: Camera3D
var _screen: SubViewport
var _center := Vector2.ZERO
var _extent := Vector2.ZERO
var _yaw := INF
var _origin := Vector3.INF
var _zoom := 1.0
var _horizontal := Transform2D.IDENTITY
var _last_height := INF
var _raised := 0.0
var _next := 0.0


func bind(screen: SubViewport) -> void:
	_screen = screen
	car = screen.get_node("Car")
	_model = screen.get_node("Section")
	_camera = screen.get_node("Survey")
	_instances = MultiMesh.new()
	_instances.transform_format = MultiMesh.TRANSFORM_3D
	_instances.use_custom_data = true
	_instances.mesh = _prism()
	_model.multimesh = _instances


func _face(st: SurfaceTool, p: Array[Vector3], normal: Vector3, code: float, side: bool = false) -> void:
	for index: int in [0, 1, 2, 2, 3, 0]:
		st.set_normal(normal)
		st.set_uv(Vector2(0, 0.0 if side and index < 2 else code))
		st.add_vertex(p[index])


func _prism() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var corners: Array[Vector3] = [
		Vector3(-0.5, -0.5, -0.5), Vector3(0.5, -0.5, -0.5),
		Vector3(0.5, -0.5, 0.5), Vector3(-0.5, -0.5, 0.5),
	]
	var cap: Array[Vector3] = []
	for i in 4:
		var a := corners[i]
		var b := corners[(i + 1) % 4]
		var out := (a + b + Vector3.UP).normalized()
		var upper_a := a + Vector3.UP * 0.75
		var upper_b := b + Vector3.UP * 0.75
		var tip_a := a + Vector3.UP + Vector3(-a.x, 0, -a.z) * 0.05
		var tip_b := b + Vector3.UP + Vector3(-b.x, 0, -b.z) * 0.05
		_face(st, [a, b, upper_b, upper_a], out, 1.0, true)
		_face(st, [upper_a, upper_b, tip_b, tip_a], (out + Vector3.UP).normalized(), 1.5)
		cap.append(tip_a)
	_face(st, cap, Vector3.UP, 2.0)
	corners.reverse()
	_face(st, corners, Vector3.DOWN, 0.0)
	st.index()
	return st.commit()


func sync(region: NavigationRegion3D) -> void:
	if _source == region.navigation_mesh and not _decks.is_empty():
		return
	_source = region.navigation_mesh
	_decks.clear()
	_types.clear()
	_moving.clear()
	for shape: CollisionShape3D in region.find_children("*", "CollisionShape3D", true, false):
		if shape.disabled or not shape.shape is BoxShape3D:
			continue
		var host := shape.get_parent()
		if not host is StaticBody3D or not (host.collision_layer & 1):
			continue
		var label := String(host.name).to_lower()
		if label in ["collision", "body", "staticbody3d"]:
			label = String(host.get_parent().name).to_lower()
		var skip := false
		for word in OMIT:
			if word in label:
				skip = true
				break
		if skip:
			continue
		var box: BoxShape3D = shape.shape
		var dimensions := box.size * shape.global_basis.get_scale().abs()
		if dimensions.x < 0.12 or dimensions.z < 0.12 or dimensions.y <= 0.0:
			continue
		var sloped := absf(shape.global_basis.y.normalized().y) < 0.995
		var flat := dimensions.y <= 0.68 and minf(dimensions.x, dimensions.z) > 0.78
		var deck := (host.get_parent().is_in_group(&"scene_ground") or flat or "platform" in label
				or "floor" in label or "deck" in label or "galleryblock" in label)
		var role := 0.0 if deck else (0.52 if dimensions.y < 2.7 else 1.0)
		if sloped and deck:
			role = 0.22
		elif deck and ("deck" in label or "landing" in label or "catwalk" in label):
			role = 0.08
		_append(shape, role)
	var level := region.get_node(^"../..")
	# Borrow only the authored meshes. This includes the dead-end spurs,
	# bridge gap and the convex departure platform missed by the box pass.
	_casts.clear()
	for key: String in CAST:
		var copy: MeshInstance3D = _screen.get_node(NodePath(key))
		var original := level.get_node_or_null(CAST[key]) as MeshInstance3D
		copy.mesh = original.mesh if original != null else null
		if original != null:
			copy.transform = original.global_transform
			_casts.append(copy)
	car.fit(level.get_node_or_null(^"Track/Cart"), _instances.mesh)
	for path: NodePath in MOVING:
		var part := level.get_node_or_null(path)
		if part == null:
			continue
		for shape: CollisionShape3D in part.find_children("*", "CollisionShape3D", true, false):
			if shape.shape is BoxShape3D:
				_moving[_decks.size()] = shape
				_append(shape, 0.15 if minf(shape.shape.size.x, shape.shape.size.z) > 0.6 else 0.5)
	_instances.instance_count = _decks.size()
	for i in _decks.size():
		_instances.set_instance_transform(i, _decks[i])
		_instances.set_instance_custom_data(i, Color(_types[i], 0.0, 0.0))
	_origin = Vector3.INF


func _pose(shape: CollisionShape3D) -> Transform3D:
	var box: BoxShape3D = shape.shape
	var transform := shape.global_transform
	transform.basis *= Basis.from_scale(box.size)
	return transform


func _append(shape: CollisionShape3D, role: float) -> void:
	_types.append(role)
	_decks.append(_pose(shape))


func _animate() -> bool:
	var dirty: bool = car.sync_pose()
	for i: int in _moving:
		var shape := _moving[i]
		var pose := _pose(shape) if is_instance_valid(shape) and not shape.disabled else Transform3D(Basis.IDENTITY, Vector3(4096.0, 0.0, 4096.0))
		if not _decks[i].is_equal_approx(pose):
			_decks[i] = pose
			_instances.set_instance_transform(i, pose)
			dirty = true
	return dirty

# Cache the orthographic pass when standing still. A map tick always moves
# model, heading and pins together, including during a frame-rate drop.
func follow(actor: Node3D, extent: Vector2, center: Vector2, reach: float, dt: float, mobile: bool) -> bool:
	_next -= dt
	# A same-aspect window resize changes drawable density without changing
	# the logical extent. Use the parent canvas, not this offscreen viewport.
	var target := AdaptiveFrame.map_pixels(extent, _screen.get_parent().get_viewport(), mobile)
	var resized := _extent != extent or center != _center or _screen.size != target
	if not resized and _next > 0.0 and _origin.is_finite():
		return false
	_next = 1.0 / (30.0 if mobile else 60.0)
	var moved := _animate()
	var yaw := actor.global_rotation.y
	var feet := actor.global_position
	if not resized and not moved and _origin.distance_squared_to(feet) < 0.0004 and absf(_yaw - yaw) < 0.001:
		return false
	if _screen.size != target:
		_screen.size = target
	_extent = extent
	_center = center
	_origin = feet
	_yaw = yaw
	_zoom = (center.y - 8.0) / (reach * sin(PITCH))
	_raised = cos(PITCH) * _zoom
	var tilt := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, -PITCH)
	_camera.size = extent.y / _zoom
	var offset := (center.y - extent.y * 0.5) / _zoom
	_camera.transform = Transform3D(tilt, feet + tilt.z * 68.0 + tilt.y * offset)
	if resized or _last_height != feet.y:
		_last_height = feet.y
		_model.material_override.set_shader_parameter(&"floor_y", feet.y)
		for part: MeshInstance3D in _casts:
			part.material_override.set_shader_parameter(&"floor_y", feet.y)
	# KEEP_HEIGHT. The texture is stretched into the exact safe area.
	var x_ratio := extent.aspect() / Vector2(_screen.size).aspect()
	_horizontal = Transform2D(yaw, Vector2.ZERO).scaled(Vector2(_zoom * x_ratio, _zoom * sin(PITCH)))
	_screen.render_target_update_mode = SubViewport.UPDATE_ONCE
	return true


func project(point: Vector3) -> Vector2:
	var d := point - _origin
	var y := absf(d.y)
	var lift := signf(d.y) * (minf(y, 2.8) + minf(maxf(y - 2.8, 0.0) * 0.21, 1.55))
	return _center + _horizontal.basis_xform(Vector2(d.x, d.z)) - Vector2.DOWN * (_raised * lift * 0.84)
