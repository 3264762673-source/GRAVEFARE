extends SceneTree
## D-49-LEVEL check (docs/execution/D49-LEVEL.md), rendered, from the real entry scene:
## - M1 V2Hall still has every D-43/D-47/D-48 node: HeavyGate, ArmorCore, 12 pickup pads,
##   Relay, both SiegeGates, Evac, IntroShot, OpeningPack, FlankLeft/FlankRight;
## - the arena owns six D51 red fuel-drum props (PROP-D51-BARREL/Barrel.tscn, power_box.gd rules,
##   3 per side) placed at the gate mouths and side aisles, clear of pads, Relay, Evac and gates;
## - a real bolter shot detonates one barrel through the existing damageable/receive_hit path,
##   the blast is one 4 m CombatEvents.explosion, the existing ExplosionFX plays, the audio
##   director plays its `explosion` cue, and a xeno standing 2.2 m away is killed by it;
## - a kicked enemy body also detonates a barrel through the existing KickSensor;
## - three C4 low-wall covers sit in the baked navigation, are below the camera line and leave
##   the centre/flank routes walkable (spawn->relay, spawn->evac, both flank starts->relay,
##   spawn->behind the approach cover);
## - the enemy budget is untouched: alive cap 19, opening pack 6, 2 x (5+5+8+4) = 44 minors.
## Screenshots: d49_arena_wide.png (hall layout), d51_barrel.png (new drum close-up),
##   d51_barrel_blast.png (real blast peak).
##   engine-cli check run --project <game> --script res://tests/v2/d49_level_check.gd \
##       --resolution 1280x720 --label D49-LEVEL --timeout 400

const Util = preload("res://tests/doom/check_util.gd")
const XENO := "res://game/v2/enemies/Xeno.tscn"
const BARREL_NAMES: Array[String] = [
	"BarrelLeft_0", "BarrelLeft_1", "BarrelLeft_2",
	"BarrelRight_0", "BarrelRight_1", "BarrelRight_2",
]
const COVER_NAMES: Array[String] = ["CoverLeft", "CoverRight", "CoverApproach"]

var u: Util
var game: Node
var level: Node3D
var player: CharacterBody3D
var weapons: Node
var intent: Object
var mission: Node
var barrels: Array[Node3D] = []
var explosions: Array = []
var kills: Array = []
var cues: Array[StringName] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	await u.enter_main(false)
	game = u.game_root()
	game.set(&"v2_intro_enabled", false)
	game.call(&"start_v2_mission")
	var loaded := await _wait_until(func() -> bool:
		var current: Variant = game.get(&"level")
		return current != null and String(current.get(&"level_id")) == "v2_hall", 300)
	u.check(loaded, "M1 v2_hall loaded")
	if not loaded:
		u.finish("D49_LEVEL_RESULT")
		return
	await u.frames(20)
	level = game.get(&"level") as Node3D
	player = game.get(&"player") as CharacterBody3D
	weapons = player.get(&"weapons")
	intent = player.get(&"intent")
	mission = level.get_node("Mission")
	var tutorial: Node = game.get_node_or_null("TutorialLayer/Tutorial")
	if tutorial != null and tutorial.has_method(&"stop"):
		tutorial.call(&"stop")
	player.set(&"invulnerable", true)
	player.call(&"set_input_owner", &"script")

	var bus: Node = root.get_node("/root/CombatEvents")
	bus.connect(&"explosion", func(pos: Vector3, radius: float) -> void:
		explosions.append([pos, radius]))
	bus.connect(&"enemy_killed", func(enemy: Node3D, info: Object) -> void:
		kills.append([enemy, info]))
	var audio: Node = game.get_node_or_null("AudioDirector")
	if audio != null:
		audio.connect(&"cue_played", func(id: StringName, _pos: Vector3, _positional: bool) -> void:
			cues.append(id))

	await _check_layout()
	await _check_cover_and_nav()
	await _check_budget()
	await _park_enemies()
	await _check_arena_wide()
	await _check_barrel_look()
	await _check_gun_blast()
	await _check_kick_blast()
	u.finish("D49_LEVEL_RESULT")


