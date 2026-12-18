extends SceneTree
## D54-HALL step 1 (docs/execution/D54-HALL.md): measure the main hall clear height.
## Enters M1 (V2Hall) from the real GameRoot, then at the entrance (z 44, first hall bay inside
## the vestibule mouth at z 45), mid nave (z 28) and in front of the altar (z 14) on the carpet
## axis (x 30) finds the lowest underside of the main structure overhead: every triangle vertex of
## the vault/beam/rib meshes (Generated/Ceilings, Generated/Navigation/Walls and nodes in group
## `d54_hall_structure`) inside a 1.5 x 1.5 m column around the point and above 2 m. The carpet
## axis is a longitudinal vault rib line, and the column also spans the nearest transverse rib.
## Chandeliers, candles and props are not structure.
## Also casts a physics ray straight up (collision ceiling) for reference.
## Each review view also records the lights whose range touches the camera frustum (32-light
## compatibility limit, same rule as tests/v2/v2_light_probe.gd) and the mission entry's cold
## first frame (ms).
## Mode argument: `before` records the baseline; `after` (default) also checks each point is
## 1.5 x BEFORE_M (+-3 %). Screenshots <mode>_entry/mid/altar.png from fixed player poses with the
## default FOV land in $CHECK_OUT (copied to docs/execution/D54-HALL/ by the card executor).
##   engine-cli check run --project <game> --script res://tests/d54/hall_measure.gd \
##       --resolution 1280x720 --label D54-HALL-MEASURE -- before|after

const Util = preload("res://tests/doom/check_util.gd")
const AXIS_X := 30.0
const POINTS: Array = [["entry", 44.0], ["mid", 28.0], ["altar", 14.0]]
const HALF_COLUMN := 0.75
const MAX_LIGHTS := 32
## Review screenshots use the pre-D54-FEEL vertical FOV so before/after compare the real hall,
## not a wider lens (brief B §二: verify height and lanes first, then tune the camera).
const REVIEW_FOV := 70.0
## Cold first frame of the mission entry on the baseline (`-- before`, run
## 20261211-051342-D54-HALL-MEASURE-BEFORE3-6b17): 1857.7 ms (it includes the hall load). The
## raised hall must not make it more than 15 % slower.
const BEFORE_FIRST_FRAME_MS := 1857.7
const FIRST_FRAME_SLACK := 1.15
## Baseline clear heights (m) measured on main 53daaa5c/fb26ef32 by `-- before`.
const BEFORE_M: Dictionary = {"entry": 3.54, "mid": 3.54, "altar": 3.54}  # run ...BEFORE3-6b17
const TARGET_SCALE := 1.5
const TOLERANCE := 0.03
## Fixed review poses: [name, feet position, look-at point]; same in before and after runs.
const VIEWS: Array = [
	["entry", Vector3(30.0, 0.0, 47.5), Vector3(30.0, 3.2, 20.0)],
	["mid", Vector3(30.0, 0.0, 31.0), Vector3(30.0, 3.0, 8.0)],
	["altar", Vector3(30.0, 0.0, 17.5), Vector3(30.0, 2.6, 6.0)],
]

var u: Object
var game: Node
var level: Node3D
var mode: String = "after"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if OS.get_cmdline_user_args().has("before"):
		mode = "before"
	u = Util.new(self)
	await u.enter_main(false)
	game = u.game_root()
	game.set(&"v2_intro_enabled", false)
	var t0 := Time.get_ticks_usec()
	game.call(&"start_v2_mission")
	var call_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	var last := Time.get_ticks_usec()
	await process_frame
	var first_ms := float(Time.get_ticks_usec() - last) / 1000.0
	u.data["entry_call_ms"] = snappedf(call_ms, 0.1)
	u.data["entry_first_frame_ms"] = snappedf(first_ms, 0.1)
	var loaded := false
	for i in 400:
		var current: Variant = game.get(&"level")
		if current != null and String((current as Node).get(&"level_id")) == "v2_hall":
			loaded = true
			break
		await process_frame
	u.check(loaded, "M1 v2_hall loaded")
	if not loaded:
		u.finish("D54_HALL_MEASURE_RESULT")
		return
	await u.frames(20)
	level = game.get(&"level") as Node3D
	var tutorial: Node = game.get_node_or_null("TutorialLayer/Tutorial")
	if tutorial != null and tutorial.has_method(&"stop"):
		tutorial.call(&"stop")
	_park_enemies()
	var line := "D54_HALL_MEASURE %s" % mode
	for point in POINTS:
		var key: String = point[0]
		var z: float = point[1]
		var h := _structure_clearance(Vector3(AXIS_X, 0.0, z))
		var ray := _ray_ceiling(Vector3(AXIS_X, 0.3, z))
		u.data["%s_clear_m" % key] = snappedf(h, 0.001)
		u.data["%s_ray_m" % key] = snappedf(ray, 0.001)
		line += " %s=%.3f(ray %.3f)" % [key, h, ray]
		u.check(h < INF and h > 2.0, "%s: structure found overhead (%.3f m)" % [key, h])
		if mode == "after":
			var base: float = float(BEFORE_M[key])
			var ratio := h / base
			u.data["%s_ratio" % key] = snappedf(ratio, 0.001)
			u.check(absf(ratio - TARGET_SCALE) <= TARGET_SCALE * TOLERANCE,
				"%s: clear height %.3f m = %.3f x baseline %.3f m (target 1.5 +-3%%)" % [key, h, ratio, base])
	print(line)
	print("D54_HALL_MEASURE entry_call_ms=%.1f first_frame_ms=%.1f" % [call_ms, first_ms])
	if mode == "after":
		u.check(first_ms <= BEFORE_FIRST_FRAME_MS * FIRST_FRAME_SLACK,
			"cold first frame %.1f ms <= baseline %.1f ms x %.2f" % [first_ms, BEFORE_FIRST_FRAME_MS, FIRST_FRAME_SLACK])
	await _screenshots()
	u.finish("D54_HALL_MEASURE_RESULT")


