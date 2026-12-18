extends SceneTree
## D54-M4 "逆取圣芯" check (docs/execution/D54-M4.md). Rendered (no --headless), 1280x720.
##   fixture: engine-cli check run --project <wt> --script <wt>/tests/d54/m4_check.gd --label D54-M4
##            --resolution 1280x720 --timeout 600 -- mode=fixture
##     Enters D54Reliquary.tscn through the real GameRoot (start_level) and checks: contract, load
##     stager, lights in view <= 32, cold first frame, the objective chain (id / HUD text / target
##     node / world marker) step by step, the grate promise (outbound view from the walkway and
##     return view from the lift car: the same landmark nodes in frame and ray-visible through the
##     bars; grate_out.png / grate_back.png), the grate blocks the marine, taking the core powers the
##     bottom (light colour), stows the last ramp (no walking back up), drops the side door, brings
##     the lift down; riding it up unlocks the lever; the lever opens the grate; the evac ring =
##     completed (stats keys); repeated E has no side effect; death + restore_checkpoint keeps
##     machines, removes enemies, does not repeat fired waves, no locked doors.
##     Fixtures: teleports, invulnerable marine, enemies killed through CombatRules.resolve.
##   pilot:   ... --label D54-M4-pilot -- mode=pilot
##     Real input only (writes player.intent: move / look / fire / melee / reload / block / dodge /
##     interact; no teleports, no health edits, no completion calls). Follows the objective target;
##     deaths: the real 从检查点继续 button (max 3). Writes docs/execution/D54-M4/pilot.json.
## Prints D54_M4_RESULT mode=<mode> checks=C failures=F.

const Util = preload("res://tests/doom/check_util.gd")
const SCENE := "res://game/d54/m4_reliquary/D54Reliquary.tscn"
const EVIDENCE := "res://docs/execution/D54-M4"
const STAT_KEYS: Array[String] = [
	"mission_id",
	"time",
	"kills",
	"melee_kills",
	"damage_taken",
	"armor_gained",
	"peak_alive",
	"seed",
]
const REACTION_S := 0.25
const AIM_ERR_DEG := 1.5
const TURN_DEG_S := 540.0
const DEFENCE_P := 0.75
const FIRE_RANGE := 40.0
const MELEE_RANGE := 2.4
const MAX_DEATHS := 3

var u: Util
var game: Node
var menus: Node
var player: CharacterBody3D
var intent: Object
var level: Node3D
var mission: Node
var objective: Node
var hud: Control
var mode: String = "fixture"

