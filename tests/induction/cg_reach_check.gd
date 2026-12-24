extends SceneTree
## Exclusive editor check. Sample the existing Orders camera on the
## original timeline. A separate option opens the prop on a neutral bench.

const Util = preload("res://tests/doom/check_util.gd")
const MARKER := "CG_REACH_RESULT"
var u: RefCounted
var args: PackedStringArray
var film: Node
var battle: Node3D
var study: Node3D
var lens: Camera3D
var wrist: Node3D
var palm: Skeleton3D
var glove: MeshInstance3D
var fitting: Node3D
var bones: PackedInt32Array
var points: PackedVector3Array
var weights: PackedFloat32Array
var sleeve: PackedVector3Array
var forearm: MeshInstance3D
var rear_edge := -INF
var cuff: PackedVector3Array
var elbow: Vector3
var probe: PackedVector3Array
var min_yoke: float = INF
var min_plate: float = INF
var min_case: float = INF
var min_key: float = INF
var worst_case: String
var worst_key: String
var min_wrist: float = INF
var min_grip: float = INF
var max_grip: float = 0.0
var press_error: float = 0.0
var walk: FileAccess


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	args = OS.get_cmdline_user_args()
	if "fitting" in args:
		await _bench()
	elif DisplayServer.get_name() == "headless":
		var actor := Fixture.new()
		root.add_child(actor)
		# RouteLights resolves this sibling even without a player.
		var mission := Node.new()
		mission.name = "Mission"
		actor.add_child(mission)
		film = load("res://game/induction/Orders.tscn").instantiate()
		actor.add_child(film)
		film._game = actor
		film.set_process(false)
		battle = film.get_node("RailDrama/Defence")
		study = battle.get_node("KnockStudy")
		lens = film.get_node("Camera")
		await _sweep()
		if not "quick" in args:
			_measure()
		u.check(lens.current and study.visible, "Orders headless camera")
		actor.queue_free()
		await u.frames(3)
	else:
		await _performance()
	u.finish(MARKER)


func _sample(t: float) -> void:
	film.elapsed = t
	if DisplayServer.get_name() == "headless":
		film._front_frame(t, false)
	else:
		film._sample_timeline(t, false)


func _screen(p: Vector3) -> Vector2:
	return lens.unproject_position(p) / root.get_visible_rect().size


func _performance() -> void:
	await u.enter_main(false)
	var game: Node = u.game_root()
	game.settings.can_save = false
	for i: int in 600:
		if not game.boot_loading():
			break
		await process_frame
	u.check(not game.boot_loading(), "game ready")
	if game.boot_loading():
		return
	game.start_induction()
	film = game.level.get_node("Orders")
	battle = film.get_node("RailDrama/Defence")
	study = battle.get_node("KnockStudy")
	lens = film.get_node("Camera")
	for i: int in 600:
		if film.active and not film.preparing and film._skip_age >= film.skip_guard:
			break
		await process_frame
	u.check(film.active and lens.current and not film.preparing, "live game camera")
	film.set_process(false)
	await _sweep()
	_sample(28.74)
	var pad: Vector3 = _tip(4464)
	await u.frames(3)
	u.check(fitting.stroke == 1.0 and pad.is_equal_approx(_tip(4464)), "held Orders clock")
	film.skip()
	u.check(not fitting.is_visible_in_tree() and fitting.stroke == 0.0, "held key clears on skip")
	u.check(not study.visible and game.player.camera.current, "release to player")
	game.open_main_menu()
	await u.frames(4)


