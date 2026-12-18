extends SceneTree
## D55-M8 lift and route checks. Run rendered; pilot writes only PlayerIntent.
##   mode=fixture: checkpoint and duplicate-interaction fixture; teleports only for setup.
##   mode=pilot: real GameRoot entry, anchors, boarding, ascent, clamps, bridge and exit.
## Screenshots and pilot trace are written to CHECK_OUT for post-run archival.

const Util = preload("res://tests/doom/check_util.gd")
const SCENE_PATH := "res://game/d55/m8_siege_lift/D55SiegeLift.tscn"
const MAX_TURN_STEP := 0.07

var u: Object
var game: Node
var player: CharacterBody3D
var intent: Object
var level: Node3D
var mission: Node
var completed_count: int = 0
var completed_stats: Dictionary = {}
var ascent_samples: Array[Dictionary] = []
var max_stance_error: float = 0.0
var supported_samples: int = 0
var floor_samples: int = 0
var moving_samples: int = 0
var lateral_delta: float = 0.0
var shots: Array[String] = []
var combat_fire_ticks: int = 0
var cold_entry_ms: float = 0.0
var visible_light_peak: int = 0
var entry_frame_gaps_ms: Array[float] = []


func _initialize() -> void:
	_run.call_deferred()


func _arg(key: String, fallback: String) -> String:
	for value in OS.get_cmdline_user_args():
		if value.begins_with(key + "="):
			return value.trim_prefix(key + "=")
	return fallback


