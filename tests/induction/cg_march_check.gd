extends SceneTree
## Native Orders clock, optics and meshes. The grey witness stage is applied
## only after recording the actual game plates, never inside the game scene.

const Util = preload("res://tests/doom/check_util.gd")
const MARKER := "CG_MARCH_RESULT"

var u: RefCounted
var film: Node
var battle: Node3D
var lens: Camera3D
var actor: Skeleton3D
var ward: Node3D
var gun: Node3D
var hands: Node3D
var args: PackedStringArray
var live: bool
var stock_faces: PackedVector3Array
var support: SkinProbe
var trigger: SkinProbe
var skin: SkinProbe
var triangles: PackedVector3Array
var support_contact := 0.0
var index_contact := 0.0
var pressure_contact := 0.0
var grip_contact := 0.0
var min_clearance := INF
var heel_error := 0.0
var heel_drift := 0.0
var wrist_error := 0.0
var muzzle_cut := 0.0
var nearest_stock := INF
var farthest_stock := 0.0
var groups: Array[PackedInt32Array] = []
var old_heels: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var last_floor: Array[bool] = [false, false]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	args = OS.get_cmdline_user_args()
	live = DisplayServer.get_name() != "headless"
	var stage: Node
	var game: Node
	if live:
		await u.enter_main(false)
		game = u.game_root()
		game.settings.can_save = false
		for i: int in 600:
			if not game.boot_loading():
				break
			await process_frame
		u.check(not game.boot_loading(), "main entry")
		game.start_induction()
		film = game.level.get_node("Orders")
		for i: int in 600:
			if film.active and not film.preparing and film._skip_age >= film.skip_guard:
				break
			await process_frame
		u.check(film.active and not film.preparing, "live prologue")
	else:
		stage = Fixture.new()
		root.add_child(stage)
		var mission := Node.new()
		mission.name = "Mission"
		stage.add_child(mission)
		film = load("res://game/induction/Orders.tscn").instantiate()
		stage.add_child(film)
		film._game = stage
	film.set_process(false)
	battle = film.get_node("RailDrama/Defence")
	ward = battle.get_node("Ward")
	actor = ward.get_node("Model/Armature/Skeleton3D")
	gun = battle.get_node("SevenGun")
	hands = gun.get_node("RifleHands")
	lens = film.get_node("Camera")
	_sample(3.9)
	u.check(lens.current and actor.get_bone_count() == 24, "original rig and game camera")
	u.check(
			actor
			.get_node("char1")
			.get_active_material(0)
			.resource_path
			.ends_with("Porcelain.tres"),
			"Ward body"
	)
	u.check(
			hands.get_node("Support").get_bone_count() == 16
			and hands.get_node("Trigger").get_bone_count() == 16,
			"two articulated hands"
	)
	if live:
		film.get_node("HudLayer").hide()
		for frame: int in [
			0,
			14,
			31,
			45,
			52,
			67,
			78,
			85,
			90,
			93,
			94,
			96,
			99,
			103,
			107,
			112,
			117,
			119,
			122,
			126,
			129,
			134,
			145,
			150,
			154,
			158,
			160,
			162,
			163,
			164,
			165,
			166,
			168,
			186,
			210,
			251,
			284,
			350,
			357,
			360,
			364,
			408,
			1707,
			1740,
			1764,
			1786,
		]:
			var t: float = (frame + 0.5) / 30.0
			_sample(t)
			u.check(lens.current and lens.is_inside_tree(), "production camera " + str(frame))
			await process_frame
			await u.screenshot("M%04d" % frame)
		if not "plates" in args:
			await _inspect()
		_sample(5.65)
		film.skip()
		u.check(
				not hands.is_visible_in_tree() and game.player.camera.current,
				"atomic skip and controls"
		)
		game.open_main_menu()
		await u.frames(4)
	else:
		_metrics()
		stage.queue_free()
		await u.frames(3)
	u.finish(MARKER)


