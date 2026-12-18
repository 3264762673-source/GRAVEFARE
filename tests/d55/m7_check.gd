extends SceneTree
## D55-M7 checks. Fixture uses direct setup/interact calls; pilot mode is rendered and writes only
## the real PlayerIntent fields while walking the saved map (no health edits or mission completion).
##   engine-cli check run --project <worktree> --script <worktree>/tests/d55/m7_check.gd
##     --label D55-M7-fixture --resolution 1280x720 -- mode=fixture

const Util = preload("res://tests/doom/check_util.gd")
const SCENE: String = "res://game/d55/m7_silent_arsenal/D55SilentArsenal.tscn"
const DEFAULT_EVIDENCE: String = "res://docs/execution/D55-M7"
const MAX_WAVE_SPAWN_WAIT_FRAMES: int = 120

var u: RefCounted
var game: Node
var objective: Node
var level: Node3D
var mission: Node
var player: CharacterBody3D
var intent: Object
var completed_count: int = 0
var mode: String = "fixture"
var evidence_dir: String = DEFAULT_EVIDENCE
var _pilot_path: PackedVector3Array = PackedVector3Array()
var _pilot_path_goal: Vector3 = Vector3.INF
var _pilot_path_index: int = 1
var _pilot_path_age: float = INF
var _pilot_interact_cooldown: float = 0.0
var _pilot_fire_cooldown: float = 0.0
var _pilot_reload_cooldown: float = 0.0
var _pilot_strafe_cooldown: float = 0.0
var _pilot_strafe_side: float = 1.0
var _pilot_current_target_distance: float = INF
var _pilot_dbs_shots: int = 0
var _pilot_dbs_close_hits: int = 0
var _pilot_dbs_kills: int = 0
var _pilot_other_shots: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _arg(key: String, fallback: String) -> String:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with(key + "="):
			return argument.trim_prefix(key + "=")
	return fallback


func _run() -> void:
	u = Util.new(self)
	mode = _arg("mode", "fixture")
	if mode == "pickup_lifetime":
		var orphans_before: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
		var packed: PackedScene = load(SCENE) as PackedScene
		var sample: Node = packed.instantiate()
		for pickup_name in ["OptionalDbsPickup", "SecretShotgunAmmo"]:
			var placed: Node = sample.get_node("Pickups/" + pickup_name)
			u.call(&"check", placed.get_child_count() == 2, "%s has one shape and one visual" % pickup_name)
			u.call(&"check", placed.get_child(0).owner == placed, "%s owns its shape" % pickup_name)
		sample.free()
		var orphan_delta: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) - orphans_before
		u.data["orphan_delta"] = orphan_delta
		u.call(&"check", orphan_delta == 0, "instantiating and freeing the saved level leaves no orphan nodes")
		u.call(&"finish", "D55_M7_RESULT mode=%s" % mode)
		return
	var check_out: String = OS.get_environment("CHECK_OUT")
	var default_evidence: String = check_out if not check_out.is_empty() else DEFAULT_EVIDENCE
	evidence_dir = _arg("evidence", default_evidence)
	await u.call(&"enter_main", false)
	game = u.call(&"game_root")
	var menus: Node = game.get_node("MenuLayer/Menus")
	menus.call(&"hide_all")
	paused = false
	game.call(&"_set_gameplay_blocked", false)
	game.call(&"_set_gameplay_hud_visible", true)
	var cold_start_usec: int = Time.get_ticks_usec()
	var scene_to_load: PackedScene = load(SCENE) as PackedScene
	var scene_load_ms: float = float(Time.get_ticks_usec() - cold_start_usec) / 1000.0
	var start_call_usec: int = Time.get_ticks_usec()
	game.call(&"start_level", scene_to_load, false)
	var start_call_ms: float = float(Time.get_ticks_usec() - start_call_usec) / 1000.0
	await process_frame
	var first_process_frame_ms: float = float(Time.get_ticks_usec() - cold_start_usec) / 1000.0
	await RenderingServer.frame_post_draw
	var first_draw_ms: float = float(Time.get_ticks_usec() - cold_start_usec) / 1000.0
	u.data["cold_scene_resource_load_ms"] = snappedf(scene_load_ms, 0.1)
	u.data["cold_start_level_call_ms"] = snappedf(start_call_ms, 0.1)
	u.data["cold_first_process_frame_ms"] = snappedf(first_process_frame_ms, 0.1)
	u.data["cold_scene_first_draw_ms"] = snappedf(first_draw_ms, 0.1)
	u.call(&"check", first_draw_ms <= 500.0, "cold first M7 frame draws within 500 ms")
	for i in 5:
		await physics_frame
	level = game.get(&"level") as Node3D
	mission = level.get_node("Mission")
	player = game.get(&"player") as CharacterBody3D
	objective = game.get_node("ObjectiveState")
	intent = player.get(&"intent")
	player.call(&"set_input_owner", &"script")
	if mode == "fixture":
		player.set(&"invulnerable", true)
	else:
		var combat_events: Node = root.get_node("/root/CombatEvents")
		combat_events.connect(&"weapon_fired", _on_pilot_weapon_fired)
		combat_events.connect(&"hit_landed", _on_pilot_hit_landed)
		combat_events.connect(&"enemy_killed", _on_pilot_enemy_killed)
	_check_view_lights("entry")
	u.call(
			&"check",
			int(u.data["lights_entry_in_view"]) <= 32,
			"entry view stays under the Compatibility light limit"
	)
	mission.connect(&"completed", _on_completed)
	_make_evidence_dir()
	for i in 150:
		await process_frame
	var stager: Node = level.get_node_or_null("LoadStager")
	u.call(&"check", stager != null, "M7 includes a load stager")
	if stager != null:
		u.call(&"check", bool(stager.call(&"is_done")), "M7 load stager reveals all staged pieces")
	await _capture("entry")
	if mode == "pilot":
		await _pilot()
	else:
		await _fixture()
	await _cleanup_run()
	u.call(&"finish", "D55_M7_RESULT mode=%s" % mode)


