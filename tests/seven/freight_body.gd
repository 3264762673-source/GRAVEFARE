extends "res://tests/seven/yard_crate.gd"
## Render all thirteen units together before and after the body exchange.
## The first two camera positions match the stone_contact dock views.

const YARD: String = "Generated/Navigation/Geometry/Cover/"
const SHOTS: Dictionary = {
	"Mail0": [Vector3(8.02, 1.63, 55.6), Vector3(11.07, 0.28, 52.51)],
	"Mail1": [Vector3(-7.09, 1.63, 66.27), Vector3(-9.54, 0.22, 69.56)],
	"Doors": [Vector3(12.54, 1.63, 55.75), Vector3(12.384, 1.404, 52.97)],
	"Keeper": [Vector3(11.73, 1.47, 54.08), Vector3(12.193, 1.086, 52.976)],
	"Stack": [Vector3(9.151, 2.942, 52.045), Vector3(11.136, 2.594, 50.832)],
	"Roof": [Vector3(22.488, 5.28, -24.76), Vector3(24.0, 2.416, -30.0)],
	"Pressed": [Vector3(21.851, 1.56, -26.28), Vector3(23.291, 1.253, -29.505)],
	"End": [Vector3(-21.99, 1.65, 12.74), Vector3(-18.66, 1.25, 14.26)],
	"Rail": [Vector3(17.027, 1.65, -19.133), Vector3(19.433, 0.47, -21.743)],
}
const STACKS: Dictionary = {
	"C_lane_0": "C_lane_1",
	"C_depot_0": "C_depot_1",
	"C_mid_0": "C_mid_1",
	"C_mid_2": "C_mid_3",
}
const TRIM: Array[String] = [
	"Rib_0",
	"Rib_1",
	"Rib_2",
	"Rib_3",
	"Rib_4",
	"DoorBar",
	"DoorBar2",
]


func _run() -> void:
	await _run_covers("FREIGHT_BODY_RESULT", 1, [3])


func _sample_item(key: String) -> bool:
	return key.begins_with(YARD + "C_")


func _triangle_limits() -> Vector3i:
	return Vector3i(5800, 1450, 205)


func _sample_covers(camera: Camera3D, chapter: int, sources: Dictionary) -> void:
	var rows: Dictionary = {}
	var red: int = 0
	var support: PackedVector3Array
	u.check(chapter == 3, "only the covered sorting yard")
	var yard: Node3D = level.get_node(YARD.trim_suffix("/"))
	for holder: Node3D in yard.get_children():
		var key := String(holder.name)
		if not key.begins_with("C_"):
			continue
		var part: MeshInstance3D = holder.get_node("Body")
		var source: Dictionary = sources[YARD + key + "/Body"]
		if _check_container(holder, part, sources):
			red += 1
		if rows.is_empty():
			support = _check_pressing(part.mesh)
		rows[key] = [part, source, part.mesh, part.material_override]
	u.check(rows.size() == 13 and red == 6, "six oxide, seven slate")
	for name: String in STACKS:
		var above: MeshInstance3D = rows[STACKS[name]][0]
		var below: MeshInstance3D = rows[name][0]
		_check_stack(below, above, support)
	for shot: String in SHOTS:
		var eye: Vector3 = SHOTS[shot][0]
		var aim: Vector3 = SHOTS[shot][1]
		await _sight(camera, yard, eye, aim)
		_compare_yard(shot, rows)
	var sample_body: MeshInstance3D = rows["C_mid_6"][0]
	var sample_source: Dictionary = rows["C_mid_6"][1]
	var side := Vector3(0.98, 0.111, 0.173).normalized()
	await _cost_at_distance(camera, sample_body, sample_source, side, "Blue")
	for key: String in rows:
		var unit: MeshInstance3D = rows[key][0]
		u.check(
				unit.mesh == rows[key][2] and unit.material_override == rows[key][3],
				key + " restored"
		)


