extends SceneTree
## D54-HALL step 4 (docs/execution/D54-HALL.md): lateral lanes of the main hall.
## Enters M1 (V2Hall) from the real GameRoot (enemies parked) and checks:
## - lane width outside every pier (outer aisles x 18-21 / 39-42 on pier rows 7/9/11) and the
##   corridor-to-aisle turn (row 6): rays at 0.3 / 1.0 / 1.6 m every 0.25 m along z against
##   static layer 1 (walls, piers, pews, barrels, cover); narrowest width >= 2.0 m;
## - a player capsule (r 0.45, h 1.7) hugging the wall and a Xeno capsule (r 0.38, h 1.7)
##   hugging the pier sweep past each other through every outer pier lane with cast_motion
##   (no contact) and keep >= 0.4 m between their surfaces (side-step margin);
## - the real FpsPlayer controller (script intent, walk speed) walks carpet -> around a pier ->
##   side aisle -> side corridor -> back to the nave on both sides without getting stuck, and the
##   Xeno capsule sweeps the same polyline without contact;
## - navigation (agent r 0.5) reaches every waypoint from the carpet;
## - from the aisle entrance the next landmark (tall stained glass of row 12, south hall end) is
##   in unobstructed sight.
## Prints D54_HALL_LANES lines and D54_HALL_LANES_RESULT checks=N failures=M.
##   engine-cli check run --project <game> --script res://tests/d54/hall_lanes.gd \
##       --resolution 1280x720 --label D54-HALL-LANES

const Util = preload("res://tests/doom/check_util.gd")
const MIN_LANE := 2.0
const PLAYER_R := 0.45
const XENO_R := 0.38
const BODY_H := 1.7
const SIDE_STEP := 0.4
const PIER_ROWS: Array[int] = [7, 9, 11]
## Left route; the right route mirrors x around 30.
const ROUTE_LEFT: Array[Vector3] = [
	Vector3(30.0, 0, 40.0), Vector3(26.0, 0, 38.5), Vector3(19.6, 0, 38.0), Vector3(19.6, 0, 31.5),
	Vector3(19.6, 0, 25.5), Vector3(19.5, 0, 18.8), Vector3(17.4, 0, 16.5), Vector3(25.5, 0, 16.5),
	Vector3(28.0, 0, 20.0), Vector3(30.0, 0, 22.0),
]

var u: Object
var game: Node
var level: Node3D
var player: CharacterBody3D
var space: PhysicsDirectSpaceState3D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	await u.enter_main(false)
	game = u.game_root()
	game.set(&"v2_intro_enabled", false)
	game.call(&"start_v2_mission")
	var loaded := false
	for i in 400:
		var current: Variant = game.get(&"level")
		if current != null and String((current as Node).get(&"level_id")) == "v2_hall":
			loaded = true
			break
		await process_frame
	u.check(loaded, "M1 v2_hall loaded")
	if not loaded:
		u.finish("D54_HALL_LANES_RESULT")
		return
	await u.frames(20)
	level = game.get(&"level") as Node3D
	var tutorial: Node = game.get_node_or_null("TutorialLayer/Tutorial")
	if tutorial != null and tutorial.has_method(&"stop"):
		tutorial.call(&"stop")
	_park_enemies()
	player = game.get(&"player") as CharacterBody3D
	player.set(&"invulnerable", true)
	player.call(&"set_input_owner", &"script")
	space = level.get_world_3d().direct_space_state
	_check_widths()
	_check_pass_by()
	_check_nav()
	_check_sightlines()
	for side in ["left", "right"]:
		await _walk_route(side)
	u.finish("D54_HALL_LANES_RESULT")


func _park_enemies() -> void:
	var mission: Node = level.get_node_or_null("Mission")
	if mission != null:
		mission.set_physics_process(false)
		mission.set_process(false)
	var enemies: Node = level.get_node_or_null("Enemies")
	if enemies == null:
		return
	var i := 0
	for node in enemies.get_children():
		if node is Node3D:
			(node as Node3D).global_position = Vector3(80.0 + float(i), 0.05, 80.0)
			node.set_physics_process(false)
			node.set_process(false)
			i += 1


func _mirror(p: Vector3, side: String) -> Vector3:
	return Vector3(60.0 - p.x, p.y, p.z) if side == "right" else p


