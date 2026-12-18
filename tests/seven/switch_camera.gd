extends "res://tests/seven/gate_camera.gd"
## At the second switch the locomotive is solid, but the signal in front
## of it is scenery. Test the visible faces against the actual moving eye.
## gate=post|offset|approach|cab selects one position. variant=all uses post.

# Captured by yard_pilot at 30 Hz, route=follow, seed=5403. Shift the pair
# one post-width for a neighbouring view, then start farther from the guard.
const START := Vector3(11.68967, 0, -11.23593)
const GUARD := Vector3(12.06915, 0, -10.11275)
const SIDE := Vector3(0.14, 0, 0)
const EPSILON_M: float = 0.002
const VIEWS := {
	"post": [START, GUARD],
	"offset": [START + SIDE, GUARD + SIDE],
	"approach": [Vector3(11.45, 0, -11.9), GUARD],
	# Holding a larger distance opens the signal side but can hide the
	# second contact behind the cab when viewed down the line of rails.
	"cab": [Vector3(11.39797, 0, -11.15171), Vector3(13.42163, 0, -10.50248)],
}

var _signal_faces: Dictionary[MeshInstance3D, TriangleMesh] = {}
var _obscured: Dictionary[int, bool] = {}
var _plow: MeshInstance3D
var _solid := TriangleMesh.new()
var _inside: Dictionary[String, Array] = {}
var _recede: Vector3
var _clipped: bool


func _run() -> void:
	_guard_segment = &"s2"
	await _exercise(3, VIEWS, "SWITCH_CAMERA_RESULT")


func _scan_room() -> void:
	var cart: Node3D = level.get_node("Track/Cart")
	var stop: Node3D = level.get_node("Track/StopS2")
	cart.restore_state(float(stop.get_meta(&"progress_m")), false)
	await u.frames(6)
	u.check(cart.global_position.distance_to(stop.global_position) < 0.05, "nose at east points")
	var faces := PackedVector3Array()
	for part: String in ["Plow", "Cab", "Slit", "LampL", "LampR", "Beacon"]:
		var mesh: MeshInstance3D = cart.get_node(part)
		faces.append_array(mesh.global_transform * mesh.mesh.get_faces())
	u.check(_trim.create_from_faces(faces), "cab and angled snowplough")
	_plow = cart.get_node("Plow")
	u.check(_solid.create_from_faces(_plow.mesh.get_faces()), "plough interior")
	for part: String in ["Post", "Head", "Lamp"]:
		var mesh: MeshInstance3D = level.get_node("Track/PointsS2/Signal/" + part)
		var shape := TriangleMesh.new()
		u.check(shape.create_from_faces(mesh.mesh.get_faces()), "east signal " + part)
		_signal_faces[mesh] = shape


func _measure(stage: Node3D, t: Take) -> void:
	if t.frames == 0:
		_recede = stage.target.global_position.direction_to(player.global_position)
	super._measure(stage, t)
	# Keep the release phase separate. The falling body can be outside
	# the shot by then, even if its visual model is still active.
	if stage.elapsed >= stage.push_start and t.hits == 2 and t.mask.is_visible_in_tree():
		var point: Vector3 = _centre(t.mask)
		if _margin(stage.camera, point, stage.top_bar.anchor_bottom) > 0.0:
			_probe(t, "release", point)


func _probe(t: Take, path: String, point: Vector3) -> void:
	# A tilted plate extends beyond the chassis collider. Test the real
	# mesh on all six sides so bevels and gaps are not counted as solid.
	var at: Vector3 = _plow.to_local(point)
	if not _plow.get_aabb().has_point(at):
		return
	var nearest: float = INF
	for axis: Vector3 in [Vector3.RIGHT, Vector3.UP, Vector3.BACK]:
		for signum: float in [-1.0, 1.0]:
			var hit: Dictionary = _solid.intersect_segment(at, at + axis * signum * 5.0)
			if hit.is_empty():
				return
			nearest = minf(nearest, point.distance_to(_plow.to_global(hit.position)))
	if nearest <= EPSILON_M:
		return
	var away: Dictionary = _solid.intersect_segment(at, _plow.to_local(point + _recede * 5.0))
	var recess: float = (
			0.0 if away.is_empty()
			else point.distance_to(_plow.to_global(away.position))
	)
	if not _inside.has(path) or recess > _inside[path][2]:
		_inside[path] = [t.frames, nearest, recess, str(point)]
	if path != "release" and path != "tip":
		_clipped = true


func _contact(stage: Node3D, t: Take) -> void:
	if is_instance_valid(_burst):
		var eye: Camera3D = stage.camera
		_trace(t, eye, "hit%d" % t.hits, eye.global_position, _burst.global_position)
	super._contact(stage, t)


func _trace(t: Take, eye: Camera3D, path: String, start: Vector3, end: Vector3) -> void:
	if path != "travel":
		_probe(t, path, end)
	if start.distance_to(end) <= EPSILON_M * 2.0:
		return
	var inset: Vector3 = start.direction_to(end) * EPSILON_M
	start += inset
	end -= inset
	super._trace(t, eye, path, start, end)
	for mesh: MeshInstance3D in _signal_faces:
		if not mesh.is_visible_in_tree() or (mesh.layers & eye.cull_mask) == 0:
			continue
		var shape: TriangleMesh = _signal_faces[mesh]
		if shape.intersect_segment(mesh.to_local(start), mesh.to_local(end)).is_empty():
			continue
		if path == "tip":
			t.tip_hidden += 1
		else:
			t.blocked += 1
			_obscured[t.frames] = true
		if not t.obstructions.has(path):
			t.obstructions[path] = [t.frames, str(mesh.get_path()), str(start), str(end)]
		break


func _review(t: Take) -> void:
	super._review(t)
	u.check(not _clipped, t.tag + " clear of plough at contact and hold")
	_takes[t.tag]["plow_frame_depth_retreat_point"] = _inside.duplicate()
	_inside.clear()
	_clipped = false
	_takes[t.tag]["signal_frames"] = _obscured.keys()
	_obscured.clear()
	for mesh: MeshInstance3D in _signal_faces:
		var back: bool = mesh.is_visible_in_tree() and (mesh.layers & player.camera.cull_mask) != 0
		u.check(back, t.tag + " restore east signal " + mesh.name)
