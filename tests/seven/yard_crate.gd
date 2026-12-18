extends "res://tests/seven/throw_lantern.gd"
## Rendered comparisons for the four inherited sizes at all nine original
## anchors. The maps supply the original wood, mesh and colliders directly.

const SHEDS: Dictionary = {
	3: {
		"source": "res://game/d54/m3_railyard/D54Railyard.tscn",
		"branch": "Generated/Navigation/Geometry/Shed/",
		"cases": {
			"Crate_0": Vector3(0.88, 0.95, 2.29),
			"Crate_1": Vector3(1.93, 1.15, 0.73),
			"Crate_2": Vector3(0.46, 1.05, 1.947),
			"Crate_3": Vector3(0.58, 1.0, 2.31),
			"Crate_4": Vector3(-0.912, 1.15, 1.78),
		},
	},
	5: {
		"source": "res://game/d54/m5_dawn/D54Dawn.tscn",
		"branch": "Generated/Navigation/Geometry/Cover/",
		"cases": {
			"Crate_18_-11": Vector3(-0.814, 1.05, 1.983),
			"Crate_19_-9": Vector3(-1.866, 1.05, 0.918),
			"Crate_-5_17": Vector3(0.83, 1.05, 2.275),
			"Crate_8_-13": Vector3(0.745, 1.05, 2.169),
		},
	},
}
const FAR_STEPS: Array[float] = [2.3, 5.0, 9.0, 14.0, 24.0, 48.0]
var _geometry: Dictionary[int, Mesh] = {}


func _run() -> void:
	await _run_covers("YARD_CRATE_RESULT", 4)


func _run_covers(marker: String, models: int, chapters: Array[int] = [3, 5]) -> void:
	u = Util.new(self)
	if DisplayServer.get_name() == "headless" or u.out_dir.is_empty():
		push_error("Use a rendered viewport with CHECK_OUT")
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
		root.size = Vector2i(640, 360) if _grade == &"low" else Vector2i(844, 390)
		u.data["tier"] = _grade
		u.data["viewport"] = str(root.size)
		for chapter: int in chapters:
			await game.start_induction(chapter)
			level = game.level
			var live: bool = is_instance_valid(level) and game.field_chapter() == chapter
			u.check(live, "loaded chapter %d" % chapter)
			if live:
				await _inspect_cargo(chapter)
				await _finish_frames()
			game.open_main_menu()
			await _finish_frames()
		u.check(_geometry.size() == models, "expected models across both stations")
		_geometry.clear()
		await _finish_frames()
	u.finish(marker)


func _finish_frames() -> void:
	# The renderer uploads materials and retires the previous map on drawn
	# frames. Multiple physics ticks can happen before a single draw.
	for i in 5:
		await RenderingServer.frame_post_draw
		await process_frame


func _inspect_cargo(chapter: int) -> void:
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
	var ready: bool = camera.is_current() and not orders.active and not paused
	u.check(ready and game.graphics.tier == _grade, "field handover")
	u.check(stager.is_done(), "staging complete")
	if not ready:
		return
	var pose: Transform3D = camera.global_transform
	var fov: float = camera.fov
	camera.fov = 63.0
	paused = true
	var room: Dictionary = SHEDS[chapter]
	var sources: Dictionary = await _source_props(room["source"])
	await _sample_covers(camera, chapter, sources)
	camera.global_transform = pose
	camera.fov = fov
	camera.reset_physics_interpolation()
	paused = false
	u.check(
			camera.is_current() and camera.global_transform.is_equal_approx(pose),
			"camera restored"
	)


