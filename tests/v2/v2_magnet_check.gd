extends SceneTree
## D40-MAGNET (docs/design_v2.md §19, docs/execution/D40-MAGNET.md), rendered: chainsword
## magnetism in V2. Real swings (weapon_system.start_swing with the V2 chainsword) at a stationary
## training xeno placed around the marine in the V2 hall:
##   57 deg / 2 m      -> the swing turns toward it, lunges, and the chainsword hit lands;
##   100 deg or 4 m    -> no magnet, no hit;
##   one enemy in the arc and one at 57 deg -> no magnet (the aimed swing stays);
##   enemy at 57 deg behind a wall -> no magnet (line of sight);
##   lunge into a wall -> the marine never passes the wall;
##   classic mode (defence off) -> no magnet;
##   right after a magnet swing the mouse turns the view freely (no lock, no snap back);
##   damage of a magnet hit equals an aimed hit (no damage change).
##   engine-cli check run --project <game> --script <game>/tests/v2/v2_magnet_check.gd --label D40-MAGNET
## Prints V2_MAGNET_RESULT checks=N failures=M.

const Util = preload("res://tests/doom/check_util.gd")
const XENO := "res://game/v2/training/TrainingXeno.tscn"

var u: Util
var game: Node
var player: CharacterBody3D
var weapons: Node
var level: Node
var enemies: Node
var hits: Array = []
var home := Vector3(30, 0.05, 40.5)
var sword: Resource


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	await u.enter_main(false)
	game = u.game_root()
	game.set("v2_intro_enabled", false)
	game.get_node("MenuLayer/Menus").call(&"start_mission")
	await u.frames(30)
	level = game.get("level")
	player = game.get("player")
	weapons = player.get("weapons")
	enemies = level.get_node("Enemies")
	for n in enemies.get_children():
		n.queue_free()
	player.call(&"set_input_owner", &"script")
	player.set(&"invulnerable", true)
	sword = game.get("v2_chainsword")
	root.get_node("/root/CombatEvents").connect(
			&"hit_landed",
			func(
					info: Object
			) -> void: hits.append(
					[info.get("target"), String(info.get("weapon_id")), float(info.get("damage"))]
			)
	)
	await u.frames(4)
	u.check(bool(player.get("defence_enabled")), "V2 mission: defence (V2 rules) on")
	# 1. Just outside the arc: 57 deg right, 2 m.
	var r := await _swing_case(57.0, 2.0)
	u.check(r["magnet"], "57 deg / 2 m: the swing is pulled toward the xeno")
	u.check(r["hit"], "57 deg / 2 m: the chainsword hit lands")
	u.check(
			absf(float(r["turn"])) > 1.0 and absf(float(r["turn"])) <= 30.5,
			"57 deg: turn is small and capped at 30 deg (%.1f)" % float(r["turn"])
	)
	u.check(
			float(r["moved"]) > 0.05 and float(r["moved"]) <= 1.05,
			"57 deg: lunge forward at most 1 m (%.2f m)" % float(r["moved"])
	)
	u.data["case_57"] = r
	var magnet_damage := float(r["damage"])
	# Same xeno in the arc, aimed: damage reference.
	var aimed := await _swing_case(10.0, 2.0)
	u.check(not aimed["magnet"] and aimed["hit"], "10 deg (in the arc): aimed hit, no magnet")
	u.check(
			is_equal_approx(magnet_damage, float(aimed["damage"])),
			"magnet hit damage equals an aimed hit (%.1f / %.1f)"
			% [magnet_damage, float(aimed["damage"])]
	)
	# 2. Too wide / too far.
	var wide := await _swing_case(100.0, 2.0)
	u.check(not wide["magnet"] and not wide["hit"], "100 deg: no magnet, no hit")
	var far := await _swing_case(57.0, 4.0)
	u.check(not far["magnet"] and not far["hit"], "4 m: no magnet, no hit")
	var left := await _swing_case(-65.0, 2.2)
	u.check(
			left["magnet"] and left["hit"] and float(left["turn"]) < -1.0,
			"-65 deg (left): pulled to the left and hits (turn %.1f)" % float(left["turn"])
	)
	# 3. One already in the arc: no magnet toward the side one.
	var both := await _two_case()
	u.check(
			not both["magnet"] and both["front_hit"] and not both["side_hit"],
			"an enemy in the arc keeps the aimed swing (no pull to the 57 deg one)"
	)
	# 4. Lunge into a wall.
	await _wall_case()
	# 5. Free look right after the magnet swing.
	await _free_look_case()
	# 6. Classic rules: no magnet.
	player.set(&"defence_enabled", false)
	var classic := await _swing_case(57.0, 2.0)
	u.check(not classic["magnet"] and not classic["hit"], "classic (defence off): no magnet")
	player.set(&"defence_enabled", true)
	u.finish("V2_MAGNET_RESULT")


