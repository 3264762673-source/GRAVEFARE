extends "res://tests/seven/switch_lens.gd"
## Inspect the west brake's recessed machinery on the live route. The
## parent checks both lever positions and the four signals on a phone.

const CASE_VIEWS: Dictionary = {
	"release": [Vector3(-18.267, 5.647, -16.138), Vector3(-17.625, 5.424, -17.678)],
	"bank": [Vector3(-16.205, 5.653, -14.839), Vector3(-18.386, 5.876, -21.99)],
	"drums": [Vector3(-17.706, 5.625, -19.594), Vector3(-17.491, 6.273, -21.96)],
	"weights": [Vector3(-20.248, 5.631, -20.092), Vector3(-19.591, 5.919, -21.96)],
	"seam": [Vector3(-16.108, 5.681, -21.321), Vector3(-17.493, 5.747, -21.969)],
}


func _inspect_switch(camera: Camera3D, gear: Node3D, lever: Node3D, label: String) -> void:
	if label == "brake":
		await _inspect_case(camera, lever)
		_last = null
	await super._inspect_switch(camera, gear, lever, label)


func _inspect_case(camera: Camera3D, lever: Node3D) -> void:
	var box: Node3D = level.get_node_or_null(^"SignalHouse/BrakeCase")
	u.check(is_instance_valid(box) and box.is_visible_in_tree(), "brake door staged")
	if not is_instance_valid(box):
		return
	var panel: MeshInstance3D = box.get_node(^"Drums")
	var count: int = _check_weight_panel(box, panel)
	var lamp: Node3D = lever.get_node(^"Lamp")
	_last = null
	for label: String in CASE_VIEWS:
		var pose: Array = CASE_VIEWS[label]
		camera.look_at_from_position(pose[0], pose[1])
		await _pair(box, camera, label)
		var row: Dictionary = u.data[label]
		var calls: Array = row["calls"]
		var faces: Array = row["primitives"]
		u.check(calls[1] - calls[0] == 1 and faces[1] - faces[0] == count, label + " one draw")
		if label == "release":
			_compare_marks(box, camera, [lamp.global_position])
	await _brake_range(camera, box, count)
	u.check(lever.enabled and is_zero_approx(lever.arm_progress()), "brake available")


func _check_weight_panel(box: Node3D, panel: MeshInstance3D) -> int:
	u.check(box.get_child_count() == 1 and box.get_script() == null, "one static bracket")
	u.check(panel.get_child_count() == 0 and panel.get_script() == null, "no live actor")
	u.check(panel.gi_mode == GeometryInstance3D.GI_MODE_DISABLED, "no GI")
	u.check(panel.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "no shadows")
	u.check(panel.visibility_range_end <= 10 and panel.visibility_range_end_margin > 1, "span")
	u.check(panel.visibility_range_fade_mode == 0, "opaque range")
	u.check(panel.material_override.resource_path == FITTINGS_ROOT + "Livery.tres", "enamel")
	var mesh: Mesh = panel.mesh
	var count: int = roundi(mesh.surface_get_array_index_len(0) / 3.0)
	u.check(count > 0 and count <= 6000 and mesh.get_surface_count() == 1, "brake budget")
	var arrays: Array = mesh.surface_get_arrays(0)
	var tags: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var enamel: bool = not tags.is_empty()
	for uv: Vector2 in tags:
		enamel = enamel and uv.x >= 0 and uv.x <= 10 and uv.y > 0.0 and uv.y <= 1.201
	u.check(enamel, "no false route lights")
	var wall: MeshInstance3D = level.get_node(^"Generated/Navigation/Geometry/Walls/NorthW")
	var solid: AABB = wall.global_transform * wall.get_aabb()
	var data: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var front: float = -INF
	var back: float = INF
	var clear: bool = true
	for vertex: Vector3 in data:
		var p: Vector3 = panel.to_global(vertex)
		front = maxf(front, p.z - solid.end.z)
		back = minf(back, p.z - solid.end.z)
		clear = clear and p.x > -20.85 and p.x < -15.19 and p.y > 4.1 and p.y < 7.87
	u.check(clear, "clear of west piers and floor")
	u.check(back <= 0.0 and back > -0.003 and front < 0.048, "sits in north wall")
	u.data["BrakeCase"] = { "batches": 1, "triangles": count, "projection": front }
	return count


func _brake_range(camera: Camera3D, box: Node3D, count: int) -> void:
	var centre: Vector3 = box.global_position
	var costs: Array[Vector2i] = []
	for distance: float in [12.5, 10.0, 6.5, 10.0, 12.5]:
		camera.look_at_from_position(centre + Vector3.BACK * distance, centre)
		camera.force_update_transform()
		camera.reset_physics_interpolation()
		await process_frame
		RenderingServer.force_draw(false)
		costs.append(_counts())
	u.check(costs[3] - costs[1] == Vector2i(1, count), "ten metre hysteresis")
	box.hide()
	RenderingServer.force_draw(false)
	u.check(costs[4] == _counts(), "no distant draw")
	box.show()
	u.data["brake_range"] = str(costs)