func _fixture() -> void:
	var power: Node3D = level.get_node("Interactables/PowerRelay") as Node3D
	var key: Node3D = level.get_node("Interactables/ArmoryKey") as Node3D
	var central: Node3D = level.get_node("Interactables/CentralPanel") as Node3D
	var secret: Node3D = level.get_node("Interactables/SecretPanel") as Node3D
	var exit_node: Node3D = level.get_node("Exit") as Node3D
	var central_door: Node = level.get_node("Doors/CentralBlastDoor")
	var power_gate: Node = level.get_node("Doors/PowerReturnGate")
	var key_gate: Node = level.get_node("Doors/KeyReturnGate")
	var power_feeder: Node3D = level.get_node("Landmarks/PowerFeeder") as Node3D
	var encounter_container: Node3D = level.get_node("Encounters") as Node3D
	var power_trigger: Area3D = level.get_node("EncounterTriggers/PowerWing") as Area3D
	var key_trigger: Area3D = level.get_node("EncounterTriggers/KeyWing") as Area3D
	var final_trigger: Area3D = level.get_node("EncounterTriggers/FinalPocket") as Area3D
	var player_collision: CollisionShape3D = player.get_node_or_null("Collision") as CollisionShape3D
	u.data["power_trigger_before_entry"] = {
		"monitoring": power_trigger.monitoring,
		"collision_layer": power_trigger.collision_layer,
		"collision_mask": power_trigger.collision_mask,
		"player_collision_layer": player.collision_layer,
		"player_collision_mask": player.collision_mask,
		"player_shape_disabled": player_collision.disabled if player_collision != null else true,
		"body_entered_connected": power_trigger.body_entered.is_connected(
			Callable(mission, "_on_power_trigger_entered")
		),
	}
	u.call(&"check", String(level.get(&"level_id")) == "d55_silent_arsenal", "D55-M7 level id")
	u.call(&"check", int(level.get(&"chapter")) == 4, "chapter 4 root")
	u.call(
			&"check",
			bool(game.get(&"v2_mode")),
			"Mission child enters existing GameRoot mission path"
	)
	for method in [
		"start_mission",
		"objective_info",
		"has_checkpoint",
		"restore_checkpoint",
		"alive_count",
	]:
		u.call(&"check", mission.has_method(StringName(method)), "mission contract %s()" % method)
	for signal_name in ["completed", "checkpoint_reached"]:
		u.call(
				&"check",
				mission.has_signal(StringName(signal_name)),
				"mission signal %s" % signal_name
		)
	u.call(&"check", not bool(mission.get(&"power_disabled")), "power starts connected")
	u.call(&"check", not bool(mission.get(&"key_carried")), "key starts in the armory")
	u.call(
			&"check",
			not bool(mission.get(&"central_door_open")),
			"central blast door starts closed"
	)
	await _check_objective(&"power", power, "power relay is the actual opening objective target")
	u.call(
			&"check",
			_has_nav_path(player.global_position, power.global_position),
			"entry-to-power path exists in baked navigation"
	)
	u.call(
			&"check",
			_has_nav_path(player.global_position, key.global_position),
			"entry-to-key path exists in baked navigation"
	)
	u.call(
			&"check",
			_has_nav_path(
					player.global_position,
					(level.get_node("Exit/Marker") as Node3D).global_position
			),
			"entry-to-central-exit corridor path exists"
	)
	u.call(
			&"check",
			not bool(central.call(&"interact", player)),
			"central panel refuses before power and key"
	)
	u.call(&"check", not bool(central.get(&"used")), "locked panel stays unused")
	player.global_position = power_trigger.global_position
	await u.call(&"frames", 10)
	await _wait_wave_spawns(&"power")
	u.data["power_trigger_after_entry"] = {
		"monitoring": power_trigger.monitoring,
		"player_position": str(player.global_position.snappedf(0.1)),
		"trigger_position": str(power_trigger.global_position.snappedf(0.1)),
		"wave_started": bool(mission.get("_power_wave_started")),
		"alive_power": int(mission.call("_alive_in_wave", &"power")),
		"pending_power": int(mission.get("_power_pending_spawns")),
	}
	_check_view_lights("power_wave")
	u.call(
			&"check",
			bool(mission.get(&"_power_wave_started")),
			"entering the power wing starts its encounter"
	)
	u.call(
			&"check",
			int(mission.call("_alive_in_wave", &"power")) == 4,
			"power wing stages a close-range pack"
	)
	u.call(
			&"check",
			not bool(power.get(&"enabled")),
			"power relay remains locked during its encounter"
	)
	await _fixture_clear_wave(&"power", encounter_container)
	await u.call(&"frames", 3)
	u.call(
			&"check",
			bool(mission.get(&"_power_wave_cleared")),
			"power encounter clears from enemy deaths"
	)
	u.call(
			&"check",
			bool(power.get(&"enabled")),
			"cleared power encounter unlocks its actual relay"
	)
	u.call(
			&"check",
			bool(power.call(&"interact", player)),
			"fixture interacts with real power relay node"
	)
	await u.call(&"frames", 2)
	u.call(&"check", bool(mission.get(&"power_disabled")), "power relay state changes")
	u.call(&"check", not power_feeder.visible, "feeder landmark visibly goes dark")
	u.call(&"check", bool(power_gate.get(&"opened")), "powered return gate opens")
	u.call(&"check", String(mission.get(&"checkpoint_id")) == "power", "checkpoint A is stored")
	u.call(
			&"check",
			not bool(power.call(&"interact", player)),
			"duplicate relay interaction has no effect"
	)
	await _capture("relay_after")
	player.global_position = Vector3(0, 0, 5)
	mission.call(&"restore_checkpoint", player)
	await u.call(&"frames", 2)
	u.call(
			&"check",
			bool(mission.get(&"power_disabled")),
			"checkpoint A preserves completed power wing"
	)
	u.call(
			&"check",
			not bool(power.call(&"interact", player)),
			"restoring checkpoint A does not rearm spent relay"
	)
	u.call(
			&"check",
			String(mission.call(&"objective_info").get("id")) == "key",
			"checkpoint A advances to key wing"
	)
	await _check_objective(&"key", key, "key objective points to the physical key node")
	player.global_position = key_trigger.global_position
	await u.call(&"frames", 10)
	await _wait_wave_spawns(&"key")
	_check_view_lights("key_wave")
	u.call(
			&"check",
			bool(mission.get(&"_key_wave_started")),
			"entering the key wing starts its encounter"
	)
	u.call(
			&"check",
			int(mission.call("_alive_in_wave", &"key")) == 4,
			"key wing stages its own encounter pack"
	)
	await _fixture_clear_wave(&"key", encounter_container)
	await u.call(&"frames", 3)
	u.call(&"check", bool(mission.get(&"_key_wave_cleared")), "key encounter clears independently")
	u.call(
			&"check",
			bool(key.call(&"interact", player)),
			"fixture interacts with physical armory key"
	)
	await u.call(&"frames", 2)
	u.call(&"check", bool(mission.get(&"key_carried")), "key is carried")
	u.call(
			&"check",
			not bool((key.get_node("PhysicalItem") as Node3D).visible),
			"physical key is removed from its plinth"
	)
	u.call(&"check", bool(key_gate.get(&"opened")), "key opens the visible return loop to the hub")
	u.call(
			&"check",
			String(mission.get(&"checkpoint_id")) == "key",
			"checkpoint B is stored after key"
	)
	u.call(&"check", not bool(key.call(&"interact", player)), "key cannot be collected twice")
	await _capture("key_return_after")
	player.global_position = Vector3(0, 0, 5)
	mission.call(&"restore_checkpoint", player)
	await u.call(&"frames", 2)
	u.call(
			&"check",
			bool(mission.get(&"power_disabled")) and bool(mission.get(&"key_carried")),
			"checkpoint B preserves both completed wings"
	)
	u.call(
			&"check",
			not bool(power.call(&"interact", player)),
			"checkpoint B never repopulates/rearms the completed power wing"
	)
	u.call(
			&"check",
			not bool(key.call(&"interact", player)),
			"checkpoint B never repopulates/rearms the completed key wing"
	)
	u.call(
			&"check",
			bool(central.get(&"enabled")),
			"central access panel enables only after both states"
	)
	(
			await _check_objective(
					&"central_door",
					central,
					"central-door objective targets its real panel"
			)
	)
	u.call(
			&"check",
			bool(central.call(&"interact", player)),
			"central blast door opens through its panel"
	)
	await u.call(&"frames", 55)
	u.call(&"check", bool(mission.get(&"central_door_open")), "central door state latches open")
	u.call(&"check", bool(central_door.get(&"opened")), "central door gate animates open")
	u.call(
			&"check",
			bool((central_door.get_node("CollisionShape3D") as CollisionShape3D).disabled),
			"opened door no longer blocks the exit corridor"
	)
	await _capture("central_door_after")
	player.global_position = final_trigger.global_position
	await u.call(&"frames", 10)
	await _wait_wave_spawns(&"final")
	_check_view_lights("final_wave")
	u.call(
			&"check",
			bool(mission.get(&"_final_wave_started")),
			"crossing the central door starts the final pocket"
	)
	u.call(
			&"check",
			not bool(exit_node.get(&"enabled")),
			"exit stays locked while final enemies are alive"
	)
	u.call(
			&"check",
			int(mission.call("_alive_in_wave", &"final")) == 3,
			"final pocket stages its exit-guard pack"
	)
	await _fixture_clear_wave(&"final", encounter_container)
	await u.call(&"frames", 3)
	u.call(
			&"check",
			bool(mission.get(&"_final_wave_cleared")),
			"final pocket clears after its enemies die"
	)
	await _capture_route()
	u.call(
			&"check",
			not bool(central.call(&"interact", player)),
			"repeated door interaction has no side effect"
	)
	var objective_before_secret: StringName = mission.call(&"objective_info").get("id")
	u.call(&"check", bool(secret.call(&"interact", player)), "optional secret can be used")
	await u.call(&"frames", 2)
	u.call(
			&"check",
			bool(mission.get(&"secret_found")),
			"secret is recorded separately from progression"
	)
	u.call(
			&"check",
			int(mission.get(&"stats").get("secrets_found")) == 1,
			"optional supply secret count updates"
	)
	u.call(
			&"check",
			StringName(mission.call(&"objective_info").get("id")) == objective_before_secret,
			"secret does not change the main objective"
	)
	u.call(&"check", completed_count == 0, "secret cannot complete the mission")
	await _capture("secret_after")
	await _check_objective(&"exit", exit_node, "exit objective targets the real exit")
	var marker: Node3D = level.get_node("Exit/Marker") as Node3D
	player.global_position = marker.global_position
	for i in 5:
		await physics_frame
	var trigger: Area3D = level.get_node("Exit/Trigger") as Area3D
	u.call(
			&"check",
			bool(exit_node.get(&"enabled")),
			"exit trigger enables after door and encounter conditions"
	)
	u.call(
			&"check",
			trigger.get_overlapping_bodies().has(player),
			"player physically overlaps the real exit trigger"
	)
	u.call(&"check", completed_count == 1, "real exit trigger completes exactly once")
	u.call(&"check", bool(mission.get(&"finished_run")), "completion latch is set")
	player.global_position = Vector3(0, 0, -15)
	await u.call(&"frames", 3)
	player.global_position = marker.global_position
	await u.call(&"frames", 3)
	u.call(&"check", completed_count == 1, "re-entering the exit cannot duplicate completion")
	await _capture("exit_complete")