func _sweep() -> void:
	var grey: bool = "grey" in args
	study.review_mode(grey, not grey)
	_sample(13.85)
	wrist = study.get_node("Wrist")
	palm = wrist.get_node("Palm")
	glove = palm.get_node("Glove")
	fitting = study.get_node("Reach/Transmit")
	var array: Array = glove.mesh.surface_get_arrays(0)
	points = array[Mesh.ARRAY_VERTEX]
	weights = array[Mesh.ARRAY_WEIGHTS]
	bones = array[Mesh.ARRAY_BONES]
	probe.resize(points.size())
	forearm = wrist.get_node("Sleeve")
	sleeve = forearm.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	cuff = _rigid(wrist.get_node("Cuff"))
	elbow = Vector3.ZERO
	for item: Vector3 in forearm.transform * sleeve:
		if item.x < elbow.x:
			elbow = item
	elbow = Vector3(elbow.x, 0.0, 0.0)
	var label: String = "grey" if grey else "final"
	var hood: CanvasLayer = film.get_node("HudLayer")
	hood.hide()
	for t: float in [
		14.39,
		14.78,
		15.37,
		15.42,
		18.70,
		20.31,
		21.52,
		22.63,
		23.40,
		25.32,
		26.23,
		27.21,
		27.91,
		28.59,
		28.74,
		32.0,
		35.26,
		36.37,
		40.52,
		41.40,
		43.66,
		44.35,
		45.7,
		46.55,
		47.3,
		48.54,
		49.5,
		49.88,
		50.22,
		50.56,
		50.83,
		51.1,
		53.68,
	]:
		_sample(t)
		if t == 22.63 or t == 23.4:
			_shoulder(t)
		var arm: Node3D = study.get_node("Wrist")
		var mesh: MeshInstance3D = study.get_node("Wrist/Palm/Glove")
		var vertex: int = 1778 if t < 26.0 else 4464
		var joint: int = 3 if vertex == 1778 else 15
		var v: Vector3 = mesh.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX][vertex]
		var local: Vector3 = mesh.skin.get_bind_pose(joint) * v
		var p: Vector3 = study.get_node(
				"Wrist/Palm"
		).to_global(study.get_node("Wrist/Palm").get_bone_global_pose(joint) * local)
		var key: Marker3D = study.get_node("Reach/Transmit/Push/InteractPoint")
		var snapshot: Dictionary = study.contact_snapshot()
		print(
				"R ",
				t,
				" tip ",
				_screen(p),
				" wrist ",
				_screen(arm.global_position),
				" cap ",
				_screen(key.global_position),
				" pad_mm ",
				key.to_local(p) * 1000.0,
				" plane ",
				snapshot.gap_mm,
				" ",
				snapshot.brace_mm
		)
		if DisplayServer.get_name() != "headless":
			await process_frame
			await u.screenshot("%s_%d" % [label, roundi(t * 100)])
	hood.show()
	if DisplayServer.get_name() != "headless":
		for t: float in [22.63, 28.74, 43.66, 47.3]:
			_sample(t)
			await process_frame
			await u.screenshot("%s_hud_%d" % [label, roundi(t * 100)])


func _rigid(part: MeshInstance3D) -> PackedVector3Array:
	var raw: PackedVector3Array = part.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	return part.transform * raw


func _tip(index: int) -> Vector3:
	var bone: int = bones[index * 4]
	return palm.to_global(
			palm.get_bone_global_pose(bone) * (glove.skin.get_bind_pose(bone) * points[index])
	)


func _xyz(p: Vector3) -> Array[float]:
	return [p.x, p.y, p.z]


func _xy(p: Vector2) -> Array[float]:
	return [p.x, p.y]