func _sample(t: float) -> void:
	film.elapsed = t
	if live:
		film._sample_timeline(t, false)
	else:
		film._front_frame(t, false)


func _metrics() -> void:
	_contacts()
	skin = SkinProbe.new(actor.get_node("char1"), actor)
	var collar := SkinProbe.new(actor.get_node("Gorget/Enamel"), actor)
	_boots()
	var csv := FileAccess.open(u.out_dir.path_join("march.csv"), FileAccess.WRITE)
	csv.store_line(
			"frame,time_s,x,y,z,muzzle_u,muzzle_v,light,stock_skin_distance_mm,"
			+ "right_shoulder_lateral_mm,left_wrist_error_mm,right_wrist_error_mm"
	)
	var last_eye := Vector3.ZERO
	var view := Vector3.ZERO
	var muzzle := Vector2.ZERO
	var leading: float = INF
	var fastest: float = 0
	var rightmost: float = 0
	var cloth: ShaderMaterial = actor.get_node("Plate/Pennant/Cloth").material_override
	for frame: int in 167:
		var t: float = (frame + 0.5) / 30.0
		_sample(t)
		var eye: Vector3 = battle.to_local(lens.global_position)
		var screen: Vector2 = (
				lens.unproject_position(gun.get_node("Muzzle").global_position)
				/ root.get_visible_rect().size
		)
		var light: float = battle.get_node("Firelight").light_energy
		var stock: float = 0
		var lateral: float = 0
		var left: float = 0
		var right: float = 0
		if frame < 166:
			skin.evaluate(battle)
			_planted(t)
			collar.evaluate(gun)
			stock = _seat(collar)
			var bone_position: Vector3 = actor.get_bone_global_pose(
					actor.find_bone("RightArm")
			).origin
			var point: Vector3 = gun.to_local(actor.to_global(bone_position))
			lateral = absf(point.x - hands.STOCK.x) * 1.32
			rightmost = maxf(rightmost, lateral)
			var mount: Vector3 = actor.get_bone_global_pose(actor.find_bone("LeftArm")).origin
			u.check(gun.to_local(actor.to_global(mount)).x < -0.22, "support comes from left")
			left = _wrist("Support", "LeftHand")
			right = _wrist("Trigger", "RightHand")
			wrist_error = maxf(wrist_error, maxf(left, right))
			nearest_stock = minf(nearest_stock, stock)
			farthest_stock = maxf(farthest_stock, stock)
			u.check(lens.fov == (53 if frame < 94 else 61), "lens before visor")
			u.check(
					ward.visible
					and hands.get_node("Support").visible
					and not hands.get_node("SupportArm/Sleeve").visible,
					"same body through two angles"
			)
			if frame >= 95:
				var speed: float = (last_eye.z - eye.z) * 30.0
				leading = minf(leading, speed)
				fastest = maxf(fastest, speed)
			if frame in [99, 103, 107]:
				var pin: Vector3 = actor.to_global(
						actor.get_bone_global_pose(actor.find_bone("Spine01"))
						* actor.get_node("Plate/Pennant").position
				)
				var lamp: OmniLight3D = battle.get_node("Firelight")
				print(
						"MARCH pennant ",
						frame,
						" energy ",
						light,
						" range ",
						lamp.omni_range,
						" pin ",
						pin.distance_to(lamp.global_position)
				)
				u.check(
						actor.get_node("Plate/Pennant/Cloth").material_override == cloth,
						"pennant material identity"
				)
				u.check(
						(light > 0.0) == (frame != 107)
						and pin.distance_to(lamp.global_position) < lamp.omni_range,
						"actual flash covers pack"
				)
			if frame >= 145:
				var helmet: MeshInstance3D = actor.get_node("Helm/Head/Enamel")
				var relative: Transform3D = (
						battle.global_transform.affine_inverse()
						* actor.global_transform
						* actor.get_bone_global_pose(actor.find_bone("Head"))
				)
				var posed: PackedVector3Array = (
						relative
						* helmet.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
				)
				for vertex: Vector3 in posed:
					min_clearance = minf(min_clearance, eye.distance_to(vertex))
		else:
			muzzle_cut = (screen - muzzle).length()
			var delta: float = rad_to_deg(view.angle_to(lens.global_basis.z))
			print("MARCH cut ", muzzle, " -> ", screen, " lens change ", delta, " deg")
			u.check(
					muzzle_cut < 0.0005 and delta < 2.1 and lens.fov == 72.0,
					"same muzzle line at visor cut"
			)
		last_eye = eye
		view = lens.global_basis.z
		muzzle = screen
		csv.store_csv_line(
				PackedStringArray(
						[
							frame,
							t,
							eye.x,
							eye.y,
							eye.z,
							screen.x,
							screen.y,
							light,
							1000 * stock,
							1000 * lateral,
							1000 * left,
							1000 * right,
						]
				)
		)
	csv.close()
	print(
			"MARCH feet mm ",
			heel_error * 1000,
			" planted drift mm ",
			heel_drift * 1000,
			" camera m/s ",
			leading,
			" to ",
			fastest
	)
	print(
			"MARCH stock mm ",
			nearest_stock * 1000,
			" to ",
			farthest_stock * 1000,
			" lateral mm ",
			rightmost * 1000,
			" wrists mm ",
			wrist_error * 1000,
			" helmet clearance ",
			min_clearance
	)
	u.check(leading > 0 and fastest < 6, "crane tracks forward on the full second shot")
	u.check(min_clearance > lens.near, "visor outside near plane")
	u.check(heel_error < 0.001 and heel_drift < 0.001, "boot soles on the shore")
	u.check(wrist_error < 0.0003, "both arms reach without stretching")
	# Lateral alignment is measured to the moving humeral pivot, while
	# contact itself is checked against the skinned outer shoulder rim.
	u.check(rightmost < 0.08 and farthest_stock < 0.003, "right shoulder plate within 3 mm")
	u.data["bearing_mm"] = [nearest_stock * 1000, farthest_stock * 1000, wrist_error * 1000]
	u.data["sole_mm"] = [heel_error * 1000, heel_drift * 1000]
	u.data["clearance_mm"] = min_clearance * 1000
	u.data["camera_forward_m_s"] = [leading, fastest]
	_neighbours()