func _check_objective(expected_id: StringName, expected_target: Node3D, label: String) -> void:
	for i in 2:
		await process_frame
	var info: Dictionary = mission.call(&"objective_info")
	u.call(&"check", StringName(info.get("id", &"")) == expected_id, "%s (id)" % label)
	u.call(&"check", info.get("target") == expected_target, "%s (node identity)" % label)
	u.call(
			&"check",
			objective.get(&"target") == expected_target,
			"%s (GameRoot ObjectiveState target)" % label
	)


func _fixture_clear_wave(segment: StringName, encounter_container: Node3D) -> void:
	var hit_info_script: Script = load("res://game/core/hit_info.gd") as Script
	var combat_events: Node = root.get_node("/root/CombatEvents")
	for enemy in encounter_container.get_children():
		if (
				enemy.get_meta(&"segment", &"") != segment
				or not enemy.has_method(&"is_alive")
				or not bool(enemy.call(&"is_alive"))
		):
			continue
		var hit: Object = hit_info_script.new()
		hit.set(&"attacker", player)
		hit.set(&"target", enemy)
		hit.set(&"damage", 1000.0)
		hit.set(&"weapon_id", &"fixture")
		enemy.call(&"receive_hit", hit)
		combat_events.call(&"emit_signal", &"enemy_killed", enemy, hit)
	for i in 3:
		await physics_frame