func _park_enemies() -> void:
	var mission: Node = level.get_node_or_null("Mission")
	if mission != null:
		mission.set_physics_process(false)
		mission.set_process(false)
	var i := 0
	var enemies: Node = level.get_node_or_null("Enemies")
	if enemies == null:
		return
	for node in enemies.get_children():
		if node is Node3D:
			(node as Node3D).global_position = Vector3(80.0 + float(i), 0.05, 80.0)
			node.set_physics_process(false)
			node.set_process(false)
			i += 1


func _structure_meshes() -> Array[MeshInstance3D]:
	var found: Array[MeshInstance3D] = []
	var roots: Array[Node] = []
	for path in ["Generated/Ceilings", "Generated/Navigation/Walls"]:
		var n: Node = level.get_node_or_null(path)
		if n != null:
			roots.append(n)
	for n in get_nodes_in_group(&"d54_hall_structure"):
		if level.is_ancestor_of(n):
			roots.append(n)
	for r in roots:
		if r is MeshInstance3D:
			found.append(r as MeshInstance3D)
		for child in r.find_children("*", "MeshInstance3D", true, false):
			if not found.has(child):
				found.append(child as MeshInstance3D)
	return found


## Lowest structure vertex above 2 m inside the HALF_COLUMN square column centred on `at`.
func _structure_clearance(at: Vector3) -> float:
	var best := INF
	var hc := HALF_COLUMN
	for mi in _structure_meshes():
		if not mi.is_visible_in_tree() or mi.mesh == null:
			continue
		var aabb := mi.global_transform * mi.get_aabb()
		if aabb.position.x > at.x + hc or aabb.end.x < at.x - hc:
			continue
		if aabb.position.z > at.z + hc or aabb.end.z < at.z - hc:
			continue
		if aabb.end.y < 2.0:
			continue
		var xf := mi.global_transform
		for s in mi.mesh.get_surface_count():
			var arrays: Array = mi.mesh.surface_get_arrays(s)
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var idx: PackedInt32Array = PackedInt32Array()
			if arrays[Mesh.ARRAY_INDEX] != null:
				idx = arrays[Mesh.ARRAY_INDEX]
			var count := idx.size() if not idx.is_empty() else verts.size()
			for t in range(0, count - 2, 3):
				var a: Vector3 = xf * verts[idx[t] if not idx.is_empty() else t]
				var b: Vector3 = xf * verts[idx[t + 1] if not idx.is_empty() else t + 1]
				var c: Vector3 = xf * verts[idx[t + 2] if not idx.is_empty() else t + 2]
				if maxf(a.y, maxf(b.y, c.y)) < 2.0:
					continue
				best = minf(best, _clip_min_y([a, b, c], at, hc))
	return best


## Lowest y of a triangle clipped to the vertical square column |x-at.x|,|z-at.z| <= hc (and
## above 2 m); INF when the triangle misses the column (Sutherland-Hodgman on four planes).
func _clip_min_y(poly: Array, at: Vector3, hc: float) -> float:
	var planes: Array = [
		[Vector3(1, 0, 0), at.x + hc], [Vector3(-1, 0, 0), -(at.x - hc)],
		[Vector3(0, 0, 1), at.z + hc], [Vector3(0, 0, -1), -(at.z - hc)],
	]
	var pts: Array = poly
	for pl in planes:
		var n: Vector3 = pl[0]
		var d: float = pl[1]
		var out: Array = []
		for i in pts.size():
			var p: Vector3 = pts[i]
			var q: Vector3 = pts[(i + 1) % pts.size()]
			var dp := n.dot(p) - d
			var dq := n.dot(q) - d
			if dp <= 0.0:
				out.append(p)
			if (dp <= 0.0) != (dq <= 0.0):
				out.append(p.lerp(q, dp / (dp - dq)))
		pts = out
		if pts.is_empty():
			return INF
	var low := INF
	for p in pts:
		var v: Vector3 = p
		if v.y >= 2.0:
			low = minf(low, v.y)
	return low


