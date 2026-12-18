extends "res://tests/seven/draft_guard.gd"
## Inspect each bay at the narrow end of the platform. The same live gate
## signal is photographed with and without the group of seven columns.

const COLUMN_Z: Array[float] = [-18.0, -11.0, -1.0, 4.0, 9.0, 19.0, 24.0]
const COLUMN_VIEWS: Dictionary = {
	"Corner": [Vector3(16.46, 1.57, -14.26), Vector3(21.71, 2.16, -18.02)],
	"Shoe": [Vector3(20.42, 1.18, -11.33), Vector3(21.45, 1.08, -11.00)],
	"Stem": [Vector3(20.81, 1.77, -0.87), Vector3(21.81, 2.04, -1.03)],
	"Bracket": [Vector3(20.28, 2.11, 4.83), Vector3(21.72, 3.55, 4.10)],
	"Transom": [Vector3(18.34, 2.59, 4.91), Vector3(21.53, 5.75, 4.03)],
	"Foot": [Vector3(20.33, 0.86, 9.72), Vector3(21.93, 0.53, 9.05)],
	"Drain": [Vector3(19.9, 1.70, 17.37), Vector3(21.76, 1.47, 19.20)],
	"Gable": [Vector3(17.78, 1.65, 22.72), Vector3(21.73, 2.54, 24.4)],
	"Bays": [Vector3(13.71, 1.46, 2.36), Vector3(16.67, 1.46, 4.17)],
	"Away": [Vector3(2.61, 2.91, -41.8), Vector3(0, 3.15, -62.01)],
}

var _columns: MultiMeshInstance3D


func _run() -> void:
	u = Util.new(self)
	if DisplayServer.get_name() == "headless" or u.out_dir.is_empty():
		push_error("A rendered viewport and CHECK_OUT are required")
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
	u.check(not game.boot_loading(), "boot completed")
	if not game.boot_loading():
		var low: bool = _grade == &"low"
		var width: int = _arg("width", "640" if low else "844").to_int()
		var height: int = _arg("height", "360" if low else "390").to_int()
		root.size = Vector2i(width, height)
		u.data["viewport"] = str(root.size)
		game.settings.can_save = false
		game.graphics.apply(_grade)
		u.data["tier"] = _grade
		await load("res://tests/seven/night_ticket.gd").open(game)
		await game.start_induction(5)
		level = game.level
		u.check(game.field_chapter() == 5, "dawn loaded")
		if game.field_chapter() == 5:
			await _inspect_exterior()
		game.open_main_menu()
		for i in 5:
			await RenderingServer.frame_post_draw
			await process_frame
	u.finish("DRAFT_COLUMN_RESULT")


func _inspect_guard(camera: Camera3D, key: String, sibling: String, z: float) -> void:
	var gate: Node3D = level.get_node("Gates/" + key)
	var other: MeshInstance3D = level.get_node("Gates/" + sibling + "/Lamp")
	var light: MeshInstance3D = gate.get_node("Lamp")
	_register_guard(gate)
	if z < 0:
		_columns = level.get_node_or_null("Gates/DraftColumns")
		u.check(is_instance_valid(_columns), "column group mounted")
		if is_instance_valid(_columns):
			_check_fit()
			await _range_sweep(camera)
			for label: String in COLUMN_VIEWS:
				await _sight(camera, level, COLUMN_VIEWS[label][0], COLUMN_VIEWS[label][1])
				_capture_column(label, camera)
	if not is_instance_valid(_columns):
		return
	mission._send_gate(&"lever", "../Gates/" + key, 1, &"elite", 0.0)
	u.check(_lamp_gain(light) == 4.0 and _lamp_gain(other) == 1.0, key + " one red warning")
	await _sight(camera, level, Vector3(14.11, 1.55, z - 0.08), Vector3(22, 2.28, z))
	_capture_column(key, camera, light)
	mission._reset_gates()
	u.check(_lamp_gain(light) == 1.0, key + " warning resets")


