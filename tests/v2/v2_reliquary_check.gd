extends SceneTree
## D40-M2 "The Reliquary Vaults" (docs/design_v2.md §15.3, docs/execution/D40-M2.md, D40-AC-02).
## Enters M2 from the real GameRoot (start_level, V2 mode) and plays the whole objective chain with
## teleports between rooms plus real interactions (E on doors and push walls, walking into keys,
## zones and the evac column): spawn sight line to the red door (ray from the spawn camera to the
## red door leaf may pass only colliders in group `see_through` - the iron grille - and the door
## must project inside the viewport), every step's objective id / text / world marker / off-screen
## arrow / navigation path, locked doors with and without keys, HUD key row, four push-wall
## secrets, five ambushes (blue key, cellar walk-in, red key, hub elite, arena lock-in), the loop
## side door (walked through, shorter than the corridor route), the seal arena (door locks, three
## waves, elites, clear -> evac), completed(stats) fields, the blue-key checkpoint and a fresh
## second entry. Also load timings and the review screenshots (docs/execution/D40-M2/).
## Fixtures: the marine is invulnerable; enemies are killed through CombatRules.resolve.
##   engine-cli check run --project <game> --script <game>/tests/v2/v2_reliquary_check.gd --label D40-M2 --timeout 600

const Util = preload("res://tests/doom/check_util.gd")
const M2_PATH := "res://game/v2/reliquary/V2Reliquary.tscn"
const HALL_PATH := "res://game/v2/level/V2Hall.tscn"
const STAT_KEYS: Array[String] = [
	"mission_id",
	"time",
	"kills",
	"melee_kills",
	"damage_taken",
	"armor_gained",
	"peak_alive",
	"seed",
	"secrets_found",
	"secrets_total",
]

