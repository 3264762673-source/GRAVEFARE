extends "res://tests/seven/yard_crate.gd"
## The roof draw includes the castings below it. Each vertex must fit
## in the original roof or wall, and both original stops remain live.
## Pass tier=medium|low and images for matched inspection pairs.

const CABIN: String = "Generated/Navigation/Geometry/Cover/"
const LODGE := { "SignalBox": "PointsStone", "SignalBoxRoof": "PointsLodge" }
const ANGLES: Dictionary = {
	"Points": [Vector3(11.56, 1.65, -13.45), Vector3(5.5, 1.45, -7.0)],
	"Tin": [Vector3(6.13, 1.61, -11.14), Vector3(5.47, 1.24, -8.84)],
	"Bank": [Vector3(10.54, 1.57, -7.19), Vector3(7.0, 1.58, -7.08)],
	"Close": [Vector3(8.19, 1.56, -8.53), Vector3(6.95, 1.73, -7.71)],
	"Return": [Vector3(1.46, 1.53, -5.96), Vector3(4.0, 1.61, -7.05)],
	"South": [Vector3(5.75, 1.61, -2.26), Vector3(5.5, 1.41, -5.0)],
	"Coping": [Vector3(7.64, 1.58, -5.19), Vector3(7.0, 2.51, -5.77)],
	"Seam": [Vector3(8.57, 4.78, -9.47), Vector3(5.45, 2.83, -6.81)],
}


func _run() -> void:
	await _run_covers("POINTS_LODGE_RESULT", 2, [3])


func _triangle_limits() -> Vector3i:
	return Vector3i(4800, 1370, 310)


func _sample_item(key: String) -> bool:
	return key.begins_with(CABIN + "SignalBox")


func _sample_covers(camera: Camera3D, chapter: int, sources: Dictionary) -> void:
	u.check(chapter == 3, "second freight switch")
	var rows: Dictionary = {}
	for name: String in LODGE:
		var part: MeshInstance3D = level.get_node(CABIN + name)
		var source: Dictionary = sources[CABIN + name]
		var stop: Dictionary = sources[CABIN + name + "/Collision/Shape"]
		_inspect_cabin(part, name, source, stop)
		rows[name] = [part, source, part.mesh, part.material_override]
	var room: Node3D = level.get_node(CABIN.trim_suffix("/"))
	for label: String in ANGLES:
		await _sight(camera, room, ANGLES[label][0], ANGLES[label][1])
		_render_cabin(label, rows)
	var top: MeshInstance3D = rows["SignalBoxRoof"][0]
	var old_top: Dictionary = rows["SignalBoxRoof"][1]
	var side := Vector3(-0.171, -0.093, 0.982).normalized()
	await _cost_at_distance(camera, top, old_top, side, "Cabin")
	for name: String in rows:
		var part: MeshInstance3D = rows[name][0]
		u.check(
				part.mesh == rows[name][2] and part.material_override == rows[name][3],
				name + " appearance restored"
		)


func _inspect_cabin(
		part: MeshInstance3D,
		name: String,
		source: Dictionary,
		stop: Dictionary
) -> void:
	var model := part.mesh as ArrayMesh
	var old: BoxMesh = source[&"mesh"]
	var body: StaticBody3D = part.get_node("Collision")
	var collision: CollisionShape3D = body.get_node("Shape")
	var shape := collision.shape as BoxShape3D
	var top: bool = name == "SignalBoxRoof"
	u.check(part.is_visible_in_tree() and part.is_in_group(&"scene_surface"), name + " staged")
	u.check(part.transform.is_equal_approx(source[&"transform"]), name + " original position")
	u.check(part.get_child_count() == 1 and part.get_script() == null, name + " static cover")
	u.check(not collision.disabled and shape == stop[&"shape"], name + " same stop")
	u.check(shape.size.is_equal_approx(old.size) and body.collision_mask == 0, name + " collision")
	u.check(model.resource_path == FITTINGS_ROOT + LODGE[name] + ".tres", name + " model")
	u.check(model.get_surface_count() == 1, name + " one surface")
	if top:
		u.check(
				part.material_override.resource_path == FITTINGS_ROOT + "Livery.tres",
				"same metal as switch casing"
		)
	else:
		u.check(part.material_override == source[&"material_override"], "original masonry")
	var data: Array = model.surface_get_arrays(0)
	var coords: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = data[Mesh.ARRAY_NORMAL]
	var films: PackedVector2Array = data[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = data[Mesh.ARRAY_INDEX]
	var ok: bool = coords.size() == normals.size() and films.size() == coords.size()
	var pigments: Dictionary = {}
	var bounds := AABB()
	for i in coords.size():
		var p: Vector3 = part.transform * coords[i] - Vector3(5.5, 0.0, -7.0)
		var overhang: float = 0.2 if top and p.y >= 2.79999 else 0.0
		ok = ok and absf(p.x) <= 1.50001 + overhang and absf(p.z) <= 2.00001 + overhang
		ok = ok and p.y >= -0.00001 and p.y <= 3.00001 and normals[i].is_normalized()
		ok = ok and films[i].x >= 0.0 and films[i].x <= 7.0
		pigments[roundi(films[i].x)] = true
		bounds = bounds.expand(p)
	u.check(ok, name + " no projecting hardware or luminous buttons")
	var size: Vector3 = bounds.size
	u.check(
			is_equal_approx(size.x, old.size.x) and is_equal_approx(size.z, old.size.z),
			name + " width"
	)
	u.check(is_equal_approx(size.y, 3.0 if top else 2.8), name + " height")
	if top:
		u.check(pigments.has_all([0, 1, 2, 3, 4, 6, 7]), "ink, bronze, iron, zinc, glass")
	u.check(indices.size() <= 3 * (4800 if top else 190), name + " near budget")
	_geometry[part.get_instance_id()] = model


func _render_cabin(label: String, rows: Dictionary) -> void:
	for name: String in rows:
		rows[name][0].hide()
	RenderingServer.force_draw(false)
	var empty: Vector2i = _counts()
	var prices: Array[Vector2i] = []
	var pair: Array[Image] = []
	for baseline: bool in [true, false]:
		for name: String in rows:
			var row: Array = rows[name]
			var item: MeshInstance3D = row[0]
			var old: Dictionary = row[1]
			item.mesh = old[&"mesh"] if baseline else row[2]
			item.material_override = old[&"material_override"] if baseline else row[3]
			item.show()
		RenderingServer.force_draw(false)
		prices.append(_counts() - empty)
		pair.append(root.get_texture().get_image())
	_keep(pair[0], label + "_old")
	_keep(pair[1], label)
	var samples: int = _changed_samples(pair[0], pair[1])
	u.check(samples > 320, label + " visible cabin")
	u.check(prices[1].y > 190 and prices[1].y <= 4990, label + " original roof and wall budget")
	# Each original box also participates in the yard's shadow cascades.
	u.check(prices[1].x == prices[0].x and prices[1].x > 0, label + " unchanged submissions")
	u.data[label] = {
		"calls": [prices[0].x, prices[1].x],
		"primitives": [prices[0].y, prices[1].y],
		"samples": samples,
	}