func _ray_x(from: Vector3, dx: float) -> float:
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3(dx, 0, 0), 1)
	var hit: Dictionary = space.intersect_ray(q)
	if hit.is_empty():
		return from.x + dx
	return (hit["position"] as Vector3).x


## Narrowest free width across the outer aisle between z0 and z1 (rays from the aisle centre).
func _lane_width(centre_x: float, z0: float, z1: float) -> Array:
	var narrow := INF
	var at_z := z0
	var z := z0
	while z <= z1 + 0.001:
		for y in [0.3, 1.0, 1.6]:
			var c := Vector3(centre_x, y, z)
			var lo := _ray_x(c, -4.0)
			var hi := _ray_x(c, 4.0)
			var w := hi - lo
			if w < narrow:
				narrow = w
				at_z = z
		z += 0.25
	return [narrow, at_z]


func _check_widths() -> void:
	var narrowest := INF
	for side in ["left", "right"]:
		var cx := 19.5 if side == "left" else 40.5
		for row in PIER_ROWS:
			var z0 := float(row) * 3.0 + 0.1
			var res := _lane_width(cx, z0, z0 + 2.8)
			var key := "lane_%s_pier_row%d" % [side, row]
			u.data[key] = [snappedf(float(res[0]), 0.01), snappedf(float(res[1]), 0.01)]
			print("D54_HALL_LANES %s width=%.2f at z=%.2f" % [key, res[0], res[1]])
			u.check(float(res[0]) >= MIN_LANE, "%s outer lane %.2f m >= %.1f m" % [key, res[0], MIN_LANE])
			narrowest = minf(narrowest, float(res[0]))
		# Corridor-to-aisle turn: row 6 (z 18-21) between the outer wall and the barrel.
		var turn := _lane_width(cx, 18.1, 20.9)
		var tkey := "lane_%s_turn_row6" % side
		u.data[tkey] = [snappedf(float(turn[0]), 0.01), snappedf(float(turn[1]), 0.01)]
		print("D54_HALL_LANES %s width=%.2f at z=%.2f" % [tkey, turn[0], turn[1]])
		u.check(float(turn[0]) >= MIN_LANE, "%s %.2f m >= %.1f m" % [tkey, turn[0], MIN_LANE])
		narrowest = minf(narrowest, float(turn[0]))
	u.data["narrowest_lane_m"] = snappedf(narrowest, 0.01)


func _capsule(radius: float) -> PhysicsShapeQueryParameters3D:
	var shape := CapsuleShape3D.new()
	shape.radius = radius
	shape.height = BODY_H
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.collision_mask = 1
	return q


## Sweep a capsule (feet at `from`) to `to`; returns the safe fraction (1.0 = no contact).
func _sweep(radius: float, from: Vector3, to: Vector3) -> float:
	var q := _capsule(radius)
	q.transform = Transform3D(Basis.IDENTITY, from + Vector3(0, BODY_H * 0.5 + 0.06, 0))
	q.motion = to - from
	var res: PackedFloat32Array = space.cast_motion(q)
	if res.is_empty():
		return 0.0
	return res[0]


## Free edges [lo, hi] of the outer aisle between z0 and z1: the innermost obstacle on the wall
## side and the outermost on the pier side, over all probe heights (conservative corridor).
func _free_edges(centre_x: float, z0: float, z1: float) -> Array:
	var lo := -INF
	var hi := INF
	var z := z0
	while z <= z1 + 0.001:
		for y in [0.3, 1.0, 1.6]:
			var c := Vector3(centre_x, y, z)
			lo = maxf(lo, _ray_x(c, -4.0))
			hi = minf(hi, _ray_x(c, 4.0))
		z += 0.1
	return [lo, hi]