func _sample_covers(camera: Camera3D, chapter: int, sources: Dictionary) -> void:
	var room: Dictionary = SHEDS[chapter]
	var cases: Dictionary = room["cases"]
	var branch: String = room["branch"]
	for key: String in cases:
		var path: String = branch + key
		var part: MeshInstance3D = level.get_node(path)
		var source: Dictionary = sources[path]
		var stop: Dictionary = sources[path + "/Collision/Shape"]
		_check_crate(part, source, stop)
		await _sight(camera, part, cases[key], Vector3(0.368, 0.062, 0.03))
		_before_after(part, source, key)
		if key in ["Crate_8_-13", "Crate_2"]:
			await _sight(camera, part, Vector3(-0.355, 0.923, 1.45), Vector3(0.302, 0.227, 0.255))
			_before_after(part, source, key + "_latch")
			await _sight(camera, part, Vector3(1.078, 1.426, -1.067), Vector3(0.176, 0.228, 0.232))
			_before_after(part, source, key + "_lid")
			var side := Vector3(0.276, 0.119, 0.956).normalized()
			var flank := Vector3(0.904, 0.391, -0.13).normalized()
			if key == "Crate_2":
				side = Vector3(-0.504, 0.152, 0.85).normalized()
				flank = Vector3(-0.961, 0.166, 0.226).normalized()
			var front: Array[int] = await _cost_at_distance(camera, part, source, side, key)
			var corner: Array[int] = (
					await _cost_at_distance(camera, part, source, flank, key + "_side")
			)
			u.check(front == corner, key + " same levels at oblique and front angles")


func _sample_item(key: String) -> bool:
	return key.contains("/Crate_")


func _triangle_limits() -> Vector3i:
	return Vector3i(4100, 1450, 180)


func _source_props(path: String) -> Dictionary:
	var source: PackedScene = load(path)
	# Keep the source scene resident through its texture uploads. Only the
	# inherited cover resources survive in the comparison table below.
	await _finish_frames()
	var state: SceneState = source.get_state()
	var records: Dictionary = {}
	for i in state.get_node_count():
		var key: String = String(state.get_node_path(i)).trim_prefix("./")
		if not _sample_item(key):
			continue
		var fields: Dictionary = {}
		for j in state.get_node_property_count(i):
			fields[state.get_node_property_name(i, j)] = state.get_node_property_value(i, j)
		records[key] = fields
	return records