var u: Object
var game: Node
var player: CharacterBody3D
var intent: Object
var level: Node3D
var mission: Node
var objective: Node
var hud: Control
var v2_hud: Node
var nav_map: RID


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	await u.enter_main(false)
	game = u.game_root()
	player = game.get("player")
	intent = player.get("intent")
	objective = game.get_node("ObjectiveState")
	hud = game.get_node("HudLayer/Hud")
	v2_hud = game.get_node("HudLayer/V2Hud")
	u.check(ResourceLoader.exists(M2_PATH), "M2 scene exists at the contract path")

	# ---------- Entry + load timing ----------
	await _enter_m2(true)
	u.check(
			String(level.get("level_id")) == "v2_reliquary" and int(level.get("chapter")) == 4,
			"level_id v2_reliquary, chapter 4"
	)
	u.check(bool(game.get("v2_mode")), "M2 runs in V2 mode (Mission child)")
	for m in ["start_mission", "objective_info", "has_checkpoint", "restore_checkpoint"]:
		u.check(mission.has_method(m), "mission contract: %s()" % m)
	for s in ["completed", "checkpoint_reached"]:
		u.check(mission.has_signal(s), "mission contract: signal %s" % s)
	u.check(
			is_equal_approx(float(player.get("armor")), float(player.get("max_armor")))
			and float(player.get("max_armor")) > 0.0,
			"V2 armour full at start"
	)
	player.set(&"invulnerable", true)
	player.call(&"set_input_owner", &"script")
	nav_map = player.get_world_3d().navigation_map
	var red_door: Node3D = mission.get("red_door")
	var blue_door: Node3D = mission.get("blue_door")
	var side_door: Node3D = mission.get("side_door")

	# ---------- Spawn: see the red door first ----------
	await u.frames(4)
	_check_sight_line(red_door)
	u.data["shot_spawn"] = await _shot("m2_01_spawn_red_door")
	_check_step(&"m2_hub", mission.get("landmark"))
	await _check_arrow_away("m2_hub")
	_check_path(
			player.global_position,
			(mission.get("landmark") as Node3D).global_position,
			"m2_hub"
	)

	# ---------- Hub entered -> red door locked ----------
	await _walk_to(Vector3(40.5, 0, 52.5), 0.8, "vestibule arm to hub")
	await _teleport(Vector3(46.5, 0, 50.5), Vector3(40.5, 0, 40.5))
	await u.frames(3)
	u.check(bool(mission.get("hub_entered")), "entering the ossuary completes the first step")
	_check_step(&"m2_red_locked", red_door)
	await _check_arrow_away("m2_red_locked")
	_check_path(player.global_position, red_door.global_position, "m2_red_locked")
	(
			u.data["shot_hub"]
	) = await _shot_at("m2_02_hub_landmark", Vector3(50.0, 0, 50.0), Vector3(40.5, 0.4, 40.5))
	# No key: red and blue doors refuse.
	var denied: Array = []
	var notices: Array = []
	root.get_node("/root/GameState").connect(&"notice", func(_k: StringName, text: String) -> void: notices.append(text))
	red_door.connect(&"access_denied", func(k: StringName) -> void: denied.append(k))
	await _interact(Vector3(40.5, 0, 27.6), red_door.global_position + Vector3(0, 1.5, 0))
	await u.frames(30)
	u.check(
			not bool(red_door.get("is_open")) and denied.has(&"red"),
			"red door stays shut without the red key"
	)
	# D40-TEXT: V2 wording at the locked door (sigil / seal door, not the classic access token).
	u.check(String(red_door.call(&"interact_prompt")) == "打开红色封印门", "D40-TEXT: red door prompt uses the V2 seal wording (%s)" % String(red_door.call(&"interact_prompt")))
	u.check(notices.has("封印：需要红色圣印") and not notices.any(func(t: String) -> bool: return t.contains("令牌")), "D40-TEXT: locked red door notice is 封印：需要红色圣印, no classic token text (%s)" % str(notices))
	u.data["shot_text_red_door"] = await u.screenshot("d40_text_m2_red_door")
	_check_step(&"m2_blue_key", mission.call(&"_key_node", &"blue"))
	await _interact(Vector3(27.4, 0, 40.5), blue_door.global_position + Vector3(0, 1.5, 0))
	await u.frames(30)
	u.check(not bool(blue_door.get("is_open")), "blue door stays shut without the blue key")
	var side_target: Node = (
			await _interact(Vector3(53.6, 0, 31.5), side_door.global_position + Vector3(0, 1.5, 0))
	)
	await u.frames(20)
	u.check(
			side_target != side_door and not bool(side_door.get("is_open")),
			"loop side door is sealed from the hub before the blue key"
	)
	await _check_arrow_away("m2_blue_key")
	var blue_key: Node3D = mission.call(&"_key_node", &"blue")
	_check_path(player.global_position, blue_key.global_position, "m2_blue_key")

	# ---------- Secrets (four push walls, real E) ----------
	var secrets: Array = [
		["vestibule", Vector3(31.4, 0, 61.5), Vector3(30.0, 1.6, 61.5), Vector3(22.5, 0, 61.5)],
		["vault", Vector3(13.5, 0, 28.4), Vector3(13.5, 1.6, 27.0), Vector3(12.0, 0, 19.5)],
		["cellar", Vector3(73.5, 0, 25.4), Vector3(73.5, 1.6, 24.0), Vector3(72.0, 0, 16.5)],
		["hub", Vector3(52.6, 0, 49.5), Vector3(54.0, 1.6, 49.5), Vector3(58.5, 0, 52.5)],
	]
	var found_before: int = int(_gs().get("secrets"))
	for s in secrets:
		var got: Node = await _interact(s[1], s[2])
		u.data["secret_target_" + String(s[0])] = str(got.get_path()) if got != null else "none"
		u.data["secret_pos_" + String(s[0])] = str(player.global_position)
		await u.frames(150)
		var wall := _secret_near(s[2])
		u.check(wall != null and bool(wall.get("found")), "secret %s found with E" % s[0])
		# Line of sight through the opened cell into the first reward-room cell (one cell past it).
		var through: Vector3 = (wall as Node3D).global_position if wall != null else s[3]
		var beyond := through + (through - Vector3(s[1].x, 0, s[1].z)).normalized() * 2.0
		var ray := _ray(player.call(&"eye_position"), Vector3(beyond.x, 1.2, beyond.z))
		u.check(
				ray.is_empty() or String((ray.collider as Node).name).begins_with("Pickup"),
				"secret %s: open line into the reward room" % s[0]
		)
		_check_path(Vector3(40.5, 0, 64.5), s[3], "secret %s reward" % s[0])
	u.check(
			int(_gs().get("secrets")) - found_before == 4 and int(_gs().get("secrets_total")) == 4,
			"four secrets counted (GameState %d/%d)"
			% [int(_gs().get("secrets")), int(_gs().get("secrets_total"))]
	)
	u.check(
			int((mission.get("stats") as Dictionary).get("secrets_total", 0)) == 4,
			"stats.secrets_total = 4"
	)

	# ---------- Book cellar: walk-in ambush, blue key ambush, loop ----------
	var entry: Node = level.get_node("Encounters/AmbushCellarEntry")
	var blue_ambush: Node = level.get_node("Encounters/AmbushBlueKey")
	await _teleport(Vector3(70.5, 0, 43.5), Vector3(70.5, 0, 30.0))
	await _walk_to(Vector3(70.5, 0, 35.0), 0.8, "corridor into cellar")
	await u.frames(60)
	u.check(
			bool(entry.get("fired")) and (entry.get("spawned") as Array).size() == 4,
			"ambush: walking into the cellar springs the shelf closet (%d)"
			% (entry.get("spawned") as Array).size()
	)
	_kill_all()
	await u.frames(5)
	await _teleport(Vector3(70.5, 0, 31.0), blue_key.global_position)
	await _teleport(blue_key.global_position, Vector3(70.5, 1.0, 40.0))
	await u.frames(90)
	u.check(bool(_gs().call(&"has_key", &"blue")), "walking into the blue key takes it")
	u.check(
			bool(blue_ambush.get("fired")) and (blue_ambush.get("spawned") as Array).size() == 6,
			"ambush: taking the blue key opens both shelf walls (%d)"
			% (blue_ambush.get("spawned") as Array).size()
	)
	(
			u.data["shot_cellar"]
	) = await _shot_at("m2_03_cellar_ambush", Vector3(70.5, 0, 37.0), Vector3(70.5, 1.0, 27.0))
	u.check(v2_hud.call(&"key_row_ids") == [&"blue"], "HUD key row shows the blue key")
	u.check(
			bool(mission.call(&"has_checkpoint"))
			and mission.get("checkpoint_id") == &"m2_key_blue",
			"checkpoint after the blue key"
	)
	await u.frames(50)
	u.check(
			bool(side_door.get("is_open")),
			"loop side door opens toward the hub after the blue key"
	)
	_kill_all()
	await u.frames(5)
	# Checkpoint restore (game_root respawns, then the mission places the marine).
	await _teleport(Vector3(40.5, 0, 60.0), Vector3(40.5, 0, 50.0))
	player.call(&"respawn", level.call(&"spawn_transform"))
	player.set(&"invulnerable", true)
	mission.call(&"restore_checkpoint", player)
	await u.frames(3)
	var cp: Node3D = level.get_node("Checkpoints/Checkpoint_blue")
	u.check(
			_flat(player.global_position).distance_to(_flat(cp.global_position)) <= 0.5,
			"restore_checkpoint puts the marine at the blue checkpoint"
	)
	u.check(
			bool(_gs().call(&"has_key", &"blue")) and bool(side_door.get("is_open")),
			"checkpoint keeps the blue key and the opened side door"
	)
	_check_step(&"m2_blue_door", blue_door)
	await _check_arrow_away("m2_blue_door")
	_check_path(player.global_position, blue_door.global_position, "m2_blue_door")
	# Loop: walk through the side door into the hub; the loop beats the corridor route.
	await _teleport(Vector3(60.0, 0, 31.5), Vector3(40.0, 1.0, 31.5))
	await _walk_to(Vector3(49.5, 0, 31.5), 0.8, "loop side door")
	u.check(
			not u.data.has("walk_fallback_loop side door"),
			"loop side door: walked from the cellar side into the hub"
	)
	var loop_len := _path_len(Vector3(70.5, 0, 31.5), Vector3(46.5, 0, 31.5))
	var corridor_len := (
			_path_len(Vector3(70.5, 0, 31.5), Vector3(61.5, 0, 46.5))
			+ _path_len(Vector3(61.5, 0, 46.5), Vector3(55.5, 0, 40.5))
			+ _path_len(Vector3(55.5, 0, 40.5), Vector3(46.5, 0, 31.5))
	)
	u.data["loop_m"] = snappedf(loop_len, 0.1)
	u.data["corridor_m"] = snappedf(corridor_len, 0.1)
	u.check(
			loop_len > 0.0 and loop_len < corridor_len * 0.7,
			"loop route %.1f m shorter than the corridor %.1f m" % [loop_len, corridor_len]
	)

	# ---------- Water vault: blue door, walkway, red key, way-back ambush ----------
	await _interact(Vector3(27.4, 0, 40.5), blue_door.global_position + Vector3(0, 1.5, 0))
	await u.frames(40)
	u.check(bool(blue_door.get("is_open")), "blue door opens with the blue key")
	await u.frames(2)
	_check_step(&"m2_red_key", mission.call(&"_key_node", &"red"))
	await _check_arrow_away("m2_red_key")
	var red_key: Node3D = mission.call(&"_key_node", &"red")
	_check_path(Vector3(22.5, 0, 40.5), red_key.global_position, "m2_red_key")
	(
			u.data["shot_vault"]
	) = await _shot_at("m2_04_vault_walkway", Vector3(21.0, 0, 51.0), Vector3(8.0, 1.6, 34.0))
	_kill_all()
	await _teleport(Vector3(7.5, 0, 52.5), Vector3(7.5, 1.4, 40.0))
	await _walk_to(Vector3(7.5, 0, 42.0), 0.8, "walkway ramp")
	u.check(
			player.global_position.y > 1.0,
			"walked up the ramp onto the raised walkway (y %.2f)" % player.global_position.y
	)
	await _walk_to(red_key.global_position, 0.6, "walkway to red key")
	await u.frames(120)
	u.check(bool(_gs().call(&"has_key", &"red")), "walking into the red key takes it")
	var red_ambush: Node = level.get_node("Encounters/AmbushRedKey")
	u.check(
			bool(red_ambush.get("fired")) and (red_ambush.get("spawned") as Array).size() == 6,
			"ambush: the way back through the vault floods after the red key"
	)
	u.check(v2_hud.call(&"key_row_ids") == [&"blue", &"red"], "HUD key row shows blue and red")
	u.check(mission.get("checkpoint_id") == &"m2_key_red", "checkpoint after the red key")
	_check_step(&"m2_red_door", red_door)
	await _check_arrow_away("m2_red_door")
	_kill_all()
	await u.frames(5)
	var elite: Node = level.get_node("Encounters/HubElite")
	await _teleport(Vector3(28.0, 0, 40.5), Vector3(40.0, 1.0, 40.5))
	await _walk_to(Vector3(31.5, 0, 40.5), 0.6, "blue door into hub")
	await u.frames(90)
	u.check(
			bool(elite.get("fired")),
			"ambush: the first elite and its pack meet the marine back in the hub"
	)
	_check_path(player.global_position, red_door.global_position, "m2_red_door")
	_kill_all()

	# ---------- Red door -> seal arena ----------
	await _interact(Vector3(40.5, 0, 27.6), red_door.global_position + Vector3(0, 1.5, 0))
	await u.frames(40)
	u.check(bool(red_door.get("is_open")), "red door opens with the red key")
	_check_step(&"m2_arena_enter", mission.get("arena_center"))
	await _check_arrow_away("m2_arena_enter")
	_check_path(
			Vector3(40.5, 0, 29.0),
			(mission.get("arena_center") as Node3D).global_position,
			"m2_arena_enter"
	)
	await _teleport(Vector3(40.5, 0, 22.5), Vector3(40.5, 1.0, 10.0))
	await _walk_to(Vector3(40.5, 0, 18.0), 0.6, "into the arena")
	await u.frames(60)
	u.check(mission.get("arena_state") == &"fighting", "entering the seal arena starts the fight")
	u.check(
			not bool(red_door.get("is_open")) and red_door.get("required_key") == &"sealed",
			"the red door seals behind the marine"
	)
	_check_step(&"m2_arena", mission.get("arena_center"))
	u.check(float(objective.get("progress")) >= 0.0, "arena progress bar shown")
	await u.frames(120)
	(
			u.data["shot_arena"]
	) = await _shot_at("m2_05_seal_arena", Vector3(40.5, 0, 21.0), Vector3(40.5, 1.2, 6.0))
	var max_wave := 0
	var elites := {}
	var guard := 0
	while mission.get("arena_state") == &"fighting" and guard < 160:
		for e in level.get_node("Encounters").get_children():
			if e.has_meta(&"elite"):
				elites[e.get_instance_id()] = true
		max_wave = maxi(max_wave, int(mission.get("wave_index")))
		_kill_all()
		await u.frames(30)
		guard += 1
	u.data["arena_rounds"] = guard
	u.check(max_wave == 3, "three arena waves (%d)" % max_wave)
	u.check(elites.size() == 2, "two elites join the arena waves (%d)" % elites.size())
	u.check(mission.get("arena_state") == &"cleared", "arena cleared")
	var evac: Node3D = mission.get("evac")
	u.check(bool(evac.get("unlocked")), "clearing the arena opens the evac shaft")
	_check_step(&"m2_evac", evac)
	await _check_arrow_away("m2_evac")
	_check_path(player.global_position, evac.global_position, "m2_evac")
	await u.frames(90)
	(
			u.data["shot_evac"]
	) = await _shot_at("m2_06_evac_beam", Vector3(40.5, 0, 13.0), Vector3(40.5, 1.4, 4.5))
	var done: Array = []
	mission.connect(&"completed", func(st: Dictionary) -> void: done.append(st))
	await _walk_to(Vector3(40.5, 0, 5.0), 0.6, "into the evac column")
	await u.frames(20)
	u.check(done.size() == 1, "walking into the evac column completes the mission")
	if done.size() == 1:
		var st: Dictionary = done[0]
		var missing: Array[String] = []
		for k in STAT_KEYS:
			if not st.has(k):
				missing.append(k)
		u.check(missing.is_empty(), "completed stats carry every field (missing %s)" % str(missing))
		u.check(
				st.get("mission_id") == &"v2_reliquary"
				and int(st.get("secrets_found", 0)) == 4
				and int(st.get("kills", 0)) > 30,
				"stats: mission id, 4/4 secrets, kills %d" % int(st.get("kills", 0))
		)
		u.data["stats"] = str(st)
	u.check(objective.get("step_id") == &"done", "objective reads done after evac")
	await u.frames(200)

	# ---------- Second entry is fresh ----------
	await _enter_m2(false)
	u.check(
			not bool(_gs().call(&"has_key", &"red")) and not bool(_gs().call(&"has_key", &"blue")),
			"second entry: no keys"
	)
	u.check(
			not bool(mission.call(&"has_checkpoint")) and mission.get("arena_state") == &"none",
			"second entry: no checkpoint, arena idle"
	)
	u.check(
			objective.get("step_id") == &"m2_hub" and int(_gs().get("secrets")) == 0,
			"second entry: first objective, 0 secrets"
	)
	u.check(
			mission.call(&"_key_node", &"red") != null
			and mission.call(&"_key_node", &"blue") != null,
			"second entry: both keys back in place"
	)
	u.check(v2_hud.call(&"key_row_ids") == [], "second entry: HUD key row empty")

	# ---------- Style reference: the hall from a matching camera ----------
	game.call(&"start_level", load(HALL_PATH), false)
	await u.frames(30)
	player = game.get("player")
	(
			u.data["shot_hall_ref"]
	) = await _shot_at("m2_07_hall_reference", Vector3(30.0, 0, 34.0), Vector3(30.0, 1.0, 22.0))
	u.finish("V2_RELIQUARY_RESULT")


