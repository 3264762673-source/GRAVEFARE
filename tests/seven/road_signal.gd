extends "res://tests/seven/rolling_contact.gd"
## Check the handoff from the approach stripes to the return arrows. An
## optional reference directory contains the three pre-bake meshes only.

const ROAD_STEP: float = 1.0 / 60.0
const ROAD_PROPS: Array[NodePath] = [
	^"ReactiveYard/RouteFlip",
	^"ReactiveYard/MouthFuse",
	^"Gallery/Hall",
	^"Gallery/Corner",
]
const REFERENCE_FILES: Array[String] = ["Semaphore.res", "Lamp.res", "plaque.mesh", "plaque.mesh"]

var _fixtures: Array[MeshInstance3D] = []
var _castings: Array[Mesh] = []
var _references: Array[Mesh] = []
var _flip: MeshInstance3D
var _fuse: MeshInstance3D
var _plate: MeshInstance3D
var _road_views: Dictionary = {}


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Render the signal fixture in a game viewport.")
		quit(2)
		return
	await _enter_phone()
	game.settings.can_save = false
	if not await _arrive(1):
		u.finish("ROAD_SIGNAL_RESULT")
		return
	_save_pairs = OS.get_cmdline_user_args().has("images")
	u.data["tier"] = game.graphics.tier
	u.data["size"] = str(root.size)
	_installation()
	_clearance()
	await _entrance()
	await _walk()
	u.data["views"] = _road_views
	game.open_main_menu()
	await u.frames(4)
	u.finish("ROAD_SIGNAL_RESULT")


func _installation() -> void:
	var expected: Array[int] = [3372, 3384, 1784, 1784]
	var painted: Array[int] = [156, 160, 24, 24]
	var ref: String = _arg("reference", "")
	for i: int in ROAD_PROPS.size():
		var path: NodePath = ROAD_PROPS[i]
		var item: MeshInstance3D = level.get_node(path)
		var body: Mesh = item.mesh
		var tag := String(item.name)
		_fixtures.append(item)
		_castings.append(body)
		u.check(item.is_visible_in_tree() and item.cast_shadow == 0, tag + " active")
		u.check(body.get_surface_count() == 1, tag + " one draw surface")
		u.check(body.get_faces().size() == 3 * expected[i], tag + " triangle budget")
		var present: PackedFloat32Array = _markings(body, i >= 2)
		u.check(present.size() == painted[i] * 9, tag + " indicator faces")
		if not ref.is_empty():
			var other: Mesh = load(ref.path_join(REFERENCE_FILES[i])) as Mesh
			u.check(other != null and other != body, tag + " independent reference")
			if other != null:
				_references.append(other)
				var original: PackedFloat32Array = _markings(other, i >= 2)
				var same: bool = original.size() == present.size()
				for j in mini(present.size(), original.size()):
					same = same and absf(present[j] - original[j]) < 0.0002
				u.check(same, tag + " retained markings")
	_flip = _fixtures[0]
	_fuse = _fixtures[1]
	_plate = _fixtures[2]
	u.check(_plate.mesh == _fixtures[3].mesh, "one shared frame")
	for item: MeshInstance3D in [_flip, _fuse]:
		u.check(is_equal_approx(item.visibility_range_end, 23.0), "original range " + item.name)
		u.check(item.find_children("*", "CollisionShape3D", true, false).is_empty(), "passable")
	u.check(_flip.find_children("*", "Light3D", true, false).is_empty(), "no new signal emitter")
	u.check(_fuse.find_children("*", "Light3D", true, false).size() == 1, "single live spill")
	u.check(_plate.get_node("West").visible, "outward marker")


func _markings(mesh: Mesh, glass: bool) -> PackedFloat32Array:
	var arrays: Array = mesh.surface_get_arrays(0)
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var sample := PackedFloat32Array()
	for i in indices:
		var selected: bool = uv[i].x > 0.6 if glass else uv[i].y >= 1.0 and uv[i].y <= 2.0
		if selected:
			sample.append(vertices[i].x)
			sample.append(vertices[i].y + 10.0)
			sample.append(vertices[i].z + 20.0)
	sample.sort()
	return sample


