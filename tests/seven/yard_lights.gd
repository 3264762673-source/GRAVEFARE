extends "res://tests/seven/west_mouth.gd"
## Inspect the sorting office under the original lights and shadow mode.
## Pass images=on and optionally baseline=res://.../SortingOfficeBefore.tres
## from the earlier survey for an A/B comparison at each camera position.

const DISTRICT: String = "res://game/greyline/yard/"
const POSTS: Array[Vector2] = [
	Vector2(-4, 74),
	Vector2(10, 58),
	Vector2(-4, 40),
	Vector2(15, 30),
	Vector2(18, 8),
	Vector2(6, -14),
	Vector2(-6, -32),
	Vector2(26, -18),
	Vector2(-24, 20),
	Vector2(26, 44),
]
const VIEWS := {
	"W1": [Vector3(-24.15, 1.65, -22.5), Vector3(-30, 1.85, -23)],
	"Shoe": [Vector3(-28.67, 1.61, -18.68), Vector3(-29.77, 0.79, -18.02)],
	"Core": [Vector3(-27.21, 1.64, -17.82), Vector3(-29.72, 4.33, -18)],
	"Duct": [Vector3(28.13, 1.56, 54.69), Vector3(29.72, 2.37, 53)],
	"East": [Vector3(24.15, 1.61, 59.48), Vector3(29.79, 2.75, 55)],
	"Port": [Vector3(13, 1.63, -38.03), Vector3(14, 3.19, -43.7)],
	"Office": [Vector3(-7.56, 1.61, 74.4), Vector3(-7.51, 2.78, 79.88)],
	"Post": [Vector3(24.34, 1.59, -15.29), Vector3(26, 5.01, -18)],
	"Brim": [Vector3(-5.83, 1.65, 72.48), Vector3(-4, 5.01, 74)],
	"Base": [Vector3(9.11, 1.64, 59.19), Vector3(10, 0.67, 58)],
	"Row": [Vector3(-13.68, 1.61, -14.05), Vector3(-29.5, 4.28, -33)],
}


func _run() -> void:
	await _enter_phone()
	game.settings.can_save = false
	_photos = _arg("images", "off") == "on"
	var tier := StringName(_arg("tier", "medium"))
	game.graphics.apply(tier)
	await load("res://tests/seven/night_ticket.gd").open(game)
	if await _arrive(3):
		var loader: Node = level.get_node("LoadStager")
		for frame in 180:
			if loader.is_done():
				break
			await process_frame
		u.check(loader.is_done(), "all station fixtures revealed")
		u.data["chapter"] = game.field_chapter()
		u.data["tier"] = game.graphics.tier
		u.check(game.graphics.tier == tier, "requested quality")
		_inspect_route()
		_closed("west inspection")
		var unit: MeshInstance3D = level.get_node("NightStation/SortingOffice")
		_frames(unit)
		if DisplayServer.get_name() != "headless":
			await _compare_lamps(unit)
		_closed("inspection complete")
		game.open_main_menu()
		await u.frames(5)
	u.finish("YARD_LIGHTS_RESULT")


func _frames(unit: MeshInstance3D) -> void:
	var model := unit.mesh as ArrayMesh
	var iron := unit.material_override as ShaderMaterial
	var buildings: MeshInstance3D = level.get_node("NightStation/FreightCity")
	u.check(unit.is_visible_in_tree(), "sorting office is in view")
	u.check(unit.global_transform.is_equal_approx(Transform3D.IDENTITY), "world survey")
	u.check(
			iron == buildings.material_override
			and iron.shader.resource_path == DISTRICT + "ironhouse.gdshader",
			"common iron"
	)
	u.check(model.resource_path == DISTRICT + "SortingOffice.tres", "existing sorting office")
	u.check(
			model.get_surface_count() == 1 and unit.cast_shadow == 1,
			"original surface and shadow mode"
	)
	var data: Array = model.surface_get_arrays(0)
	var points: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = data[Mesh.ARRAY_TEX_UV]
	var faces: PackedInt32Array = data[Mesh.ARRAY_INDEX]
	u.check(points.size() < 17000 and faces.size() <= 8600 * 3, "mobile budget")
	var chambers: Dictionary = {}
	var shades: Dictionary = {}
	var valid: bool = true
	for i in uv.size():
		var coat: Vector2 = uv[i]
		if coat.y != 2.0 or coat.x != floorf(coat.x):
			continue
		var center: Vector3 = (points[i] + points[i + 2]) * 0.5
		var axis := Vector2i(roundi(center.x), roundi(center.z))
		if coat.x == 10.0:
			var screened: bool = center.z > 79 and absf(center.x) < 16.5
			var pitch: float = 0.352 if screened else 0.531
			var offset: float = center.y - (3.17 if screened else 4.33)
			valid = valid and absf(offset) <= pitch + 0.001
			valid = valid and (absf(center.x) > 29.7 or center.z > 79.7 or center.z < -43.7)
			if screened:
				valid = valid and center.z > 79.922 and center.y < 3.53
			var band: int = roundi(offset / pitch) + 1
			chambers[axis] = int(chambers.get(axis, 0)) | (1 << band)
		elif coat.x == 8.0:
			valid = valid and absf(center.y - 5.038) < 0.001
			shades[axis] = int(shades.get(axis, 0)) + 1
		else:
			valid = false
	u.check(valid and chambers.size() == 30 and shades.size() == 10, "wall and canopy optics")
	for key: Vector2i in chambers:
		u.check(chambers[key] == 7, "three recessed cells %s" % str(key))
	for i in POSTS.size():
		var post: Node3D = level.get_node("Lights/Flood_%d" % i)
		var light: OmniLight3D = post.get_node("Light")
		var head: MeshInstance3D = post.get_node("Head")
		var p: Vector2 = POSTS[i]
		u.check(post.global_position == Vector3(p.x, 0, p.y), "original lamp %d" % i)
		u.check(
				shades.get(Vector2i(p), 0) == 4 and head.is_visible_in_tree(),
				"four facets around live head %d" % i
		)
		u.check(
				light.position.is_equal_approx(Vector3(0, 4.8, 0)) and light.distance_fade_enabled,
				"fading flood %d" % i
		)
	u.data["geometry"] = [points.size(), faces.size(), chambers.size(), shades.size()]