func _wrist(glove: String, bone: String) -> float:
	var joint: Vector3 = actor.to_global(actor.get_bone_global_pose(actor.find_bone(bone)).origin)
	var hand: Node3D = hands.get_node(glove)
	return joint.distance_to(hand.to_global(Vector3(-1.8, 0, 0)))


func _seat(plate: SkinProbe) -> float:
	var gap: float = INF
	for j: int in plate.points.size():
		var p: Vector3 = plate.at(j)
		if p.z < 0.12 or p.z > 0.27 or absf(p.x) > 0.1 or p.y < 0.04 or p.y > 0.22:
			continue
		for i: int in range(0, stock_faces.size(), 3):
			var q: Vector3 = _nearest(p, stock_faces[i], stock_faces[i + 1], stock_faces[i + 2])
			gap = minf(gap, p.distance_to(q))
	return gap * 1.32


func _neighbours() -> void:
	var old: Node3D = battle.get_node("KnockStudy/Wrist")
	for t: float in [
		5.53,
		7.54,
		11.91,
		12.25,
		13.8,
		22.63,
		28.74,
		36.37,
		51.1,
		53.68,
		54.69,
		55.4,
		56.92,
		56.93,
		58.75,
		59.66,
	]:
		_sample(t)
		var new_hand: Node3D = hands.get_node("Support")
		u.check(
				not ward.visible
				and not (old.is_visible_in_tree() and new_hand.is_visible_in_tree()),
				"single left hand " + str(t)
		)
		u.check(
				new_hand.is_visible_in_tree() == (t < 12.23 or (t >= 56.93 and t < 59.64)),
				"rifle support timing " + str(t)
		)
		if t in [53.68, 54.69]:
			u.check(old.is_visible_in_tree(), "knock retained")
	_sample(3.9)
	var first: Transform3D = gun.transform
	_sample(58.75)
	_sample(3.9)
	u.check(gun.transform.is_equal_approx(first), "reverse seek")
	battle.stop()
	u.check(not hands.is_visible_in_tree(), "clean stop")


