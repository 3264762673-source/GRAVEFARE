extends "res://tests/seven/switch_crown.gd"
## Check the four route contacts on a compact landscape screen. They
## share an enable signal. The handle lamp still reports the lever state.
## The parent retains STATION_CONTROLS_RESULT and the normal route probes.

const SMALL_SCREEN := Vector2i(640, 360)


func _inspect_contacts(camera: Camera3D, lever: Node3D) -> void:
	await super._inspect_contacts(camera, lever)
	if not u.failures.is_empty():
		return
	var road: Node3D = level.get_node(^"DepartureRoad")
	var lens: MultiMeshInstance3D = road.get_node(^"Pull/Climb")
	_check_glass(lens)
	var size: Vector2i = root.size
	root.size = SMALL_SCREEN
	game.touch.refresh_layout()
	camera.look_at_from_position(
			lever.to_global(Vector3(-0.48, 1.638, 2.382)),
			lever.to_global(Vector3(0.641, 2.099, -0.4))
	)
	camera.force_update_transform()
	camera.reset_physics_interpolation()
	for frame in 5:
		await process_frame
	var lamp: OmniLight3D = lever.get_node(^"LampLight")
	lever.set_enabled(false)
	road.pose(true, false, false, false, false)
	u.check(lamp.light_color.is_equal_approx(lever.locked_color), "locked handle")
	_small_signal(camera, lens, "locked", false)
	lever.set_enabled(true)
	road.pose(true, true, false, false, false)
	u.check(lamp.light_color.is_equal_approx(lever.ready_color), "ready handle")
	_small_signal(camera, lens, "ready", true)
	lever.mark_used()
	road.pose(true, true, true, false, false)
	u.check(lamp.light_color.is_equal_approx(lever.used_color), "spent handle")
	_small_signal(camera, lens, "spent", false)
	lever.reset_lever()
	road.pose(true, true, false, false, false)
	u.check(lamp.light_color.is_equal_approx(lever.ready_color), "reset handle")
	_small_signal(camera, lens, "reset", true)
	root.size = size
	game.touch.refresh_layout()
	for frame in 5:
		await process_frame
	u.check(lever.enabled and not lever.used and lens.is_visible_in_tree(), "switch restored")
	u.check(camera.is_current() and root.size == size, "viewport restored")


func _check_glass(lens: MultiMeshInstance3D) -> void:
	var bank: MultiMesh = lens.multimesh
	var mesh: Mesh = bank.mesh
	var material: ShaderMaterial = lens.material_override as ShaderMaterial
	u.check(mesh.resource_path == FITTINGS_ROOT + "SwitchLens.tres", "shared optic")
	var finish: String = material.shader.resource_path
	u.check(finish == FITTINGS_ROOT + "register_glass.gdshader", "shared porcelain")
	u.check(bank.instance_count == 4 and mesh.get_surface_count() == 1, "one signal batch")
	var count: int = roundi(mesh.surface_get_array_index_len(0) / 3.0) * 4
	u.check(count > 0 and count <= 1040, "four signal budget")
	u.check(lens.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "no shadows")
	var arrays: Array = mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var centre := Vector2(11.0, 2.679)
	var clearance: float = INF
	for i in bank.instance_count:
		var pose: Transform3D = lens.global_transform * bank.get_instance_transform(i)
		var socket := Vector3(11, 2.155 + i * 0.34, -20.74)
		u.check(pose.origin.distance_to(socket) < 0.0001, "signal position %d" % i)
		var left: bool = false
		var right: bool = false
		for point: Vector3 in vertices:
			var p: Vector3 = pose * point
			var r: float = Vector2(p.x, p.y).distance_to(centre)
			clearance = minf(clearance, 0.785 - r)
			if absf(p.z + 20.741) < 0.069:
				left = left or absf(p.x - 10.561) < 0.047
				right = right or absf(p.x - 11.439) < 0.047
		u.check(left and right, "both contacts engaged %d" % i)
	u.check(clearance > 0.05, "inside the turned ring")
	u.data["SwitchLens"] = { "triangles": count, "batches": 1, "clearance": clearance }


func _small_signal(camera: Camera3D, lens: MultiMeshInstance3D, tag: String, live: bool) -> void:
	u.check(lens.is_visible_in_tree() == live, tag + " logical state")
	RenderingServer.force_draw(false)
	var shot: Image = root.get_texture().get_image()
	u.check(shot.get_size() == SMALL_SCREEN, tag + " small phone")
	var size: Vector2 = camera.get_viewport().get_visible_rect().size
	var centres: Array[int] = []
	var gaps: Array[int] = []
	for index in 7:
		var point: Vector3 = lens.to_global(Vector3.UP * (0.17 * index))
		var uv: Vector2 = camera.unproject_position(point) / size
		var at := Vector2i((uv * Vector2(shot.get_size())).round())
		var inside: bool = Rect2i(Vector2i.ZERO, shot.get_size()).grow(-3).has_point(at)
		u.check(inside, tag + " point %d visible" % index)
		if not inside:
			continue
		var count: int = 0
		for y in range(at.y - 2, at.y + 3):
			for x in range(at.x - 2, at.x + 3):
				var p: Color = shot.get_pixel(x, y)
				if p.g > 0.7 and p.b > 0.7 and p.b > p.r + 0.12:
					count += 1
		if index % 2 == 0:
			centres.append(count)
			u.check(count >= 17 if live else count == 0, tag + " centre %d" % index)
		else:
			gaps.append(count)
			u.check(count == 0, tag + " dark gap %d" % index)
	u.data[tag] = { "centres": centres, "gaps": gaps, "size": str(shot.get_size()) }
	if _record:
		var file: String = u.out_dir.path_join("phone_" + tag + ".jpg")
		u.check(shot.save_jpg(file, 0.94) == OK, tag + " saved")