func _compare_lamps(unit: MeshInstance3D) -> void:
	var model: Mesh = unit.mesh
	var path: String = _arg("baseline", "")
	var old: Mesh
	if not path.is_empty():
		old = load(path) as ArrayMesh
		u.check(old != null and old != model, "independent survey")
		if old != null:
			u.check(old.surface_get_array_index_len(0) == 5872 * 3, "prior office")
			u.check(
					model.get_aabb().position.distance_to(old.get_aabb().position) < 0.005,
					"same footprint"
			)
			u.check(model.get_aabb().end.distance_to(old.get_aabb().end) < 0.005, "same crown")
	var camera: Camera3D = player.camera
	var origin: Transform3D = camera.global_transform
	var fov: float = camera.fov
	game._set_gameplay_hud_visible(false)
	paused = true
	camera.fov = 57.0
	var seen: int = 0
	for label: String in VIEWS:
		camera.look_at_from_position(VIEWS[label][0], VIEWS[label][1])
		camera.force_update_transform()
		camera.reset_physics_interpolation()
		await process_frame
		if _take_pair(unit, old, camera, label):
			seen += 1
	u.check(seen >= 7, "fixtures visible from the track")
	camera.global_transform = origin
	camera.fov = fov
	camera.reset_physics_interpolation()
	paused = false
	game._set_gameplay_hud_visible(true)
	await u.frames(5)
	u.check(unit.mesh == model and pad.visible and not paused, "restore live view")


func _take_pair(unit: MeshInstance3D, old: Mesh, camera: Camera3D, label: String) -> bool:
	var current: Mesh = unit.mesh
	var pair: Array[Image] = []
	var cost: Array[Vector2i] = []
	unit.hide()
	RenderingServer.force_draw(false)
	var none: Vector2i = _read_meter()
	unit.show()
	for mesh: Mesh in [old, current]:
		if mesh == null:
			unit.hide()
		else:
			unit.mesh = mesh
			unit.show()
		RenderingServer.force_draw(false)
		cost.append(_read_meter() - none)
		pair.append(root.get_texture().get_image())
	if _photos:
		var file: String = u.out_dir.path_join(label)
		var suffix: String = "_old.jpg" if old else "_off.jpg"
		u.check(pair[0].save_jpg(file + suffix, 0.96) == OK, label + " prior")
		u.check(pair[1].save_jpg(file + ".jpg", 0.96) == OK, label + " new")
	var changed: int = 0
	var delta: float = 0.0
	for y in range(0, pair[0].get_height(), 2):
		for x in range(0, pair[0].get_width(), 2):
			var d: Color = pair[1].get_pixel(x, y) - pair[0].get_pixel(x, y)
			delta += d.get_luminance()
			if absf(d.r) + absf(d.g) + absf(d.b) > 0.058:
				changed += 1
	delta *= 4.0 / (pair[0].get_width() * pair[0].get_height())
	u.check(
			cost[1].x >= 1 and cost[1].y * 3 == current.surface_get_array_index_len(0),
			label + " geometry"
	)
	if old:
		u.check(cost[0].x == cost[1].x, label + " same draws")
		u.check(absf(delta) < 0.025, label + " preserve exposure")
	u.data[label] = { "cost": str(cost), "shift": delta, "pixels": changed }
	if label == "Core":
		_glare(camera, pair)
	return changed > 65


func _glare(camera: Camera3D, pair: Array[Image]) -> void:
	var cells: Array[float] = []
	for image: Image in pair:
		var peak: float = 0.0
		var mean: float = 0.0
		var scale: Vector2 = Vector2(image.get_size()) / root.get_visible_rect().size
		var frame := Rect2i(Vector2i.ZERO, image.get_size())
		var samples: int = 0
		for i in range(-1, 2):
			for step in range(-3, 4):
				var p := Vector3(-29.72, 4.33 + i * 0.531 + step * 0.055, -18)
				var at := Vector2i(camera.unproject_position(p) * scale)
				if not frame.has_point(at):
					continue
				samples += 1
				var sample: Color = image.get_pixelv(at)
				peak = maxf(peak, sample.r)
				mean += sample.get_luminance()
		u.check(samples == 21, "all three amber cells in frame")
		cells.append(mean / 21.0)
		cells.append(peak)
	u.data["amber"] = cells
	u.check(cells[2] > 0.16 and cells[3] < 0.98, "visible warm cells without clipping")


func _read_meter() -> Vector2i:
	var mode: int = Viewport.RENDER_INFO_TYPE_VISIBLE
	return Vector2i(
			root.get_render_info(mode, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME),
			root.get_render_info(mode, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)
	)