# Pilot state.
var rng := RandomNumberGenerator.new()
var _game_t: float = 0.0
var _target: Node3D
var _target_seen_at: float = 0.0
var _aim_offset: Vector2 = Vector2.ZERO
var _path: PackedVector3Array = PackedVector3Array()
var _path_i: int = 0
var _path_goal: Vector3 = Vector3.INF
var _path_age: float = 0.0
var _interact_cd: float = 0.0
var _stuck_t: float = 0.0
var _stuck_pos: Vector3 = Vector3.ZERO
var _unstick_left: float = 0.0
var _unstick_dir: Vector2 = Vector2.ZERO
var _tele_seen: Dictionary = {}
var _tele_done: Dictionary = {}
var _sample_t: float = 0.0
var samples: Array = []
var deaths: Array = []
var peak_alive: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _arg(key: String, fallback: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with(key + "="):
			return a.trim_prefix(key + "=")
	return fallback


func _run() -> void:
	u = Util.new(self)
	mode = _arg("mode", "fixture")
	await u.enter_main(false)
	game = u.game_root()
	menus = game.get_node("MenuLayer/Menus")
	objective = game.get_node("ObjectiveState")
	hud = game.get_node("HudLayer/Hud")
	if mode == "pilot":
		await _pilot_run()
	else:
		await _fixture_run()
	u.finish("D54_M4_RESULT mode=%s" % mode)


# ================================================================ entry


func _enter(timed: bool) -> void:
	menus.call(&"hide_all")
	paused = false
	game.call(&"_set_gameplay_blocked", false)
	game.call(&"_set_gameplay_hud_visible", true)
	var t0 := Time.get_ticks_usec()
	game.call(&"start_level", load(SCENE), false)
	var call_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	var gaps: Array[float] = []
	var last := Time.get_ticks_usec()
	for i in 30:
		await process_frame
		var now := Time.get_ticks_usec()
		gaps.append(snappedf(float(now - last) / 1000.0, 0.1))
		last = now
	if timed:
		u.data["entry_call_ms"] = snappedf(call_ms, 0.1)
		u.data["entry_first_frame_ms"] = gaps[0]
		u.data["entry_max_gap_ms"] = gaps.max()
	level = game.get("level")
	mission = level.get_node("Mission")
	player = game.get("player")
	intent = player.get("intent")
	player.call(&"set_input_owner", &"script")


func _m(path: String) -> Node3D:
	return level.get_node("Machines/" + path) as Node3D


# ================================================================ fixture


func _fixture_run() -> void:
	await _enter(true)
	player.set(&"invulnerable", true)
	u.check(
			String(level.get("level_id")) == "d54_reliquary" and int(level.get("chapter")) == 4,
			"level_id d54_reliquary, chapter 4"
	)
	u.check(bool(game.get("v2_mode")), "runs in V2 mode (Mission child)")
	for m in ["start_mission", "objective_info", "has_checkpoint", "restore_checkpoint"]:
		u.check(mission.has_method(m), "mission contract: %s()" % m)
	for s in ["completed", "checkpoint_reached"]:
		u.check(mission.has_signal(s), "mission contract: signal %s" % s)
	u.check(
			float(u.data["entry_first_frame_ms"]) <= 500.0
			and float(u.data["entry_max_gap_ms"]) <= 500.0,
			"cold entry frames <= 500 ms (first %.0f, max %.0f)"
			% [float(u.data["entry_first_frame_ms"]), float(u.data["entry_max_gap_ms"])]
	)
	await u.frames(40)
	u.check(bool(level.get_node("LoadStager").call(&"is_done")), "load stager revealed every staged node")
	var cam := player.get("camera") as Camera3D
	# Entry view (spawn as placed by the game root).
	var lights := _lights_in_view(cam)
	u.data["entry_lights"] = lights
	u.check(int(lights[0]) <= 32, "entry view lights %d <= 32 (of %d)" % [lights[0], lights[1]])
	u.check(_landmark_visible(cam).size() >= 2, "entry: landmark nodes in view (%s)" % str(_landmark_visible(cam)))
	u.data["shot_entry"] = await _save_evidence("entry")
	u.data["entry_screen"] = await _annotate_entry()
	_check_step(&"d54_m4_descend", level.get_node("Waypoints/W0_Rim") as Node3D)

	# Rim: the relic core glows at the bottom, seen from the rim (ray from the eye to the gem).
	await _teleport(Vector3(3.0, 5.0, 7.5), _m("RelicCore").call(&"aim_point"))
	await u.frames(5)
	u.check(_ray_clear(player.call(&"eye_position"), _m("RelicCore").call(&"aim_point"), [_m("RelicCore")]), "rim: the relic core is in line of sight")
	u.check(_on_screen(cam, _m("RelicCore").call(&"aim_point")), "rim: the relic core is on screen")
	lights = _lights_in_view(cam)
	u.data["rim_lights"] = lights
	u.check(int(lights[0]) <= 32, "rim view lights %d <= 32 (of %d)" % [lights[0], lights[1]])
	u.data["shot_rim"] = await _save_evidence("rim_core")
	_kill_all()

	# Walk the ring route: every waypoint becomes the target in turn; at P1 the seal over R2 holds
	# until the A1 wave is cleared.
	var route: Array = ["W0_Rim", "W1_P1", "W2_NW", "W3_Grate"]
	for i in route.size():
		var wp := level.get_node("Waypoints/" + String(route[i])) as Node3D
		_check_step(&"d54_m4_descend", wp)
		await _teleport(wp.global_position, wp.global_position + Vector3(0, 1.5, 4))
		await u.frames(3)
		_kill_all()
		if route[i] == "W1_P1":
			await _clear_seal(&"r2", Vector3(5.0, 2.0, -8.5))
	u.check(int(mission.get("route_index")) == 3 and bool(mission.get("grate_seen")), "grate walkway reached (route %d)" % int(mission.get("route_index")))
	u.check(mission.call(&"has_checkpoint") and mission.get("checkpoint_id") == &"grate", "checkpoint at the grate")

	# Promise 1: outbound look through the locked grate (from the walkway behind the recess rail).
	await _teleport(Vector3(0.0, 0.0, 8.7), Vector3(0.0, 2.6, 26.0))
	await u.frames(6)
	var seen_out := _landmark_visible(cam)
	u.data["grate_out_visible"] = seen_out
	u.check(seen_out.has("Window") and seen_out.has("Statue"), "outbound: window and statue in frame and ray-visible through the grate (%s)" % str(seen_out))
	u.data["shot_grate_out"] = await _save_evidence("grate_out")
	lights = _lights_in_view(cam)
	u.check(int(lights[0]) <= 32, "grate view lights %d <= 32 (of %d)" % [lights[0], lights[1]])
	u.check(not bool(_m("Grate").call(&"is_open")) and not bool(_m("GateLever").get(&"enabled")), "grate locked and lever out of reach before the core")
	u.check(_path_len(Vector3(0, 0, 8.6), Vector3(0, 0, 18.0)) == INF or _path_len(Vector3(0, 0, 8.6), Vector3(0, 0, 18.0)) > 30.0, "no short way through the grate yet")
	_kill_all()

	await u.frames(150)
	await _clear_seal(&"r3", Vector3(8.5, -0.5, 4.0))
	route = ["W4_SE", "W5_P3", "W6_Bottom"]
	for i in route.size():
		var wp := level.get_node("Waypoints/" + String(route[i])) as Node3D
		_check_step(&"d54_m4_descend", wp)
		await _teleport(wp.global_position, wp.global_position + Vector3(0, 1.5, 4))
		await u.frames(3)
		_kill_all()
		if route[i] == "W5_P3":
			await u.frames(40)
			await _clear_seal(&"r4", Vector3(2.0, -3.4, -8.5))
	_check_step(&"d54_m4_core", _m("RelicCore"))

	# Death before the core: back at the grate, feeders back, A1/A2 not repeated.
	var fired_before: Dictionary = (mission.get("fired") as Dictionary).duplicate()
	await _die_and_continue()
	await u.frames(10)
	u.check(player.global_position.distance_to(Vector3(0, 0, 8.4)) < 1.5, "restore 1: marine back at the grate checkpoint")
	u.check(int(mission.call(&"alive_count")) <= 4, "restore 1: live enemies removed (%d, feeders may return)" % int(mission.call(&"alive_count")))
	var fired_after: Dictionary = mission.get("fired")
	u.check(fired_after.has(&"a1") and fired_after.has(&"a2"), "restore 1: waves before the checkpoint stay fired (%s)" % str(fired_after.keys()))
	u.data["fired_before_death1"] = fired_before.keys()
	_kill_all()

	# Take the core.
	var lamp_before: Color = (level.get_node("Lights/Power_0") as OmniLight3D).light_color
	u.data["shot_core_before"] = await _shot_at("core_before", Vector3(-3.5, -5.0, 4.0), Vector3(0, -3.6, 0))
	var core := _m("RelicCore")
	var hit: Node = await _interact(Vector3(0, -5.0, 2.0), core.call(&"aim_point"))
	u.check(hit == core and bool(core.get(&"extracting")) and not bool(mission.get("core_taken")), "E starts the extraction")
	_check_step(&"d54_m4_extract", core)
	u.check(float(objective.get("progress")) >= 0.0, "extraction progress on the HUD bar")
	await u.frames(30)
	u.check(int(mission.call(&"pending_spawns")) + int(mission.call(&"alive_count")) >= 5, "extraction guards queued/live")
	for i in 200:
		await u.frames(10)
		_kill_all()
		if bool(mission.get("core_taken")):
			break
	u.check(bool(core.get(&"taken_flag")) and bool(mission.get("core_taken")), "holding the plinth takes the relic core")
	u.check((level.get_node("CoreHud") as CanvasLayer).visible and _m("CarriedCore").visible, "carrying: HUD badge and the glow behind the marine")
	_check_step(&"d54_m4_power", _m("LiftCar"))
	await u.frames(int(60.0 * (float(mission.get("power_delay")) + 0.4)))
	var lamp_after: Color = (level.get_node("Lights/Power_0") as OmniLight3D).light_color
	u.check(lamp_after.b > lamp_before.b + 0.3, "power on: bottom light turns electric white (%s -> %s)" % [lamp_before, lamp_after])
	await u.frames(int(60.0 * float(mission.get("ramp_seconds"))))
	u.check(bool(_m("LastRamp").call(&"is_open")), "last ramp swung up (stowed)")
	u.check(bool(_m("SideDoor").call(&"is_open")), "side door dropped with the power")
	var back := _nav_path(Vector3(0, -5, 2), Vector3(8.5, -2.5, -8.5))
	u.data["back_path_end"] = str(back[back.size() - 1]) if not back.is_empty() else "none"
	u.check(back.is_empty() or back[back.size() - 1].y < -4.0, "no way back up the ramp after the take (path ends %s)" % u.data["back_path_end"])
	u.check(int(mission.call(&"pending_spawns")) + int(mission.call(&"alive_count")) >= 5, "power wave queued/live (%d + %d)" % [int(mission.call(&"pending_spawns")), int(mission.call(&"alive_count"))])
	u.check(bool(_m("LiftCar").call(&"is_moving")), "cargo lift descending")
	u.data["shot_core_after"] = await _shot_at("core_after", Vector3(-3.5, -5.0, 4.0), Vector3(0, -3.6, 0))
	# Repeated E on the core: nothing.
	var kills0 := int(mission.get("stats")["kills"])
	hit = await _interact(Vector3(0, -5.0, 2.0), core.call(&"aim_point"))
	u.check(String(core.call(&"interact_prompt")) == "" and mission.get("stage") != &"descend", "repeated E on the empty plinth has no effect")
	# Death during the descent hold: back at the core, the power wave is not repeated, lift comes again.
	for i in 30:
		await u.frames(10)
		_kill_all()
		if int(mission.call(&"pending_spawns")) == 0:
			break
	await _die_and_continue()
	await u.frames(20)
	u.check(player.global_position.distance_to(Vector3(0, -5, 3.2)) < 1.5, "restore 2: marine back at the core checkpoint")
	u.check(bool(core.get(&"taken_flag")) and bool(_m("LastRamp").call(&"is_open")) and bool(_m("SideDoor").call(&"is_open")), "restore 2: core kept, ramp stowed, side door open (not locked)")
	var power_live := int(mission.call(&"pending_spawns")) + int(mission.call(&"alive_count"))
	u.data["restore2_live"] = power_live
	u.check(power_live <= 10, "restore 2: only the power rush comes back (%d live/queued)" % power_live)
	var old_segments := 0
	for e in level.get_node("Encounters").get_children():
		if e.has_method(&"is_alive") and bool(e.call(&"is_alive")) and String(e.get_meta(&"segment", &"")) in ["a1", "a2", "a3", "pit", "start", "feed"]:
			old_segments += 1
	u.check(old_segments == 0, "restore 2: no descent wave repeats (%d)" % old_segments)
	# Wait for the lift (kill everything on the way); the brute rides down on the car.
	var brute_seen := false
	for i in 400:
		await u.frames(10)
		for e in level.get_node("Encounters").get_children():
			if e.get_meta(&"segment", &"") == &"lift" and e.has_method(&"is_alive") and bool(e.call(&"is_alive")):
				brute_seen = true
		_kill_all()
		if mission.get("stage") == &"lift_ready":
			break
	u.check(brute_seen, "a brute rides down on the lift (lift mouth breakthrough)")
	u.check(mission.get("stage") == &"lift_ready" and bool(_m("LiftCar").call(&"is_open")), "lift arrived at the bottom")
	_check_step(&"d54_m4_lift", _m("LiftCar"))
	await u.frames(90)
	_kill_all()
	# Ride: stand on the car (fixture: teleport onto the deck).
	await _teleport(_m("LiftCar").global_position + Vector3(0, 0.1, 0.2), Vector3(0, -2.0, 20.0))
	await u.frames(5)
	u.check(mission.get("stage") == &"lift_up", "standing on the car sends it up")
	_check_step(&"d54_m4_ride", _m("LiftCar"))
	for i in 160:
		await u.frames(10)
		if mission.get("stage") != &"lever":
			_kill_all()
		if mission.get("stage") == &"lever":
			break
	u.check(mission.get("stage") == &"lever" and player.global_position.y > -0.3, "lift carried the marine up behind the grate (y %.2f)" % player.global_position.y)
	u.check(mission.get("checkpoint_id") == &"top", "checkpoint at the top")
	u.check(bool(_m("GateLever").get(&"enabled")), "lever unlocked once the car is up")
	_check_step(&"d54_m4_lever", _m("GateLever"))
	# Promise 2: return view from inside the grate (same landmark nodes).
	await _teleport(Vector3(0.0, 0.0, 11.4), Vector3(0.0, 2.6, 26.0))
	await u.frames(6)
	var seen_back := _landmark_visible(cam)
	u.data["grate_back_visible"] = seen_back
	u.check(seen_back.has("Window") and seen_back.has("Statue"), "return: window and statue in frame and ray-visible through the grate (%s)" % str(seen_back))
	u.data["shot_grate_back"] = await _save_evidence("grate_back")
	# Grate blocks before the lever.
	for i in 40:
		intent.set(&"move", Vector2(0, 1))
		await u.frames(1)
	intent.set(&"move", Vector2.ZERO)
	u.check(player.global_position.z < 12.9, "grate blocks a marine walking south (z %.2f)" % player.global_position.z)
	# Death at the lever: back at the top, lift stays up, lever enabled.
	await _die_and_continue()
	await u.frames(10)
	u.check(player.global_position.distance_to(Vector3(0, 0, 11.0)) < 1.5 and not bool(_m("LiftCar").call(&"is_open")), "restore 3: at the top, lift up")
	await u.frames(60)
	u.check(int(mission.call(&"alive_count")) + int(mission.call(&"pending_spawns")) == 0, "restore 3: no enemies come back at the top (%d)" % (int(mission.call(&"alive_count")) + int(mission.call(&"pending_spawns"))))
	u.check(bool(_m("GateLever").get(&"enabled")), "restore 3: lever live (no permanent lock)")
	# Pull the lever.
	var lever := _m("GateLever")
	hit = await _interact(Vector3(-0.8, 0, 11.7), lever.call(&"aim_point"))
	u.check(hit == lever and bool(lever.get(&"used")), "E pulls the gate lever")
	await u.frames(int(60.0 * (float(mission.get("grate_seconds")) + 0.3)))
	u.check(bool(_m("Grate").call(&"is_open")) and mission.get("stage") == &"open", "grate slid up")
	u.check((mission.get("fired") as Dictionary).has(&"hall"), "exit rush down the hall ramp")
	_check_step(&"d54_m4_evac", _m("Evac"))
	hit = await _interact(Vector3(-0.8, 0, 11.7), lever.call(&"aim_point"))
	u.check(mission.get("stage") == &"open" and bool(_m("Grate").call(&"is_open")), "repeated E on the lever has no effect")
	u.data["shot_grate_open"] = await _save_evidence("grate_open")
	u.check(_path_len(Vector3(0, 0, 11.4), Vector3(0, 0, 18.5)) < 12.0, "a few steps from the grate to the evac ring (%.1f m)" % _path_len(Vector3(0, 0, 11.4), Vector3(0, 0, 18.5)))
	# Walk through to the evac ring.
	var done := [false]
	var got: Array = [{}]
	mission.connect(&"completed", func(s: Dictionary) -> void:
		done[0] = true
		got[0] = s
	)
	_kill_all()
	await _walk_to(Vector3(0, 0, 18.5), 0.6)
	await u.frames(10)
	u.check(done[0], "evac ring in the entry hall = completed")
	var missing: Array = []
	for k in STAT_KEYS:
		if not (got[0] as Dictionary).has(k):
			missing.append(k)
	u.check(missing.is_empty(), "stats keys present (missing %s)" % str(missing))
	objective.call(&"_refresh_mission")
	u.check(mission.call(&"current_step") == &"done", "objective chain ends at done")
	u.data["stats"] = got[0]


## A combat seal: the clear step points at it, it blocks while its wave lives, opens once cleared.
func _clear_seal(id: StringName, beyond: Vector3) -> void:
	var seal := _m("Seal" + String(id).to_upper())
	await u.frames(4)
	_check_step(&"d54_m4_clear", seal)
	u.check(not bool(seal.call(&"is_open")), "seal %s closed while its wave lives" % id)
	# Walk into the seal: the marine must stay on this side of its plane.
	var start := player.global_position
	var to_seal := seal.global_position - start
	to_seal.y = 0.0
	player.rotation.y = atan2(-(beyond.x - start.x), -(beyond.z - start.z))
	for i in 70:
		intent.set(&"move", Vector2(0, 1))
		_kill_all()
		await u.frames(1)
	intent.set(&"move", Vector2.ZERO)
	var moved := player.global_position - start
	moved.y = 0.0
	var passed := moved.dot(to_seal.normalized()) > to_seal.length() + 0.3
	u.check(not passed, "seal %s bars stop a marine walking into them (%.2f of %.2f m)" % [id, moved.dot(to_seal.normalized()), to_seal.length()])
	for i in 120:
		_kill_all()
		await u.frames(10)
		if bool(seal.call(&"is_open")):
			break
	u.check(bool(seal.call(&"is_open")), "seal %s opens once its wave is cleared" % id)
	await u.frames(5)


func _shot_at(shot_name: String, pos: Vector3, look: Vector3) -> String:
	var keep := player.global_transform
	var keep_pitch := float(player.get("pitch"))
	await _teleport(pos, look)
	var path := await _save_evidence(shot_name)
	player.global_transform = keep
	player.set(&"pitch", keep_pitch)
	await u.frames(2)
	return path


## Landmark nodes (group d54m4_landmark) on screen and ray-visible from the eye (a ray to the node
## centre plus offsets, ignoring the node itself).
func _landmark_visible(cam: Camera3D) -> Array:
	var out: Array = []
	var eye: Vector3 = player.call(&"eye_position")
	for node in level.get_tree().get_nodes_in_group(&"d54m4_landmark"):
		var n := node as Node3D
		if not level.is_ancestor_of(n):
			continue
		var probes: Array[Vector3] = []
		var nm := String(n.name)
		if nm == "Window":
			for h in [2.2, 2.8, 3.4]:
				for dx in [-0.4, 0.0, 0.4]:
					probes.append(n.global_position + Vector3(dx, h, 0.25))
		elif nm == "Statue":
			for h in [1.0, 1.6, 2.1]:
				for dx in [-0.3, 0.0, 0.3]:
					probes.append(n.global_position + Vector3(dx, h, 0))
		else:
			for h in [1.3, 1.6]:
				probes.append(n.global_position + Vector3(0, h, 0))
		for p in probes:
			if _on_screen(cam, p) and _ray_clear(eye, p, [n]):
				out.append(nm)
				break
	return out


func _on_screen(cam: Camera3D, p: Vector3) -> bool:
	if cam.is_position_behind(p):
		return false
	var sp := cam.unproject_position(p)
	var size := cam.get_viewport().get_visible_rect().size
	return sp.x >= 0 and sp.y >= 0 and sp.x <= size.x and sp.y <= size.y


## True when nothing on layer 1 blocks eye -> p, except colliders inside one of `allow`.
func _ray_clear(from: Vector3, p: Vector3, allow: Array) -> bool:
	var space := player.get_world_3d().direct_space_state
	var excl: Array[RID] = [player.get_rid()]
	for i in 6:
		var q := PhysicsRayQueryParameters3D.create(from, p, 1, excl)
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			return true
		var node := hit.collider as Node
		var ok := false
		for a in allow:
			if node == a or (a as Node).is_ancestor_of(node):
				ok = true
		if not ok:
			return false
		excl.append(hit.rid)
	return true


## Entry image annotations: where key nodes project on the 1280x720 entry frame (labels on a
## temporary overlay, entry_annotated.png); returns the screen positions for the results.
func _annotate_entry() -> Dictionary:
	var cam := player.get("camera") as Camera3D
	var marks: Array = [
		["地标：彩窗＋雕像＋烛台（认路锚点）", level.get_node("Landmark/Statue") as Node3D, Vector3(0, 2.6, 0)],
		["去哪：沿坡道上到井口门", level.get_node("Generated/Navigation/Structure/M_v2_dais_stone/HallRamp") as Node3D, Vector3(0, 1.2, -2.5)],
		["第一步：左侧坡道脚", level.get_node("Generated/Navigation/Structure/M_v2_dais_stone/HallRamp") as Node3D, Vector3(0, -1.6, 3.6)],
	]
	var layer := CanvasLayer.new()
	layer.layer = 100
	root.add_child(layer)
	var out := {}
	for m in marks:
		var node: Node3D = m[1]
		if node == null:
			continue
		var p: Vector3 = node.global_position + (m[2] as Vector3)
		if cam.is_position_behind(p):
			out[m[0]] = "behind"
			continue
		var sp := cam.unproject_position(p)
		out[m[0]] = [int(sp.x), int(sp.y)]
		var label := Label.new()
		label.text = "▼ " + String(m[0])
		label.add_theme_font_size_override(&"font_size", 20)
		label.add_theme_color_override(&"font_color", Color(1, 0.95, 0.4))
		label.add_theme_color_override(&"font_outline_color", Color.BLACK)
		label.add_theme_constant_override(&"outline_size", 6)
		label.position = sp + Vector2(-14, -30)
		layer.add_child(label)
	await u.frames(3)
	await _save_evidence("entry_annotated")
	layer.queue_free()
	return out


# ================================================================ pilot


func _pilot_run() -> void:
	rng.seed = int(_arg("seed", "5404"))
	await _enter(true)
	var done := [false]
	mission.connect(&"completed", func(_s: Dictionary) -> void: done[0] = true)
	var wall0 := Time.get_ticks_msec()
	var step_times: Dictionary = {}
	while true:
		await physics_frame
		var dt := 1.0 / float(Engine.physics_ticks_per_second)
		_game_t += dt
		if done[0]:
			break
		if not bool(player.get("alive")) or bool(menus.call(&"v2_end_visible")):
			if not await _on_death():
				break
			continue
		if _game_t > 520.0 or float(Time.get_ticks_msec() - wall0) / 1000.0 > 560.0:
			u.data["stopped"] = "time cap (game %.0f s)" % _game_t
			break
		peak_alive = maxi(peak_alive, int(mission.call(&"alive_count")))
		var step: StringName = mission.call(&"current_step")
		if not step_times.has(String(step)):
			step_times[String(step)] = snappedf(_game_t, 0.1)
		_sample_t += dt
		if _sample_t >= 0.5:
			_sample_t = 0.0
			samples.append([snappedf(_game_t, 0.1), player.global_position.snappedf(0.1), String(mission.call(&"zone_of", player.global_position)), String(step), int(mission.call(&"alive_count"))])
		_pilot(dt)
	intent.set(&"move", Vector2.ZERO)
	var stats: Dictionary = mission.get("stats")
	u.check(done[0], "pilot completed the mission with real input")
	u.check(peak_alive <= 22, "peak alive %d <= 22" % peak_alive)
	u.check(_game_t >= 150.0, "pilot run lasted >= 2.5 min (%.1f s)" % _game_t)
	var result := {
		"completed": done[0],
		"game_time": snappedf(_game_t, 0.1),
		"deaths": deaths,
		"peak_alive": peak_alive,
		"stats": stats,
		"step_times": step_times,
		"samples": samples,
	}
	u.data["pilot"] = result.duplicate()
	u.data["pilot"].erase("samples")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(EVIDENCE))
	var f := FileAccess.open(ProjectSettings.globalize_path(EVIDENCE.path_join("pilot.json")), FileAccess.WRITE)
	f.store_string(JSON.stringify(result, " "))
	f.close()
	u.data["shot_pilot_end"] = await u.screenshot("pilot_end")