func _shoulder(t: float) -> void:
	var rig: Skeleton3D = battle.get_node("Finn/Model/Armature/Skeleton3D")
	var mesh: MeshInstance3D = rig.get_node("char1")
	var skin: Skin = mesh.skin
	var data: Array = mesh.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = data[Mesh.ARRAY_BONES]
	var influences: PackedFloat32Array = data[Mesh.ARRAY_WEIGHTS]
	var pose: Array[Transform3D] = []
	var armour: Array[bool] = []
	for k: int in skin.get_bind_count():
		var bone: int = skin.get_bind_bone(k)
		if bone < 0:
			bone = rig.find_bone(skin.get_bind_name(k))
		pose.append(rig.global_transform * rig.get_bone_global_pose(bone) * skin.get_bind_pose(k))
		armour.append(rig.get_bone_name(bone) in [&"LeftShoulder", &"LeftArm"])
	var shoulder: Vector3 = rig.to_global(
			rig.get_bone_global_pose(rig.find_bone(&"LeftArm")).origin
	)
	var finger: Vector3 = _tip(1778)
	var uv: Vector2 = _screen(finger)
	var visible_edge: float = INF
	var near: float = INF
	var edge: Vector3
	var edge_id: int = -1
	var step: int = indices.size() / vertices.size()
	var world := PackedVector3Array()
	world.resize(vertices.size())
	var signed := PackedFloat32Array()
	signed.resize(vertices.size())
	var row: Vector3 = lens.to_local(finger)
	var normal: Vector3 = lens.global_basis * Vector3(0, 1, -row.y / row.z)
	for i: int in vertices.size():
		var p := Vector3.ZERO
		for s: int in step:
			var j: int = i * step + s
			if influences[j] > 0.0:
				p += (pose[indices[j]] * vertices[i]) * influences[j]
		world[i] = p
		signed[i] = normal.dot(p - lens.global_position)
		if armour[indices[i * step]] and p.distance_to(shoulder) <= 0.45:
			near = minf(near, p.distance_to(finger))
	# Intersect Finn's skinned triangle edges with the exact image row
	# through the index tip. Measure shoulder distances independently.
	var triangles: PackedInt32Array = data[Mesh.ARRAY_INDEX]
	for i: int in triangles.size():
		var a: int = triangles[i]
		var b: int = triangles[i + 1 if i % 3 < 2 else i - 2]
		if (signed[a] < 0.0) == (signed[b] < 0.0):
			continue
		var hit: Vector3 = world[a].lerp(world[b], signed[a] / (signed[a] - signed[b]))
		var x: float = _screen(hit).x
		if x < visible_edge:
			visible_edge = x
			edge_id = i
			edge = hit
	var gap: float = visible_edge - uv.x if edge_id >= 0 else -1.0
	u.check(edge_id >= 0 and gap > 0.02 and gap < 0.19, "visible gap at %.2f" % t)
	u.check(near > 1.0 and near < 2.1, "cannot reach shoulder at %.2f" % t)
	u.data["shoulder_%.2f" % t] = {
		"tip_world_m": _xyz(finger),
		"tip_uv": _xy(uv),
		"joint_world_m": _xyz(shoulder),
		"joint_uv": _xy(_screen(shoulder)),
		"edge_index": edge_id,
		"edge_world_m": _xyz(edge),
		"edge_uv": _xy(_screen(edge)),
		"horizontal_gap_px_2560": gap * 2560.0,
		"edge_gap_m": finger.distance_to(edge),
		"nearest_vertex_m": near,
		"joint_gap_m": finger.distance_to(shoulder),
		"sleeve_end_world_m": _xyz(wrist.to_global(elbow)),
	}