func _check_fit() -> void:
	var hall: MultiMeshInstance3D = level.get_node("SignalHouse/PowerHall")
	var wing: Node3D = level.get_node("PressureHouse")
	var batch: MultiMesh = _columns.multimesh
	var mesh: Mesh = batch.mesh
	u.check(_columns.is_visible_in_tree() and _columns.is_in_group(&"scene_surface"), "staged")
	u.check(_columns.get_child_count() == 0 and _columns.cast_shadow == 0, "static casing")
	u.check(_columns.gi_mode == 0 and _columns.visibility_range_end == 0.0, "full approach")
	u.check(
			_columns.material_override.resource_path == FITTINGS_ROOT + "Livery.tres",
			"shared paint"
	)
	u.check(mesh.resource_path == FITTINGS_ROOT + "DraftColumn.tres", "fitted mesh")
	u.check(batch.instance_count == COLUMN_Z.size(), "one shared column per shaft")
	u.check(
			mesh.get_surface_count() == 1 and mesh.surface_get_array_index_len(0) <= 1140,
			"one surface"
	)
	var original: MultiMesh = hall.multimesh
	var stock: AABB = original.mesh.get_aabb()
	for i in batch.instance_count:
		var post: Transform3D = _columns.global_transform * batch.get_instance_transform(i)
		u.check(post.origin.is_equal_approx(Vector3(22, 0, COLUMN_Z[i])), "station %s" % i)
		u.check(post.basis.z.is_equal_approx(Vector3.LEFT), "faces platform %s" % i)
		var cover: AABB = post * mesh.get_aabb()
		u.check(cover.position.x > 21.34 and absf(cover.position.y) < 0.003, "toe seated %s" % i)
		for j in range(1, 6):
			var index: int = 62 + i * 12 + j
			var base: Transform3D = hall.global_transform * original.get_instance_transform(index)
			u.check(cover.encloses(base * stock), "copper and keeper %s" % index)
		var clear: bool = true
		for part: MultiMeshInstance3D in wing.get_children():
			var casts: MultiMesh = part.multimesh
			for k in casts.instance_count:
				var pose: Transform3D = part.global_transform * casts.get_instance_transform(k)
				var panel: AABB = pose * casts.mesh.get_aabb()
				clear = clear and not cover.grow(0.021).intersects(panel)
		u.check(clear, "independent pressure drive %s" % i)
		for z: float in [-6.0, 14.0]:
			u.check(cover.end.z < z - 4.5 or cover.position.z > z + 4.5, "gate clear %s" % i)


func _range_sweep(camera: Camera3D) -> void:
	var faces: Array[int] = []
	var aim := Vector3(21.65, 1.64, 4.0)
	for metres: float in [2.8, 13.8, 37.0]:
		await _sight(camera, level, aim + Vector3.LEFT * metres, aim)
		RenderingServer.force_draw(false)
		_columns.hide()
		RenderingServer.force_draw(false)
		var off: Vector2i = _counts()
		_columns.show()
		RenderingServer.force_draw(false)
		var extra: Vector2i = _counts() - off
		# Compatibility reports one index buffer for a MultiMesh. Charge
		# its submitted detail against every instance in the shared draw.
		faces.append(extra.y * _columns.multimesh.instance_count)
		u.check(extra.x == 1 and extra.y > 0, "single draw at %s m" % metres)
	u.check(faces[0] >= faces[1] and faces[1] >= faces[2], "decreasing detail")
	if root.size.y <= 420:
		u.check(faces[0] > faces[1] and faces[1] > faces[2], "three phone detail levels")
		u.check(faces[0] <= 2660 and faces[1] <= 770 and faces[2] <= 315, "phone budgets")
	u.data["columns"] = faces


func _capture_column(label: String, camera: Camera3D, light: MeshInstance3D = null) -> void:
	RenderingServer.force_draw(false)
	_columns.hide()
	RenderingServer.force_draw(false)
	var off: Vector2i = _counts()
	var before: Image = root.get_texture().get_image()
	_columns.show()
	RenderingServer.force_draw(false)
	var extra: Vector2i = _counts() - off
	var faces: int = extra.y * _columns.multimesh.instance_count
	var after: Image = root.get_texture().get_image()
	var moved: int = 0
	var old_luma: float = 0.0
	var new_luma: float = 0.0
	for y in range(0, after.get_height(), 2):
		for x in range(0, after.get_width(), 2):
			var old: Color = before.get_pixel(x, y)
			var now: Color = after.get_pixel(x, y)
			var diff: Color = old - now
			if absf(diff.r) + absf(diff.g) + absf(diff.b) > 0.047:
				moved += 1
				old_luma += old.get_luminance()
				new_luma += now.get_luminance()
	if label == "Away":
		u.check(extra == Vector2i.ZERO and moved < 4, "fully culled past the platform")
	else:
		u.check(moved > 180, label + " visible column")
		u.check(extra.x == 1 and faces <= 2660, label + " single shared batch")
		u.check(new_luma / maxi(moved, 1) > 0.065, label + " relief readable")
	var lit: int = 0
	if is_instance_valid(light):
		lit = _hot_area(camera, after, light)
		u.check(
				lit >= 12 and lit == _hot_area(camera, before, light),
				label + " unobstructed red cells"
		)
	u.data[label] = {
		"calls": extra.x,
		"faces": faces,
		"red": lit,
		"changed": moved,
		"luma": [old_luma / maxi(moved, 1), new_luma / maxi(moved, 1)],
	}
	_keep(before, label + "_old")
	_keep(after, label)
