extends "res://tests/seven/archive_apron.gd"
## Confirm the original red rail is still a barrier and inspect its two
## skins from the car and the gallery. Inherits ARCHIVE_DRIVE_RESULT.

const GUARD_VIEWS: Dictionary = {
	"landing": [Vector3(0.1182, 0.9939, 11.5219), Vector3(-0.3796, 0.0076, -0.9251)],
	"buffers": [Vector3(-0.092, 0.987, 11.522), Vector3(-0.742, -0.31, -0.989)],
	"reach": [Vector3(0.63, 1.631, 11.36), Vector3(0.425, -0.926, -1.0)],
	"gallery": [Vector3(0.903, 1.671, 8.33), Vector3(0.126, -0.709, 1.0)],
}


func _positions() -> void:
	await super._positions()
	if not u.failures.is_empty():
		return
	var guard: Node3D = level.get_node_or_null(^"ArchiveVault/RegisterGuard")
	u.check(is_instance_valid(guard) and guard.is_visible_in_tree(), "upper rail staged")
	if not is_instance_valid(guard):
		return
	var faces: int = _guard_budget(guard)
	if DisplayServer.get_name() == "headless":
		return
	var camera: Camera3D = player.camera
	var pose: Transform3D = camera.global_transform
	var fov: float = camera.fov
	paused = true
	camera.fov = 63.0
	# Reuse the one-batch comparison from the well with the new subject.
	var well: Node3D = _trim
	var cost: int = _triangles
	_trim = guard
	_triangles = faces
	for label: String in GUARD_VIEWS:
		var view: Array = GUARD_VIEWS[label]
		var eye: Vector3 = view[0]
		camera.look_at_from_position(eye, eye + view[1])
		camera.force_update_transform()
		camera.reset_physics_interpolation()
		await process_frame
		_pair(camera, label)
	await _guard_cull(camera)
	_trim = well
	_triangles = cost
	camera.global_transform = pose
	camera.reset_physics_interpolation()
	camera.fov = fov
	paused = false
	u.check(guard.visible and camera.is_current(), "lift camera restored")


func _guard_budget(guard: Node3D) -> int:
	var block: MultiMeshInstance3D = guard.get_node(^"Buffers")
	u.check(guard.get_child_count() == 1 and guard.get_script() == null, "one static batch")
	u.check(block.get_child_count() == 0 and block.get_script() == null, "static buffers")
	u.check(block.gi_mode == GeometryInstance3D.GI_MODE_DISABLED, "no GI")
	u.check(block.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "no shadows")
	u.check(block.visibility_range_end < 9 and block.visibility_range_end_margin > 1, "range")
	u.check(block.visibility_range_fade_mode == 0, "opaque finish")
	var finish: String = block.material_override.resource_path
	u.check(finish == "res://assets/client/greyline/fittings/Livery.tres", "shared paint")
	var bank: MultiMesh = block.multimesh
	u.check(bank.instance_count == 2 and bank.mesh.get_surface_count() == 1, "paired guards")
	var arrays: Array = bank.mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var tags: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var faces: int = bank.instance_count * roundi(indices.size() / 3.0)
	u.check(faces > 0 and faces <= 2500, "combined buffer budget")
	var unlit: bool = tags.size() == points.size()
	for uv: Vector2 in tags:
		unlit = unlit and uv.x >= 0 and uv.x <= 10 and uv.y > 0 and uv.y < 1.201
	u.check(unlit, "no new lights")
	var path: String = "Generated/Navigation/Structure/M_v2_iron_crimson/RailRecess"
	var rail: MeshInstance3D = level.get_node(path)
	var shape: CollisionShape3D = rail.get_node(^"Collision/Shape")
	var box: BoxShape3D = shape.shape as BoxShape3D
	var solid: AABB = shape.global_transform * AABB(-box.size * 0.5, box.size)
	u.check(not shape.disabled and solid.size.is_equal_approx(Vector3(4.8, 0.8, 0.14)), "rail")
	var cage: MeshInstance3D = _car.get_node(^"ArchiveCage/Rails")
	var sweep: AABB = cage.global_transform * cage.get_aabb()
	var gap: float = INF
	for index in bank.instance_count:
		var mount: Transform3D = block.global_transform * bank.get_instance_transform(index)
		var bounds: AABB = mount * bank.mesh.get_aabb()
		u.check(bounds.position.y > solid.position.y and bounds.end.y < solid.end.y, "height")
		u.check(bounds.position.x > solid.position.x and bounds.end.x < solid.end.x, "width")
		gap = minf(gap, sweep.position.z - bounds.end.z)
		var clear: bool = true
		for i in range(0, indices.size(), 3):
			var p: Vector3 = mount * points[indices[i]]
			var q: Vector3 = mount * points[indices[i + 1]]
			var r: Vector3 = mount * points[indices[i + 2]]
			var near: float = minf(p.z, minf(q.z, r.z))
			var far: float = maxf(p.z, maxf(q.z, r.z))
			if near < solid.end.z - 0.0001 and far > solid.position.z + 0.0001:
				clear = false
		u.check(clear, "all faces outside original rail")
	u.check(gap >= 0.49, "carriage travel clear")
	u.data["RegisterGuard"] = { "batches": 1, "triangles": faces, "gap": gap }
	return faces


func _guard_cull(camera: Camera3D) -> void:
	var eye := Vector3(0.118, 1.661, -2.3)
	camera.look_at_from_position(eye, eye + Vector3.BACK)
	camera.force_update_transform()
	camera.reset_physics_interpolation()
	await process_frame
	_trim.hide()
	RenderingServer.force_draw(false)
	var before: Vector2i = _counts()
	_trim.show()
	RenderingServer.force_draw(false)
	var after: Vector2i = _counts()
	u.check(before == after, "both castings hidden from the far side of the gallery")
	u.data["gallery_cull"] = str(after - before)