func _measure() -> void:
	walk = FileAccess.open(u.out_dir.path_join("travel.csv"), FileAccess.WRITE)
	walk.store_line(
			"master_s,wrist_x,wrist_y,wrist_z,tip_u,tip_v,cap_u,cap_v,stroke,thumb_gap_mm,plate_mm"
	)
	var last := Vector3.ZERO
	var previous := 0.0
	var cycles: int = 0
	var frames: int = 0
	var worst_step := 0.0
	var at := 0.0
	for i: int in range(414, 1525):
		var t: float = (i + 0.5) / 30.0
		_sample(t)
		_scan(t)
		var step: float = wrist.position.distance_to(last)
		if frames > 0 and step > worst_step:
			worst_step = step
			at = t
		var stroke: float = fitting.stroke
		if stroke > 0.0 and previous == 0.0:
			cycles += 1
		previous = stroke
		last = wrist.position
		frames += 1
	walk.close()
	u.data["scan"] = {
		"frames": frames,
		"cycles": cycles,
		"min_plate_mm": min_plate * 1000,
		"min_yoke_mm": min_yoke * 1000,
		"sleeve_end_max_u": rear_edge,
		"worst_step_mm": worst_step * 1000,
		"step_at_s": at,
		"min_body_mm": min_case * 1000,
		"worst_body": worst_case,
		"min_key_mm": min_key * 1000,
		"worst_key": worst_key,
		"max_pad_error_mm": press_error * 1000,
		"min_pinch_gap_mm": min_grip * 1000,
		"max_pinch_gap_mm": max_grip * 1000,
		"min_hardware_gap_in_grasp_mm": min_wrist * 1000,
	}
	var reach: Dictionary = u.data["shoulder_22.63"]
	var slip: Dictionary = u.data["shoulder_23.40"]
	var drop: float = reach.sleeve_end_world_m[1] - slip.sleeve_end_world_m[1]
	u.data["elbow_drop_mm"] = drop * 1000.0
	u.check(drop > 0.025 and slip.joint_gap_m > reach.joint_gap_m, "elbow slips after failed reach")
	u.check(cycles == 2, "two pressure cycles at 30 fps")
	u.check(min_plate > 0.0, "no penetration of the wet plate")
	u.check(min_yoke >= 0.0, "clear of breastplate")
	u.check(is_finite(rear_edge) and rear_edge < 0.02, "elbow stays behind left visor rim")
	u.check(worst_step < 0.03, "continuous wrist path")
	u.check(min_case >= -0.0001, "housing clearance")
	u.check(min_key >= -0.0001, "cap clearance")
	u.check(max_grip < 0.00025 and min_grip > -0.0001, "opposing sling contact")
	u.check(press_error < 0.0001, "real thumb vertex follows cap")
	for t: float in [
		28.589,
		28.59,
		28.739,
		28.74,
		29.51,
		34.46,
		34.461,
		34.565,
		35.26,
		36.089,
		36.09,
		36.369,
		36.37,
		40.52,
		40.521,
		40.673,
		41.4,
		43.66,
		44.1,
		45.7,
		47.3,
		48.54,
		49.02,
		49.5,
		49.88,
		50.799,
		50.8,
	]:
		_sample(t)
		var pressure: float = fitting.stroke
		var p: Vector3 = fitting.key.to_local(_tip(4464))
		if t in [28.74, 29.51, 34.46, 36.37, 40.52]:
			u.check(pressure == 1.0 and p.length() < 0.0001, "seated %.3f" % t)
		elif t in [28.739, 34.461, 36.369, 40.521]:
			u.check(pressure > 0.0 and pressure < 1.0, "partial stroke %.3f" % t)
		else:
			u.check(pressure == 0.0, "no transmission %.3f" % t)
		if t in [35.26, 41.4, 43.66, 44.1, 45.7]:
			u.check(p.y > 0.015, "raised pad on receive %.3f" % t)
		if t in [28.74, 34.46, 35.26, 36.37, 40.52, 41.4, 43.66, 44.1, 47.3, 48.54, 49.5]:
			(
					u.data["at_%.2f" % t]
			) = [pressure, _xy(_screen(fitting.key.global_position)), _xyz(1000.0 * p)]
	_sample(28.74)
	var pose: Transform3D = wrist.transform
	var replay: Vector3 = _tip(4464)
	_sample(50.9)
	_sample(28.74)
	u.check(
			pose.is_equal_approx(wrist.transform) and replay.is_equal_approx(_tip(4464)),
			"seek returns the same pose"
	)
	film._game.settings.camera_strength = 0.0
	for t: float in [43.66, 47.3]:
		_sample(t)
		var cap := _screen(fitting.key.global_position)
		u.check(cap.y > 0.95, "reduced motion returns to shore %.2f" % t)
	for t: float in [22.63, 28.74, 36.37, 50.83]:
		_sample(t)
		var focus: Vector2 = _screen(_tip(1778 if t < 25.0 else 4464))
		u.check(
				focus.x > 0.1 and focus.x < 0.6 and focus.y > 0.18 and focus.y < 0.85,
				"reduced motion %.2f" % t
		)
	film._game.settings.camera_strength = 1.0
	_sample(50.83)
	u.check(not fitting.is_visible_in_tree() and wrist.is_visible_in_tree(), "single P15 hand")
	_sample(28.74)
	battle.stop()
	u.check(
			not study.visible and not fitting.is_visible_in_tree() and fitting.stroke == 0.0,
			"stop drops key"
	)
	_sample(53.68)