func _clearance() -> void:
	# The radial envelope covers every possible angle of the flipping
	# panel including its damped oscillation. Only the shaft may enter it.
	var arrays: Array = _flip.mesh.surface_get_arrays(0)
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var ids: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var radius: float = 0.0
	var width: float = 0.0
	for i in points.size():
		if uv[i].x > 0.5:
			width = maxf(width, absf(points[i].x))
			radius = maxf(radius, Vector2(points[i].y - 1.57, points[i].z).length())
	var shaft: int = 0
	var gap: float = INF
	for t in range(0, ids.size(), 3):
		if uv[ids[t]].x > 0.5:
			continue
		var left: float = INF
		var right: float = -INF
		var top: float = -INF
		var limit: float = 0.0
		for j in 3:
			var v: Vector3 = points[ids[t + j]]
			left = minf(left, v.x)
			right = maxf(right, v.x)
			top = maxf(top, v.y)
			limit = maxf(limit, Vector2(v.y - 1.57, v.z).length())
		if limit <= 0.0361:
			shaft += 1
			continue
		var dx: float = maxf(maxf(left, -right) - width, 0.0)
		var dy: float = maxf(1.57 - top - radius, 0.0)
		gap = minf(gap, Vector2(dx, dy).length())
	u.data["hinge_mm"] = gap * 1000.0
	u.check(shaft == 40 and is_finite(gap) and gap >= 0.0119, "spindle and radial clearance")


func _entrance() -> void:
	# Use the same actor placement and real HUD path as meter_glass.
	var mark: Vector3 = player.global_position + Vector3.FORWARD * 4.7
	var guard: Node3D = mission._spawn_enemy(mark, &"elite", &"hold", false)
	guard.set_physics_process(false)
	_face(guard.get_node("TorsoHitbox").global_position)
	await u.frames(4)
	_press(&"fire")
	for tick in 45:
		await process_frame
		if _bar.is_visible_in_tree():
			break
	u.check(_bar.is_visible_in_tree() and _meter.ratio < 1.0, "live approach")
	player.take_damage(18.0, guard.global_position, &"probe")
	await u.frames(3)
	await create_timer(0.8, true, false, true).timeout
	await u.frames(8)
	# Both synchronous draws run inside one process tick. Pausing here
	# would dismiss the live keeper bar and change the entrance framing.
	u.check(_bar.is_visible_in_tree(), "keeper still in view")
	_lens = root.get_camera_3d()
	_record_road("contact")
	guard.queue_free()
	await u.frames(2)


