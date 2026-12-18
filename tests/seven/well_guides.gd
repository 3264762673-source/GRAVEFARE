extends "res://tests/seven/archive_drive.gd"
## The drive fixture exercises the real rack and carriage. This adds the
## approach and two stations of the return trip, in the same phone viewport.
## The final marker is the inherited ARCHIVE_DRIVE_RESULT.

const WELL_VIEWS: Dictionary = {
	"advance": [Vector3(2.3728, -3.365, 5.6729), Vector3(-0.2518, -0.0249, 0.9675)],
	"west": [Vector3(-0.541, -3.348, 11.418), Vector3(-0.944, 0.456, 0.023)],
	"board": [Vector3(0.1181, -3.135, 11.5218), Vector3(-0.5536, 0.0, 0.8328)],
	"east": [Vector3(-0.008, -3.135, 11.522), Vector3(0.657, 0.073, 0.927)],
	"shaft": [Vector3(0.1182, -1.7737, 11.5219), Vector3(-0.6117, 0.1892, -0.7681)],
	"guide": [Vector3(0.92, -1.7737, 11.49), Vector3(1.0, -0.204, 0.16)],
	"crown": [Vector3(0.067, -1.76, 11.33), Vector3(0.0, 0.136, -1.0)],
}

var _trim: Node3D
var _triangles: int


func _positions() -> void:
	game.graphics.apply(StringName(_arg("tier", "medium")))
	u.data["tier"] = game.graphics.tier
	u.data["viewport"] = str(root.size)
	await super._positions()
	_trim = level.get_node_or_null(^"ArchiveVault/WellGuides")
	u.check(is_instance_valid(_trim), "well fittings present")
	if not is_instance_valid(_trim):
		return
	_check_guides()
	if DisplayServer.get_name() == "headless":
		return
	_car.snap_open()
	await u.frames(4)
	await _station(["advance", "west"])
	_car.move_to_closed(1.65)
	var captures: int = 0
	for index in 170:
		await process_frame
		if _car.global_position.y < (-4.786 if captures == 0 else -3.424):
			continue
		await RenderingServer.frame_post_draw
		u.check(_aligned(), "register gears and glass travel")
		if captures == 0:
			await _station(["board", "east"])
		else:
			await _station(["shaft", "guide", "crown"])
		captures += 1
		if captures == 2:
			break
	u.check(captures == 2, "two stations")
	_car.snap_closed()
	await u.frames(3)
	u.check(_aligned(), "upper landing")


func _check_guides() -> void:
	var rails: MeshInstance3D = _trim.get_node(^"Rails")
	u.check(_trim.get_child_count() == 1 and _trim.get_script() == null, "one static batch")
	u.check(rails.get_child_count() == 0 and rails.get_script() == null, "no extra nodes")
	u.check(rails.gi_mode == GeometryInstance3D.GI_MODE_DISABLED, "no GI")
	u.check(rails.visibility_range_end < 12 and rails.visibility_range_end_margin > 1, "cull")
	u.check(rails.visibility_range_fade_mode == 0, "opaque")
	var livery: String = rails.material_override.resource_path
	u.check(livery == "res://assets/client/greyline/fittings/Livery.tres", "shared finish")
	_triangles = _batch_cost(rails)
	u.check(_triangles > 0 and _triangles <= 9500, "well hardware budget")
	var arrays: Array = rails.mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var tags: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var faces: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var regions: PackedByteArray
	var zone_counts: Array[int] = [0, 0, 0, 0]
	var clear: bool = true
	for point: Vector3 in points:
		regions.append(_band(rails.global_transform * point))
	for i in range(0, faces.size(), 3):
		var region: int = regions[faces[i]]
		zone_counts[region] += 1
		clear = clear and region == regions[faces[i + 1]] and region == regions[faces[i + 2]]
	u.check(clear and zone_counts[0] == 0, "no triangle crosses the gate or the cabin sweep")
	u.check(zone_counts[1] == zone_counts[2] and zone_counts[1] > 0, "balanced rails")
	u.check(zone_counts[3] > 0, "folded return above the gate")
	var unlit: bool = tags.size() == points.size()
	for uv: Vector2 in tags:
		unlit = unlit and uv.x <= 10 and uv.x >= 0 and uv.y > 0 and uv.y <= 1.201
	u.check(unlit, "non-emissive plates")
	u.data["WellGuides"] = {
		"triangles": _triangles,
		"batches": 1,
		"per_wall": zone_counts[1],
		"crown": zone_counts[3],
	}


func _band(p: Vector3) -> int:
	if p.z > 9.9459 and p.z < 10.051 and p.y > -2.08 and p.y < -1.22 and absf(p.x) < 2.38:
		return 3
	if p.z > 10.59 and p.z < 12.61 and p.y > -3.9 and p.y < -0.43:
		if absf(p.x) > 2.08 and absf(p.x) < 2.401:
			return 1 if p.x < 0 else 2
	return 0


func _station(labels: Array[String]) -> void:
	var camera: Camera3D = player.camera
	var pose: Transform3D = camera.global_transform
	var fov: float = camera.fov
	paused = true
	camera.fov = 63.0
	for label: String in labels:
		var view: Array = WELL_VIEWS[label]
		var eye: Vector3 = view[0]
		camera.look_at_from_position(eye, eye + view[1])
		camera.force_update_transform()
		camera.reset_physics_interpolation()
		await process_frame
		_pair(camera, label)
	camera.global_transform = pose
	camera.reset_physics_interpolation()
	camera.fov = fov
	paused = false


func _pair(camera: Camera3D, label: String) -> void:
	_trim.hide()
	RenderingServer.force_draw(false)
	var before: Vector2i = _counts()
	var off: Image = root.get_texture().get_image()
	_trim.show()
	RenderingServer.force_draw(false)
	var after: Vector2i = _counts()
	var on: Image = root.get_texture().get_image()
	u.check(after - before == Vector2i(1, _triangles), label + " single opaque draw")
	var lights: Array = _lights_in_view(camera)
	u.check(lights[0] <= 32, label + " light limit")
	var changed: int = 0
	for y in range(0, on.get_height(), 2):
		for x in range(0, on.get_width(), 2):
			var d: Color = off.get_pixel(x, y) - on.get_pixel(x, y)
			if absf(d.r) + absf(d.g) + absf(d.b) > 0.048:
				changed += 1
	u.check(changed > 40, label + " visible hardware")
	u.data[label] = {
		"calls": [before.x, after.x],
		"primitives": [before.y, after.y],
		"lights": lights,
		"changed_samples": changed,
		"car": _car.global_position.y,
	}
	if _photos:
		var path: String = u.out_dir.path_join(label)
		u.check(off.save_jpg(path + "_off.jpg", 0.94) == OK, label + " before")
		u.check(on.save_jpg(path + "_on.jpg", 0.94) == OK, label + " after")


func _counts() -> Vector2i:
	var mode: int = Viewport.RENDER_INFO_TYPE_VISIBLE
	return Vector2i(
			root.get_render_info(mode, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME),
			root.get_render_info(mode, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)
	)