func _wait_wave_spawns(segment: StringName) -> void:
	var pending_property: StringName
	match segment:
		&"power":
			pending_property = &"_power_pending_spawns"
		&"key":
			pending_property = &"_key_pending_spawns"
		&"final":
			pending_property = &"_final_pending_spawns"
		_:
			return
	var waited_frames: int = 0
	while waited_frames < MAX_WAVE_SPAWN_WAIT_FRAMES:
		if int(mission.get(pending_property)) == 0:
			break
		await process_frame
		waited_frames += 1
	u.data["%s_spawn_wait_frames" % segment] = waited_frames
	u.call(
			&"check",
			int(mission.get(pending_property)) == 0,
			"%s encounter finishes staged spawns within bounded wait" % segment
	)


func _has_nav_path(from: Vector3, to: Vector3) -> bool:
	var map: RID = player.get_world_3d().navigation_map
	var start: Vector3 = NavigationServer3D.map_get_closest_point(map, from)
	var finish: Vector3 = NavigationServer3D.map_get_closest_point(map, to)
	var path: PackedVector3Array = NavigationServer3D.map_get_path(map, start, finish, true)
	return path.size() >= 2


func _check_view_lights(label: String) -> void:
	var camera: Camera3D = player.get(&"camera") as Camera3D
	var planes: Array[Plane] = camera.get_frustum()
	var in_view: int = 0
	var total: int = 0
	for node: Node in level.find_children("*", "Light3D", true, false):
		var light: Light3D = node as Light3D
		if (
				light == null
				or not light.is_inside_tree()
				or light is DirectionalLight3D
				or not light.is_visible_in_tree()
		):
			continue
		if light.light_energy <= 0.0:
			continue
		total += 1
		var radius: float = 0.0
		if light is OmniLight3D:
			radius = (light as OmniLight3D).omni_range
		elif light is SpotLight3D:
			radius = (light as SpotLight3D).spot_range
		else:
			continue
		if (
				light.distance_fade_enabled
				and camera.global_position.distance_to(light.global_position)
				> light.distance_fade_begin + light.distance_fade_length
		):
			continue
		var intersects_frustum: bool = true
		for plane: Plane in planes:
			if plane.distance_to(light.global_position) > radius:
				intersects_frustum = false
				break
		if intersects_frustum:
			in_view += 1
	u.data["lights_%s_in_view" % label] = in_view
	u.data["lights_%s_total" % label] = total
	u.call(&"check", in_view <= 32, "%s view stays under the Compatibility light limit" % label)