func _run() -> void:
	u = Util.new(self)
	u.check(not u.out_dir.is_empty(), "engine-cli provides an isolated output directory")
	if u.out_dir.is_empty():
		quit(1)
		return
	var mode: String = _arg("mode", "pilot")
	if mode == "layout":
		var packed: PackedScene = load(SCENE_PATH)
		level = packed.instantiate()
		root.add_child(level)
		level.get_node("LoadStager").call(&"begin")
		_check_opening_geometry(level)
		var lift: AnimatableBody3D = level.get_node("SetPieces/SiegeLift")
		var bridge: AnimatableBody3D = level.get_node("SetPieces/Bridge")
		u.check(not lift.get_node("DeckCollision").disabled, "lift deck remains physically solid")
		for side in [-1, 1]:
			var line: MeshInstance3D = bridge.get_node("LaneEdge%d" % side)
			u.check(line.mesh != null and line.material_override != null, "attached bridge edge %d" % side)
		u.finish("D55_M8_R1_LAYOUT")
		return
	await u.enter_main(false)
	game = u.game_root()
	var boot_wait_started_usec: int = Time.get_ticks_usec()
	while bool(game.call(&"boot_loading")):
		await process_frame
	u.data["m8_boot_ready_wait_ms"] = snappedf(
			float(Time.get_ticks_usec() - boot_wait_started_usec) / 1000.0, 0.1)
	var menus: Node = game.get_node("MenuLayer/Menus")
	menus.call(&"hide_all")
	paused = false
	game.call(&"_set_gameplay_blocked", false)
	game.call(&"_set_gameplay_hud_visible", true)
	var load_started_usec: int = Time.get_ticks_usec()
	var scene: PackedScene = load(SCENE_PATH) as PackedScene
	var scene_load_ms: float = float(Time.get_ticks_usec() - load_started_usec) / 1000.0
	var start_level_started_usec: int = Time.get_ticks_usec()
	game.call(&"start_level", scene, false)
	var start_level_returned_usec: int = Time.get_ticks_usec()
	var staged_level: Node3D = game.get(&"level") as Node3D
	var stager: Node = staged_level.get_node("LoadStager")
	var entry_player: CharacterBody3D = game.get(&"player") as CharacterBody3D
	var camera: Camera3D = entry_player.get_node("Head/Camera") as Camera3D
	var camera_report: Dictionary = _opening_camera_report(camera, staged_level)
	u.data["m8_opening_camera"] = camera_report
	u.check(bool(camera_report.get("all_in_view")) and bool(camera_report.get("all_unoccluded")),
			"lift deck and both clamps are in view and unobstructed at gameplay spawn")
	_check_opening_geometry(staged_level)
	await RenderingServer.frame_post_draw
	var first_draw_usec: int = Time.get_ticks_usec()
	var start_level_ms: float = float(start_level_returned_usec - start_level_started_usec) / 1000.0
	var start_to_draw_ms: float = float(first_draw_usec - start_level_started_usec) / 1000.0
	var return_to_draw_ms: float = float(first_draw_usec - start_level_returned_usec) / 1000.0
	cold_entry_ms = scene_load_ms + start_to_draw_ms
	u.data["m8_scene_load_ms"] = snappedf(scene_load_ms, 0.1)
	u.data["m8_start_level_sync_ms"] = snappedf(start_level_ms, 0.1)
	u.data["m8_return_to_first_gameplay_draw_ms"] = snappedf(return_to_draw_ms, 0.1)
	u.data["m8_first_gameplay_draw_from_start_ms"] = snappedf(start_to_draw_ms, 0.1)
	u.data["m8_cold_entry_ms"] = snappedf(cold_entry_ms, 0.1)
	u.data["m8_process_user_dir"] = OS.get_user_data_dir()
	u.data["m8_cache_note"] = "Fresh check process; project import cache reused; OS/driver shader cache not isolated."
	u.check(cold_entry_ms <= 500.0, "M8 cold scene load and first draw stay under 500 ms")
	var previous_frame_usec: int = first_draw_usec
	for _frame in 12:
		await process_frame
		var frame_usec: int = Time.get_ticks_usec()
		entry_frame_gaps_ms.append(snappedf(float(frame_usec - previous_frame_usec) / 1000.0, 0.1))
		previous_frame_usec = frame_usec
	u.data["m8_first_12_frame_gaps_ms"] = entry_frame_gaps_ms
	u.data["m8_first_12_frame_gap_max_ms"] = snappedf(
			entry_frame_gaps_ms.max() if not entry_frame_gaps_ms.is_empty() else 0.0, 0.1)
	await u.frames(40)
	u.check(bool(stager.call(&"is_done")), "M8 entry stager finishes revealing its set pieces")
	u.check(
			bool(staged_level.get_node("SetPieces/SiegeLift").get(&"visible"))
			and bool(staged_level.get_node("SetPieces/ClampFrames").get(&"visible"))
			and bool(staged_level.get_node("SetPieces/Bridge").get(&"visible"))
			and bool(staged_level.get_node("SetPieces/ExitElevator").get(&"visible")),
			"M8 staged set pieces become visible during the opening seconds"
	)
	level = game.get(&"level") as Node3D
	mission = level.get_node("Mission")
	player = game.get(&"player") as CharacterBody3D
	intent = player.get(&"intent")
	player.call(&"set_input_owner", &"script")
	_record_view_lights("entry")
	mission.connect(&"completed", _on_completed)
	u.check(
			String(level.get(&"level_id")) == "d55_siege_lift",
			"entered M8 through GameRoot.start_level"
	)
	u.check(int(level.get(&"chapter")) == 4, "chapter 4 level contract")
	for method_name in ["start_mission", "objective_info", "has_checkpoint", "restore_checkpoint"]:
		u.check(mission.has_method(StringName(method_name)), "mission method: %s" % method_name)
	for signal_name in ["completed", "checkpoint_reached"]:
		u.check(mission.has_signal(StringName(signal_name)), "mission signal: %s" % signal_name)
	u.check(
			StringName(mission.get(&"phase")) == &"yard",
			"fresh mission starts with the yard encounter"
	)
	var initial_objective: Dictionary = mission.call(&"objective_info")
	u.check(
			initial_objective.get("target") == level.get_node("Markers/YardWestSpawn"),
			"opening objective points to the real yard encounter lane"
	)
	if mode == "entry":
		await _save_shot("m8_r1_entry")
		var entry_evidence: Dictionary = {
			"mode": mode,
			"scene_load_ms": scene_load_ms,
			"start_level_sync_ms": u.data.get("m8_start_level_sync_ms", 0.0),
			"start_to_first_gameplay_draw_ms": u.data.get(
					"m8_first_gameplay_draw_from_start_ms", 0.0),
			"return_to_first_gameplay_draw_ms": u.data.get(
					"m8_return_to_first_gameplay_draw_ms", 0.0),
			"cold_entry_ms": cold_entry_ms,
			"first_12_frame_gaps_ms": entry_frame_gaps_ms,
			"first_12_frame_gap_max_ms": u.data.get("m8_first_12_frame_gap_max_ms", 0.0),
			"opening_camera": u.data.get("m8_opening_camera", {}),
			"cache_note": u.data.get("m8_cache_note", ""),
			"screenshot": "m8_r1_entry.png",
		}
		_write_json("m8_r1_entry.json", entry_evidence)
		u.data["evidence"] = entry_evidence
		u.finish("D55_M8_R1_ENTRY")
		return
	await _save_shot("entry")
	if mode == "fixture":
		await _fixture()
	else:
		await _pilot()
	var evidence: Dictionary = {
		"mode": mode,
		"level_id": String(level.get(&"level_id")),
		"completed_count": completed_count,
		"completed_stats": completed_stats,
		"ascent_samples": ascent_samples,
		"supported_samples": supported_samples,
		"floor_samples": floor_samples,
		"moving_samples": moving_samples,
		"max_stance_error_m": max_stance_error,
		"lateral_delta_m": lateral_delta,
		"combat_fire_ticks": combat_fire_ticks,
		"visible_light_peak": visible_light_peak,
		"cold_entry_ms": cold_entry_ms,
		"screenshots": shots,
	}
	_write_json("m8_%s.json" % mode, evidence)
	u.data["evidence"] = evidence
	u.finish("D55_M8_RESULT mode=%s" % mode)


func _check_opening_geometry(stage: Node3D) -> void:
	for path in ["SiegeLift/Deck", "SiegeLift/DeckRim-1", "SiegeLift/DeckRim1",
			"ClampFrames/ClampLeft/ClampCap", "ClampFrames/ClampRight/ClampCap"]:
		var landmark: MeshInstance3D = stage.get_node("SetPieces/" + path)
		u.check(landmark.is_visible_in_tree(), "opening silhouette present: " + path)
	u.check(not stage.get_node("SetPieces/Bridge").is_visible_in_tree(), "bridge details still staged")