func _gun_shape() -> void:
	var source: MeshInstance3D = gun.get_node(
			"Model"
	).find_children("*", "MeshInstance3D", true, false)[0]
	var data: Array = source.mesh.surface_get_arrays(0)
	var source_points: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var points: PackedVector3Array = (
			(gun.global_transform.affine_inverse() * source.global_transform)
			* source_points
	)
	var faces: PackedInt32Array = data[Mesh.ARRAY_INDEX]
	for j: int in faces:
		triangles.append(points[j])
	for j: int in range(0, triangles.size(), 3):
		if maxf(triangles[j].z, maxf(triangles[j + 1].z, triangles[j + 2].z)) > 0.18:
			stock_faces.append_array(triangles.slice(j, j + 3))


func _distance(p: Vector3) -> float:
	var d: float = INF
	for i: int in range(0, triangles.size(), 3):
		var a: Vector3 = triangles[i]
		var b: Vector3 = triangles[i + 1]
		var c: Vector3 = triangles[i + 2]
		if p.z + d < minf(a.z, minf(b.z, c.z)) or p.z - d > maxf(a.z, maxf(b.z, c.z)):
			continue
		var q: Vector3 = _nearest(p, a, b, c)
		d = minf(d, p.distance_to(q))
	return d


func _nearest(p: Vector3, a: Vector3, b: Vector3, c: Vector3) -> Vector3:
	var n: Vector3 = (b - a).cross(c - a)
	if (
			n.length_squared() > 1e-20
			and (b - a).cross(p - a).dot(n) >= 0.0
			and (c - b).cross(p - b).dot(n) >= 0.0
			and (a - c).cross(p - c).dot(n) >= 0.0
	):
		return p - n * (p - a).dot(n) / n.length_squared()
	var q: Vector3 = Geometry3D.get_closest_point_to_segment(p, a, b)
	var r: Vector3 = Geometry3D.get_closest_point_to_segment(p, b, c)
	var s: Vector3 = Geometry3D.get_closest_point_to_segment(p, c, a)
	if r.distance_squared_to(p) < q.distance_squared_to(p):
		q = r
	return s if s.distance_squared_to(p) < q.distance_squared_to(p) else q


func _contacts() -> void:
	_gun_shape()
	support = SkinProbe.new(hands.get_node("Support/Glove"), hands.get_node("Support"))
	trigger = SkinProbe.new(hands.get_node("Trigger/Glove"), hands.get_node("Trigger"))
	_sample(3.12)
	support.evaluate(gun)
	trigger.evaluate(gun)
	for id: int in [1041, 1482, 2156, 2856, 3469, 4468]:
		var gap: float = _distance(support.at(id))
		print("MARCH fore ", id, " mm ", gap * 1000)
		support_contact = maxf(support_contact, gap)
	for id: int in [951, 2431, 2732, 3745, 4468]:
		var gap: float = _distance(trigger.at(id))
		print("MARCH grip ", id, " mm ", gap * 1000)
		grip_contact = maxf(grip_contact, gap)
	var fired: Vector3 = trigger.at(1772)
	index_contact = _distance(fired)
	_sample(3.28 - 0.02)
	trigger.evaluate(gun)
	var released: Vector3 = trigger.at(1772)
	pressure_contact = _distance(released)
	print(
			"MARCH index pressed ",
			fired,
			" mm ",
			1000 * index_contact,
			" rest ",
			released,
			" mm ",
			pressure_contact * 1000
	)
	u.check(support_contact < 0.0018, "fore-end held at five fingers and palm")
	u.check(grip_contact < 0.002, "trigger-side palm, thumb and three lower digits bear weight")
	u.check(
			index_contact < 0.001 and pressure_contact > 0.0025 and pressure_contact < 0.006,
			"trigger press and release on skinned index"
	)
	u.check(
			absf(fired.x) < 0.01
			and fired.y > 0.018
			and fired.y < 0.031
			and fired.z < -0.064
			and fired.z > -0.071,
			"contact inside trigger guard"
	)
	(
			u.data["local_contact_mm"]
	) = [support_contact * 1000, grip_contact * 1000, index_contact * 1000, pressure_contact * 1000]