## Place one stationary xeno at `angle` degrees (positive = right) and `dist` metres, swing once.
func _swing_case(angle: float, dist: float) -> Dictionary:
	_place()
	await u.frames(3)
	var x := _spawn_at(angle, dist)
	await u.frames(4)
	var yaw0: float = player.rotation.y
	var pos0 := player.global_position
	hits.clear()
	weapons.set(&"magnet_target", null)
	weapons.call(&"start_swing", sword)
	await u.frames(1)
	var magnet: bool = weapons.get("magnet_target") == x
	await u.frames(40)
	var hit := false
	var damage := 0.0
	for h in hits:
		if h[0] == x and h[1] == "chainsword":
			hit = true
			damage = h[2]
	var turn := rad_to_deg(wrapf(yaw0 - player.rotation.y, -PI, PI))
	var moved := Vector2(
			player.global_position.x - pos0.x,
			player.global_position.z - pos0.z
	).length()
	if is_instance_valid(x):
		x.queue_free()
	await u.frames(20)
	return {
		"magnet": magnet,
		"hit": hit,
		"turn": snappedf(turn, 0.1),
		"moved": snappedf(moved, 0.01),
		"damage": damage,
	}


func _two_case() -> Dictionary:
	_place()
	await u.frames(3)
	var front := _spawn_at(0.0, 2.0)
	var side := _spawn_at(57.0, 2.0)
	await u.frames(4)
	hits.clear()
	weapons.set(&"magnet_target", null)
	weapons.call(&"start_swing", sword)
	await u.frames(1)
	var magnet: bool = weapons.get("magnet_target") != null
	await u.frames(40)
	var front_hit := hits.any(func(h: Array) -> bool: return h[0] == front)
	var side_hit := hits.any(func(h: Array) -> bool: return h[0] == side)
	for n in [front, side]:
		if is_instance_valid(n):
			n.queue_free()
	await u.frames(20)
	return { "magnet": magnet, "front_hit": front_hit, "side_hit": side_hit }