func _ray_ceiling(from: Vector3) -> float:
	var space := level.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3(0, 30.0, 0), 0xFFFFFFFF)
	q.collide_with_areas = false
	var hit: Dictionary = space.intersect_ray(q)
	if hit.is_empty():
		return INF
	return (hit["position"] as Vector3).y


func _screenshots() -> void:
	var player: Node3D = game.get("player") as Node3D
	player.set(&"invulnerable", true)
	player.call(&"set_input_owner", &"script")
	var cam: Camera3D = player.get("camera") as Camera3D
	# D54-FEEL camera: set_base_fov() refits the per-frame FOV; older cameras only had base_fov.
	if cam.has_method(&"set_base_fov"):
		cam.call(&"set_base_fov", REVIEW_FOV)
	elif cam.get(&"base_fov") != null:
		cam.set(&"base_fov", REVIEW_FOV)
	for v in VIEWS:
		var key: String = v[0]
		player.global_position = (v[1] as Vector3) + Vector3(0, 0.05, 0)
		await u.frames(3)
		var eye: Vector3 = player.call(&"eye_position")
		var d: Vector3 = (v[2] as Vector3) - eye
		player.rotation.y = atan2(-d.x, -d.z)
		var pitch := atan2(d.y, Vector2(d.x, d.z).length())
		player.set(&"pitch", pitch)
		(player.get("head") as Node3D).rotation.x = pitch
		await u.frames(10)
		await RenderingServer.frame_post_draw
		u.data["%s_fov" % key] = snappedf(cam.fov, 0.1)
		u.check(absf(cam.fov - REVIEW_FOV) < 0.5, "%s view rendered at the review FOV %.1f (%.1f)" % [key, REVIEW_FOV, cam.fov])
		var counts := _lights_in_view(cam)
		u.data["%s_lights" % key] = counts
		print("D54_HALL_MEASURE %s lights_in_view=%d total=%d" % [key, counts[0], counts[1]])
		if mode == "after":
			u.check(int(counts[0]) <= MAX_LIGHTS, "%s view: %d lights in view <= %d" % [key, counts[0], MAX_LIGHTS])
		await RenderingServer.frame_post_draw
		var grey := _grey(root.get_viewport().get_texture().get_image())
		u.data["%s_grey" % key] = grey
		print("D54_HALL_MEASURE %s grey mean=%.1f centre=%.1f upper=%.1f" % [key, grey[0], grey[1], grey[2]])
		var path: String = await u.screenshot("%s_%s" % [mode, key])
		u.data["%s_shot" % key] = path
	print("D54_HALL_MEASURE fov=%.1f keep_aspect=%d" % [cam.fov, cam.keep_aspect])


## [positional lights whose range touches the frustum, visible positional lights in the level]
## (rule copied from tests/v2/v2_light_probe.gd: distance-faded lights past begin + length skip).
func _lights_in_view(cam: Camera3D) -> Array:
	var planes := cam.get_frustum()
	var in_view := 0
	var total := 0
	for node in level.find_children("*", "Light3D", true, false):
		var light := node as Light3D
		if light is DirectionalLight3D or not light.is_visible_in_tree() or light.light_energy <= 0.0:
			continue
		total += 1
		var r := float(light.get(&"omni_range")) if light is OmniLight3D else float(light.get(&"spot_range"))
		if light.distance_fade_enabled and cam.global_position.distance_to(light.global_position) \
				> light.distance_fade_begin + light.distance_fade_length:
			continue
		var inside := true
		for plane in planes:
			if plane.distance_to(light.global_position) > r:
				inside = false
				break
		if inside:
			in_view += 1
	return [in_view, total]


## [mean, centre half, upper third] grey (Rec.601 luma, 0-255), as tests/v2/v2_light_probe.gd.
func _grey(img: Image) -> Array:
	img.convert(Image.FORMAT_RGB8)
	var s := img.get_size()
	return [
		snappedf(_mean(img, Rect2i(Vector2i.ZERO, s)), 0.1),
		snappedf(_mean(img, Rect2i(s / 4, s / 2)), 0.1),
		snappedf(_mean(img, Rect2i(Vector2i.ZERO, Vector2i(s.x, s.y / 3))), 0.1),
	]


func _mean(img: Image, rect: Rect2i) -> float:
	var total := 0.0
	var n := 0
	for y in range(rect.position.y, rect.end.y, 2):
		for x in range(rect.position.x, rect.end.x, 2):
			var c := img.get_pixel(x, y)
			total += (0.299 * c.r + 0.587 * c.g + 0.114 * c.b) * 255.0
			n += 1
	return total / maxf(float(n), 1.0)