func _boots() -> void:
	groups = [PackedInt32Array(), PackedInt32Array()]
	for j: int in skin.points.size():
		var p: Vector3 = skin.points[j]
		if p.y < 0.006:
			groups[0 if p.x < 0 else 1].append(j)
	print("MARCH sole vertices ", groups[0].size(), " ", groups[1].size())


func _planted(t: float) -> void:
	for side: int in 2:
		var cycle: float = fposmod((t - battle.FIRST_STEP) / battle.CADENCE - side, 2.0)
		var down: bool = cycle <= 0.71
		if down:
			var low: float = INF
			var center: Vector3 = Vector3.ZERO
			for index: int in groups[side]:
				var contact: Vector3 = skin.at(index)
				low = minf(low, contact.y)
				center += contact
			center /= float(groups[side].size())
			heel_error = maxf(heel_error, absf(low + 0.028))
			if last_floor[side]:
				heel_drift = maxf(heel_drift, center.distance_to(old_heels[side]))
			else:
				old_heels[side] = center
		last_floor[side] = down


func _inspect() -> void:
	_sample(3.90)
	# Restrict this test camera to the actual actor, bolter and hands. A
	# soft grey fill keeps the weathered enamel and shoulder trim legible.
	for subject: Node3D in [ward, gun]:
		for piece: GeometryInstance3D in subject.find_children(
				"*",
				"GeometryInstance3D",
				true,
				false
		):
			piece.layers = 1 << 17
	gun.get_node("Spark").hide()
	lens.cull_mask = 1 << 17
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.375, 0.375, 0.375)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.WHITE
	env.ambient_light_energy = 1.38
	lens.environment = env
	var key := DirectionalLight3D.new()
	key.light_energy = 1.92
	key.light_cull_mask = 1 << 17
	root.add_child(key)
	lens.fov = 36.0
	var mark: Vector3 = battle.route(3.9) + Vector3(0, 1.015, 0)
	for label: String in [
		"Front",
		"Right",
		"Left",
		"Support",
		"Trigger",
		"Under",
		"Shoulder",
		"Stock",
		"Butt",
		"Helmet",
	]:
		var focus: Vector3 = mark
		var eye: Vector3 = mark + Vector3(0, 0, -3.65)
		if label == "Right":
			eye = mark + Vector3(3.77, 0, 0.21)
		if label == "Left":
			eye = mark + Vector3(-3.77, 0, 0.21)
		if label in ["Front", "Right", "Left"]:
			eye = battle.to_global(eye)
			focus = battle.to_global(focus)
		else:
			focus = gun.to_global(Vector3(0, 0.042, -0.213))
			if label == "Support":
				eye = gun.to_global(Vector3(-0.73, -0.099, -0.42))
			if label == "Trigger":
				eye = gun.to_global(Vector3(0.874, 0.063, -0.090))
			if label == "Under":
				eye = gun.to_global(Vector3(0.471, -0.745, -0.365))
			if label == "Shoulder":
				focus = gun.to_global(Vector3(0, 0.075, 0.142))
				eye = gun.to_global(Vector3(0.522, 0.207, 0.032))
			if label == "Stock":
				focus = gun.to_global(Vector3(0, 0.09, 0.13))
				eye = gun.to_global(Vector3(0.154, 0.515, 0.103))
			if label == "Butt":
				focus = gun.to_global(Vector3(0.03, 0.099, 0.07))
				eye = gun.to_global(Vector3(0.492, 0.457, -0.354))
			if label == "Helmet":
				(
						focus
				) = actor.to_global(
						actor.get_bone_global_pose(actor.find_bone("Head")).origin
						+ Vector3(0, 5, 6)
				)
				eye = focus + battle.global_basis * Vector3(-0.28, 0.126, -1.24)
		lens.look_at_from_position(eye, focus)
		key.look_at_from_position(eye + Vector3.UP * 1.4 + lens.global_basis.x * 0.64, focus)
		await process_frame
		await u.screenshot("Ward_" + label)
	key.queue_free()
	# Isolate the actual animated shell against a diagnostic green world.
	# The counted mask is separate from both the stage and the game plates.
	env.background_color = Color.GREEN
	for frame: int in [93, 94]:
		_sample((frame + 0.5) / 30.0)
		lens.environment = env
		lens.cull_mask = 1 << 17
		gun.hide()
		await process_frame
		await RenderingServer.frame_post_draw
		var image: Image = root.get_texture().get_image()
		var covered: int = 0
		var lower_right: int = 0
		for y: int in image.get_height():
			for x: int in image.get_width():
				var color: Color = image.get_pixel(x, y)
				if color.g > 0.82 and color.r < 0.22 and color.b < 0.22:
					continue
				covered += 1
				if x * 2 >= image.get_width() and y * 2 >= image.get_height():
					lower_right += 1
		var area: float = float(covered) / (image.get_width() * image.get_height())
		var corner: float = float(lower_right) / maxi(covered, 1)
		u.data["armor_" + str(frame)] = [area, corner]
		print("MARCH shoulder ", frame, " silhouette ", area, " in corner ", corner)
		u.check(area > 0.14 and area < 0.40 and corner > 0.51, "right shoulder crosses cut")
	gun.show()