func _opening_camera_report(camera: Camera3D, stage: Node3D) -> Dictionary:
	var viewport_size: Vector2 = camera.get_viewport().get_visible_rect().size
	var targets: Array[Dictionary] = [
		{
			"name": "lift_deck",
			"node": stage.get_node("SetPieces/SiegeLift/Deck"),
			"root": stage.get_node("SetPieces/SiegeLift"),
			"point": stage.get_node("SetPieces/SiegeLift/Deck").global_position + Vector3.UP * 0.2,
		},
		{
			"name": "clamp_left",
			"node": stage.get_node("SetPieces/ClampFrames/ClampLeft/ClampCap"),
			"root": stage.get_node("SetPieces/ClampFrames/ClampLeft"),
			"point": stage.get_node("SetPieces/ClampFrames/ClampLeft/ClampCap").global_position,
		},
		{
			"name": "clamp_right",
			"node": stage.get_node("SetPieces/ClampFrames/ClampRight/ClampCap"),
			"root": stage.get_node("SetPieces/ClampFrames/ClampRight"),
			"point": stage.get_node("SetPieces/ClampFrames/ClampRight/ClampCap").global_position,
		},
	]
	var items: Array[Dictionary] = []
	var all_in_view: bool = viewport_size.x > 0.0 and viewport_size.y > 0.0
	var all_unoccluded: bool = true
	for item in targets:
		var point: Vector3 = item["point"] as Vector3
		var screen: Vector2 = camera.unproject_position(point)
		var in_view: bool = (
				not camera.is_position_behind(point)
				and screen.x >= 0.0
				and screen.x <= viewport_size.x
				and screen.y >= 0.0
				and screen.y <= viewport_size.y
		)
		all_in_view = all_in_view and in_view
		var query := PhysicsRayQueryParameters3D.create(camera.global_position, point, 1)
		var hit: Dictionary = camera.get_world_3d().direct_space_state.intersect_ray(query)
		var target_root: Node = item["root"] as Node
		var collider: Object = hit.get("collider")
		var clear: bool = _is_target_or_child(collider, target_root)
		all_unoccluded = all_unoccluded and clear
		items.append({
			"name": String(item["name"]),
			"screen": screen,
			"viewport": viewport_size,
			"in_view": in_view,
			"ray_clear": clear,
			"hit_path": str(collider.get_path()) if collider is Node else "",
		})
	return {
		"all_in_view": all_in_view,
		"all_unoccluded": all_unoccluded,
		"targets": items,
	}


func _is_target_or_child(candidate: Object, target: Node) -> bool:
	if not candidate is Node:
		return false
	var node: Node = candidate as Node
	while node != null:
		if node == target:
			return true
		node = node.get_parent()
	return false