func _goal_node() -> Node3D:
	var t: Node3D = objective.get("target") as Node3D
	return t if t != null and is_instance_valid(t) else null


func _pilot(dt: float) -> void:
	intent.move = Vector2.ZERO
	intent.fire = false
	intent.block = false
	intent.sprint = false
	_interact_cd = maxf(0.0, _interact_cd - dt)
	if bool(player.get("locked")):
		return
	var enemies := _alive_enemies()
	_defend(enemies)
	var exe: Node3D = player.call(&"find_execution_target")
	if exe != null:
		_aim_at(exe.global_position + Vector3(0, 1.0, 0), dt, false)
		intent.melee = true
		return
	var step: StringName = mission.call(&"current_step")
	var goal_node := _goal_node()
	var goal := goal_node.global_position if goal_node != null else Vector3.INF
	# Lift steps: stand in the middle of the car deck.
	if step == &"d54_m4_lift" or step == &"d54_m4_ride":
		goal = _m("LiftCar").global_position + Vector3(0, 0, 0.1)
	var on_car: bool = step == &"d54_m4_ride"
	var waiting: bool = step == &"d54_m4_power" or (
			step == &"d54_m4_extract" and _flat(goal).distance_to(_flat(player.global_position)) < 3.0
	)
	var threat := _nearest_visible(enemies)
	if threat != null:
		if threat != _target:
			_target = threat
			_target_seen_at = _game_t
			_aim_offset = Vector2(rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * deg_to_rad(AIM_ERR_DEG)
		var d := player.global_position.distance_to(threat.global_position)
		var on := _aim_at(threat.call(&"aim_point"), dt, true)
		if _game_t - _target_seen_at >= REACTION_S:
			if d <= MELEE_RANGE:
				intent.melee = true
			elif on and d <= FIRE_RANGE:
				intent.fire = true
		if goal != Vector3.INF and not waiting and not on_car:
			_walk_to_goal(goal, dt, false)
		elif waiting and d < 6.0:
			# Hold the bottom: back away from close melee while firing.
			var away := player.global_position - threat.global_position
			var local := Basis(Vector3.UP, player.rotation.y).inverse() * Vector3(away.x, 0, away.z).normalized()
			intent.move = Vector2(local.x, -local.z) * 0.8
	else:
		_target = null
		if goal != Vector3.INF and not waiting and not on_car:
			_walk_to_goal(goal, dt, true)
		elif not enemies.is_empty():
			var best: Node3D = enemies[0]
			for e in enemies:
				if e.global_position.distance_to(player.global_position) < best.global_position.distance_to(player.global_position):
					best = e
			_aim_at(best.call(&"aim_point"), dt, false)
	if on_car:
		var c := _m("LiftCar").global_position
		var off := Vector3(c.x - player.global_position.x, 0, c.z + 0.1 - player.global_position.z)
		if off.length() > 0.3:
			var local := Basis(Vector3.UP, player.rotation.y).inverse() * off.normalized()
			intent.move = Vector2(local.x, -local.z) * 0.5
	_weapons_upkeep()
	if goal_node != null and (step == &"d54_m4_core" or step == &"d54_m4_lever"):
		_maybe_interact(goal_node)
	if not on_car:
		_unstick(dt)


# ================================================================ helpers


func _alive_enemies() -> Array[Node3D]:
	var out: Array[Node3D] = []
	for e in level.get_node("Encounters").get_children():
		if e.has_method(&"is_alive") and bool(e.call(&"is_alive")):
			out.append(e as Node3D)
	return out


func _nearest_visible(enemies: Array[Node3D]) -> Node3D:
	var best: Node3D = null
	var best_d := FIRE_RANGE + 5.0
	var space := player.get_world_3d().direct_space_state
	var eye: Vector3 = player.call(&"eye_position")
	for e in enemies:
		var d := e.global_position.distance_to(player.global_position)
		if d >= best_d:
			continue
		var q := PhysicsRayQueryParameters3D.create(
				eye,
				e.call(&"aim_point"),
				1,
				[player.get_rid()]
		)
		if not space.intersect_ray(q).is_empty():
			continue
		best = e
		best_d = d
	return best


func _aim_at(p: Vector3, dt: float, with_error: bool) -> bool:
	var eye: Vector3 = player.call(&"eye_position")
	var to := p - eye
	if to.length() < 0.05:
		return true
	var want_yaw := atan2(-to.x, -to.z) + (_aim_offset.x if with_error else 0.0)
	var want_pitch := (
			atan2(to.y, Vector2(to.x, to.z).length())
			+ (_aim_offset.y if with_error else 0.0)
	)
	var dy := wrapf(want_yaw - player.rotation.y, -PI, PI)
	var dp := want_pitch - float(player.get("pitch"))
	var step := deg_to_rad(TURN_DEG_S) * dt
	intent.look += Vector2(-clampf(dy, -step, step), -clampf(dp, -step, step))
	return absf(dy) < deg_to_rad(4.0) and absf(dp) < deg_to_rad(5.0)


func _nav_path(a: Vector3, b: Vector3) -> PackedVector3Array:
	var nav: RID = player.get_world_3d().navigation_map
	return NavigationServer3D.map_get_path(
			nav,
			NavigationServer3D.map_get_closest_point(nav, a),
			NavigationServer3D.map_get_closest_point(nav, b),
			true
	)


func _walk_to_goal(goal: Vector3, dt: float, face_path: bool) -> void:
	_path_age += dt
	if _path.is_empty() or _path_goal.distance_to(goal) > 1.5 or _path_age > 2.0:
		_path = _nav_path(player.global_position, goal)
		_path_i = 1
		_path_goal = goal
		_path_age = 0.0
	var next := goal
	while _path_i < _path.size():
		var wp := _path[_path_i]
		var reach := 0.9
		if _path_i + 1 < _path.size() and absf(_path[_path_i + 1].y - wp.y) > 0.3:
			reach = 0.5
		if (
				Vector2(wp.x - player.global_position.x, wp.z - player.global_position.z).length()
				>= reach
				or absf(wp.y - player.global_position.y) >= 1.2
		):
			break
		# Cut a corner only when the way to the following waypoint is clear at knee height (a player
		# walks round a rail end instead of into it).
		if (
				_path_i + 1 < _path.size()
				and not _clear(player.global_position, _path[_path_i + 1])
				and Vector2(
						wp.x - player.global_position.x,
						wp.z - player.global_position.z
				).length()
				>= 0.3
		):
			break
		_path_i += 1
	if _path_i < _path.size():
		next = _path[_path_i]
	var flat := Vector3(next.x - player.global_position.x, 0, next.z - player.global_position.z)
	if flat.length() < 0.4:
		return
	var local := Basis(Vector3.UP, player.rotation.y).inverse() * flat.normalized()
	intent.move = Vector2(local.x, -local.z).limit_length(1.0)
	if face_path:
		_aim_at(Vector3(next.x, player.call(&"eye_position").y, next.z), dt, false)
		intent.sprint = intent.move.y > 0.7


func _clear(a: Vector3, b: Vector3) -> bool:
	var space := player.get_world_3d().direct_space_state
	for h in [0.4, 1.0]:
		var q := PhysicsRayQueryParameters3D.create(
				a + Vector3(0, h, 0),
				b + Vector3(0, h, 0),
				1,
				[player.get_rid()]
		)
		if not space.intersect_ray(q).is_empty():
			return false
	return true


func _defend(enemies: Array[Node3D]) -> void:
	for e in enemies:
		var kind: StringName = e.get(&"_telegraph_kind")
		var id := e.get_instance_id()
		if kind == &"":
			_tele_seen.erase(id)
			_tele_done.erase(id)
			continue
		if e.global_position.distance_to(player.global_position) > 9.0:
			continue
		if not _tele_seen.has(id):
			_tele_seen[id] = _game_t
			_tele_done[id] = rng.randf() < DEFENCE_P
			continue
		if not bool(_tele_done[id]) or _game_t - float(_tele_seen[id]) < REACTION_S:
			continue
		if kind == &"parry":
			intent.block = true
		elif kind == &"unblockable":
			intent.dodge = true
			var away := player.global_position - e.global_position
			var local := (
					Basis(Vector3.UP, player.rotation.y).inverse()
					* Vector3(away.x, 0, away.z).normalized()
			)
			intent.move = Vector2(local.x, -local.z)
			_tele_done[id] = false


func _weapons_upkeep() -> void:
	var weapons: Node = player.get("weapons")
	var cur: Resource = weapons.get("current")
	if cur != null and int(cur.get("kind")) == 0:
		var mag: int = int((weapons.get("magazine") as Dictionary).get(cur.get("id"), 0))
		if mag == 0 and not bool(weapons.get("reloading")):
			intent.reload = true
	elif cur != null and _target == null:
		intent.weapon_slot = 2


func _maybe_interact(target: Node3D) -> void:
	# The objective strip can still point at the car on the first tick of
	# the lever step. Only aim at an actual interaction, not a waypoint.
	if not target.has_method(&"aim_point"):
		return
	if _interact_cd > 0.0 or player.global_position.distance_to(target.global_position) > 3.0:
		return
	_aim_at(target.call(&"aim_point"), 1.0 / 60.0, false)
	if player.call(&"interact_target") == target:
		intent.interact = true
		_interact_cd = 0.8


func _unstick(dt: float) -> void:
	if _unstick_left > 0.0:
		_unstick_left -= dt
		intent.move = _unstick_dir
		return
	if intent.move.length() < 0.3:
		_stuck_t = 0.0
		_stuck_pos = player.global_position
		return
	_stuck_t += dt
	if _stuck_t > 1.5:
		if player.global_position.distance_to(_stuck_pos) < 0.6:
			_unstick_left = 0.8
			_unstick_dir = Vector2(rng.randf_range(-1, 1), -0.6).normalized()
			_path = PackedVector3Array()
		_stuck_t = 0.0
		_stuck_pos = player.global_position


func _on_death() -> bool:
	deaths.append(
			{
				"t": snappedf(_game_t, 0.1),
				"pos": str(player.global_position.snappedf(0.1)),
				"step": String(mission.call(&"current_step")),
			}
	)
	for i in 240:
		await process_frame
		if bool(menus.call(&"v2_end_visible")):
			break
	await u.frames(30)
	if deaths.size() >= MAX_DEATHS:
		u.data["stopped"] = "%d deaths" % deaths.size()
		return false
	var btn: Button = menus.call(&"v2_end_button", &"checkpoint")
	if btn == null or not btn.is_visible_in_tree():
		btn = menus.call(&"v2_end_button", &"retry")
	if btn == null or not btn.is_visible_in_tree():
		return false
	deaths[-1]["resume"] = String(btn.name)
	var at: Vector2 = root.get_final_transform() * btn.get_global_rect().get_center()
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = pressed
		e.position = at
		e.global_position = at
		Input.parse_input_event(e)
		await u.frames(2)
	for i in 600:
		await process_frame
		player = game.get("player")
		if player != null and bool(player.get("alive")) and not bool(menus.call(&"v2_end_visible")):
			break
	await u.frames(30)
	level = game.get("level")
	player = game.get("player")
	intent = player.get("intent")
	player.call(&"set_input_owner", &"script")
	_path = PackedVector3Array()
	_target = null
	return true


# ================================================================ helpers


func _check_step(id: StringName, target: Node3D) -> void:
	objective.call(&"_refresh_mission")
	var info: Dictionary = mission.call(&"objective_info")
	u.check(
			info.get("id") == id and objective.get("step_id") == id,
			"%s is the current objective (mission %s / state %s)"
			% [id, str(info.get("id")), str(objective.get("step_id"))]
	)
	u.check(
			not String(objective.get("text")).is_empty()
			and String(objective.get("text")) == String(info.get("text")),
			"%s objective text on the HUD (%s)" % [id, String(objective.get("text"))]
	)
	u.check(
			target != null and info.get("target") == target and objective.get("target") == target,
			"%s objective target is the real node" % id
	)
	if target != null:
		var marker: Vector3 = objective.call(&"target_position")
		u.check(
				_flat(marker).distance_to(_flat(target.global_position)) <= 0.5,
				"%s world marker on the target" % id
		)


func _lights_in_view(cam: Camera3D) -> Array:
	var planes := cam.get_frustum()
	var in_view := 0
	var total := 0
	for node in level.find_children("*", "Light3D", true, false):
		var light := node as Light3D
		if (
				light is DirectionalLight3D
				or not light.is_visible_in_tree()
				or light.light_energy <= 0.0
		):
			continue
		total += 1
		var r := (
				float(light.get(&"omni_range")) if light is OmniLight3D
				else float(light.get(&"spot_range"))
		)
		if (
				light.distance_fade_enabled
				and cam.global_position.distance_to(light.global_position)
				> light.distance_fade_begin + light.distance_fade_length
		):
			continue
		var inside := true
		for plane in planes:
			if plane.distance_to(light.global_position) > r:
				inside = false
				break
		if inside:
			in_view += 1
	return [in_view, total]


func _path_len(from: Vector3, to: Vector3) -> float:
	var p := _nav_path(from, to)
	if p.is_empty() or _flat(p[p.size() - 1]).distance_to(_flat(to)) > 2.5:
		return INF
	var length := 0.0
	for i in range(1, p.size()):
		length += p[i - 1].distance_to(p[i])
	return length


func _save_evidence(shot_name: String) -> String:
	await u.frames(3)
	var path: String = await u.screenshot("m4_" + shot_name)
	if path != "":
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(EVIDENCE))
		DirAccess.copy_absolute(
				path,
				ProjectSettings.globalize_path(EVIDENCE.path_join(shot_name + ".png"))
		)
	return path


