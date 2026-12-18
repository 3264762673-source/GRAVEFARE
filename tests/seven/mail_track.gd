extends "res://tests/seven/yard_points.gd"
## Probe the wheel tread on the actual through line and at both turnouts.
## Render matching eyes over the stock wooden strips and the dressed track.

const CASTINGS: Dictionary = {
	"Ballast": ["MailBed", &"scene_ground", 400],
	"Sleepers": ["MailTies", &"scene_surface", 2600],
	"Rails": ["MailRails", &"scene_surface", 8200],
}
const NEAR_VIEWS: Dictionary = {
	"running": [Vector3(1.8, 0.74, 56.1), Vector3(0.48, 0.13, 54.9), 39.0],
	"seat": [Vector3(-1.58, 0.36, 43.27), Vector3(-0.68, 0.14, 42.52), 38.0],
	"west": [Vector3(-2.24, 2.14, 33.08), Vector3(0.48, 0.12, 28.53), 46.0],
	"curve": [Vector3(3.2, 1.19, 20.03), Vector3(6.24, 0.13, 20.9), 42.0],
	"east": [Vector3(14.45, 2.64, -8.4), Vector3(11.91, 0.19, -12.2), 48.0],
	"last": [Vector3(1.1, 1.27, -36.6), Vector3(-0.3, 0.18, -40.4), 49.0],
}


func _yard_marker() -> String:
	return "MAIL_TRACK_RESULT"


func _rail_views_at_rest() -> void:
	var bed: Node3D = level.get_node("Track/Bed")
	for key: String in CASTINGS:
		var part: MeshInstance3D = bed.get_node(key)
		var donor: MeshInstance3D = _inherited.get_node("Track/Bed/" + key)
		var spec: Array = CASTINGS[key]
		u.check(part.is_visible_in_tree() and part.is_in_group(spec[1]), key + " active")
		u.check(part.mesh.resource_path == YARD_FITTINGS + spec[0] + ".tres", key + " resource")
		u.check(part.transform.is_equal_approx(donor.transform), key + " same transform")
		u.check(
				part.mesh.get_surface_count() == 1 and part.cast_shadow == donor.cast_shadow,
				key + " one caster"
		)
		u.check(part.mesh.get_faces().size() <= int(spec[2]) * 3, key + " triangle budget")
		u.check(
				part.find_children("*", "CollisionObject3D", true, false).is_empty(),
				key + " visual"
		)
		_ironwork.append(part)
		_cast_parts.append(part.mesh)
		_cast_paint.append(part.material_override)
		_old_parts.append(donor.mesh)
		_old_paint.append(donor.material_override)
	var rails: MeshInstance3D = bed.get_node("Rails")
	var tops: PackedVector3Array = _crowns(rails)
	u.check(tops.size() > 100, "railheads in 22 cm plane")
	var ribbon := TriangleMesh.new()
	u.check(ribbon.create_from_faces(tops), "contact faces")
	var main: Path3D = level.get_node("Track/Path")
	var length: float = main.curve.get_baked_length()
	var missed: Array[float] = []
	var samples: int = 0
	for i in floori(length * 10.0):
		var d: float = (i + 0.5) / 10.0
		var pos: Vector3 = main.curve.sample_baked(d, true)
		var front: Vector3 = main.curve.sample_baked(minf(d + 0.025, length), true)
		var side: Vector3 = pos.direction_to(front).cross(Vector3.UP).normalized()
		for rail: float in [-0.72, 0.72]:
			var at: Vector3 = main.to_global(pos + side * rail)
			var seam: Dictionary = ribbon.intersect_segment(
					at + Vector3.UP * 0.07,
					at - Vector3.UP * 0.07
			)
			if seam.is_empty() or absf(seam.position.y - at.y) > 0.001:
				missed.append(d)
			samples += 1
	u.data["tested"] = samples
	u.data["missed"] = missed
	u.check(missed.is_empty(), "continuous tread at 10 cm intervals")
	_engine.restore_state(65.0, false)
	for key: String in NEAR_VIEWS:
		var view: Array = NEAR_VIEWS[key]
		await _yard_view(key, bed, view[0], view[1], view[2])
	_engine.restore_state(4.0, false)
	await _yard_view("wheel", _engine, Vector3(2.9, 0.5, -1.8), Vector3(0.64, -0.01, -1.9), 40.0)
	for side in [1, 2]:
		await _turnout(side)


func _turnout(side: int) -> void:
	var here: String = "Track/PointsS%d" % side
	var anchor: Node3D = level.get_node(here)
	var hinge: Node3D = anchor.get_node("Blades")
	var previous: Node3D = _inherited.get_node(here + "/Blades")
	u.check(hinge.transform.is_equal_approx(previous.transform), here + " pivot at rest")
	for name: String in ["Blades/Blade_-7", "Blades/Blade_7", "Tie"]:
		var moving: bool = name.begins_with("Blades")
		var part: MeshInstance3D = anchor.get_node(name)
		var old: MeshInstance3D = _inherited.get_node(here + "/" + name)
		var key: String = "MailBlade" if moving else "MailStretcher"
		u.check(part.is_visible_in_tree() and part.is_in_group(&"scene_surface"), name + " shown")
		u.check(part.mesh.resource_path == YARD_FITTINGS + key + ".tres", name + " shared")
		u.check(
				part.mesh.get_surface_count() == 1 and part.cast_shadow == old.cast_shadow,
				name + " one draw"
		)
		u.check(part.mesh.get_faces().size() <= 1200, name + " vertex budget")
		u.check(part.transform.is_equal_approx(old.transform), name + " preserve travel")
		_ironwork.append(part)
		_cast_parts.append(part.mesh)
		_cast_paint.append(part.material_override)
		_old_parts.append(old.mesh)
		_old_paint.append(old.material_override)
	var eye := Vector3(-1.76, 0.97, -2.59)
	var target := Vector3(-0.88, 0.15, -3.77)
	var prefix: String = "throw%d" % side
	var start: Vector3 = _clearance(hinge, prefix + " open")
	await _yard_view(prefix + "_out", anchor, eye, target, 40.0)
	_throw(side)
	await u.frames(3)
	var finish: Vector3 = _clearance(hinge, prefix + " locked")
	u.check(finish.x - start.x > 0.265, prefix + " tongue follows signal")
	await _yard_view(prefix + "_in", anchor, eye, target, 40.0)
	u.data[prefix] = { "start": str(start), "finish": str(finish) }


func _clearance(hinge: Node3D, tag: String) -> Vector3:
	var toe: Vector3
	for item in hinge.get_children():
		var cast: MeshInstance3D = item
		var stock: float = cast.position.x
		var clearance: float = INF
		var highest: float = -INF
		var nearest: float = INF
		for local: Vector3 in cast.mesh.get_faces():
			var pos: Vector3 = hinge.transform * (cast.transform * local)
			highest = maxf(highest, pos.y)
			if pos.y > 0.178:
				clearance = minf(clearance, stock - pos.x - 0.049)
			if local.z < nearest:
				toe = pos
				nearest = local.z
		u.check(nearest < -1.98 and highest > 0.205 and highest < 0.212, tag + " below tread")
		u.check(clearance > 0.018, tag + " no coincident steel")
	return toe