# ---------- Entry ----------


func _enter_m2(timed: bool) -> void:
	# Same screen ownership as game_root.start_v2_mission (menus closed, HUD and input live).
	game.get_node("MenuLayer/Menus").call(&"hide_all")
	paused = false
	game.call(&"_set_gameplay_blocked", false)
	game.call(&"_set_gameplay_hud_visible", true)
	var t0 := Time.get_ticks_usec()
	game.call(&"start_level", load(M2_PATH), false)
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
		u.data["entry_over_500ms"] = gaps.filter(func(g: float) -> bool: return g > 500.0).size()
	else:
		u.data["reentry_call_ms"] = snappedf(call_ms, 0.1)
		u.data["reentry_max_gap_ms"] = gaps.max()
	level = game.get("level")
	mission = level.get_node("Mission")
	player.set(&"invulnerable", true)


func _gs() -> Node:
	return root.get_node("/root/GameState")


# ---------- Objective checks ----------


func _check_step(id: StringName, target: Node3D) -> void:
	var info: Dictionary = mission.call(&"objective_info")
	var label := String(id)
	u.check(
			info.get("id") == id and objective.get("step_id") == id,
			"%s is the current objective (mission %s / state %s)"
			% [label, str(info.get("id")), str(objective.get("step_id"))]
	)
	u.check(
			not String(objective.get("text")).is_empty()
			and String(objective.get("text")) == String(info.get("text")),
			"%s objective text on the HUD" % label
	)
	u.check(
			target != null and info.get("target") == target and objective.get("target") == target,
			"%s objective target is the real node" % label
	)
	if target == null:
		return
	var marker: Vector3 = objective.call(&"target_position")
	u.check(
			_flat(marker).distance_to(_flat(target.global_position)) <= 0.5,
			"%s world marker on the target (%.2f m)"
			% [label, _flat(marker).distance_to(_flat(target.global_position))]
	)