func _scan(t: float) -> void:
	var skin: Array[Transform3D] = []
	var root_pose: Transform3D = wrist.transform * palm.transform
	for i: int in glove.skin.get_bind_count():
		skin.append(root_pose * palm.get_bone_global_pose(i) * glove.skin.get_bind_pose(i))
	var floor_y: float = INF
	for i: int in points.size():
		var p := Vector3.ZERO
		for k: int in 4:
			var j: int = i * 4 + k
			if weights[j] > 0.0:
				p += (skin[bones[j]] * points[i]) * weights[j]
		probe[i] = p
		floor_y = minf(floor_y, p.y)
	var shell: PackedVector3Array = wrist.transform * forearm.transform * sleeve
	# The open end of the arm must stay behind the left visor rim.
	if t >= 27.0 and t < 46.5:
		for i: int in sleeve.size():
			if sleeve[i].z < -0.0001:
				continue
			var point := study.to_global(shell[i])
			if not lens.is_position_behind(point):
				var screen := _screen(point)
				if screen.y > 0.0 and screen.y < 1.0:
					rear_edge = maxf(rear_edge, screen.x)
	var ring: PackedVector3Array = wrist.transform * cuff
	for p: Vector3 in shell:
		floor_y = minf(floor_y, p.y)
	for p: Vector3 in ring:
		floor_y = minf(floor_y, p.y)
	var cap := Vector2(-1.0, -1.0)
	var offset: float = -1.0
	if fitting.is_visible_in_tree():
		var plane: Transform3D = fitting.transform.affine_inverse()
		var base: Vector3 = fitting.shoe.position
		var thumb: Vector3 = plane * probe[4464] - base
		offset = thumb.y
		cap = _screen(fitting.key.global_position)
		if fitting.stroke > 0.0:
			press_error = maxf(press_error, thumb.length())
			# The operator glances down only for the onset of each call.
			if t <= 29.2 or (t >= 36.09 and t <= 36.72):
				if cap.x < 0.15 or cap.x > 0.55 or cap.y < 0.35 or cap.y > 0.85:
					u.check(false, "key in left frame during glance %.3f" % t)
			elif t >= 31.0 and t < 34.0 and cap.y <= 1.0:
				u.check(false, "eyes back on the beach %.3f" % t)
		var rise: Vector3 = fitting.lead.global_position - fitting.tail.global_position
		if rise.normalized().dot(Vector3.UP) < 0.60:
			u.check(false, "web follows chest up to collar %.3f" % t)
		var corners: AABB = fitting.transform * fitting.get_node("Housing").mesh.get_aabb()
		floor_y = minf(floor_y, corners.position.y)
		var hand: PackedVector3Array = plane * probe
		hand.append_array(plane * shell)
		hand.append_array(plane * ring)
		var yoke: Node3D = study.get_node("Reach/Chest")
		var mount := yoke.transform.affine_inverse() * fitting.transform
		var pinch: bool = t >= 47.3 and t <= 49.02
		var front: float = INF
		var rear: float = INF
		var local_case: float = INF
		var local_key: float = INF
		for i: int in hand.size():
			var p: Vector3 = hand[i]
			var vest: Vector3 = mount * p
			# Undo the two bends in forge.gd before testing the chest shell.
			if vest.x > -0.26 and vest.x < 0.262 and absf(vest.z + 0.063) < 0.345:
				var rib := maxf(0.0, absf(vest.z + 0.063) - 0.105)
				var belly := minf(0.0, vest.x + 0.080)
				var height := vest.y + rib * rib * 1.25 + belly * belly * 3.8
				min_yoke = minf(min_yoke, absf(height + 0.028) - 0.028)
			# The hand crosses the projection of the housing while reaching
			# for Finn. The rear face is the measured y=0 mounting plane.
			if p.y >= 0.0 and absf(p.x) < 0.051 and absf(p.z) < 0.045:
				if absf(p.x) < 0.0225 and absf(p.z) < 0.01425:
					local_key = minf(local_key, p.y - base.y)
					if p.y - base.y < min_key:
						min_key = p.y - base.y
						worst_key = "%.4f %d %s" % [t, i, str(p)]
				else:
					var top: float = 0.0348 if absf(p.x) < 0.0335 and absf(p.z) < 0.0255 else 0.032
					local_case = minf(local_case, p.y - top)
					if p.y - top < min_case:
						min_case = p.y - top
						worst_case = "%.4f %d %s" % [t, i, str(p)]
			if (
					pinch
					and absf(p.x - 0.1565) <= 0.03
					and absf(p.y - 0.0654) <= 0.0145
					and i < probe.size()
			):
				if bones[i * 4] in [13, 14, 15]:
					front = minf(front, p.z - 0.002)
				if bones[i * 4] in [1, 2, 3]:
					rear = minf(rear, -p.z - 0.002)
		if pinch:
			min_wrist = minf(min_wrist, minf(local_key, local_case))
			min_grip = minf(min_grip, minf(front, rear))
			max_grip = maxf(max_grip, maxf(front, rear))
	min_plate = minf(floor_y, min_plate)
	var tip: Vector2 = _screen(study.to_global(probe[1778]))
	var p: Vector3 = wrist.position
	walk.store_line(
			"%.6f,%.7f,%.7f,%.7f,%.6f,%.6f,%.6f,%.6f,%.6f,%.5f,%.5f"
			% [
				t,
				p.x,
				p.y,
				p.z,
				tip.x,
				tip.y,
				cap.x,
				cap.y,
				fitting.stroke,
				offset * 1000,
				floor_y * 1000,
			]
	)