func _wait_until(condition: Callable, max_frames: int) -> bool:
	for i in max_frames:
		if bool(condition.call()):
			return true
		await process_frame
	return false


# ---------- layout ----------

func _check_layout() -> void:
	for path in ["Generated/Navigation/Props/Relay", "GateLeft", "GateRight", "Evac", "IntroShot", "OpeningPack",
			"FlankLeft", "FlankRight", "HeavyWeapon/HeavyGate", "ArmorCore/Cache",
			"Mission", "Enemies"]:
		u.check(level.get_node_or_null(path) != null, "key node exists: %s" % path)
	var pads: Array[Node] = []
	var arsenal := level.get_node("Arsenal")
	for node in arsenal.get_children():
		if node.is_in_group(&"weapon_pickup"):
			pads.append(node)
	u.data["pickup_pads"] = pads.size()
	u.check(pads.size() == 12, "12 weapon pickup pads still exist (%d)" % pads.size())
	var holder := level.get_node_or_null("Arena/Barrels") as Node3D
	u.check(holder != null, "Arena/Barrels holder exists")
	if holder == null:
		return
	for barrel_name in BARREL_NAMES:
		var barrel := holder.get_node_or_null(barrel_name) as Node3D
		u.check(barrel != null, "explosive prop exists: %s" % barrel_name)
		if barrel != null:
			barrels.append(barrel)
	u.data["barrels"] = barrels.size()
	u.check(barrels.size() == 6, "6 explosive arena props (3 left / 3 right)")
	var left := 0
	var right := 0
	for barrel in barrels:
		u.check(barrel.has_method(&"explode") and barrel.has_method(&"receive_hit"),
			"%s uses the existing damageable explosive script" % String(barrel.name))
		u.check(barrel.is_in_group(&"power_box") and barrel.is_in_group(&"damageable")
			and barrel.is_in_group(&"kickable"), "%s has the existing explosive groups" % String(barrel.name))
		u.check(not bool(barrel.get(&"is_exploded")), "%s starts intact" % String(barrel.name))
		u.check(barrel.has_meta(&"d49_barrel"), "%s is marked by the D49 builder" % String(barrel.name))
		if barrel.global_position.x < 30.0:
			left += 1
		else:
			right += 1
	u.check(left == 3 and right == 3, "barrels split 3 left / 3 right (%d/%d)" % [left, right])
	# Existing rules are kept (no new explosion numbers): 30 hp, 4 m, 120 enemy / 35 player.
	for barrel in barrels:
		u.check(is_equal_approx(float(barrel.get(&"health")), 30.0)
			and is_equal_approx(float(barrel.get(&"radius")), 4.0)
			and is_equal_approx(float(barrel.get(&"enemy_damage")), 120.0)
			and is_equal_approx(float(barrel.get(&"player_damage")), 35.0),
			"%s keeps the existing 30 hp / 4 m / 120-35 blast" % String(barrel.name))
		var sensor := barrel.get_node_or_null("KickSensor") as Area3D
		u.check(sensor != null and (sensor.collision_mask & 4) != 0,
			"%s KickSensor still sees enemy layer 4" % String(barrel.name))
		# D51-BARREL: the visual is the GameStudio-catalog red drum, not the classic power box.
		u.check(barrel.scene_file_path == "res://assets/models/PROP-D51-BARREL/Barrel.tscn",
			"%s instances the D51 red barrel scene (%s)" % [String(barrel.name), barrel.scene_file_path])
		var visual: Node3D = barrel.get_node_or_null("Intact/Visual") as Node3D
		var glb_mesh: MeshInstance3D = null
		if visual != null:
			glb_mesh = visual.get_node_or_null("Barrel_01") as MeshInstance3D
		var glb_mat: StandardMaterial3D = null
		if glb_mesh != null:
			glb_mat = glb_mesh.get_active_material(0) as StandardMaterial3D
		# D52-BARREL-GLB: the wrapper now instances the GameStudio-adopted GLB, whose own
		# embedded material must keep the 1K PBR maps (no black placeholder).
		u.check(visual != null and visual.scene_file_path.ends_with("Barrel_01_1k.glb")
			and glb_mat != null and glb_mat.albedo_texture != null
			and glb_mat.normal_texture != null and glb_mat.metallic_texture != null,
			"%s intact visual is the converted GLB with embedded PBR maps (%s)" % [
				String(barrel.name), visual.scene_file_path if visual != null else "<null>"])
	# Placement: away from the protected set pieces.
	var relay := level.get_node("Generated/Navigation/Props/Relay") as Node3D
	var evac := level.get_node("Evac") as Node3D
	var gate_left := level.get_node("GateLeft") as Node3D
	var gate_right := level.get_node("GateRight") as Node3D
	var closest_pad := INF
	var min_relay := INF
	var min_evac := INF
	var min_gate := INF
	for barrel in barrels:
		var p: Vector3 = barrel.global_position
		u.check(absf(p.y) < 0.1, "%s stands on the hall floor" % String(barrel.name))
		min_relay = minf(min_relay, p.distance_to(relay.global_position))
		min_evac = minf(min_evac, p.distance_to(evac.global_position))
		min_gate = minf(min_gate, minf(p.distance_to(gate_left.global_position), p.distance_to(gate_right.global_position)))
		for pad in pads:
			closest_pad = minf(closest_pad, p.distance_to((pad as Node3D).global_position))
	u.data["closest_pad_m"] = snappedf(closest_pad, 0.01)
	u.data["min_relay_m"] = snappedf(min_relay, 0.01)
	u.data["min_evac_m"] = snappedf(min_evac, 0.01)
	u.data["min_gate_m"] = snappedf(min_gate, 0.01)
	u.check(closest_pad > 2.0, "barrels stay clear of pickup pads (closest %.2f m)" % closest_pad)
	u.check(min_relay > 5.5, "barrels stay off Relay (closest %.2f m)" % min_relay)
	u.check(min_evac > 6.0, "barrels stay off Evac (closest %.2f m)" % min_evac)
	u.check(min_gate > 4.0, "barrels stay off the siege gates (closest %.2f m)" % min_gate)