func _check_arrow_away(label: String) -> void:
	var target_pos: Vector3 = objective.call(&"target_position")
	var d := target_pos - player.global_position
	# Face 130 degrees away from the target so it is off screen to one side.
	player.rotation.y = atan2(-d.x, -d.z) + deg_to_rad(130.0)
	player.set(&"pitch", 0.0)
	(player.get("head") as Node3D).rotation.x = 0.0
	await u.frames(3)
	await process_frame
	await RenderingServer.frame_post_draw
	var arrow: Control = hud.get("edge_arrow")
	var shown: bool = bool(arrow.get_meta(&"shown", false))
	var dir: Vector2 = arrow.get_meta(&"direction", Vector2.ZERO)
	var pos: Vector2 = arrow.get_meta(&"position", Vector2(-1, -1))
	var cam := player.get("camera") as Camera3D
	var local := cam.global_transform.affine_inverse() * target_pos
	var expected := Vector2(local.x, -local.y).normalized()
	u.check(
			shown and hud.get_viewport_rect().has_point(pos),
			"%s off-screen arrow visible inside the screen" % label
	)
	u.check(
			dir.dot(expected) > 0.7,
			"%s arrow points toward the target (dot %.2f)" % [label, dir.dot(expected)]
	)


func _check_path(from: Vector3, to: Vector3, label: String) -> void:
	var path := NavigationServer3D.map_get_path(nav_map, from, to, true)
	var end_gap := INF if path.is_empty() else _flat(path[path.size() - 1]).distance_to(_flat(to))
	u.check(
			not path.is_empty() and end_gap <= 2.0,
			"%s reachable on the navmesh (end gap %.2f m)" % [label, end_gap]
	)