class SkinProbe:
	var points: PackedVector3Array
	var bones: PackedInt32Array
	var weights: PackedFloat32Array
	var bindings: PackedInt32Array
	var source: MeshInstance3D
	var rig: Skeleton3D
	var offsets: Array[Transform3D] = []
	var index: PackedInt32Array

	func _init(mesh: MeshInstance3D, skeleton: Skeleton3D) -> void:
		source = mesh
		rig = skeleton
		var data: Array = mesh.mesh.surface_get_arrays(0)
		points = data[Mesh.ARRAY_VERTEX]
		weights = data[Mesh.ARRAY_WEIGHTS]
		bones = data[Mesh.ARRAY_BONES]
		index = data[Mesh.ARRAY_INDEX]
		for j: int in source.skin.get_bind_count():
			var key: StringName = source.skin.get_bind_name(j)
			bindings.append(rig.find_bone(key) if key else source.skin.get_bind_bone(j))
		offsets.resize(bindings.size())

	func evaluate(space: Node3D) -> void:
		var relative: Transform3D = space.global_transform.affine_inverse() * rig.global_transform
		for j: int in bindings.size():
			(
					offsets[j]
			) = relative * rig.get_bone_global_pose(bindings[j]) * source.skin.get_bind_pose(j)

	func at(j: int) -> Vector3:
		var p := Vector3.ZERO
		for k: int in 4:
			var id: int = j * 4 + k
			if weights[id] > 0:
				p += (offsets[bones[id]] * points[j]) * weights[id]
		return p


class Fixture extends Node:
	var settings: Dictionary = { "camera_strength": 1.0 }