func _fixture() -> void:
	var left: Node = level.get_node("Switches/AnchorLeft")
	var right: Node = level.get_node("Switches/AnchorRight")
	u.check(StringName(mission.get(&"phase")) == &"yard", "opening encounter precedes the anchors")
	u.check(
			not bool(left.get(&"enabled")) and not bool(right.get(&"enabled")),
			"anchors stay locked until the yard is clear"
	)
	u.check(
			bool(level.get_node("Cues/YardWestCue").get(&"visible"))
			and bool(level.get_node("Cues/YardEastCue").get(&"visible")),
			"both flank routes warn before the opening pack appears"
	)
	await u.frames(110)
	var encounters: Node3D = level.get_node("Encounters") as Node3D
	u.check(encounters.get_child_count() == 3, "opening pack stages three enemies")
	var opening_spitters: int = 0
	for enemy in encounters.get_children():
		if enemy.get_meta(&"kind", &"") == &"spitter":
			opening_spitters += 1
	u.check(opening_spitters == 1, "opening pack includes one ranged role")
	u.check(
			not bool(left.call(&"interact", player)),
			"locked anchor rejects interaction during combat"
	)
	_fixture_kill_all()
	await _wait_for_phase(&"anchors", 120)
	u.check(
			StringName(mission.get(&"phase")) == &"anchors",
			"clearing the yard unlocks the anchors"
	)
	u.check(
			bool(left.get(&"enabled")) and bool(right.get(&"enabled")),
			"both anchors enable after the encounter"
	)
	u.check(bool(left.call(&"interact", player)), "fixture releases left anchor")
	u.check(
			not bool(left.call(&"interact", player)),
			"duplicate left-anchor interaction is ignored"
	)
	u.check(
			StringName(mission.get(&"phase")) == &"anchors",
			"one anchor alone does not release lift"
	)
	u.check(bool(right.call(&"interact", player)), "fixture releases right anchor")
	u.check(StringName(mission.get(&"phase")) == &"board", "both anchors unlock boarding")
	u.check(bool(mission.call(&"has_checkpoint")), "checkpoint A is saved")
	var stats_snapshot: Dictionary = mission.get(&"stats")
	var spawned_after_yard: int = int(stats_snapshot.get("enemies_spawned", 0))
	_fixture_die_and_continue("A")
	await u.frames(2)
	u.check(
			bool(left.get(&"used")) and bool(right.get(&"used")),
			"checkpoint A keeps released anchors latched"
	)
	u.check(StringName(mission.get(&"phase")) == &"board", "checkpoint A restores boarding phase")
	u.check(encounters.get_child_count() == 0, "checkpoint A clears active enemies")
	stats_snapshot = mission.get(&"stats")
	u.check(
			int(stats_snapshot.get("enemies_spawned", 0)) == spawned_after_yard,
			"completed yard encounter does not replay after checkpoint A"
	)

	var lift: AnimatableBody3D = level.get_node("SetPieces/SiegeLift") as AnimatableBody3D
	player.global_position = lift.global_position + Vector3(0.75, 0.25, 0.6)
	player.set(&"velocity", Vector3.ZERO)
	await u.frames(3)
	await _wait_for_phase(&"ascent", 120)
	u.check(
			StringName(mission.get(&"phase")) == &"ascent",
			"fixture boards through the actual boarding area"
	)
	var checkpoint_b: Dictionary = mission.get("_checkpoint")
	u.check(
			StringName(checkpoint_b.get("id", &"")) == &"m8_b"
			and StringName(checkpoint_b.get("phase", &"")) == &"board",
			"checkpoint B saves aboard before the ascent encounters"
	)
	var clamp_left: Node = level.get_node("Switches/ClampLeft")
	var clamp_right: Node = level.get_node("Switches/ClampRight")
	u.check(
			not bool(clamp_left.get(&"enabled")) and not bool(clamp_right.get(&"enabled")),
			"upper clamps stay locked during ascent"
	)
	var cue_seen: bool = false
	for _i in 240:
		if int(mission.get("_ascent_cue_stage")) == 0:
			cue_seen = true
			break
		await physics_frame
	u.check(cue_seen, "first ascent lane warns before spawning")
	u.check(
			bool(level.get_node("Cues/AscentWestCue").get(&"visible")),
			"west gallery warning is visible"
	)
	await u.frames(66)
	stats_snapshot = mission.get(&"stats")
	u.check(
			int(stats_snapshot.get("ascent_waves_spawned", 0)) >= 1 and _live_enemy_count() > 0,
			"the warning resolves into a live ranged threat"
	)
	var spawned_before_b_restore: int = int(stats_snapshot.get("enemies_spawned", 0))
	_fixture_die_and_continue("B")
	await u.frames(4)
	u.check(
			StringName(mission.get(&"phase")) == &"ascent"
			or StringName(mission.get(&"phase")) == &"board",
			"checkpoint B restores a retryable lower-lift state"
	)
	u.check(_live_enemy_count() == 0, "checkpoint B clears the unfinished ascent encounter")
	u.check(int(mission.get("_ascent_stage")) == 0, "checkpoint B re-arms ascent encounters")
	await _wait_for_ascent_wave(0, 240)
	stats_snapshot = mission.get(&"stats")
	u.check(
			int(stats_snapshot.get("enemies_spawned", 0)) == spawned_before_b_restore + 1,
			"checkpoint B retries only its unfinished ascent encounter"
	)
	_fixture_kill_all()
	mission.call(&"restore_checkpoint", player)
	await _wait_for_phase(&"ascent", 120)
	u.check(
			StringName(mission.get(&"phase")) == &"ascent",
			"checkpoint B can restart the physical ascent after a retry"
	)
	await _observe_ascent(false)
	await _wait_for_phase(&"clamps", 360)
	u.check(
			StringName(mission.get(&"phase")) == &"clamps",
			"physical lift reaches upper clamp phase"
	)
	u.check(
			supported_samples >= 290,
			"fixture player stays supported throughout ascent (%d samples)" % supported_samples
	)
	stats_snapshot = mission.get(&"stats")
	u.check(
			float(stats_snapshot.get("lift_distance", 0.0)) >= 12.0,
			"fixture observes a complete lift traversal after checkpoint B reset"
	)
	u.check(
			max_stance_error <= 0.3,
			"fixture stance follows the moving deck (%.3f m)" % max_stance_error
	)
	u.check(
			bool(clamp_left.get(&"enabled")) and bool(clamp_right.get(&"enabled")),
			"both clamps unlock when the lift reaches the top"
	)
	u.check(bool(clamp_left.call(&"interact", player)), "fixture releases first upper clamp")
	u.check(StringName(mission.get(&"phase")) == &"clamps", "first clamp alone keeps bridge closed")
	u.check(not bool(clamp_left.call(&"interact", player)), "released clamp refuses a second pull")
	u.check(not level.get_node("SetPieces/ClampFrames/ClampLeft").visible
			and level.get_node("SetPieces/ClampFrames/ClampRight").visible,
			"only the operated clamp retracts")
	u.check(bool(clamp_right.call(&"interact", player)), "fixture releases second upper clamp")
	await _wait_for_phase(&"exit", 240)
	u.check(StringName(mission.get(&"phase")) == &"exit", "both clamps unfold a walkable bridge")
	u.check(bool(mission.call(&"bridge_is_open")), "bridge open state latches")
	u.check(bool(mission.call(&"has_checkpoint")), "checkpoint C is saved")
	_fixture_die_and_continue("C")
	await u.frames(2)
	u.check(StringName(mission.get(&"phase")) == &"exit", "checkpoint C restores exit phase")
	u.check(bool(mission.call(&"bridge_is_open")), "checkpoint C keeps bridge open")
	u.check(
			bool(clamp_left.get(&"used")) and bool(clamp_right.get(&"used")),
			"checkpoint C keeps both clamps released"
	)
	u.check(_live_enemy_count() == 0, "checkpoint C clears enemies without replaying ascent")
	await _save_shot("bridge_open")
	mission.call(&"_on_exit_reached")
	mission.call(&"_on_exit_reached")
	u.check(completed_count == 1, "duplicate exit callbacks complete the mission only once")
	u.check(
			StringName(mission.get(&"phase")) == &"done",
			"completion latch survives duplicate callbacks"
	)


func _fixture_die_and_continue(checkpoint_id: String) -> void:
	player.call(&"take_damage", 9999.0, player.global_position, &"fixture")
	u.check(not bool(player.get(&"alive")), "death recorded at checkpoint " + checkpoint_id)
	game.call(&"continue_from_checkpoint")
	u.check(bool(player.get(&"alive")), "GameRoot revives at checkpoint " + checkpoint_id)