func _path_len(from: Vector3, to: Vector3) -> float:
	var path := NavigationServer3D.map_get_path(nav_map, from, to, true)
	var total := 0.0
	for i in range(1, path.size()):
		total += path[i].distance_to(path[i - 1])
	return total


## Spawn sight line: only `see_through` colliders (the grille) may sit between the spawn camera and
## the red door leaf, and the door must project inside the viewport in front of the camera.
func _check_sight_line(red_door: Node3D) -> void:
	var cam := player.get("camera") as Camera3D
	var from := cam.global_position
	var to := red_door.global_position + Vector3(0, 1.5, 0)
	var exclude: Array[RID] = [player.get_rid()]
	var through: Array[String] = []
	var reached := false
	var blocker := ""
	for i in 8:
		var q := PhysicsRayQueryParameters3D.create(
				from,
				to + (to - from).normalized() * 0.5,
				1,
				exclude
		)
		var hit := player.get_world_3d().direct_space_state.intersect_ray(q)
		if hit.is_empty():
			blocker = "nothing (ray missed the door)"
			break
		var col := hit.collider as Node
		if red_door.is_ancestor_of(col):
			reached = true
			break
		if col.is_in_group(&"see_through"):
			through.append(String(col.get_parent().name))
			exclude.append((col as CollisionObject3D).get_rid())
			continue
		blocker = str(col.get_path())
		break
	u.data["sight_through"] = through
	u.check(
			reached,
			"spawn camera -> red door: only see-through colliders in between (%s; blocker %s)"
			% [str(through), blocker]
	)
	u.check(through.has("Grille"), "the red door is seen through the vestibule grille")
	var screen := cam.unproject_position(to)
	u.check(
			not cam.is_position_behind(to) and hud.get_viewport_rect().has_point(screen),
			"red door projects inside the spawn view (%s)" % str(screen)
	)


