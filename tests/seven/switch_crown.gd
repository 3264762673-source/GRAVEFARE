extends "res://tests/seven/station_controls.gd"
## Inspect the static bezel on the live east switch. The parent then
## releases the arm and verifies its new state. Read STATION_CONTROLS_RESULT.

const CONTACT_VIEWS: Dictionary = {
	"ring": [Vector3(-0.267, 1.647, 1.662), Vector3(0.375, 1.424, 0.122)],
	"signal": [Vector3(-0.451, 1.681, 2.125), Vector3(0.697, 2.092, -0.321)],
	"wheel": [Vector3(0.485, 1.691, 3.46), Vector3(0.918, 2.613, -0.408)],
	"tooth": [Vector3(1.208, 1.685, 0.972), Vector3(0.739, 2.234, -0.556)],
	"rim": [Vector3(-1.152, 1.688, 0.918), Vector3(-0.632, 2.014, -0.53)],
	"entry": [Vector3(-1.786, 1.654, 5.345), Vector3(0.282, 2.033, -0.484)],
}


func _inspect_switch(camera: Camera3D, gear: Node3D, lever: Node3D, label: String) -> void:
	if label == "tower":
		await _inspect_contacts(camera, lever)
		_last = null
	await super._inspect_switch(camera, gear, lever, label)


func _inspect_contacts(camera: Camera3D, lever: Node3D) -> void:
	var crown: Node3D = level.get_node_or_null(^"SignalHouse/SwitchCrown")
	u.check(is_instance_valid(crown) and crown.is_visible_in_tree(), "crown staged")
	if not is_instance_valid(crown):
		return
	var pole: MultiMeshInstance3D = level.get_node(^"DepartureRoad/Pull/Climb")
	var climb: Array[Vector3] = []
	for index in pole.multimesh.instance_count:
		climb.append(pole.to_global(pole.multimesh.get_instance_transform(index).origin))
	u.check(pole.is_visible_in_tree() and climb.size() == 4, "four active route lights")
	var faces: int = _check_crown(crown)
	_last = null
	for tag: String in CONTACT_VIEWS:
		var view: Array = CONTACT_VIEWS[tag]
		camera.look_at_from_position(lever.to_global(view[0]), lever.to_global(view[1]))
		await _pair(crown, camera, tag)
		var shot: Dictionary = u.data[tag]
		var calls: Array = shot["calls"]
		var primitives: Array = shot["primitives"]
		u.check(calls[1] - calls[0] == 1, tag + " one draw")
		u.check(primitives[1] - primitives[0] == faces, tag + " full ring")
		if tag == "signal":
			_compare_marks(crown, camera, climb)
		elif tag == "ring":
			var lamp: Node3D = lever.get_node(^"Lamp")
			_compare_marks(crown, camera, [lamp.global_position, climb[0]])
	await _crown_range(camera, crown, faces)
	u.check(lever.enabled and is_zero_approx(lever.arm_progress()), "switch still available")
	u.check(crown.visible and pole.is_visible_in_tree(), "active signal restored")


func _check_crown(crown: Node3D) -> int:
	var contacts: MeshInstance3D = crown.get_node(^"Contacts")
	u.check(crown.get_child_count() == 1 and crown.get_script() == null, "static mount")
	u.check(contacts.get_child_count() == 0 and contacts.get_script() == null, "no extra node")
	u.check(contacts.gi_mode == GeometryInstance3D.GI_MODE_DISABLED, "no GI")
	u.check(contacts.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "no shadow")
	u.check(contacts.visibility_range_end <= 9 and contacts.visibility_range_end_margin > 1, "end")
	u.check(contacts.visibility_range_fade_mode == 0, "opaque")
	u.check(contacts.material_override.resource_path == FITTINGS_ROOT + "Livery.tres", "paint")
	var mesh: Mesh = contacts.mesh
	var arrays: Array = mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var tags: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var faces: int = roundi(indices.size() / 3.0)
	u.check(faces > 0 and faces <= 2600 and mesh.get_surface_count() == 1, "signal budget")
	var metal: bool = tags.size() == points.size()
	var bright: int = 0
	for paint: Vector2 in tags:
		metal = metal and paint.x >= 0 and paint.x <= 10 and paint.y > 0 and paint.y <= 1.201
		bright += int(paint.y > 1.05)
	u.check(metal and bright > 100, "worn corners without emission")
	var clear: bool = true
	for i in range(0, indices.size(), 3):
		var a: Vector3 = points[indices[i]]
		var b: Vector3 = points[indices[i + 1]]
		var c: Vector3 = points[indices[i + 2]]
		var normal: Vector3 = a + b + c
		normal.z = 0.0
		normal = normal.normalized()
		clear = clear and minf(a.dot(normal), minf(b.dot(normal), c.dot(normal))) > 0.785
	u.check(clear, "open centre for all four climb signals")
	var volume: AABB = contacts.global_transform * contacts.get_aabb()
	u.check(volume.end.z < -20.81 and volume.position.z > -21.06, "rim behind the uprights")
	var intake: MultiMeshInstance3D = level.get_node(^"SignalHouse/Intake")
	for i in 16:
		var slot: Transform3D = intake.multimesh.get_instance_transform(145 + i)
		var tooth: Transform3D = intake.global_transform * slot
		var a: float = TAU * i / 16.0
		var seat := Vector3(sin(a) * 0.955, cos(a) * 0.955, 0.0)
		var face: Vector3 = tooth.origin + Vector3.BACK * 0.0765
		u.check(contacts.to_global(seat).distance_to(face) < 0.0001, "tooth %d aligned" % i)
	u.data["SwitchCrown"] = { "triangles": faces, "batches": 1, "worn_vertices": bright }
	return faces


func _crown_range(camera: Camera3D, crown: Node3D, faces: int) -> void:
	var centre: Vector3 = crown.global_position
	var samples: Array[Vector2i] = []
	for range_m: float in [11.5, 9.0, 6.0, 9.0, 11.5]:
		camera.look_at_from_position(centre + Vector3.BACK * range_m, centre)
		camera.force_update_transform()
		camera.reset_physics_interpolation()
		await process_frame
		RenderingServer.force_draw(false)
		samples.append(_counts())
	u.check(samples[3] - samples[1] == Vector2i(1, faces), "hysteresis at nine metres")
	crown.hide()
	RenderingServer.force_draw(false)
	u.check(samples[4] == _counts(), "no extra draw beyond the switch")
	crown.show()
	u.data["crown_range"] = str(samples)