func _fixture_kill_all() -> void:
	var encounters: Node3D = level.get_node("Encounters") as Node3D
	var hit_info_script: Script = load("res://game/core/hit_info.gd") as Script
	var combat_rules_script: Script = load("res://game/core/combat_rules.gd") as Script
	for enemy_node in encounters.get_children():
		var enemy: Node3D = enemy_node as Node3D
		if not enemy.has_method(&"is_alive") or not bool(enemy.call(&"is_alive")):
			continue
		var info: Object = hit_info_script.new()
		info.set(&"attacker", player)
		info.set(&"target", enemy)
		info.set(&"position", enemy.call(&"aim_point") as Vector3)
		info.set(
				&"direction",
				(enemy.global_position - player.global_position).normalized()
		)
		info.set(&"distance", enemy.global_position.distance_to(player.global_position))
		info.set(&"weapon_id", &"fixture")
		info.set(&"damage", maxf(float(enemy.get(&"health")) + 1.0, 1000.0))
		combat_rules_script.call(&"resolve", info)


func _live_enemy_count() -> int:
	var count: int = 0
	var encounters: Node3D = level.get_node("Encounters") as Node3D
	for enemy in encounters.get_children():
		if enemy.has_method(&"is_alive") and bool(enemy.call(&"is_alive")):
			count += 1
	return count


func _wait_for_ascent_wave(stage: int, max_frames: int) -> void:
	for _i in max_frames:
		var stats_snapshot: Dictionary = mission.get(&"stats")
		if (
				int(mission.get("_ascent_stage")) > stage
				and int(stats_snapshot.get("ascent_waves_spawned", 0)) > stage
				and _live_enemy_count() > 0
		):
			return
		await physics_frame


func _pilot() -> void:
	var yard_cleared: bool = await _fight_until_yard(3600)
	u.check(yard_cleared, "real PlayerIntent fire clears the opening encounter")
	if not yard_cleared:
		return
	var opening_stats: Dictionary = mission.get(&"stats")
	u.check(
			int(opening_stats.get("kills", 0)) >= 3,
			"opening enemies die to normal player weapon input"
	)
	var left: Node3D = level.get_node("Switches/AnchorLeft") as Node3D
	var right: Node3D = level.get_node("Switches/AnchorRight") as Node3D
	var ok: bool = (
			await _walk_to(
					Vector3(left.global_position.x, 0.0, left.global_position.z + 1.4),
					0.35,
					2400
			)
	)
	u.check(ok, "real-input route reaches left anchor")
	if not ok:
		return
	await _pull_lever(left, "left anchor")
	(
			ok
	) = (
			await _walk_to(
					Vector3(right.global_position.x, 0.0, right.global_position.z + 1.4),
					0.35,
					2400
			)
	)
	u.check(ok, "real-input route reaches right anchor")
	if not ok:
		return
	await _pull_lever(right, "right anchor")
	u.check(
			StringName(mission.get(&"phase")) == &"board",
			"real E interactions release both anchors"
	)

	ok = await _walk_to(Vector3(0.0, 0.0, 5.0), 0.45, 2400)
	u.check(ok, "player walks across the lower yard to the physical ramp")
	if not ok:
		return
	ok = await _walk_to(Vector3(0.0, 0.0, -0.6), 0.4, 1200)
	u.check(ok, "player walks up the ramp and onto the moving deck")
	if not ok:
		return
	if StringName(mission.get(&"phase")) == &"board":
		ok = await _walk_to(Vector3(0.0, 0.0, -1.5), 0.25, 600)
		u.check(ok, "player advances fully onto the deck")
	var lift: AnimatableBody3D = level.get_node("SetPieces/SiegeLift")
	u.check(lift.position.y > 0.25, "deck is already moving before retreat")
	ok = await _walk_to(Vector3(0.0, 0.0, 6.0), 0.25, 180)
	u.check(ok and player.is_on_floor() and player.global_position.y < 0.2,
			"player leaves the moving deck and stands on the lower yard")
	await _wait_for_phase(&"board", 360)
	u.check(is_equal_approx(lift.position.y, 0.25), "empty lift physically returns to ramp height")
	await _save_shot("lift_ground")
	if not ok or StringName(mission.get(&"phase")) != &"board":
		return
	ok = await _walk_to(Vector3(0.0, 0.0, -0.6), 0.4, 240)
	u.check(ok and StringName(mission.get(&"phase")) == &"ascent", "reboarding restarts the supported ride")
	await _observe_ascent(true)
	u.check(StringName(mission.get(&"phase")) == &"clamps", "lift carries player to upper landing")
	u.check(
			supported_samples >= 450 and supported_samples >= moving_samples - 2,
			"player remained floor-supported during ascent (%d samples)" % supported_samples
	)
	u.check(
			max_stance_error <= 0.3,
			"player feet track deck height throughout ascent (max %.3f m)" % max_stance_error
	)
	u.check(lateral_delta >= 0.35, "player can strafe on the moving lift (%.2f m)" % lateral_delta)
	await _save_shot("lift_top")
	var stats_at_top: Dictionary = mission.get(&"stats")
	u.data["lift_distance_at_top_m"] = float(stats_at_top.get("lift_distance", 0.0))
	u.check(
			float(stats_at_top.get("lift_distance", 0.0)) >= 12.0,
			"mission records actual lift travel distance"
	)
	var ascent_cleared: bool = await _fight_until_ascent_clear(1200)
	if not ascent_cleared:
		_record_ascent_debug()
	u.check(ascent_cleared, "real PlayerIntent fire clears the staged ascent threats")
	if not ascent_cleared:
		return
	var combat_stats: Dictionary = mission.get(&"stats")
	u.data["pilot_kills"] = int(combat_stats.get("kills", 0))
	u.data["pilot_ascent_waves"] = int(combat_stats.get("ascent_waves_spawned", 0))
	var clamp_left: Node3D = level.get_node("Switches/ClampLeft") as Node3D
	var clamp_right: Node3D = level.get_node("Switches/ClampRight") as Node3D
	for pair in [[clamp_left, "left clamp"], [clamp_right, "right clamp"]]:
		var lever: Node3D = pair[0] as Node3D
		var label: String = String(pair[1])
		(
				ok
		) = (
				await _walk_to(
						Vector3(lever.global_position.x, 0.0, lever.global_position.z + 1.25),
						0.35,
						1000
				)
		)
		u.check(ok, "player walks to %s on the lift" % label)
		if not ok:
			return
		await _pull_lever(lever, label)
	u.check(
			StringName(mission.get(&"phase")) == &"bridge",
			"second real clamp release begins bridge motion"
	)
	await _wait_for_phase(&"exit", 240)
	u.check(
			StringName(mission.get(&"phase")) == &"exit",
			"bridge finishes in a permanent walkable pose"
	)
	await _save_shot("bridge_open")
	ok = await _walk_to(Vector3(0.0, 0.0, -7.0), 0.15, 360)
	var foot_ray := PhysicsRayQueryParameters3D.create(
			player.global_position + Vector3.UP * 0.12,
			player.global_position + Vector3.DOWN * 0.28, 1, [player.get_rid()])
	var support: Dictionary = player.get_world_3d().direct_space_state.intersect_ray(foot_ray)
	var on_bridge: bool = support.get("collider") == level.get_node("SetPieces/Bridge")
	u.data["midspan_foot"] = player.global_position
	if support.has("collider"):
		u.data["midspan_support"] = str(support["collider"].get_path())
	u.check(ok and on_bridge and player.is_on_floor(), "bridge collision actually supports the player across the gap")
	ok = await _walk_to(Vector3(0.0, 0.0, -12.0), 0.45, 1200)
	u.check(ok, "player crosses bridge onto the upper rampart")
	if not ok:
		return
	await _save_shot("upper_entry")
	_record_view_lights("upper_entry")
	var exit_trigger: Area3D = level.get_node("SetPieces/ExitElevator/Model/ExitTrigger") as Area3D
	var exit_goal: Vector3 = exit_trigger.global_position + Vector3(0.0, 0.0, 0.05)
	ok = await _walk_to(exit_goal, 1.0, 3600)
	u.check(ok, "player walks the upper rampart to the real exit trigger")
	if not ok:
		await _save_shot("exit_blocked")
		return
	for _i in 30:
		if completed_count > 0:
			break
		await physics_frame
	u.check(completed_count == 1, "real exit trigger completes exactly once")
	u.check(StringName(mission.get(&"phase")) == &"done", "mission latches completed state")
	u.check(
			StringName(completed_stats.get("mission_id", &"")) == &"d55_siege_lift",
			"completion carries M8 stats"
	)
	await _save_shot("exit")
	_record_view_lights("exit")


