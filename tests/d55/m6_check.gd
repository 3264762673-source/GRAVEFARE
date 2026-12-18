extends SceneTree
## D55-M6 real GameRoot-entry fixture. Fixture relocations only exercise relay/gate/exit state;
## physical route traversal and combat require the rendered pilot and are reported separately.

const Util = preload("res://tests/doom/check_util.gd")
const SCENE := "res://game/d55/m6_ashen_causeway/D55AshenCauseway.tscn"
const EVIDENCE := "res://docs/execution/D55-M6"

var u: Util
var game: Node
var level: Node3D
var mission: Node
var player: CharacterBody3D
var intent: PlayerIntent
var completion_stats: Dictionary = {}
var route_trace: Array[Array] = []
var max_step_distance: float = 0.0
var checkpoint_events: Array[StringName] = []
var checkpoint_restore_distance_a: float = -1.0
var checkpoint_restore_distance_b: float = -1.0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	await u.enter_main(false)
	paused = false
	game = u.game_root()
	var menus := game.get_node("MenuLayer/Menus")
	menus.call(&"hide_all")
	game.call(&"_set_gameplay_blocked", false)
	game.call(&"_set_gameplay_hud_visible", true)
	game.call(&"start_level", load(SCENE), false)
	for i in 360:
		if not bool(game.call(&"boot_loading")):
			break
		await process_frame
	level = game.get(&"level") as Node3D
	mission = level.get_node("Mission")
	player = game.get(&"player") as CharacterBody3D
	player.call(&"set_input_owner", &"script")
	intent = player.get(&"intent") as PlayerIntent
	mission.connect(&"completed", func(result: Dictionary) -> void: completion_stats = result)
	mission.connect(&"checkpoint_reached", func(id: StringName) -> void: checkpoint_events.append(id))
	var route_name: String = "high"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--d55-route="):
			route_name = arg.trim_prefix("--d55-route=")

	u.check(String(level.get(&"level_id")) == "d55_ashen_causeway", "entered M6 through GameRoot.start_level")
	u.check(int(level.get(&"chapter")) == 4, "level chapter is four")
	u.check(mission.is_in_group(&"v2_mission"), "Mission is registered for the V2 objective path")
	u.check(mission.has_method(&"start_mission") and mission.has_method(&"objective_info"), "Mission start/objective contract exists")
	u.check(mission.has_method(&"has_checkpoint") and mission.has_method(&"restore_checkpoint"), "Mission checkpoint contract exists")
	u.check(
		mission.has_signal(&"completed")
		and mission.has_signal(&"failed")
		and mission.has_signal(&"checkpoint_reached"),
		"Mission completed/failed/checkpoint signals match the D54 contract"
	)
	u.check(mission.get(&"stats") is Dictionary, "Mission exposes its run stats dictionary")
	u.data["shot_entry"] = await u.screenshot("m6_entry")

	var geometry := level.get_node("Geometry")
	u.check(geometry.get_node_or_null("HighRampUp") != null and geometry.get_node_or_null("HighCatwalk") != null, "upper catwalk route exists")
	u.check(geometry.get_node_or_null("TrenchFloor") != null and geometry.get_node_or_null("TrenchRampUp") != null, "lower trench route exists")
	u.check(level.get_node_or_null("Checkpoints/CheckpointA") != null and level.get_node_or_null("Checkpoints/CheckpointB") != null, "both relay terraces connect to checkpoint markers")
	var relay_a := level.get_node("Interact/TowerARelay") as Node3D
	var relay_b := level.get_node("Interact/TowerBRelay") as Node3D
	var info: Dictionary = mission.call(&"objective_info")
	u.check(StringName(info.get("id", &"")) == &"m6_tower_a" and info.get("target") == relay_a, "opening objective targets the real Tower A relay")

	if route_name == "trench":
		u.check(await _walk_to(Vector3(4.0, 0.0, 4.5), "trench entrance"), "player enters the lower trench on foot")
		u.check(await _walk_to(Vector3(4.0, 0.0, -14.5), "trench floor"), "player traverses the lower trench")
		u.check(player.global_position.y < -0.45, "trench route drops below the overlook floor through collision")
		u.check(await _walk_to(Vector3(4.0, 0.0, -18.5), "trench return ramp"), "player climbs the physical trench return ramp")
		u.check(player.global_position.y > -0.45, "trench return reaches the relay terrace elevation")
		u.check(await _walk_to(Vector3(4.0, 0.0, -26.0), "Tower A south approach"), "player skirts Tower A collision from the trench approach")
		u.check(await _walk_to(Vector3(-1.5, 0.0, -26.0), "Tower A approach"), "trench route reaches Tower A on the shared terrace")
	else:
		u.check(await _walk_to(Vector3(-7.0, 0.0, 10.0), "high-lane entrance"), "player reaches the upper-lane entrance")
		u.check(await _walk_to(Vector3(-7.0, 0.0, -7.0), "upper catwalk"), "player traverses the uphill ramp and catwalk")
		u.check(player.global_position.y > 2.0, "upper route climbs to the physical deck height")
		u.check(await _walk_to(Vector3(-7.0, 0.0, -21.5), "upper descent"), "player descends the return ramp without jumping")
		u.check(player.global_position.y < 1.5, "upper route returns to the relay terrace")
		u.check(await _walk_to(Vector3(-1.5, 0.0, -25.5), "Tower A approach"), "high route reaches Tower A on the shared terrace")
	u.check(await _interact_with(relay_a), "Tower A interaction is available in player reach")
	u.check(StringName(mission.get(&"phase")) == &"tower_b", "Tower A advances the ordered objective")
	u.check(not bool(relay_a.call(&"interact", player)), "Tower A relay ignores duplicate interaction")
	u.check(bool((level.get_node("Gates/GateA/Barrier/Collision") as CollisionShape3D).disabled), "Tower A opens and latches Gate A")
	u.check(StringName(mission.get(&"checkpoint_id")) == &"tower_a", "Tower A stores checkpoint A")
	u.check(not (level.get_node("Interact/TowerARelay/Visual/Beam") as MeshInstance3D).visible, "Tower A guide beam visibly goes dark")
	u.data["shot_tower_a_disabled"] = await u.screenshot("m6_tower_a_disabled")
	mission.call(&"restore_checkpoint", player)
	await physics_frame
	var checkpoint_a_position: Vector3 = (level.get_node("Checkpoints/CheckpointA") as Node3D).global_position
	checkpoint_restore_distance_a = Vector2(
		player.global_position.x - checkpoint_a_position.x,
		player.global_position.z - checkpoint_a_position.z
	).length()
	u.check(checkpoint_restore_distance_a < 0.1 and player.is_on_floor(), "checkpoint A restores the player to its marker")
	u.check(not bool(relay_a.get(&"active")) and StringName(mission.get(&"phase")) == &"tower_b", "checkpoint A keeps relay A spent and objective order")
	u.check(bool((level.get_node("Gates/GateA/Barrier/Collision") as CollisionShape3D).disabled), "checkpoint A keeps Gate A open")
	u.check(checkpoint_events == [&"tower_a"], "checkpoint A restoration does not emit a duplicate checkpoint")

	u.check(await _walk_to(Vector3(0.0, 0.0, -35.0), "service passage"), "player passes Gate A into the service passage")
	u.check(await _walk_to(Vector3(0.0, 0.0, -47.0), "covered passage"), "player clears both passage buttresses")
	u.check(await _walk_to(Vector3(0.0, 0.0, -55.0), "breach yard"), "player emerges into the open yard")
	u.check(await _walk_to(Vector3(-5.0, 0.0, -59.0), "yard flank"), "player flanks the perpendicular yard cover")
	u.check(await _walk_to(Vector3(-5.0, 0.0, -72.5), "Tower B north flank"), "player loops around the central Tower B cover")
	u.check(await _walk_to(Vector3(0.0, 0.0, -72.5), "Tower B approach"), "player reaches Tower B on foot")
	u.check(await _interact_with(relay_b), "Tower B interaction is available in player reach")
	u.check(StringName(mission.get(&"phase")) == &"exit", "Tower B advances to the exit objective")
	u.check(bool((level.get_node("Gates/GateB/Barrier/Collision") as CollisionShape3D).disabled), "Tower B opens and latches Gate B")
	u.check(StringName(mission.get(&"checkpoint_id")) == &"tower_b", "Tower B stores checkpoint B")
	u.check(not (level.get_node("Interact/TowerBRelay/Visual/Beam") as MeshInstance3D).visible, "Tower B guide beam visibly goes dark")
	u.data["shot_tower_b_disabled"] = await u.screenshot("m6_tower_b_disabled")
	mission.call(&"restore_checkpoint", player)
	await physics_frame
	var checkpoint_b_position: Vector3 = (level.get_node("Checkpoints/CheckpointB") as Node3D).global_position
	checkpoint_restore_distance_b = Vector2(
		player.global_position.x - checkpoint_b_position.x,
		player.global_position.z - checkpoint_b_position.z
	).length()
	u.check(checkpoint_restore_distance_b < 0.1 and player.is_on_floor(), "checkpoint B restores the player to its marker")
	u.check(not bool(relay_a.get(&"active")) and not bool(relay_b.get(&"active")), "checkpoint B keeps both relays spent")
	u.check(StringName(mission.get(&"phase")) == &"exit", "checkpoint B preserves the exit objective")
	u.check(
		bool((level.get_node("Gates/GateA/Barrier/Collision") as CollisionShape3D).disabled)
		and bool((level.get_node("Gates/GateB/Barrier/Collision") as CollisionShape3D).disabled),
		"checkpoint B keeps both gates open"
	)
	u.check(checkpoint_events == [&"tower_a", &"tower_b"], "checkpoint B restoration does not emit a duplicate checkpoint")

	u.check(await _walk_to(Vector3(0.0, 0.0, -88.0), "real exit"), "player walks through Gate B to the exit trigger")
	for i in 8:
		await physics_frame
	u.check(not completion_stats.is_empty(), "real exit trigger completes the mission once")
	u.check(int(completion_stats.get("towers_disabled", 0)) == 2, "completion records both relays")
	u.check(StringName(mission.get(&"phase")) == &"done", "mission latches the done state")

	u.data["entry_route_fixture"] = "GameRoot.start_level; scripted movement intent traversed the %s route with collision; no jump/teleport; not a real-keyboard pilot" % route_name
	u.data["mission_id"] = String(level.get(&"level_id"))
	u.data["route"] = route_name
	u.data["completion"] = completion_stats
	u.data["checkpoint_events"] = checkpoint_events
	u.data["checkpoint_restore_distance_a"] = checkpoint_restore_distance_a
	u.data["checkpoint_restore_distance_b"] = checkpoint_restore_distance_b
	u.data["route_trace"] = route_trace
	u.data["max_step_distance"] = max_step_distance
	u.finish("D55_M6_RESULT mode=fixture")