func _capture(name: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var path: String = ProjectSettings.globalize_path(evidence_dir.path_join("%s.png" % name))
	var image: Image = root.get_viewport().get_texture().get_image()
	image.save_png(path)


func _capture_route() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var player_camera: Camera3D = player.get(&"camera") as Camera3D
	var overview: Camera3D = Camera3D.new()
	overview.name = "M7RouteEvidenceCamera"
	overview.projection = Camera3D.PROJECTION_ORTHOGONAL
	overview.size = 58.0
	level.add_child(overview)
	overview.global_position = Vector3(0, 43, -2)
	overview.rotation = Vector3(-PI * 0.5, 0, 0)
	overview.current = true
	await RenderingServer.frame_post_draw
	var path: String = ProjectSettings.globalize_path(evidence_dir.path_join("route.png"))
	root.get_viewport().get_texture().get_image().save_png(path)
	overview.current = false
	overview.queue_free()
	player_camera.current = true
	await process_frame


func _make_evidence_dir() -> void:
	var absolute: String = ProjectSettings.globalize_path(evidence_dir)
	DirAccess.make_dir_recursive_absolute(absolute)


func _pilot() -> void:
	var include_dbs: bool = _arg("dbs", "1") != "0"
	var start_usec: int = Time.get_ticks_usec()
	var start_position: Vector3 = player.global_position
	var weapons: Node = player.get(&"weapons") as Node
	var acquired_dbs: bool = bool(weapons.call(&"has_weapon", &"dbs"))
	while not bool(mission.get(&"finished_run")):
		await physics_frame
		var dt: float = 1.0 / float(Engine.physics_ticks_per_second)
		_pilot_interact_cooldown = maxf(0.0, _pilot_interact_cooldown - dt)
		_pilot_fire_cooldown = maxf(0.0, _pilot_fire_cooldown - dt)
		_pilot_reload_cooldown = maxf(0.0, _pilot_reload_cooldown - dt)
		_pilot_strafe_cooldown = maxf(0.0, _pilot_strafe_cooldown - dt)
		intent.set(&"move", Vector2.ZERO)
		intent.set(&"look", Vector2.ZERO)
		intent.set(&"fire", false)
		intent.set(&"fire_pressed", false)
		intent.set(&"reload", false)
		intent.set(&"interact", false)
		if bool(player.get(&"locked")):
			continue
		var active_enemy: Node3D = _nearest_alive_enemy()
		if active_enemy != null:
			_pilot_fight(active_enemy, dt, include_dbs, weapons)
			acquired_dbs = bool(weapons.call(&"has_weapon", &"dbs"))
			if not bool(player.get(&"alive")):
				break
			if Time.get_ticks_usec() - start_usec > 540_000_000:
				break
			continue
		var target: Node3D = null
		var objective_info: Dictionary = mission.call(&"objective_info")
		if include_dbs and not acquired_dbs:
			target = level.get_node("Pickups/OptionalDbsPickup") as Node3D
		else:
			target = objective_info.get("target") as Node3D
		if target == null or not is_instance_valid(target):
			break
		var is_interactable: bool = target.is_in_group(&"interactable")
		if is_interactable:
			var radius_value: Variant = target.get(&"interact_radius")
			var radius: float = float(radius_value) if radius_value != null else 2.8
			var distance: float = _flat(
					player.global_position
			).distance_to(_flat(target.global_position))
			_pilot_aim_at(target.call(&"aim_point"), dt)
			if distance <= radius - 0.2:
				if _pilot_interact_cooldown <= 0.0 and player.call(&"interact_target") == target:
					intent.set(&"interact", true)
					_pilot_interact_cooldown = 0.8
			else:
				_pilot_walk_to(target.global_position, dt)
		else:
			_pilot_walk_to(target.global_position, dt)
		if include_dbs:
			acquired_dbs = bool(weapons.call(&"has_weapon", &"dbs"))
		if Time.get_ticks_usec() - start_usec > 540_000_000:
			break
	var elapsed_seconds: float = float(Time.get_ticks_usec() - start_usec) / 1_000_000.0
	intent.call(&"clear")
	u.call(
			&"check",
			bool(mission.get(&"finished_run")),
			"intent pilot traverses and completes the real mission"
	)
	u.call(
			&"check",
			player.global_position.distance_to(start_position) > 20.0,
			"pilot completes the route by movement, without teleporting"
	)
	u.call(&"check", bool(player.get(&"alive")), "pilot survives without health manipulation")
	u.call(
			&"check",
			bool(weapons.call(&"has_weapon", &"dbs")) == include_dbs,
			"pilot route respects the optional DBS choice"
	)
	u.call(
			&"check",
			int(mission.get(&"stats").get("kills", 0)) >= 11,
			"pilot clears all three encounter pockets"
	)
	u.call(
			&"check",
			int(mission.get(&"stats").get("peak_alive", 0)) <= 22,
			"active encounter cap stays within mission budget"
	)
	if include_dbs:
		u.call(&"check", _pilot_dbs_shots > 0, "DBS is fired during the close-range route")
		u.call(&"check", _pilot_dbs_close_hits > 0, "DBS lands a close-range hit")
	else:
		u.call(
				&"check",
				_pilot_other_shots > 0,
				"standard starting firearm route uses no mandatory DBS"
		)
	u.data["pilot_sample_seconds"] = snappedf(elapsed_seconds, 0.1)
	u.data["pilot_dbs_acquired"] = bool(weapons.call(&"has_weapon", &"dbs"))
	u.data["pilot_kills"] = int(mission.get(&"stats").get("kills", 0))
	u.data["pilot_peak_alive"] = int(mission.get(&"stats").get("peak_alive", 0))
	u.data["pilot_dbs_shots"] = _pilot_dbs_shots
	u.data["pilot_dbs_close_hits"] = _pilot_dbs_close_hits
	u.data["pilot_dbs_kills"] = _pilot_dbs_kills
	u.data["pilot_other_shots"] = _pilot_other_shots
	u.data["pilot_health_remaining"] = float(player.get(&"health"))
	u.data["pilot_position_start"] = str(start_position.snappedf(0.1))
	u.data["pilot_position_end"] = str(player.global_position.snappedf(0.1))
	await _capture("pilot_end_dbs" if include_dbs else "pilot_end_standard")


func _nearest_alive_enemy() -> Node3D:
	var nearest: Node3D = null
	var nearest_distance: float = INF
	var encounters: Node3D = level.get_node("Encounters") as Node3D
	for node in encounters.get_children():
		if not node.has_method(&"is_alive") or not bool(node.call(&"is_alive")):
			continue
		var enemy: Node3D = node as Node3D
		var distance: float = player.global_position.distance_to(enemy.global_position)
		if distance < nearest_distance:
			nearest = enemy
			nearest_distance = distance
	return nearest


func _pilot_fight(enemy: Node3D, dt: float, include_dbs: bool, weapons: Node) -> void:
	var target_point: Vector3 = enemy.call(&"aim_point")
	_pilot_current_target_distance = player.global_position.distance_to(target_point)
	_pilot_aim_at(target_point, dt)
	if _pilot_strafe_cooldown <= 0.0:
		_pilot_strafe_side *= -1.0
		_pilot_strafe_cooldown = 1.15
	intent.set(&"move", Vector2(_pilot_strafe_side * 0.65, -0.05))

	var wanted_id: StringName = &""
	if (
			include_dbs
			and bool(weapons.call(&"has_weapon", &"dbs"))
			and _pilot_current_target_distance <= 8.0
	):
		wanted_id = &"dbs"
	else:
		var firearms: Array = weapons.call(&"owned_firearms")
		for firearm in firearms:
			var weapon_id: StringName = StringName(firearm.get(&"id"))
			if weapon_id != &"dbs":
				wanted_id = weapon_id
				break
	if wanted_id == &"":
		return
	var current: Object = weapons.get(&"current") as Object
	var current_id: StringName = StringName(current.get(&"id")) if current != null else &""
	if current_id != wanted_id:
		weapons.call(&"select_weapon_id", wanted_id)
		return
	if int(weapons.call(&"rounds")) <= 0:
		if _pilot_reload_cooldown <= 0.0:
			intent.set(&"reload", true)
			_pilot_reload_cooldown = 2.0
	elif _pilot_fire_cooldown <= 0.0:
		intent.set(&"fire_pressed", true)
		_pilot_fire_cooldown = 0.32


func _on_pilot_weapon_fired(weapon_id: StringName, _muzzle: Transform3D) -> void:
	if weapon_id == &"dbs":
		_pilot_dbs_shots += 1
	elif weapon_id != &"chainsword":
		_pilot_other_shots += 1


func _on_pilot_hit_landed(info: Object) -> void:
	if StringName(info.get(&"weapon_id")) == &"dbs" and float(info.get(&"distance")) <= 8.0:
		_pilot_dbs_close_hits += 1


func _on_pilot_enemy_killed(_enemy: Node3D, info: Object) -> void:
	if StringName(info.get(&"weapon_id")) == &"dbs":
		_pilot_dbs_kills += 1


func _pilot_walk_to(goal: Vector3, dt: float) -> void:
	var flat_goal: Vector3 = Vector3(goal.x, 0.0, goal.z)
	_pilot_path_age += dt
	if (
			_pilot_path.is_empty()
			or _pilot_path_goal.distance_to(flat_goal) > 1.0
			or _pilot_path_age > 1.2
	):
		var nav_map: RID = player.get_world_3d().navigation_map
		var start: Vector3 = NavigationServer3D.map_get_closest_point(
				nav_map,
				player.global_position
		)
		var finish: Vector3 = NavigationServer3D.map_get_closest_point(nav_map, flat_goal)
		_pilot_path = NavigationServer3D.map_get_path(nav_map, start, finish, true)
		_pilot_path_goal = flat_goal
		_pilot_path_index = mini(1, maxi(0, _pilot_path.size() - 1))
		_pilot_path_age = 0.0
	if _pilot_path.is_empty():
		return
	while _pilot_path_index < _pilot_path.size() - 1:
		var waypoint: Vector3 = _pilot_path[_pilot_path_index]
		if _flat(waypoint).distance_to(_flat(player.global_position)) >= 0.8:
			break
		_pilot_path_index += 1
	var next: Vector3 = _pilot_path[_pilot_path_index]
	var direction: Vector3 = Vector3(
			next.x - player.global_position.x,
			0.0,
			next.z - player.global_position.z
	)
	if direction.length() < 0.3:
		return
	var local: Vector3 = Basis(Vector3.UP, player.rotation.y).inverse() * direction.normalized()
	intent.set(&"move", Vector2(local.x, -local.z).limit_length(1.0))
	var eye: Vector3 = player.call(&"eye_position")
	_pilot_aim_at(Vector3(next.x, eye.y, next.z), dt)


func _pilot_aim_at(point: Vector3, dt: float) -> void:
	var eye: Vector3 = player.call(&"eye_position")
	var to: Vector3 = point - eye
	if to.length() < 0.05:
		return
	var wanted_yaw: float = atan2(-to.x, -to.z)
	var wanted_pitch: float = atan2(to.y, Vector2(to.x, to.z).length())
	var yaw_delta: float = wrapf(wanted_yaw - player.rotation.y, -PI, PI)
	var pitch_delta: float = wanted_pitch - float(player.get(&"pitch"))
	var max_step: float = deg_to_rad(150.0) * dt
	intent.set(
			&"look",
			Vector2(
					-clampf(yaw_delta, -max_step, max_step),
					-clampf(pitch_delta, -max_step, max_step)
			)
	)


func _flat(point: Vector3) -> Vector3:
	return Vector3(point.x, 0.0, point.z)


func _cleanup_run() -> void:
	paused = false
	var running_scene: Node = current_scene
	if running_scene != null and is_instance_valid(running_scene):
		running_scene.queue_free()
	for i in 4:
		await process_frame
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw


func _on_completed(_result: Dictionary) -> void:
	completed_count += 1
