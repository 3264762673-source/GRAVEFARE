extends "res://tests/seven/switch_camera.gd"
## Inspect the Dead Letter Yard at street height and during the live S2 lift.
## Optionally supply baseline=res://tmp/.../FreightCityBefore.tres exported
## from revision 99f54263. shots=on saves both sides and the real touch take.

const DISTRICT: String = "res://game/greyline/yard/"
const ROOFS: Dictionary = {
	"Points": [Vector3(11.56, 1.65, -13.45), Vector3(-12, 9, 7)],
	"South": [Vector3(-3.65, 1.65, 46.42), Vector3(-5, 14, 87)],
	"Upper": [Vector3(7, 3.35, 34), Vector3(-42, 15, 34)],
	"West": [Vector3(-11, 1.58, 8), Vector3(-42, 14, 24)],
	"East": [Vector3(19.24, 1.67, -16), Vector3(41, 13, -22)],
	"North": [Vector3(7, 1.65, 0), Vector3(5, 17, -73)],
	"Depot": [Vector3(-4, 1.63, 59), Vector3(-11, 13, 93)],
	"Aisle": [Vector3(0, 1.55, 69), Vector3(0, 8, -19)],
}


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Use a rendered viewport for the freight skyline")
		quit(2)
		return
	_guard_segment = &"s2"
	await _exercise(3, { "post": VIEWS["post"] }, "FREIGHT_CITY_RESULT")


func _arrive(station: int) -> bool:
	var tier := StringName(_arg("tier", "medium"))
	game.graphics.apply(tier)
	var live: bool = await super._arrive(station)
	u.data["tier"] = game.graphics.tier
	u.check(game.graphics.tier == tier, "requested quality")
	return live


func _scan_room() -> void:
	await super._scan_room()
	var city: MeshInstance3D = level.get_node("NightStation/FreightCity")
	var model := city.mesh as ArrayMesh
	var skin := city.material_override as ShaderMaterial
	u.check(city.is_visible_in_tree() and not level.get_node("Backdrop").visible, "single backdrop")
	u.check(city.global_transform.is_equal_approx(Transform3D.IDENTITY), "survey coordinates")
	u.check(city.cast_shadow == 0 and city.gi_mode == 0, "no shadow or GI pass")
	u.check(model.resource_path == DISTRICT + "FreightCity.tres", "new station resource")
	u.check(skin.shader.resource_path == DISTRICT + "ironhouse.gdshader", "night palette")
	u.check(model.get_surface_count() == 1, "single opaque surface")
	var count: int = model.surface_get_array_index_len(0)
	u.check(count > 0 and count <= 11628 * 3, "original index budget")
	u.check(model.surface_get_array_len(0) <= 23116, "original vertex budget")
	_check_yard(model)
	var path: String = _arg("baseline", "")
	var reference: ArrayMesh
	if not path.is_empty():
		reference = load(path) as ArrayMesh
		u.check(reference != null and reference != model, "independent reference")
		if reference != null:
			var bounds: AABB = model.get_aabb()
			u.check(
					bounds.position.distance_to(reference.get_aabb().position) < 0.005,
					"street limits"
			)
			u.check(bounds.end.distance_to(reference.get_aabb().end) < 0.005, "same skyline height")
			u.check(reference.surface_get_array_index_len(0) == 11628 * 3, "original city")
	var camera: Camera3D = player.camera
	var pose: Transform3D = camera.global_transform
	var fov: float = camera.fov
	var reads: int = 0
	game._set_gameplay_hud_visible(false)
	paused = true
	camera.fov = 60.0
	for label: String in ROOFS:
		camera.look_at_from_position(ROOFS[label][0], ROOFS[label][1])
		camera.force_update_transform()
		camera.reset_physics_interpolation()
		await process_frame
		if _compare_streets(city, reference, label):
			reads += 1
	u.check(reads >= 5, "district reads from the yard")
	camera.global_transform = pose
	camera.fov = fov
	camera.reset_physics_interpolation()
	paused = false
	game._set_gameplay_hud_visible(true)
	await u.frames(5)
	u.check(camera.is_current() and pad.visible and not paused, "restore actual touch")
	u.check(city.mesh == model and city.material_override == skin, "restore live buildings")


func _check_yard(model: ArrayMesh) -> void:
	var data: Array = model.surface_get_arrays(0)
	var points: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var faces: PackedInt32Array = data[Mesh.ARRAY_INDEX]
	var uv: PackedVector2Array = data[Mesh.ARRAY_TEX_UV]
	var windows: int = 0
	var old_streets: bool = true
	for coord: Vector2 in uv:
		if coord.y == 2.0 and (coord.x == 10.0 or coord.x == 11.0):
			windows += 1
	# A long span can intersect the yard even with all three vertices outside.
	for i in range(0, faces.size(), 3):
		var a: Vector3 = points[faces[i]]
		var b: Vector3 = points[faces[i + 1]]
		var c: Vector3 = points[faces[i + 2]]
		var lo: Vector3 = a.min(b).min(c)
		var hi: Vector3 = a.max(b).max(c)
		if not (hi.x < -38 or lo.x > 38 or hi.z < -65 or lo.z > 84):
			old_streets = false
			break
	u.check(old_streets, "every face outside combat and camera envelope")
	u.check(windows > 371 and windows <= 441, "limited end-wall and rear lighting")
	u.data["district"] = { "recesses": windows, "vertices": points.size(), "indices": faces.size() }


func _compare_streets(city: MeshInstance3D, reference: ArrayMesh, label: String) -> bool:
	var model := city.mesh as ArrayMesh
	var revision: bool = reference != null
	if revision:
		city.mesh = reference
	else:
		city.hide()
	RenderingServer.force_draw(false)
	var base: Vector2i = _district_cost()
	var before: Image = root.get_texture().get_image()
	city.mesh = model
	city.show()
	RenderingServer.force_draw(false)
	var cost: Vector2i = _district_cost()
	var after: Image = root.get_texture().get_image()
	if _photos:
		var suffix: String = "_old" if revision else "_off"
		var path: String = u.out_dir.path_join(label)
		u.check(before.save_jpg(path + suffix + ".jpg", 0.96) == OK, label + " baseline")
		u.check(after.save_jpg(path + ".jpg", 0.96) == OK, label + " new view")
	var samples: int = 0
	var shift: float = 0.0
	for y in range(0, after.get_height(), 2):
		for x in range(0, after.get_width(), 2):
			var change: Color = after.get_pixel(x, y) - before.get_pixel(x, y)
			if absf(change.r) + absf(change.g) + absf(change.b) > 0.056:
				samples += 1
			shift += change.get_luminance()
	shift *= 4.0 / (after.get_width() * after.get_height())
	u.check(cost.x - base.x == (0 if revision else 1), label + " one city call")
	var old_count: int = reference.surface_get_array_index_len(0) if revision else 0
	var count: int = model.surface_get_array_index_len(0)
	u.check((cost.y - base.y) * 3 == count - old_count, label + " submitted triangles")
	if revision:
		u.check(absf(shift) < 0.015, label + " retain exposure")
	u.data[label] = {
		"calls": [base.x, cost.x],
		"primitives": [base.y, cost.y],
		"samples": samples,
		"light_shift": shift,
	}
	return samples > 100


func _district_cost() -> Vector2i:
	var mode: int = Viewport.RENDER_INFO_TYPE_VISIBLE
	return Vector2i(
			root.get_render_info(mode, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME),
			root.get_render_info(mode, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)
	)