func _fight_until_yard(max_frames: int) -> bool:
	for frame_index in max_frames:
		if StringName(mission.get(&"phase")) == &"anchors":
			_clear_movement()
			intent.set(&"fire", false)
			intent.set(&"aim", false)
			return true
		var side: float = 0.55 if (frame_index / 90) % 2 == 0 else -0.55
		await _combat_input_step(Vector2(side, 0.0))
	_clear_movement()
	intent.set(&"fire", false)
	intent.set(&"aim", false)
	return StringName(mission.get(&"phase")) == &"anchors"


func _fight_until_ascent_clear(max_frames: int) -> bool:
	for _i in max_frames:
		var stage: int = int(mission.get("_ascent_stage"))
		var cue_stage: int = int(mission.get("_ascent_cue_stage"))
		if stage >= 3 and cue_stage < 0 and _live_enemy_count() == 0:
			_clear_movement()
			intent.set(&"fire", false)
			intent.set(&"aim", false)
			return true
		await _combat_input_step(Vector2.ZERO)
	_clear_movement()
	intent.set(&"fire", false)
	intent.set(&"aim", false)
	return (
			int(mission.get("_ascent_stage")) >= 3
			and int(mission.get("_ascent_cue_stage")) < 0
			and _live_enemy_count() == 0
	)


func _record_ascent_debug() -> void:
	var encounters: Node3D = level.get_node("Encounters") as Node3D
	var enemy_states: Array[Dictionary] = []
	for node in encounters.get_children():
		var enemy: Node3D = node as Node3D
		enemy_states.append(
				{
					"name": enemy.name,
					"segment": enemy.get_meta(&"m8_segment", &""),
					"position": enemy.global_position,
					"alive": bool(enemy.call(&"is_alive")) if enemy.has_method(&"is_alive") else true,
					"health": enemy.get(&"health"),
				}
		)
	var pending: Array[Dictionary] = mission.get("_spawn_queue")
	u.data["ascent_combat_debug"] = {
		"phase": StringName(mission.get(&"phase")),
		"ascent_stage": int(mission.get("_ascent_stage")),
		"cue_stage": int(mission.get("_ascent_cue_stage")),
		"pending_spawns": pending.size(),
		"player_position": player.global_position,
		"stats": mission.get(&"stats"),
		"enemies": enemy_states,
	}