func _check_container(holder: Node3D, body: MeshInstance3D, sources: Dictionary) -> bool:
	var label := String(holder.name)
	var anchor: String = YARD + label
	var mount: Dictionary = sources[anchor]
	var old: Dictionary = sources[anchor + "/Body"]
	var original: BoxMesh = old[&"mesh"]
	var old_coat: StandardMaterial3D = old[&"material_override"]
	var steel := body.material_override as ShaderMaterial
	var red: bool = old_coat.albedo_color.r > 0.95
	var slug: String = "FreightOxide" if red else "FreightSlate"
	u.check(
			holder.transform.is_equal_approx(mount[&"transform"]),
			label + " inherited yaw and stack"
	)
	u.check(body.transform.is_equal_approx(old[&"transform"]), label + " centred body")
	u.check(
			body.is_visible_in_tree() and body.is_in_group(&"scene_surface"),
			label + " staged body"
	)
	u.check(
			body.get_child_count() == 1 and holder.get_child_count() == 8,
			label + " unchanged hierarchy"
	)
	var stop: StaticBody3D = body.get_node("Collision")
	var test: CollisionShape3D = stop.get_node("Shape")
	var shape := test.shape as BoxShape3D
	var record: Dictionary = sources[anchor + "/Body/Collision/Shape"]
	u.check(
			not test.disabled and stop.collision_mask == 0 and shape == record[&"shape"],
			label + " original stop"
	)
	u.check(shape.size.is_equal_approx(original.size), label + " full cover")
	var hidden: bool = true
	for name in TRIM:
		var strip: MeshInstance3D = holder.get_node(name)
		var src: Dictionary = sources[anchor + "/" + name]
		(
				hidden
		) = (
				hidden
				and not strip.visible
				and strip.get_child_count() == 0
				and strip.mesh == src[&"mesh"]
		)
	u.check(hidden, label + " seven decorative strips retired")
	u.check(
			body.mesh.get_aabb().is_equal_approx(original.get_aabb()),
			label + " unchanged visual bounds"
	)
	u.check(body.mesh.get_surface_count() == 1, label + " one casting")
	_geometry[body.mesh.get_instance_id()] = body.mesh
	u.check(
			body.mesh.resource_path == FITTINGS_ROOT + "FreightBody.tres",
			label + " common geometry"
	)
	u.check(
			steel != null and steel.resource_path == FITTINGS_ROOT + slug + ".tres",
			label + " original colour"
	)
	if steel != null:
		u.check(
				steel.get_shader_parameter(&"plate") == old_coat.albedo_texture,
				label + " mill scale"
		)
		u.check(steel.get_shader_parameter(&"cut") == old_coat.normal_texture, label + " pitting")
		u.check(steel.get_shader_parameter(&"rough") == old_coat.roughness_texture, label + " grit")
	return red


func _check_pressing(mesh: Mesh) -> PackedVector3Array:
	var data: Array = mesh.surface_get_arrays(0)
	var points: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = data[Mesh.ARRAY_NORMAL]
	var grades: PackedVector2Array = data[Mesh.ARRAY_TEX_UV]
	var bounds: AABB = mesh.get_aabb().grow(0.00001)
	var inside: bool = true
	var folds: Dictionary = {}
	var channels: Dictionary = {}
	for i in points.size():
		var point: Vector3 = points[i]
		var kind: int = floori(grades[i].x)
		channels[kind] = true
		inside = inside and bounds.has_point(point) and normals[i].is_normalized()
		if kind == 9 and absf(point.x) > 1.14 and absf(point.z) < 2.88:
			folds[roundi(absf(point.x) * 1000.0)] = true
	var faces: PackedVector3Array = mesh.get_faces()
	u.check(inside, "hardware contained in the existing collision")
	u.check(folds.size() >= 4, "pressed shoulders and webs")
	u.check(channels.has_all([0, 1, 2, 3, 4, 5, 6, 7, 8, 9]), "detail materials")
	u.check(faces.size() > 0 and faces.size() <= _triangle_limits().x * 3, "near triangle limit")
	var support := PackedVector3Array()
	for i in range(0, faces.size(), 3):
		if absf(faces[i].y) < 1.299:
			continue
		if faces[i].y == faces[i + 1].y and faces[i].y == faces[i + 2].y:
			support.append_array(faces.slice(i, i + 3))
	u.check(not support.is_empty(), "bearing faces")
	return support


func _check_stack(
		lower: MeshInstance3D,
		upper: MeshInstance3D,
		support: PackedVector3Array
) -> void:
	var same_height: bool = is_equal_approx(upper.global_position.y - lower.global_position.y, 2.6)
	var sides: Dictionary = {}
	for i in range(0, support.size(), 3):
		if support[i].y > 0.0:
			continue
		for step in range(1, 5):
			var p: Vector3 = support[i].lerp(support[i + 1], step * 0.2)
			p = p.lerp(support[i + 2], 0.17)
			var local: Vector3 = lower.to_local(upper.to_global(p))
			for j in range(0, support.size(), 3):
				if support[j].y < 0.0:
					continue
				var hit: Variant = Geometry3D.segment_intersects_triangle(
						local + Vector3.UP * 0.001,
						local - Vector3.UP * 0.001,
						support[j],
						support[j + 1],
						support[j + 2]
				)
				if hit != null:
					sides[signf(p.x)] = true
					break
	u.check(
			same_height and sides.size() == 2,
			String(lower.get_parent().name) + " supports both rails"
	)


func _compare_yard(shot: String, rows: Dictionary) -> void:
	var counts: Array[Vector2i] = []
	var frames: Array[Image] = []
	for original: bool in [true, false]:
		for key: String in rows:
			var row: Array = rows[key]
			var part: MeshInstance3D = row[0]
			var old: Dictionary = row[1]
			part.mesh = old[&"mesh"] if original else row[2]
			part.material_override = old[&"material_override"] if original else row[3]
			for name in TRIM:
				part.get_parent().get_node(name).visible = original
		RenderingServer.force_draw(false)
		counts.append(_counts())
		frames.append(root.get_texture().get_image())
	_keep(frames[0], shot + "_old")
	_keep(frames[1], shot)
	var changes: int = _changed_samples(frames[0], frames[1])
	u.check(counts[1].x < counts[0].x, shot + " fewer draw calls")
	u.check(changes > 200, shot + " visible improvement")
	(
			u.data[shot]
	) = {
		"calls": [counts[0].x, counts[1].x],
		"primitives": [counts[0].y, counts[1].y],
		"samples": changes,
	}
