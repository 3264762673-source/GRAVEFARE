extends "res://tests/seven/line_fittings.gd"
## Compare five covers and the generator hall at the positions and fields
## of view measured on the yard route. The first six cameras are recorded
## from live play. Run rendered with CHECK_OUT, tier=medium or tier=low and images.

const SOUTH_VIEWS: Dictionary = {
	"courtyard": [Vector3(10.8115, 1.6543, -11.9455), Vector3(-0.2199, -0.0049, 0.9755), 66.593],
	"shutters": [Vector3(21.7411, 1.6546, -5.5533), Vector3(-0.6878, 0.0769, 0.7219), 63.0],
	"gallery": [Vector3(4.0992, 2.5415, -2.0558), Vector3(-0.9819, 0.1329, 0.1351), 63.09],
	"fountain": [Vector3(2.4958, 4.9295, 19.8115), Vector3(-0.3168, -0.2614, -0.9118), 63.027],
	"crossing": [Vector3(4.2118, 1.6433, 9.9541), Vector3(-0.5124, -0.0482, -0.8574), 63.0],
	"plaza": [Vector3(1.1701, 5.6315, 24.4354), Vector3(0.5726, -0.0037, -0.8198), 65.702],
	"fan": [Vector3(4.661, 2.841, 17.903), Vector3(-0.479, 0.472, 0.751), 63.0],
	"return": [Vector3(7.11, 1.653, 4.517), Vector3(-0.16, 0.326, 0.91), 63.0],
	"landing": [Vector3(-3.16, 5.659, 25.573), Vector3(-0.09, 0.208, 0.973), 63.0],
	"cover": [Vector3(14.637, 1.661, -6.792), Vector3(-0.473, 0.196, 0.864), 63.0],
	"jacket": [Vector3(-4.464, 1.657, 3.538), Vector3(-0.98, -0.05, -0.259), 63.0],
	"bridge": [Vector3(-4.889, 1.673, -8.709), Vector3(0.331, 0.114, 0.896), 63.0],
}
const BRICK_POSTS: Array[String] = [
	"Pillar_-7_12",
	"Pillar_12_14",
	"Pillar_-6_-12",
	"Pillar_13_-4",
	"Pillar_-7_3",
]


func _run() -> void:
	u = Util.new(self)
	if DisplayServer.get_name() == "headless" or u.out_dir.is_empty():
		push_error("A rendered viewport with CHECK_OUT is required")
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	_record = OS.get_cmdline_user_args().has("images")
	_grade = StringName(_arg("tier", "medium"))
	await u.enter_main(false)
	game = u.game_root()
	for frame in 1500:
		if not game.boot_loading():
			break
		await process_frame
	u.check(not game.boot_loading(), "boot complete")
	if not game.boot_loading():
		game.settings.can_save = false
		game.graphics.apply(_grade)
		game.touch.force_visible = true
		game.touch.safe_insets_override = Vector4(68, 0, 68, 24)
		await load("res://tests/seven/night_ticket.gd").open(game)
		u.data["tier"] = _grade
		u.data["viewport"] = str(root.size)
		await game.start_induction(5)
		level = game.level
		var live: bool = is_instance_valid(level) and game.field_chapter() == 5
		u.check(live, "dawn loaded")
		if live:
			await _inspect_works()
		game.open_main_menu()
		await u.frames(6)
	u.finish("SOUTH_WORKS_RESULT")


func _inspect_works() -> void:
	var orders: Node = level.get_node("Orders")
	for frame in 600:
		await process_frame
		if orders.active and not orders.preparing:
			orders.skip()
			if not orders.active:
				break
	var stager: Node = level.get_node("LoadStager")
	for frame in 420:
		if stager.is_done():
			break
		await process_frame
	await u.frames(12)
	var camera: Camera3D = game.player.camera
	var released: bool = camera.is_current() and not orders.active and not paused
	u.check(released and game.graphics.tier == _grade, "first light handover")
	u.check(stager.is_done(), "station staging complete")
	var works: Node3D = level.get_node_or_null("SignalHouse/SouthWorks")
	u.check(is_instance_valid(works) and works.is_visible_in_tree(), "south works present")
	if not released or not is_instance_valid(works):
		return
	_check_works(works)
	var original: Transform3D = camera.global_transform
	var fov: float = camera.fov
	paused = true
	for label: String in SOUTH_VIEWS:
		var view: Array = SOUTH_VIEWS[label]
		var eye: Vector3 = view[0]
		var heading: Vector3 = view[1]
		camera.fov = view[2]
		camera.look_at_from_position(eye, eye + heading)
		await _pair(works, camera, label)
	camera.global_transform = original
	camera.fov = fov
	camera.reset_physics_interpolation()
	_last = null
	paused = false
	u.check(works.is_visible_in_tree() and camera.is_current(), "station camera restored")


