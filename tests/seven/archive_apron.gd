extends "res://tests/seven/well_guides.gd"
## Run the carriage and well checks first, then inspect both walls of the
## lower Registry. The inherited test prints ARCHIVE_DRIVE_RESULT.

const APRON_VIEWS: Dictionary = {
	"arrival": [Vector3(6.549, -3.347, -5.714), Vector3(-0.301, -0.021, 0.954)],
	"threshold": [Vector3(6.599, -3.349, -5.851), Vector3(-0.321, 0.001, 0.947)],
	"guard": [Vector3(5.632, -3.338, -3.249), Vector3(-0.296, -0.019, 0.955)],
	"impact": [Vector3(4.505, -3.337, -0.201), Vector3(-0.288, -0.024, 0.958)],
	"joint": [Vector3(5.911, -3.361, -5.175), Vector3(1.0, 0.049, 0.025)],
	"portal": [Vector3(-1.867, -3.35, -2.342), Vector3(-0.946, -0.034, 0.323)],
	"reserve": [Vector3(-7.834, -3.356, 0.12), Vector3(-1.0, 0.092, -0.146)],
}

var _apron: Node3D
var _east: int
var _west: int


func _positions() -> void:
	await super._positions()
	if not u.failures.is_empty():
		return
	_apron = level.get_node_or_null(^"ArchiveVault/ArchiveApron")
	u.check(is_instance_valid(_apron), "two walls of the lower Registry")
	if not is_instance_valid(_apron):
		return
	u.check(_apron.get_child_count() == 2 and _apron.get_script() == null, "static supports")
	_east = _check_wall(_apron.get_node(^"Cable"), true)
	_west = _check_wall(_apron.get_node(^"Door"), false)
	u.check(_east > 0 and _west > 0 and _east + _west <= 6300, "combined wall cost")
	u.data["ArchiveApron"] = { "batches": 2, "cable": _east, "door": _west }
	if DisplayServer.get_name() == "headless":
		return
	var camera: Camera3D = player.camera
	var pose: Transform3D = camera.global_transform
	var fov: float = camera.fov
	paused = true
	camera.fov = 63.0
	for label: String in APRON_VIEWS:
		var view: Array = APRON_VIEWS[label]
		var eye: Vector3 = view[0]
		camera.look_at_from_position(eye, eye + view[1])
		camera.force_update_transform()
		camera.reset_physics_interpolation()
		await process_frame
		_wall_pair(camera, label)
	await _shaft_cull(camera)
	camera.global_transform = pose
	camera.reset_physics_interpolation()
	camera.fov = fov
	paused = false
	u.check(_apron.visible and camera.is_current(), "restored the live view")


func _check_wall(part: MeshInstance3D, east: bool) -> int:
	var label: String = part.name
	u.check(part.get_child_count() == 0 and part.get_script() == null, label + " static")
	u.check(part.gi_mode == GeometryInstance3D.GI_MODE_DISABLED, label + " no GI")
	u.check(part.visibility_range_end < 12 and part.visibility_range_end_margin > 1, "range")
	u.check(part.visibility_range_fade_mode == 0, label + " opaque")
	var finish: String = part.material_override.resource_path
	u.check(finish == "res://assets/client/greyline/fittings/Livery.tres", "shared finish")
	var arrays: Array = part.mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var tags: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var faces: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var geometry: bool = true
	var paint: bool = tags.size() == points.size()
	for i in points.size():
		var p: Vector3 = part.global_transform * points[i]
		if east:
			geometry = geometry and p.x >= 6.945 and p.x <= 7.0 and absf(p.z) < 6.97
			geometry = geometry and p.y > -3.61 and p.y < -2.91
		else:
			geometry = geometry and p.x >= -10 and p.x <= -9.945 and absf(p.z) < 1.85
			geometry = geometry and p.y > -5 and p.y < -1.14
		points[i] = p
	for uv: Vector2 in tags:
		paint = paint and uv.x >= 0 and uv.x <= 10 and uv.y > 0 and uv.y < 1.201
	u.check(geometry, label + " less than 55 mm off the wall")
	u.check(paint, label + " no signal colours")
	if not east:
		var clear: bool = true
		for i in range(0, faces.size(), 3):
			var bounds := AABB(points[faces[i]], Vector3.ZERO)
			bounds = bounds.expand(points[faces[i + 1]]).expand(points[faces[i + 2]])
			if bounds.position.y <= -1.5 and bounds.position.z <= 1.5 and bounds.end.z >= -1.5:
				clear = false
		u.check(clear, "three by three and a half metre reserve door stays clear")
	return _batch_cost(part)


func _wall_pair(camera: Camera3D, label: String) -> void:
	_apron.hide()
	RenderingServer.force_draw(false)
	var before: Vector2i = _counts()
	var off: Image = root.get_texture().get_image()
	_apron.show()
	RenderingServer.force_draw(false)
	var after: Vector2i = _counts()
	var on: Image = root.get_texture().get_image()
	var delta: Vector2i = after - before
	var expected: int = _west if label == "portal" or label == "reserve" else _east
	var one_side: bool = delta == Vector2i(1, expected)
	u.check(one_side or delta == Vector2i(2, _east + _west), label + " wall budget")
	var lights: Array = _lights_in_view(camera)
	u.check(lights[0] <= 32, label + " light limit")
	var changed: int = 0
	var central: int = 0
	for y in range(0, on.get_height(), 2):
		for x in range(0, on.get_width(), 2):
			var d: Color = off.get_pixel(x, y) - on.get_pixel(x, y)
			if absf(d.r) + absf(d.g) + absf(d.b) > 0.048:
				changed += 1
				if absi(2 * x - on.get_width()) < 40 and absi(2 * y - on.get_height()) < 50:
					central += 1
	u.check(changed > 24, label + " visible fittings")
	if label != "joint":
		u.check(central == 0, label + " clear reticle")
	u.data[label] = {
		"calls": [before.x, after.x],
		"primitives": [before.y, after.y],
		"lights": lights,
		"changed_samples": changed,
		"changed_centre": central,
	}
	if _photos:
		var path: String = u.out_dir.path_join(label)
		u.check(off.save_jpg(path + "_off.jpg", 0.94) == OK, label + " before")
		u.check(on.save_jpg(path + "_on.jpg", 0.94) == OK, label + " after")


func _shaft_cull(camera: Camera3D) -> void:
	var eye := Vector3(0.118, -1.774, 11.522)
	camera.look_at_from_position(eye, eye + Vector3.FORWARD)
	camera.force_update_transform()
	camera.reset_physics_interpolation()
	await process_frame
	_apron.hide()
	RenderingServer.force_draw(false)
	var before: Vector2i = _counts()
	_apron.show()
	RenderingServer.force_draw(false)
	var after: Vector2i = _counts()
	u.check(before == after, "both distant walls leave the lift budget untouched")
	u.data["shaft_cull"] = str(after - before)
