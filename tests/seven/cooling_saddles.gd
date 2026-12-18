extends "res://tests/seven/works_fittings.gd"
## The Works fixture owns the real Foundry handover and the final
## WORKS_FITTINGS_RESULT marker. Exercise the cooling passage in both
## directions and check the existing lamps, chevrons and doorway cull.

const PIPE_VIEWS: Dictionary = {
	"passage": [Vector3(-2.24, 1.67, 37.28), Vector3(-2.23, 1.81, 17.91)],
	"arrows": [Vector3(-2.94, 1.66, 37.35), Vector3(-2.25, 0.86, 33.7)],
	"cold": [Vector3(-2.77, 1.67, 31.62), Vector3(-1.36, 2.37, 29.67)],
	"feed": [Vector3(-2.38, 1.697, 26.137), Vector3(-1.15, 1.657, 25.77)],
	"west": [Vector3(-4.441, 1.69, 23.113), Vector3(-5.726, 1.318, 21.015)],
	"pipework": [Vector3(-4.737, 1.62, 17.919), Vector3(-5.514, 1.423, 17.088)],
	"filament": [Vector3(-3.316, 1.62, 19.66), Vector3(-5.106, 2.447, 17.237)],
	"rafters": [Vector3(-3.8, 1.672, 16.542), Vector3(-3.03, 3.154, 13.727)],
	"southbound": [Vector3(-4.74, 1.67, 14.897), Vector3(-3.71, 2.33, 20.61)],
	"steam": [Vector3(-2.267, 1.649, 8.604), Vector3(-2.741, 1.669, 20.617)],
}


func _inspect_works() -> void:
	await super._inspect_works()
	var camera: Camera3D = game.player.camera
	var tunnel: Node3D = level.get_node("PressureHall/Tunnel")
	var gear: Node3D = tunnel.get_node_or_null("CoolingSaddles")
	u.check(is_instance_valid(gear) and camera.is_current(), "cooling passage staged")
	if not is_instance_valid(gear) or not camera.is_current():
		return
	var original: Transform3D = camera.global_transform
	paused = true
	_last = null
	_check_supports(tunnel, gear)
	for label: String in PIPE_VIEWS:
		var view: Array = PIPE_VIEWS[label]
		camera.look_at_from_position(view[0], view[1])
		await _pair(gear, camera, label)
		if label == "arrows":
			_check_arrows(gear, camera)
		if label == "filament":
			_check_lamp(gear, camera)
	await _check_range(gear, camera)
	camera.global_transform = original
	camera.reset_physics_interpolation()
	_last = null
	paused = false
	u.check(gear.visible and camera.is_current(), "foundry camera restored")