func _flat(v: Vector3) -> Vector2:
	return Vector2(v.x, v.z)


func _face(point: Vector3) -> void:
	var eye: Vector3 = player.call(&"eye_position")
	var d := point - eye
	player.rotation.y = atan2(-d.x, -d.z)
	var pitch := atan2(d.y, Vector2(d.x, d.z).length())
	player.set(&"pitch", pitch)
	(player.get("head") as Node3D).rotation.x = pitch


func _teleport(pos: Vector3, look: Vector3) -> void:
	player.global_position = pos + Vector3(0, 0.05, 0)
	player.set(&"velocity", Vector3.ZERO)
	await u.frames(3)
	_face(look)
	await u.frames(2)


func _interact(stand: Vector3, look: Vector3) -> Node:
	await _teleport(stand, look)
	var target: Node = player.call(&"interact_target")
	intent.set(&"interact", true)
	await u.frames(3)
	return target


func _walk_to(to: Vector3, radius: float) -> void:
	for i in 600:
		var d := to - player.global_position
		d.y = 0.0
		if d.length() <= radius:
			break
		player.rotation.y = atan2(-d.x, -d.z)
		intent.set(&"move", Vector2(0, 1))
		await u.frames(1)
	intent.set(&"move", Vector2.ZERO)
	await u.frames(2)


func _die_and_continue() -> void:
	player.set(&"invulnerable", false)
	player.call(&"take_damage", 9999.0, player.global_position + Vector3.FORWARD, &"test")
	await u.frames(10)
	game.call(&"continue_from_checkpoint")
	await u.frames(10)
	player = game.get("player")
	intent = player.get("intent")
	player.set(&"invulnerable", true)
	player.call(&"set_input_owner", &"script")
	menus.call(&"hide_all")


func _kill(e: Node) -> void:
	if e == null or not is_instance_valid(e) or not bool(e.call(&"is_alive")):
		return
	var info: Object = (load("res://game/core/hit_info.gd") as Script).new()
	info.set(&"attacker", player)
	info.set(&"target", e)
	info.set(&"damage", 99999.0)
	info.set(&"weapon_id", &"bolter")
	info.set(&"direction", Vector3.FORWARD)
	(load("res://game/core/combat_rules.gd") as Script).call(&"resolve", info)


func _kill_all() -> void:
	for e in level.get_node("Encounters").get_children():
		if e.has_method(&"is_alive"):
			_kill(e)