func _bench() -> void:
	var fitting: Node3D = load("res://game/induction/cg/reach/Transmit.tscn").instantiate()
	root.add_child(fitting)
	var cast: MeshInstance3D = fitting.get_node("Housing")
	var bounds: AABB = cast.transform * cast.mesh.get_aabb()
	var slide: MeshInstance3D = fitting.shoe
	var point: Vector3 = fitting.key.position + slide.position
	var dim: AABB = slide.mesh.get_aabb()
	u.check(absf(bounds.position.y) < 0.00001, "flat mounting datum")
	u.check(absf(point.y - 0.048) < 0.00001, "rest height")
	u.check(absf(dim.end.y) < 0.00001, "contact marker on cap")
	fitting.press(1.0)
	var travel: float = point.distance_to(fitting.key.global_position)
	var floor_gap: float = (slide.transform * dim).position.y - 0.0176
	u.check(is_equal_approx(travel, 0.011), "11 mm stroke")
	u.check(floor_gap >= 0.001, "lower seat clearance")
	u.check((cast.transform * cast.mesh.get_aabb()) == bounds, "fixed housing bounds")
	fitting.press(0.0)
	u.check(fitting.key.global_position.is_equal_approx(point), "spring reset")
	u.data["travel_mm"] = travel * 1000.0
	u.data["seat_gap_mm"] = floor_gap * 1000.0
	u.data["size_mm"] = [bounds.size.x * 1000, bounds.size.y * 1000, bounds.size.z * 1000]
	if DisplayServer.get_name() != "headless":
		await _turn(fitting)
	fitting.queue_free()
	await u.frames(3)


func _turn(fitting: Node3D) -> void:
	var fixture := Node3D.new()
	root.add_child(fixture)
	var eye := Camera3D.new()
	fixture.add_child(eye)
	eye.near = 0.004
	eye.far = 3.0
	eye.fov = 25.0
	eye.make_current()
	var sweep := DirectionalLight3D.new()
	fixture.add_child(sweep)
	sweep.light_color = Color(0.98, 0.95, 0.91)
	sweep.light_energy = 1.3
	var fill := DirectionalLight3D.new()
	fixture.add_child(fill)
	fill.light_color = Color(0.53, 0.69, 0.83)
	fill.light_energy = 0.82
	fill.rotation_degrees = Vector3(26.0, -137.0, 0.0)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.14, 0.149, 0.18)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.61, 0.66, 0.76)
	env.ambient_light_energy = 0.59
	eye.environment = env
	var grey: bool = "grey" in args
	fitting.review_mode(grey)
	var label: String = "grey" if grey else "paint"
	var focus := Vector3(0, 0.022, 0)
	for shot: String in ["full", "back", "edge", "rest", "down"]:
		var at := Vector3(0.087, 0.248, 0.17)
		var target: Vector3 = focus
		if shot == "back":
			at = Vector3(-0.064, -0.24, -0.163)
		if shot == "edge":
			at = Vector3(0.235, 0.043, 0.187)
		if shot in ["rest", "down"]:
			at = Vector3(0.061, 0.146, 0.123)
			target = Vector3(0, 0.035, 0)
		sweep.rotation_degrees = Vector3(-56.0, -30.0, 0.0)
		if shot == "edge":
			sweep.rotation_degrees = Vector3(-8.0, -71.0, 0.0)
		if shot == "back":
			sweep.rotation_degrees = Vector3(45.0, 140.0, 0.0)
		fitting.press(1.0 if shot == "down" else 0.0)
		eye.look_at_from_position(at, target)
		await process_frame
		await u.screenshot(label + "_" + shot)
	fixture.queue_free()


class Fixture extends Node:
	var settings: Dictionary = { "camera_strength": 1.0 }