func _walk() -> void:
	var rig: Node3D = load("res://tests/induction/field_visual.tscn").instantiate()
	level.add_child(rig)
	_lens = rig.get_node("Camera")
	_lens.make_current()
	game._set_gameplay_hud_visible(false)
	await u.frames(3)
	paused = true
	var chalk: Material = level.get_node("Gallery/Conduit").material_override
	await _street_view("fork", _flip, Vector3(0.65, 1.29, 2.31), 1.01, 50.0)
	await _street_view("cleat", _flip, Vector3(0.62, 0.35, 1.28), 0.45, 45.0)
	await _street_view("shutter", _flip, Vector3(-0.62, 1.71, 1.74), 1.51, 32.0)
	await _street_view("fuse", _fuse, Vector3(0.67, 1.59, 1.33), 1.71, 47.0)
	await _street_view("gallery", _plate, Vector3(1.21, -0.53, 2.71), 0.0, 50.0)
	var observer: Vector3 = _flip.to_global(Vector3(0.31, 0.0, 2.1))
	for tick in 16:
		_flip.advance(observer, ROAD_STEP)
	u.check(_flip.inside and _flip.drive > 0.45 and _flip.drive < 0.55, "actual half turn")
	await _street_view("turn", _flip, Vector3(0.49, 1.85, 1.78), 1.51, 32.0)
	for tick in 45:
		_flip.advance(observer, ROAD_STEP)
	u.check(
			_flip.drive > 0.99
			and not _flip.material_override.get_shader_parameter(&"reverse_signal"),
			"approach arrow"
	)
	await _street_view("out", _flip, Vector3(0.49, 1.85, 1.78), 1.51, 32.0)
	var spill: OmniLight3D = _fuse.get_node("Spill")
	var dim: float = INF
	var bright: float = 0.0
	var follows: bool = true
	observer = _fuse.to_global(Vector3(0.25, 0.0, 1.71))
	for tick in 94:
		_fuse.advance(observer, ROAD_STEP)
		var power: float = spill.light_energy
		var motion: Vector4 = _fuse.material_override.get_shader_parameter(&"motion")
		follows = follows and is_equal_approx(power, 1.22 * motion.w)
		dim = minf(dim, power)
		bright = maxf(bright, power)
		if tick == 4:
			await _street_view("blink", _fuse, Vector3(0.67, 1.59, 1.33), 1.71, 47.0)
	u.data["light"] = [dim, bright]
	u.check(_fuse.inside and bright > dim + 0.55 and follows, "glass and spill blink together")
	mission._set_bridge(true)
	mission._set_phase(&"relay")
	u.check(_flip.material_override.get_shader_parameter(&"reverse_signal"), "actual return")
	u.check(
			not _plate.get_node("West").visible and _plate.get_node("Dial/Joined").visible,
			"wall transfer"
	)
	u.check(level.get_node("Gallery/Conduit").material_override != chalk, "floor transfer")
	await _street_view("return", _flip, Vector3(0.49, 1.85, 1.78), 1.51, 32.0)
	await _street_view("joined", _plate, Vector3(1.21, -0.53, 2.71), 0.0, 50.0)
	paused = false
	player.camera.make_current()
	game._set_gameplay_hud_visible(true)
	rig.queue_free()
	await u.frames(2)


func _street_view(tag: String, fixture: Node3D, eye: Vector3, height: float, angle: float) -> void:
	_lens.look_at_from_position(
			fixture.to_global(eye),
			fixture.global_position + Vector3.UP * height
	)
	_lens.fov = angle
	_lens.reset_physics_interpolation()
	_lens.force_update_transform()
	await process_frame
	_record_road(tag)


func _road_meshes(setup: Array[Mesh]) -> Image:
	for i in setup.size():
		_fixtures[i].mesh = setup[i]
	RenderingServer.force_draw(false)
	RenderingServer.force_draw(false)
	return root.get_texture().get_image()


func _record_road(tag: String) -> void:
	var pose: Transform3D = _lens.global_transform
	var before: Image
	var calls: int = 0
	var profile: Vector2i
	if _references.size() == _castings.size():
		before = _road_meshes(_references)
		calls = _draw_calls()
		profile = _draw_profile()
	var after: Image = _road_meshes(_castings)
	u.check(_lens.global_transform.is_equal_approx(pose), tag + " same eye")
	if _save_pairs:
		after.save_jpg(u.out_dir.path_join(tag + "_cast.jpg"), 0.97)
	if before == null:
		return
	var extra: int = _draw_calls() - calls
	var delta: Vector2i = _draw_profile() - profile
	var changed: int = 0
	for y in range(0, after.get_height(), 2):
		for x in range(0, after.get_width(), 2):
			var d: Color = before.get_pixel(x, y) - after.get_pixel(x, y)
			if absf(d.r) + absf(d.g) + absf(d.b) > 0.07:
				changed += 1
	u.check(extra <= 0 and delta.y <= 0, tag + " draw budget %d" % extra)
	u.check(changed > 24, tag + " visible change %d" % changed)
	_road_views[tag] = { "draws": extra, "shadow": delta.y, "faces": delta.x, "visible": changed }
	if _save_pairs:
		before.save_jpg(u.out_dir.path_join(tag + "_before.jpg"), 0.97)