func _check_cover_and_nav() -> void:
	var region := level.get_node("Generated/Navigation") as NavigationRegion3D
	var eye := player.call(&"eye_position") as Vector3
	var spawn := (level.call(&"spawn_transform") as Transform3D).origin
	var covers := 0
	for cover_name in COVER_NAMES:
		var cover := level.get_node_or_null("Generated/Navigation/Props/%s" % cover_name) as Node3D
		u.check(cover != null, "cover exists: %s" % cover_name)
		if cover == null:
			continue
		covers += 1
		var body := cover.get_node_or_null("Collision") as StaticBody3D
		var shape := cover.get_node_or_null("Collision/CollisionShape3D") as CollisionShape3D
		u.check(body != null and (body.collision_layer & 1) != 0, "%s has layer-1 static cover collision" % cover_name)
		u.check(shape != null and shape.shape is BoxShape3D, "%s has a box cover shape" % cover_name)
		var top := 0.0
		if body != null and shape != null and shape.shape is BoxShape3D:
			top = body.position.y + shape.position.y + (shape.shape as BoxShape3D).size.y * 0.5
		u.data["%s_top_m" % cover_name] = snappedf(top, 0.01)
		u.check(top < 1.5 and top < eye.y, "%s stays below the camera line (top %.2f m)" % [cover_name, top])
		u.check(cover.global_position.distance_to(spawn) > 5.0,
			"%s is not in the spawn camera face" % cover_name)
	u.data["covers"] = covers
	u.check(covers == 3, "3 low-wall covers in the hall")
	var polygons := region.navigation_mesh.get_polygon_count()
	u.data["nav_polygons"] = polygons
	u.check(polygons >= 80, "navigation keeps at least the old 80 polygons (%d)" % polygons)
	var map: RID = region.get_navigation_map()
	await u.frames(3)
	var targets := {
		"spawn_relay": spawn,
		"spawn_evac": spawn,
		"flank_left": (level.get_node("FlankLeft") as Node3D).global_position,
		"flank_right": (level.get_node("FlankRight") as Node3D).global_position,
		"spawn_behind_cover": spawn,
	}
	var relay := level.get_node("Generated/Navigation/Props/Relay") as Node3D
	var evac := level.get_node("Evac") as Node3D
	var ends := {
		"spawn_relay": relay.global_position + Vector3(0, 0, 2.6),
		"spawn_evac": evac.global_position + Vector3(0, 0, 1.5),
		"flank_left": relay.global_position + Vector3(0, 0, 2.6),
		"flank_right": relay.global_position + Vector3(0, 0, 2.6),
		"spawn_behind_cover": Vector3(30.0, 0.05, 32.0),
	}
	for key in targets:
		var from: Vector3 = targets[key]
		var to: Vector3 = ends[key]
		var path := NavigationServer3D.map_get_path(map, from, to, true)
		var length := 0.0
		for k in range(1, path.size()):
			length += path[k].distance_to(path[k - 1])
		var end_ok := path.size() >= 2 and _flat(path[path.size() - 1]).distance_to(_flat(to)) < 1.0
		u.data["nav_%s" % key] = snappedf(length, 0.01)
		u.check(end_ok, "navigation path %s is complete" % key)