func _combat_input_step(move_intent: Vector2) -> void:
	var target: Node3D = _nearest_live_enemy()
	if target == null:
		intent.set(&"look", Vector2.ZERO)
		intent.set(&"aim", false)
		intent.set(&"fire", false)
		intent.set(&"fire_pressed", false)
	else:
		var aim_point: Vector3 = target.call(&"aim_point")
		var camera: Camera3D = player.get_node("Head/Camera") as Camera3D
		var camera_position: Vector3 = camera.global_position
		var to_target: Vector3 = aim_point - camera_position
		var flat_target: Vector3 = Vector3(to_target.x, 0.0, to_target.z)
		var desired_yaw: float = atan2(-flat_target.x, -flat_target.z)
		var yaw_error: float = wrapf(desired_yaw - player.rotation.y, -PI, PI)
		var desired_pitch: float = atan2(to_target.y, maxf(flat_target.length(), 0.001))
		var pitch_error: float = desired_pitch - float(player.get(&"pitch"))
		intent.set(
				&"look",
				Vector2(
						-clampf(yaw_error, -MAX_TURN_STEP, MAX_TURN_STEP),
						-clampf(pitch_error, -MAX_TURN_STEP, MAX_TURN_STEP)
				)
		)
		intent.set(&"aim", true)
		intent.set(&"fire", true)
		intent.set(&"fire_pressed", true)
		combat_fire_ticks += 1
		intent.set(&"move", move_intent.limit_length(1.0))
		intent.set(&"sprint", move_intent.length_squared() > 0.0)
		await physics_frame
		intent.set(&"fire_pressed", false)
		return
	intent.set(&"move", move_intent.limit_length(1.0))
	intent.set(&"sprint", move_intent.length_squared() > 0.0)
	await physics_frame


func _nearest_live_enemy() -> Node3D:
	var nearest: Node3D = null
	var nearest_distance: float = INF
	var encounters: Node3D = level.get_node("Encounters") as Node3D
	for node in encounters.get_children():
		if not node.has_method(&"is_alive") or not bool(node.call(&"is_alive")):
			continue
		var enemy: Node3D = node as Node3D
		var distance: float = player.global_position.distance_squared_to(enemy.global_position)
		if distance < nearest_distance:
			nearest = enemy
			nearest_distance = distance
	return nearest


func _pull_lever(lever: Node3D, label: String) -> void:
	var prompt: String = String(lever.call(&"interact_prompt"))
	if prompt.is_empty():
		u.check(false, "%s prompt is available" % label)
		return
	var aim: Vector3 = lever.call(&"aim_point")
	await _face_point(aim)
	var target: Node = player.call(&"interact_target") as Node
	u.check(target == lever, "real input targets %s lever" % label)
	intent.set(&"interact", true)
	await physics_frame
	intent.set(&"interact", false)
	await u.frames(2)
	u.check(bool(lever.get(&"used")), "real E pulls %s" % label)


func _walk_to(destination: Vector3, stop_radius: float, max_frames: int) -> bool:
	var best_distance: float = INF
	for _i in max_frames:
		if completed_count > 0:
			_clear_movement()
			return true
		var offset: Vector3 = destination - player.global_position
		offset.y = 0.0
		best_distance = minf(best_distance, offset.length())
		if offset.length() <= stop_radius:
			_clear_movement()
			await u.frames(2)
			return true
		var world_dir: Vector3 = offset.normalized()
		var local_dir: Vector3 = Basis(Vector3.UP, player.rotation.y).inverse() * world_dir
		intent.set(&"move", Vector2(local_dir.x, -local_dir.z).limit_length(1.0))
		intent.set(&"sprint", true)
		await physics_frame
	_clear_movement()
	var slide_collisions: Array[Dictionary] = []
	for collision_index in player.get_slide_collision_count():
		var collision: KinematicCollision3D = player.get_slide_collision(collision_index)
		slide_collisions.append(
				{
					"collider": collision.get_collider().get_path() if collision.get_collider()
					!= null
					else NodePath(),
					"normal": collision.get_normal(),
					"position": collision.get_position(),
				}
		)
	u.data["walk_failure"] = {
		"destination": destination,
		"position": player.global_position,
		"best_distance_m": best_distance,
		"velocity": player.velocity,
		"on_floor": player.is_on_floor(),
		"phase": StringName(mission.get(&"phase")),
		"exit_position": level.get_node("SetPieces/ExitElevator").global_position,
		"exit_rotation_y": level.get_node("SetPieces/ExitElevator").rotation.y,
		"exit_doors_open": bool(level.get_node("SetPieces/ExitElevator").get(&"doors_open")),
		"exit_door_openness": float(level.get_node("SetPieces/ExitElevator").get(&"door_openness")),
		"collisions": slide_collisions,
	}
	return false


func _face_point(point: Vector3) -> void:
	for _i in 180:
		var toward: Vector3 = point - player.global_position
		toward.y = 0.0
		if toward.length_squared() < 0.0001:
			return
		var desired_yaw: float = atan2(-toward.x, -toward.z)
		var yaw_error: float = wrapf(desired_yaw - player.rotation.y, -PI, PI)
		if absf(yaw_error) <= 0.06:
			return
		intent.set(&"look", Vector2(-clampf(yaw_error, -MAX_TURN_STEP, MAX_TURN_STEP), 0.0))
		await physics_frame
	intent.set(&"look", Vector2.ZERO)