func _check_crate(part: MeshInstance3D, source: Dictionary, stop: Dictionary) -> void:
	var label := String(part.name)
	var old: BoxMesh = source[&"mesh"]
	var board: Mesh = part.mesh
	var size: int = roundi(old.size.y * 100.0)
	u.check(
			part.is_visible_in_tree() and part.is_in_group(&"scene_surface"),
			label + " staged surface"
	)
	u.check(part.transform.is_equal_approx(source[&"transform"]), label + " original transform")
	u.check(part.get_child_count() == 1 and part.get_script() == null, label + " no overlay")
	var body: StaticBody3D = part.get_node("Collision")
	var collision: CollisionShape3D = body.get_node("Shape")
	var shape := collision.shape as BoxShape3D
	u.check(
			body.collision_mask == 0 and not collision.disabled and shape == stop[&"shape"],
			label + " inherited stop"
	)
	u.check(shape.size.is_equal_approx(old.size), label + " full collider")
	u.check(board.get_aabb().is_equal_approx(old.get_aabb()), label + " original silhouette")
	u.check(
			board.resource_path == FITTINGS_ROOT + "YardCrate%d.tres" % size,
			label + " correct casting"
	)
	u.check(
			part.material_override.resource_path == FITTINGS_ROOT + "YardCrate.tres",
			label + " common material"
	)
	if _geometry.has(size):
		u.check(board == _geometry[size], label + " shares geometry")
	else:
		_geometry[size] = board
	var finish := part.material_override as ShaderMaterial
	var timber: StandardMaterial3D = source[&"material_override"]
	if finish == null:
		u.check(false, label + " missing finish")
		return
	u.check(finish.get_shader_parameter(&"oak") == timber.albedo_texture, "original oak")
	u.check(finish.get_shader_parameter(&"pores") == timber.normal_texture, "original pores")
	u.check(board.get_surface_count() == 1, label + " one surface")
	var data: Array = board.surface_get_arrays(0)
	var vertices: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = data[Mesh.ARRAY_NORMAL]
	var grades: PackedVector2Array = data[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = data[Mesh.ARRAY_INDEX]
	var valid: bool = vertices.size() > 0 and vertices.size() == normals.size()
	var width: float = float(size) / 100.0
	var half: float = width * 0.5
	var channels: Dictionary = {}
	for i in vertices.size():
		var v: Vector3 = vertices[i].abs()
		var uv: Vector2 = grades[i]
		var extent: float = maxf(v.x, maxf(v.y, v.z))
		valid = valid and extent <= half + 0.0001 and normals[i].is_normalized()
		valid = valid and absf(1.0 + 2.0 * fposmod(uv.x, 1.0) - width) < 0.0001
		channels[floori(uv.x)] = true
	u.check(valid, label + " geometry inside collision")
	u.check(channels.has_all([1, 2, 3, 4, 10, 14, 20, 25, 30]), label + " boards, rails and seal")
	u.check(indices.size() > 0 and indices.size() <= 4100 * 3, label + " near budget")


func _before_after(part: MeshInstance3D, source: Dictionary, label: String) -> void:
	var model: Mesh = part.mesh
	var coat: Material = part.material_override
	part.mesh = source[&"mesh"]
	part.material_override = source[&"material_override"]
	RenderingServer.force_draw(false)
	var base: Vector2i = _counts()
	var before: Image = root.get_texture().get_image()
	part.mesh = model
	part.material_override = coat
	RenderingServer.force_draw(false)
	var cost: Vector2i = _counts()
	var after: Image = root.get_texture().get_image()
	_keep(before, label + "_old")
	_keep(after, label)
	var changed: int = _changed_samples(before, after)
	u.check(cost.x == base.x, label + " no new submissions")
	u.check(
			cost.y > base.y and cost.y - base.y <= _triangle_limits().x,
			label + " near primitive budget"
	)
	u.check(changed > 130, label + " see physical change")
	u.data[label] = {
		"calls": [base.x, cost.x],
		"primitives": [base.y, cost.y],
		"samples": changed,
	}


func _changed_samples(before: Image, after: Image) -> int:
	var changed: int = 0
	for y in range(0, before.get_height(), 2):
		for x in range(0, before.get_width(), 2):
			var d: Color = after.get_pixel(x, y) - before.get_pixel(x, y)
			if absf(d.r) + absf(d.g) + absf(d.b) > 0.064:
				changed += 1
	return changed


func _cost_at_distance(
		camera: Camera3D,
		part: MeshInstance3D,
		source: Dictionary,
		side: Vector3,
		label: String
) -> Array[int]:
	var model: Mesh = part.mesh
	var coat: Material = part.material_override
	var old_draws: Array[int] = []
	var draws: Array[int] = []
	var costs: Array[int] = []
	for step: float in FAR_STEPS:
		await _sight(camera, part, side * step, Vector3.ZERO)
		# Whole-view draw counts include shadow passes. Charge the replacement
		# against its original box under exactly the same lighting and camera.
		part.hide()
		RenderingServer.force_draw(false)
		var base: Vector2i = _counts()
		part.mesh = source[&"mesh"]
		part.material_override = source[&"material_override"]
		part.show()
		RenderingServer.force_draw(false)
		var old: Vector2i = _counts() - base
		var before: Image
		if step == 5.0 or step == 9.0:
			before = root.get_texture().get_image()
		part.mesh = model
		part.material_override = coat
		RenderingServer.force_draw(false)
		var delta: Vector2i = _counts() - base
		old_draws.append(old.x)
		draws.append(delta.x)
		costs.append(delta.y)
		u.check(old.y == 12 and old.x > 0, label + " original box present at %s m" % step)
		if before != null:
			var after: Image = root.get_texture().get_image()
			var shot: String = label + "_range_%d" % roundi(step)
			_keep(after, shot)
			u.check(_changed_samples(before, after) > 36, shot + " unobstructed view")
	u.data[label + "_lod"] = {
		"metres": FAR_STEPS,
		"old_calls": old_draws,
		"calls": draws,
		"faces": costs,
	}
	var monotone: bool = true
	for i in costs.size():
		monotone = monotone and costs[i] > 0
		if i > 0:
			monotone = monotone and costs[i] <= costs[i - 1]
	u.check(draws == old_draws, label + " no extra submissions at any distance")
	u.check(monotone, label + " non-increasing primitive cost")
	var limits: Vector3i = _triangle_limits()
	u.check(costs[0] > limits.y and costs[-1] <= limits.z, label + " near and far levels")
	u.check(costs[2] > limits.z and costs[2] <= limits.y, label + " intermediate level")
	return costs