func _check_budget() -> void:
	u.check(int(mission.get(&"alive_cap")) == 19, "alive cap stays 19")
	u.check(int(mission.get(&"alive_cap_ceiling")) == 19, "alive cap ceiling stays 19")
	u.check(int(mission.get(&"peak_refill_target")) == 0, "peak refill target stays 0")
	u.check(int(mission.get(&"opening_pack")) == 6, "opening pack stays 6")
	var sizes: PackedInt32Array = mission.get(&"wave_sizes")
	var minors := 0
	for size in sizes:
		minors += int(size) * 2
	u.data["wave_minors"] = minors
	u.check(int(mission.get(&"wave_count")) == 4 and minors == 44,
		"44 wave minors stay unchanged (%d)" % minors)
	var enemies: Array = level.members(&"enemy")
	u.data["approach_enemies"] = enemies.size()
	u.check(enemies.size() == 6, "arena props add no enemies to the opening approach (%d)" % enemies.size())


func _park_enemies() -> void:
	mission.set_physics_process(false)
	mission.set_process(false)
	var i := 0
	for node in level.get_node("Enemies").get_children():
		if node is Node3D:
			(node as Node3D).global_position = Vector3(80.0 + float(i), 0.05, 80.0)
			node.set_physics_process(false)
			node.set_process(false)
			i += 1


# ---------- screenshots and blast paths ----------

func _check_arena_wide() -> void:
	# Elevated free camera over the entrance vestibule: shows both flank rows, the cover line
	# and the dais without moving the marine or hiding the HUD from the capture.
	var player_camera: Camera3D = player.get(&"camera")
	var free := Camera3D.new()
	free.name = "D49WideCamera"
	free.fov = 92.0
	level.add_child(free)
	free.global_position = Vector3(30.0, 2.6, 42.0)
	free.look_at(Vector3(30.0, 0.55, 17.0), Vector3.UP)
	free.current = true
	await u.frames(8)
	var shot := await u.screenshot("d49_arena_wide")
	free.current = false
	free.queue_free()
	player_camera.current = true
	u.data["arena_wide"] = shot
	u.check(not String(shot).is_empty(), "wide arena screenshot written")


## D51-BARREL: close third-person view of the new red drum before it is destroyed.
func _check_barrel_look() -> void:
	var barrel: Node3D = barrels[0]
	var player_camera: Camera3D = player.get(&"camera")
	var free := Camera3D.new()
	free.name = "D51BarrelCamera"
	free.fov = 55.0
	level.add_child(free)
	free.global_position = barrel.global_position + Vector3(1.6, 1.15, 1.9)
	free.look_at(barrel.global_position + Vector3(0.0, 0.5, 0.0), Vector3.UP)
	free.current = true
	await u.frames(8)
	var shot := await u.screenshot("d51_barrel")
	free.current = false
	free.queue_free()
	player_camera.current = true
	u.data["barrel_look"] = shot
	u.check(not String(shot).is_empty(), "barrel close-up screenshot written")