func _observe_ascent(move_laterally: bool) -> void:
	var lift: AnimatableBody3D = level.get_node("SetPieces/SiegeLift") as AnimatableBody3D
	var initial_lift_y: float = lift.global_position.y
	var initial_x: float = player.global_position.x
	var lateral_goal: Vector3 = Vector3(initial_x + 0.9, 0.0, player.global_position.z)
	var lateral_done: bool = not move_laterally
	var elapsed: float = 0.0
	var capture_mid: bool = false
	for frame_index in 2400:
		if StringName(mission.get(&"phase")) != &"ascent":
			break
		var move_intent: Vector2 = Vector2.ZERO
		var previous_height: float = lift.global_position.y
		if not lateral_done:
			var offset: Vector3 = lateral_goal - player.global_position
			offset.y = 0.0
			if offset.length() <= 0.18:
				lateral_delta = absf(player.global_position.x - initial_x)
				lateral_done = true
			else:
				var local_dir: Vector3 = (
						Basis(Vector3.UP, player.rotation.y).inverse()
						* offset.normalized()
				)
				move_intent = Vector2(local_dir.x, -local_dir.z).limit_length(1.0)
		if move_laterally:
			await _combat_input_step(move_intent)
		else:
			_clear_movement()
			_fixture_kill_all()
			await physics_frame
		elapsed += 1.0 / float(Engine.physics_ticks_per_second)
		if lift.global_position.y > previous_height + 0.001:
			moving_samples += 1
		if player.is_on_floor():
			floor_samples += 1
			var local_player: Vector3 = lift.to_local(player.global_position)
			var deck_collision: CollisionShape3D = (
					lift.get_node("DeckCollision") as CollisionShape3D
			)
			var deck_shape: BoxShape3D = deck_collision.shape as BoxShape3D
			var deck_top: float = deck_collision.position.y + deck_shape.size.y * 0.5
			var stance_error: float = absf(local_player.y - deck_top)
			max_stance_error = maxf(max_stance_error, stance_error)
			if bool(mission.call(&"player_on_lift")):
				supported_samples += 1
		if frame_index % 12 == 0:
			ascent_samples.append(
					{
						"time_s": snappedf(elapsed, 0.02),
						"lift_y": snappedf(lift.global_position.y, 0.02),
						"player_y": snappedf(player.global_position.y, 0.02),
						"on_floor": player.is_on_floor(),
						"platform_velocity": player.get_platform_velocity(),
						"on_lift": bool(mission.call(&"player_on_lift")),
					}
			)
		if not capture_mid and lift.position.y >= 6.0:
			capture_mid = true
			await _save_shot("ascent_mid")
			_record_view_lights("ascent_mid")
		if StringName(mission.get(&"phase")) != &"ascent":
			break
	if move_laterally:
		lateral_delta = maxf(lateral_delta, absf(player.global_position.x - initial_x))
	_clear_movement()
	u.data["ascent_elapsed_s"] = elapsed
	u.data["ascent_distance_m"] = lift.global_position.y - initial_lift_y
	u.data["ascent_end_y"] = lift.position.y


func _wait_for_phase(target: StringName, max_frames: int) -> void:
	for _i in max_frames:
		if StringName(mission.get(&"phase")) == target:
			return
		await physics_frame


func _save_shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var image: Image = root.get_viewport().get_texture().get_image()
	var absolute_path: String = u.out_dir.path_join(name + ".png")
	var error: Error = image.save_png(absolute_path)
	u.check(error == OK, "saved rendered evidence: %s" % name)
	if error == OK:
		shots.append(name + ".png")


func _record_view_lights(label: String) -> void:
	var camera: Camera3D = player.get_node("Head/Camera") as Camera3D
	var counts: Array[int] = _lights_in_view(camera)
	var visible_count: int = counts[0]
	visible_light_peak = maxi(visible_light_peak, visible_count)
	u.data[label + "_lights_visible"] = visible_count
	u.data[label + "_lights_total"] = counts[1]
	u.check(
			visible_count <= 32,
			"%s view stays below Compatibility's 32-light limit (%d)" % [label, visible_count]
	)


func _lights_in_view(camera: Camera3D) -> Array[int]:
	var planes: Array[Plane] = camera.get_frustum()
	var in_view: int = 0
	var total: int = 0
	for node in level.find_children("*", "Light3D", true, false):
		var light: Light3D = node as Light3D
		if (
				light is DirectionalLight3D
				or not light.is_visible_in_tree()
				or light.light_energy <= 0.0
		):
			continue
		total += 1
		var radius: float = (
				float(light.get(&"omni_range"))
				if light is OmniLight3D
				else float(light.get(&"spot_range"))
		)
		if (
				light.distance_fade_enabled
				and camera.global_position.distance_to(light.global_position)
				> light.distance_fade_begin + light.distance_fade_length
		):
			continue
		var inside: bool = true
		for plane in planes:
			if plane.distance_to(light.global_position) > radius:
				inside = false
				break
		if inside:
			in_view += 1
	return [in_view, total]


func _write_json(filename: String, data: Dictionary) -> void:
	var file := FileAccess.open(
			u.out_dir.path_join(filename),
			FileAccess.WRITE
	)
	if file == null:
		u.check(false, "open evidence output %s" % filename)
		return
	file.store_string(JSON.stringify(data, "  "))
	file.close()


func _clear_movement() -> void:
	intent.set(&"move", Vector2.ZERO)
	intent.set(&"sprint", false)


func _on_completed(stats: Dictionary) -> void:
	completed_count += 1
	completed_stats = stats.duplicate(true)