## A wall right in front: the xeno at 57 deg is in the open, the lunge heads at the wall corner.
func _wall_case() -> void:
	_place()
	await u.frames(3)
	var wall := StaticBody3D.new()
	wall.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.4, 3.0, 4.0)
	shape.shape = box
	wall.add_child(shape)
	level.add_child(wall)
	# Wall 0.75 m to the right of the marine, parallel to its forward line.
	wall.global_position = player.global_position + _dir(90.0) * 0.95 + Vector3(0, 1.5, 0)
	var x := _spawn_at(60.0, 2.4)
	# Put the xeno beyond the wall so it is blocked from view.
	x.global_position = player.global_position + _dir(70.0) * 2.4
	await u.frames(4)
	hits.clear()
	weapons.set(&"magnet_target", null)
	weapons.call(&"start_swing", sword)
	await u.frames(1)
	u.check(
			weapons.get("magnet_target") == null,
			"a xeno behind a wall does not pull the swing (line of sight)"
	)
	wall.queue_free()
	await u.frames(30)
	# A waist-high wall across the lunge path (30 deg right, the capped turn): the eye still sees
	# the xeno at 60 deg / 2.6 m over it, so the magnet starts, but the body must stop at the wall.
	_place()
	await u.frames(3)
	var low := StaticBody3D.new()
	low.collision_mask = 0
	var low_shape := CollisionShape3D.new()
	var low_box := BoxShape3D.new()
	low_box.size = Vector3(2.0, 1.0, 0.2)
	low_shape.shape = low_box
	low.add_child(low_shape)
	level.add_child(low)
	var lunge_dir := _dir(30.0)
	low.global_position = player.global_position + lunge_dir * 0.9 + Vector3(0, 0.5, 0)
	low.rotation.y = player.rotation.y - deg_to_rad(30.0)
	x.global_position = player.global_position + _dir(60.0) * 2.6
	await u.frames(4)
	var start := player.global_position
	weapons.set(&"magnet_target", null)
	weapons.call(&"start_swing", sword)
	await u.frames(1)
	u.check(
			weapons.get("magnet_target") == x,
			"low wall: the xeno is seen over it, the magnet starts"
	)
	await u.frames(40)
	var along := (player.global_position - start).dot(lunge_dir)
	var face_gap := (low.global_position - player.global_position).dot(lunge_dir) - 0.1
	(
			u.data["wall_lunge"]
	) = { "along": snappedf(along, 0.01), "gap_to_face": snappedf(face_gap, 0.01) }
	u.check(
			along < 0.5 and face_gap > 0.3,
			"the lunge stops at the wall, never through it (moved %.2f m, %.2f m from its face)"
			% [along, face_gap]
	)
	if is_instance_valid(x):
		x.queue_free()
	low.queue_free()
	await u.frames(20)


func _free_look_case() -> void:
	_place()
	await u.frames(3)
	var x := _spawn_at(57.0, 2.0)
	await u.frames(4)
	weapons.call(&"start_swing", sword)
	await u.frames(10)
	var yaw_after: float = player.rotation.y
	var intent: Object = player.get("intent")
	intent.set(&"look", Vector2(-0.6, 0.0))
	await u.frames(2)
	var turned := rad_to_deg(wrapf(player.rotation.y - yaw_after, -PI, PI))
	u.check(
			turned > 20.0,
			"right after the magnet swing the look input turns the view at once (%.1f deg)" % turned
	)
	var yaw_mid: float = player.rotation.y
	await u.frames(30)
	u.check(
			absf(rad_to_deg(wrapf(player.rotation.y - yaw_mid, -PI, PI))) < 0.5,
			"no snap back or drift after the swing"
	)
	u.check(not bool(player.call(&"melee_magnet_active")), "the magnet is over by then")
	if is_instance_valid(x):
		x.queue_free()
	await u.frames(20)


# ---------- helpers ----------


func _place() -> void:
	player.global_position = home
	player.rotation.y = 0.0
	player.set(&"pitch", 0.0)
	(player.get("head") as Node3D).rotation.x = 0.0
	player.set(&"velocity", Vector3.ZERO)
	(player.get("intent") as Object).call(&"clear")


## Horizontal direction `angle` degrees right of the marine's forward (-Z at yaw 0).
func _dir(angle: float) -> Vector3:
	return Basis(Vector3.UP, player.rotation.y - deg_to_rad(angle)) * Vector3(0, 0, -1)


func _dir_from(p: Vector3) -> Vector3:
	var d := player.global_position - p
	d.y = 0.0
	return d.normalized()


func _spawn_at(angle: float, dist: float) -> Node3D:
	var x: Node3D = (load(XENO) as PackedScene).instantiate()
	x.set(&"stationary", true)
	enemies.add_child(x)
	x.global_position = player.global_position + _dir(angle) * dist
	var to := player.global_position - x.global_position
	x.rotation.y = atan2(to.x, to.z)
	return x