func _check_gun_blast() -> void:
	var barrel: Node3D = barrels[0]
	player.global_position = barrel.global_position + Vector3(0.0, 0.05, 5.6)
	player.rotation.y = 0.0
	await u.frames(4)
	var target := _spawn_target(barrel.global_position + Vector3(0.0, 0.05, -2.2))
	await u.frames(4)
	u.check(bool(target.call(&"is_alive")), "blast fixture xeno is alive")
	var aim := barrel.global_position + Vector3(0.0, 0.9, 0.0)
	explosions.clear()
	kills.clear()
	cues.clear()
	var captured := false
	for i in 75:
		_aim_at(aim)
		intent.set(&"fire", true)
		await u.frames(1)
		if not explosions.is_empty() and not captured:
			captured = true
			await u.screenshot("d51_barrel_blast")
		if bool(barrel.get(&"is_exploded")):
			break
	intent.set(&"fire", false)
	await u.frames(10)
	u.data["gun_blast_shots_events"] = explosions.size()
	u.data["gun_blast_kills"] = kills.size()
	u.check(bool(barrel.get(&"is_exploded")), "a real bolter shot detonates the barrel")
	u.check(explosions.size() == 1 and is_equal_approx(float(explosions[0][1]), 4.0),
		"the barrel emits one 4 m CombatEvents.explosion")
	u.check(not bool(target.call(&"is_alive")), "the blast kills the xeno 2.2 m away")
	var killed_by_blast := false
	for entry in kills:
		if entry[0] == target:
			var info: Object = entry[1]
			killed_by_blast = info != null and String(info.get(&"weapon_id")) == "explosion"
	u.check(killed_by_blast, "the kill is credited to the existing explosion weapon id")
	u.check(float(player.get(&"health")) > 0.0, "the marine outside the 4 m radius survives")
	var fx: Node = game.find_child("ExplosionFX", true, false)
	if fx != null:
		var stats: Dictionary = fx.call(&"stats")
		u.data["explosion_fx"] = stats
		u.check(int(stats.get("played", 0)) >= 1, "the existing ExplosionFX played the blast")
	else:
		u.check(false, "ExplosionFX module is mounted")
	u.data["cues"] = cues
	u.check(cues.has(&"explosion"), "the audio director plays its existing explosion cue")


func _check_kick_blast() -> void:
	var barrel: Node3D = barrels[3]
	var kicker := _spawn_target(barrel.global_position + Vector3(0.0, 0.05, 1.1))
	kicker.set_meta(&"kicked", true)
	kicker.set(&"velocity", Vector3(0.0, 0.0, -6.0))
	kicker.set_physics_process(true)
	var exploded := false
	for i in 30:
		await u.frames(1)
		if bool(barrel.get(&"is_exploded")):
			exploded = true
			break
	u.check(exploded, "an enemy kicked into a barrel also detonates it")
	kicker.set_physics_process(false)


func _spawn_target(pos: Vector3) -> Node3D:
	var xeno := (load(XENO) as PackedScene).instantiate() as Node3D
	level.get_node("Enemies").add_child(xeno)
	xeno.global_position = pos
	xeno.set_physics_process(false)
	xeno.set_process(false)
	return xeno


func _aim_at(point: Vector3) -> void:
	var camera: Camera3D = player.get(&"camera")
	var dir: Vector3 = (point - camera.global_position).normalized()
	player.rotation.y = atan2(-dir.x, -dir.z)
	var pitch := clampf(asin(clampf(dir.y, -1.0, 1.0)), -1.4, 1.4)
	player.set(&"pitch", pitch)
	(player.get(&"head") as Node3D).rotation.x = pitch


func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)