func _check_supports(tunnel: Node3D, gear: Node3D) -> void:
	u.check(gear.get_child_count() == 2 and gear.get_script() == null, "two static batches")
	var ribs: MultiMeshInstance3D = level.get_node("WorksIron/TunnelRibs")
	var count: int = 0
	var shared: MultiMesh
	for part: MultiMeshInstance3D in gear.get_children():
		u.check(part.get_child_count() == 0 and part.get_script() == null, "static prop")
		u.check(part.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "no shadow")
		u.check(part.gi_mode == GeometryInstance3D.GI_MODE_DISABLED, "no GI")
		u.check(part.material_override.resource_path == FITTINGS_ROOT + "Livery.tres", "enamel")
		u.check(part.visibility_range_end < 13 and part.visibility_range_end_margin > 1, "range")
		u.check(part.visibility_range_fade_mode == 0, "opaque")
		var bank: MultiMesh = part.multimesh
		if shared == null:
			shared = bank
		u.check(bank == shared and bank.instance_count == 3, "shared hardware")
		for index in bank.instance_count:
			var post: Transform3D = part.global_transform * bank.get_instance_transform(index)
			var rib: Transform3D = (
					ribs.global_transform
					* ribs.multimesh.get_instance_transform(count)
			)
			u.check(post.is_equal_approx(rib), "attached to existing truss")
			var bounds: AABB = post * bank.mesh.get_aabb()
			u.check(bounds.position.z > 10 and bounds.end.z < 38, "doorways clear")
			count += 1
	var mesh: Mesh = shared.mesh
	var arrays: Array = mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var tags: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var clear: bool = not points.is_empty() and tags.size() == points.size()
	for point: Vector3 in points:
		if point.y <= 2.94:
			clear = clear and (point.x <= -1.94 or point.x >= 2.16)
		else:
			clear = clear and absf(point.x) > 0.36
	for uv: Vector2 in tags:
		clear = clear and uv.x <= 10 and uv.x >= 0 and uv.y > 0 and uv.y <= 1.201
	u.check(clear, "4.1 metres clear through the passage, no added lamps")
	var triangles: int = count * roundi(mesh.surface_get_array_index_len(0) / 3.0)
	u.check(mesh.get_surface_count() == 1 and triangles > 0 and triangles <= 5450, "saddles")
	var total: int = triangles
	for piece: Node in tunnel.get_parent().get_children():
		if piece is MeshInstance3D:
			total += roundi(piece.mesh.surface_get_array_index_len(0) / 3.0)
	u.check(total < 150000, "shared hall budget including both batches")
	u.data["CoolingSaddles"] = { "triangles": triangles, "batches": 2, "plant": total }


func _check_arrows(gear: Node3D, camera: Camera3D) -> void:
	var points: Array[Vector3] = []
	for z: float in [29.61, 33.695]:
		for s: float in [-1, 1]:
			for offset: float in [-0.26, 0.26]:
				points.append(Vector3(-3.5 + s * 0.11, 0.026, z + offset - 0.0085))
	_check_sight(gear, camera, points, "floor")


func _check_lamp(gear: Node3D, camera: Camera3D) -> void:
	var points: Array[Vector3] = []
	for y: float in [2.089, 2.171]:
		for a: float in [0.73, 1.09]:
			points.append(Vector3(-5.59 + 0.12 * cos(a), y, 17.355 + 0.12 * sin(a)))
	_check_sight(gear, camera, points, "lantern")


func _check_sight(
		gear: Node3D,
		camera: Camera3D,
		points: Array[Vector3],
		label: String
) -> void:
	var size: Vector2 = camera.get_viewport().get_visible_rect().size
	gear.hide()
	RenderingServer.force_draw(false)
	var off: Image = root.get_texture().get_image()
	gear.show()
	RenderingServer.force_draw(false)
	var on: Image = root.get_texture().get_image()
	var clear: int = 0
	var bright: int = 0
	for target: Vector3 in points:
		var uv: Vector2 = camera.unproject_position(target) / size
		var col: int = roundi(uv.x * on.get_width())
		var row: int = roundi(uv.y * on.get_height())
		if not Rect2i(Vector2i.ZERO, on.get_size()).has_point(Vector2i(col, row)):
			continue
		var c: Color = off.get_pixel(col, row)
		var d: Color = on.get_pixel(col, row) - c
		if c.g > 0.42 and maxf(c.r, c.b) > 0.54:
			bright += 1
		if absf(d.r) + absf(d.g) + absf(d.b) < 0.048:
			clear += 1
	u.check(clear == points.size() and bright >= 2, label + " remains legible")
	u.data[label] = { "clear": clear, "bright": bright }


func _check_range(gear: Node3D, camera: Camera3D) -> void:
	var start: Vector3 = level.get_node("Waypoints/GalleryRamp").global_position
	camera.look_at_from_position(start + Vector3.UP * 1.67, Vector3(-3.5, 1.7, 23.5))
	camera.force_update_transform()
	camera.reset_physics_interpolation()
	await process_frame
	RenderingServer.force_draw(false)
	var shown: Vector2i = _counts()
	gear.hide()
	RenderingServer.force_draw(false)
	u.check(shown == _counts(), "no passage detail on the far gallery")
	gear.show()