func _walk_to(destination: Vector3, segment: String) -> bool:
	var reached: bool = false
	for frame in 900:
		var offset := Vector2(destination.x - player.global_position.x, destination.z - player.global_position.z)
		if offset.length() <= 0.65:
			reached = true
			break
		var direction := Vector3(offset.x, 0.0, offset.y).normalized()
		player.rotation.y = atan2(-direction.x, -direction.z)
		intent.move = Vector2(0.0, 1.0)
		intent.jump = false
		var before: Vector3 = player.global_position
		await physics_frame
		max_step_distance = maxf(max_step_distance, player.global_position.distance_to(before))
		if segment == "real exit" and StringName(mission.get(&"phase")) == &"done":
			# GameRoot pauses the run on the real completion signal before the player can reach
			# the trigger's center waypoint; the event itself proves the on-foot exit entry.
			reached = true
			break
	intent.move = Vector2.ZERO
	await physics_frame
	reached = reached or Vector2(destination.x - player.global_position.x, destination.z - player.global_position.z).length() <= 0.65
	route_trace.append([segment, player.global_position.x, player.global_position.y, player.global_position.z, reached])
	return reached


func _interact_with(target: Node3D) -> bool:
	var to_target := target.global_position - player.global_position
	to_target.y = 0.0
	if to_target.length() > 0.01:
		player.rotation.y = atan2(-to_target.x, -to_target.z)
		await physics_frame
	if player.call(&"interact_target") != target:
		return false
	intent.interact = true
	await physics_frame
	return not bool(target.get(&"active"))