func _check_pass_by() -> void:
	for side in ["left", "right"]:
		var cx := 19.5 if side == "left" else 40.5
		for row in PIER_ROWS:
			# The pier span (z row*3 .. row*3+3). Pews stand against the outer wall in the open
			# rows between the piers, where the aisle is open to the nave, so the sweep stays on
			# the pier span. The player keeps to the wall-side free edge, the xeno to the pier
			# side, moving in opposite directions.
			var z0 := float(row) * 3.0 + 0.1
			var z1 := float(row) * 3.0 + 2.9
			var edges := _free_edges(cx, z0 - PLAYER_R, z1 + PLAYER_R)
			var lo: float = edges[0]
			var hi: float = edges[1]
			var px := lo + PLAYER_R + 0.05
			var xx := hi - XENO_R - 0.05
			var fp := _sweep(PLAYER_R, Vector3(px, 0, z0), Vector3(px, 0, z1))
			var fx := _sweep(XENO_R, Vector3(xx, 0, z1), Vector3(xx, 0, z0))
			var gap := absf(xx - px) - PLAYER_R - XENO_R
			var key := "passby_%s_row%d" % [side, row]
			u.data[key] = [snappedf(lo, 0.01), snappedf(hi, 0.01), snappedf(fp, 0.01), snappedf(fx, 0.01), snappedf(gap, 0.01)]
			print("D54_HALL_LANES %s free=%.2f..%.2f gap=%.2f" % [key, lo, hi, gap])
			u.check(fp >= 0.999 and fx >= 0.999,
				"%s: player and xeno capsules sweep the pier lane without contact (%.2f / %.2f)" % [key, fp, fx])
			u.check(gap >= SIDE_STEP, "%s: %.2f m between the two bodies >= %.1f m" % [key, gap, SIDE_STEP])


func _check_nav() -> void:
	var region := level.get_node("Generated/Navigation") as NavigationRegion3D
	var map: RID = region.get_navigation_map()
	u.data["nav_polygons"] = region.navigation_mesh.get_polygon_count()
	for side in ["left", "right"]:
		var start := _mirror(ROUTE_LEFT[0], side)
		for i in range(1, ROUTE_LEFT.size()):
			var to := _mirror(ROUTE_LEFT[i], side)
			var path := NavigationServer3D.map_get_path(map, start, to, true)
			var ok := path.size() >= 2 and Vector2(path[path.size() - 1].x, path[path.size() - 1].z).distance_to(Vector2(to.x, to.z)) < 0.8
			u.check(ok, "nav (agent r 0.5) reaches %s waypoint %d %s" % [side, i, str(to)])


func _check_sightlines() -> void:
	for side in ["left", "right"]:
		var eye := _mirror(Vector3(19.5, 1.6, 19.5), side)
		var targets := {
			"window_row12": _mirror(Vector3(18.4, 3.0, 37.5), side),
			"hall_south_end": _mirror(Vector3(19.5, 1.6, 43.5), side),
		}
		for key in targets:
			var q := PhysicsRayQueryParameters3D.create(eye, targets[key], 1)
			var hit: Dictionary = space.intersect_ray(q)
			u.check(hit.is_empty(), "%s aisle entrance sees %s" % [side, key])


func _walk_route(side: String) -> void:
	var route: Array[Vector3] = []
	for p in ROUTE_LEFT:
		route.append(_mirror(p, side))
	# Xeno capsule sweeps the same polyline.
	var xeno_ok := true
	for i in range(1, route.size()):
		if _sweep(XENO_R, route[i - 1], route[i]) < 0.999:
			xeno_ok = false
			print("D54_HALL_LANES xeno sweep blocked %s leg %d" % [side, i])
	u.check(xeno_ok, "%s route: xeno capsule sweeps every leg without contact" % side)
	player.global_position = route[0] + Vector3(0, 0.05, 0)
	player.velocity = Vector3.ZERO
	await u.frames(3)
	var intent: Object = player.get(&"intent")
	var reached := 0
	var frames_used := 0
	var budget := 60 * 40
	var stuck := false
	for i in range(1, route.size()):
		var target := route[i]
		var best := INF
		var since_best := 0
		while frames_used < budget:
			var to := target - player.global_position
			to.y = 0.0
			var d := to.length()
			if d < 0.45:
				reached += 1
				break
			player.rotation.y = atan2(-to.x, -to.z)
			intent.set(&"move", Vector2(0, 1))
			await physics_frame
			frames_used += 1
			if d < best - 0.02:
				best = d
				since_best = 0
			else:
				since_best += 1
			if since_best > 90:
				stuck = true
				print("D54_HALL_LANES player stuck %s leg %d at %s" % [side, i, str(player.global_position)])
				break
		if stuck or frames_used >= budget:
			break
	intent.set(&"move", Vector2.ZERO)
	await u.frames(3)
	u.data["walk_%s" % side] = [reached, route.size() - 1, frames_used]
	print("D54_HALL_LANES walk %s reached=%d/%d frames=%d" % [side, reached, route.size() - 1, frames_used])
	u.check(reached == route.size() - 1, "%s route: the real player controller walks carpet -> pier -> aisle -> corridor -> nave (%d/%d)" % [side, reached, route.size() - 1])