# ---------- Movement, interaction, combat fixtures ----------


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


## Stand at `stand`, look at `look`, press E through the player's intent. Returns the target the
## player was looking at (null when nothing interactable was in reach).
func _interact(stand: Vector3, look: Vector3) -> Node:
	await _teleport(stand, look)
	var target: Node = player.call(&"interact_target")
	intent.set(&"interact", true)
	await u.frames(3)
	return target


func _walk_to(to: Vector3, radius: float, label: String) -> void:
	for i in 600:
		var d := to - player.global_position
		d.y = 0.0
		if d.length() <= radius:
			break
		player.rotation.y = atan2(-d.x, -d.z)
		intent.set(&"move", Vector2(0, 1))
		await u.frames(1)
	intent.set(&"move", Vector2.ZERO)
	var left := to - player.global_position
	left.y = 0.0
	if left.length() > radius + 0.5:
		u.data["walk_fallback_" + label] = str(player.global_position)
		player.global_position = Vector3(to.x, maxf(to.y, player.global_position.y), to.z)
	await u.frames(2)


func _ray(from: Vector3, to: Vector3) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(from, to, 1, [player.get_rid()])
	return player.get_world_3d().direct_space_state.intersect_ray(q)


func _secret_near(face: Vector3) -> Node:
	var best: Node = null
	var best_d := INF
	for s in level.call(&"members", &"secret"):
		var d := _flat((s as Node3D).global_position).distance_to(_flat(face))
		if d < best_d:
			best_d = d
			best = s
	return best if best_d < 2.5 else null


func _kill_all() -> void:
	for e in level.get_node("Encounters").get_children():
		if e.has_method(&"is_alive") and bool(e.call(&"is_alive")):
			var info: Object = (load("res://game/core/hit_info.gd") as Script).new()
			info.set(&"attacker", player)
			info.set(&"target", e)
			info.set(&"damage", 9999.0)
			info.set(&"weapon_id", &"bolter")
			info.set(&"direction", Vector3.FORWARD)
			(load("res://game/core/combat_rules.gd") as Script).call(&"resolve", info)


func _shot(shot_name: String) -> String:
	await u.frames(2)
	return await u.screenshot(shot_name)


func _shot_at(shot_name: String, pos: Vector3, look: Vector3) -> String:
	var back := player.global_position
	var back_yaw := player.rotation.y
	player.global_position = pos + Vector3(0, 0.05, 0)
	await u.frames(2)
	_face(look)
	await u.frames(6)
	var path: String = await u.screenshot(shot_name)
	player.global_position = back
	player.rotation.y = back_yaw
	await u.frames(2)
	return path