func _check_works(works: Node3D) -> void:
	u.check(works.get_child_count() == 2 and works.get_script() == null, "two batches")
	var generator: MeshInstance3D = works.get_node("GeneratorHall")
	var posts: MultiMeshInstance3D = works.get_node("CoverJackets")
	var mm: MultiMesh = posts.multimesh
	var scenery: Node3D = level.get_node("Generated/Navigation/Geometry")
	var wall: MeshInstance3D = scenery.get_node("Walls/South")
	var masonry: AABB = wall.global_transform * wall.get_aabb()
	var frame: AABB = generator.global_transform * generator.get_aabb()
	u.check(generator.global_basis.z.dot(Vector3.FORWARD) > 0.999, "hall faces court")
	u.check(frame.position.z >= masonry.position.z - 1.11, "hall within cornice depth")
	u.check(frame.position.x >= masonry.position.x and frame.end.x <= masonry.end.x, "wall ends")
	u.check(mm.instance_count == BRICK_POSTS.size(), "five covers")
	for i in mm.instance_count:
		var base: MeshInstance3D = scenery.get_node("Cover/" + BRICK_POSTS[i])
		var brick: AABB = base.global_transform * base.get_aabb()
		var pose: Transform3D = posts.global_transform * mm.get_instance_transform(i)
		var wrap: AABB = pose * mm.mesh.get_aabb()
		var centre: Vector3 = brick.get_center() - wrap.get_center()
		u.check(absf(centre.x) < 0.001 and absf(centre.z) < 0.001, "centred on brick")
		u.check(wrap.position.y >= brick.position.y and wrap.end.y <= brick.end.y, "top clear")
		u.check(brick.grow(0.05).encloses(wrap), "cover footprint")
		u.check(base.get_node("Collision").collision_layer == 1, "solid post")
	for part: GeometryInstance3D in [posts, generator]:
		u.check(part.get_child_count() == 0 and part.get_script() == null, "no logic")
		u.check(part.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "no shadow")
		u.check(part.gi_mode == GeometryInstance3D.GI_MODE_DISABLED, "no GI")
		u.check(part.material_override.resource_path == FITTINGS_ROOT + "Livery.tres", "paint")
	var hall: int = _geometry(generator.mesh)
	var guard: int = _geometry(mm.mesh)
	var triangles: int = hall + mm.instance_count * guard
	u.check(triangles > 0 and triangles <= 12000, "south works budget")
	u.data["SouthWorks"] = { "triangles": triangles, "generator": hall, "cover": guard }


func _geometry(model: Mesh) -> int:
	u.check(model != null and model.get_surface_count() == 1, "one mesh surface")
	u.check(model.resource_path.begins_with(FITTINGS_ROOT), "authored geometry")
	var arrays: Array = model.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var finishes: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var valid: bool = vertices.size() == normals.size() and vertices.size() == finishes.size()
	u.check(valid and indices.size() % 3 == 0, "complete surface")
	var aligned: float = 1.0
	for i in range(0, indices.size(), 3):
		var a: int = indices[i]
		var b: int = indices[i + 1]
		var c: int = indices[i + 2]
		var p: Vector3 = vertices[c] - vertices[a]
		var q: Vector3 = vertices[b] - vertices[a]
		var n: Vector3 = p.cross(q).normalized()
		for k in range(i, i + 3):
			var v: int = indices[k]
			aligned = minf(aligned, n.dot(normals[v]))
			valid = valid and finishes[v].x == finishes[a].x and finishes[v].x < 10.5
	u.check(aligned > 0.83 and valid, "outward normals without signal colours")
	return roundi(float(indices.size()) / 3.0)
