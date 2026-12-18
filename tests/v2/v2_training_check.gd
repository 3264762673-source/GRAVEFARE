extends SceneTree
## D-38 recruit training room (docs/design_v2.md §13.3, docs/execution/D38-TRAIN.md) from the real
## entry scene: game_root.start_v2_training() -> intro staging (any key skips it) -> 8 steps driven
## by real intents and real hits (walk into the ring, shoot the 3 drill targets, reload, 2 chainsword
## kills, melee kill restores armour with one slow motion, E on the gate console) -> exit staging ->
## mission (training_done = true). Per step: one current objective, world cursor on the objective
## node (<= 0.5 m), off-screen edge arrow visible and pointing the right way, navigation path to the
## target, unrelated actions do not advance (R in step 2, bolter kill in step 4). Second entry is
## fresh; holding T 1 s skips (completed.skipped) into the mission. Also records load timings.
## Fixtures: aim is set on the player (yaw / pitch) before real shots; walking uses intent.move
## with a teleport fallback. Settings live in the check's isolated user:// and are restored.
##   engine-cli check run --project <game> --script <game>/tests/v2/v2_training_check.gd --label D38-TRAIN

const Util = preload("res://tests/doom/check_util.gd")

var u: Object
var game: Node
var player: CharacterBody3D
## Real defence events seen by the check: [result, attacker] (the mission's per-step list is
## cleared when a step completes).
var defence: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	await u.enter_main(false)
	game = u.game_root()
	player = game.get("player")
	var settings: Node = game.get_node("GameSettings")
	var original_done: bool = bool(settings.get("training_done"))
	settings.call(&"set_value", &"training_done", false)
	u.check(ResourceLoader.exists(String(game.get("v2_training_path"))), "training scene exists at the game root path")

	# ---------- Entry + load timing ----------
	var t0 := Time.get_ticks_usec()
	game.call(&"start_v2_training")
	var call_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	var gaps: Array[float] = []
	var last := Time.get_ticks_usec()
	for i in 30:
		await process_frame
		var now := Time.get_ticks_usec()
		gaps.append(snappedf(float(now - last) / 1000.0, 0.1))
		last = now
	u.data["entry_call_ms"] = snappedf(call_ms, 0.1)
	u.data["entry_first_frame_ms"] = gaps[0]
	u.data["entry_max_gap_ms"] = gaps.max()
	u.data["entry_over_500ms"] = gaps.filter(func(g: float) -> bool: return g > 500.0).size()
	var level: Node = game.get("level")
	u.check(level != null and String(level.get("level_id")) == "v2_training", "training room loaded")
	u.check(bool(game.get("v2_mode")), "training runs in V2 mode")
	var mission: Node = level.get_node("Mission")
	u.check(mission.is_in_group(&"v2_training"), "Mission joins group v2_training")
	var weapons: Object = player.get("weapons")
	u.check(bool(weapons.call(&"has_weapon", &"bolter")) and bool(weapons.call(&"has_weapon", &"chainsword")), "V2 loadout: bolter + chainsword")
	u.check(is_equal_approx(float(player.get("armor")), 40.0), "training armour starts at 40")
	u.check(int(mission.get("step")) == 0 and bool(mission.get("staging_active")), "step 0: intro staging")
	var stage_cam: Camera3D = level.get_node("Staging/Camera")
	u.check(stage_cam.current, "staging camera owns the view")
	u.check(not bool(game.call(&"gameplay_hud_visible")), "HUD hidden during staging")
	var overlay: Node = level.get_node("Overlay")
	await u.frames(50)
	u.check(float(overlay.get("letterbox_amount")) > 0.5, "letterbox bars during the intro")
	u.check(String(overlay.get("subtitle_text")).contains("最后一次校准"), "intro subtitle line")
	u.data["shot_intro"] = await u.screenshot("d38_train_01_intro")
	await _tap_key(KEY_SPACE)
	u.check(int(mission.get("step")) == 1 and not bool(mission.get("staging_active")), "any key skips the intro staging")
	u.check((player.get("camera") as Camera3D).current, "first-person camera back after the intro")
	u.check(bool(game.call(&"gameplay_hud_visible")), "HUD back after the intro")
	player.call(&"set_input_owner", &"script")
	var intent: Object = player.get("intent")
	var objective: Node = game.get_node("ObjectiveState")
	var cursor: Node3D = level.get_node("WorldCursor")
	var hud: Control = game.get_node("HudLayer/Hud")
	var nav_map: RID = player.get_world_3d().navigation_map
	await u.frames(3)

	# ---------- Step 1: move ----------
	var goal: Node3D = level.get_node("MoveGoal")
	_check_step(mission, objective, cursor, &"train_move", goal)
	_check_path(nav_map, player.global_position, goal.global_position, "step 1")
	u.check(Array(overlay.get("keys")) == ["W", "A", "S", "D"], "step 1 keycaps W A S D")
	u.check(_hint_text() == "WASD 移动 · 鼠标 转视角", "D40-RANGE: step 1 control line shows only WASD / mouse (%s)" % _hint_text())
	# Face east: the ring (north) is off screen to the left.
	player.rotation.y = -PI * 0.5
	await u.frames(4)
	await process_frame
	await RenderingServer.frame_post_draw
	_check_edge_arrow(hud, objective, "step 1", -1.0)
	player.rotation.y = 0.0
	await _walk_to(intent, goal.global_position, 1.0)
	await u.frames(2)
	u.check(int(mission.get("step")) == 2, "walking into the ring completes step 1")
	# ---------- D40-RANGE: firing line ----------
	var rail: Node3D = level.get_node("FiringRail")
	var v2_hud_r: Node = game.get_node("HudLayer/V2Hud")
	u.check(rail != null and bool(rail.call(&"blocking")), "D40-RANGE: the firing-line rail stands and blocks during step 2")
	u.check(_hint_text() == "左键 开火", "D40-RANGE: step 2 control line shows only 左键 开火 (%s)" % _hint_text())
	# Hold W for 3 s straight at the middle target: the marine stops behind the rail.
	var hold_from := player.global_position
	player.rotation.y = 0.0
	intent.set(&"move", Vector2(0, 1))
	await u.frames(180)
	intent.set(&"move", Vector2.ZERO)
	await u.frames(4)
	var rail_z: float = rail.global_position.z
	u.data["held_w_z"] = snappedf(player.global_position.z, 0.01)
	u.check(player.global_position.z >= rail_z + 0.3, "D40-RANGE: holding W the marine stops behind the rail (z %.2f >= %.2f)" % [player.global_position.z, rail_z + 0.3])
	u.check(hold_from.z - player.global_position.z > 0.2, "D40-RANGE: the marine did walk forward up to the rail")
	var max_angle := 0.0
	for t in level.get_node("Enemies/Targets").get_children():
		var to := (t as Node3D).global_position - player.global_position
		max_angle = maxf(max_angle, rad_to_deg(absf(atan2(to.x, -to.z))))
	u.data["targets_max_angle"] = snappedf(max_angle, 0.1)
	u.check(max_angle <= 25.0, "D40-RANGE: all three targets within +-25 degrees of the forward view at the rail (%.1f)" % max_angle)
	var dist_mid := Vector2(player.global_position.x - 9.0, player.global_position.z - 15.6).length()
	u.data["rail_target_distance"] = snappedf(dist_mid, 0.01)
	u.check(dist_mid >= 8.0, "D40-RANGE: about 9 m to the middle target from the rail (%.1f m)" % dist_mid)
	u.data["shot_rail"] = await u.screenshot("d40_range_rail_step2")

	# ---------- Step 2: shoot ----------
	var targets: Node = level.get_node("Enemies/Targets")
	var first_target: Node3D = mission.call(&"objective_info")["target"]
	_check_step(mission, objective, cursor, &"train_shoot", first_target)
	_check_path(nav_map, player.global_position, first_target.global_position, "step 2")
	u.check(bool(overlay.get("crosshair_ring")), "step 2 crosshair ring")
	intent.set(&"reload", true)
	await u.frames(20)
	u.check(int(mission.get("step")) == 2, "R does not advance step 2")
	_aim(first_target.call(&"aim_point"))
	await u.frames(3)
	u.data["shot_step2"] = await u.screenshot("d38_train_02_targets")
	var shots := 0
	for target in targets.get_children():
		var guard := 0
		while bool(target.call(&"is_alive")) and guard < 12:
			_aim(target.call(&"aim_point"))
			intent.set(&"aim", true)
			await u.frames(2)
			intent.set(&"fire_pressed", true)
			shots += 1
			guard += 1
			await u.frames(16)
		intent.set(&"aim", false)
	u.data["step2_shots"] = shots
	await u.frames(3)
	u.check(int(mission.get("step")) == 3, "killing the 3 drill targets completes step 2")

	# ---------- Step 3: reload ----------
	_check_step(mission, objective, cursor, &"train_reload", null)
	u.check(bool(rail.call(&"blocking")), "D40-RANGE: the rail still stands during the reload lesson")
	u.check(_hint_text().begins_with("R 换弹"), "D40-RANGE: step 3 control line shows R (%s)" % _hint_text())
	await u.frames(2)
	var v2_hud: Node = game.get_node("HudLayer/V2Hud")
	var ammo_rect: Rect2 = v2_hud.call(&"region_rect", &"ammo")
	var box: Rect2 = overlay.get("highlight_rect")
	u.check(overlay.get("highlight_id") == &"ammo" and box.size.x > 1.0 and box.is_equal_approx(ammo_rect), "step 3 highlight box frames the ammo block")
	u.data["shot_step3"] = await u.screenshot("d38_train_03_reload")
	intent.set(&"reload", true)
	var guard3 := 0
	while int(mission.get("step")) == 3 and guard3 < 240:
		await u.frames(1)
		guard3 += 1
	u.check(int(mission.get("step")) == 4, "bolter reload_finished completes step 3")
	await u.frames(60)
	u.check(not bool(rail.call(&"blocking")) and bool(rail.get("is_lowered")), "D40-RANGE: the rail is lowered when the melee lesson starts")
	u.check(_hint_text() == "F 链锯剑", "D40-RANGE: step 4 control line shows F (%s)" % _hint_text())
	var through := PhysicsRayQueryParameters3D.create(player.global_position + Vector3(0, 0.6, 0), Vector3(player.global_position.x, 0.6, rail_z - 3.0), 1, [player.get_rid()])
	u.check(player.get_world_3d().direct_space_state.intersect_ray(through).is_empty(), "D40-RANGE: nothing blocks the way past the lowered rail")
	_check_path(nav_map, player.global_position, Vector3(11.5, 0, 15.5), "D40-RANGE melee area")

	# ---------- Step 4: chainsword ----------
	var pen: Node = level.get_node("Enemies/Pen")
	var pen_gate: Node = level.get_node("PenGate")
	u.check(bool(pen_gate.get("is_open")), "step 4 opens the pen gate")
	u.check(String(overlay.get("big_key")) == "F", "step 4 big F keycap")
	await u.frames(40)
	var front: Node3D = mission.call(&"objective_info")["target"]
	_check_step(mission, objective, cursor, &"train_melee", front)
	_check_path(nav_map, player.global_position, front.global_position, "step 4")
	# A bolter kill does not count for the chainsword lesson.
	var gun_victim: Node3D = front
	var g4 := 0
	while bool(gun_victim.call(&"is_alive")) and g4 < 12:
		_aim(gun_victim.call(&"aim_point"))
		intent.set(&"aim", true)
		await u.frames(2)
		intent.set(&"fire_pressed", true)
		g4 += 1
		await u.frames(16)
	intent.set(&"aim", false)
	await u.frames(2)
	u.check(not bool(gun_victim.call(&"is_alive")), "bolter killed one pen xeno")
	u.check(int(mission.get("step")) == 4 and int(mission.get("melee_kills_in_step")) == 0, "a bolter kill does not count in step 4")
	await _walk_to(intent, Vector3(11.5, 0, 15.5), 1.0)
	var armor_before := -1.0
	var slow_seen := false
	var slow_scale := 1.0
	var slow_real_ms := 0.0
	var g45 := 0
	while int(mission.get("step")) in [4, 5] and g45 < 1800:
		var victim: Node3D = _nearest_alive(pen)
		if victim == null:
			await u.frames(5)
			g45 += 5
			continue
		var flat := Vector2(victim.global_position.x - player.global_position.x, victim.global_position.z - player.global_position.z)
		if flat.length() > 2.3:
			_aim(victim.call(&"aim_point"))
			await u.frames(3)
			g45 += 3
			continue
		_aim(victim.call(&"aim_point"))
		if int(mission.get("step")) == 5 and not slow_seen:
			armor_before = float(player.get("armor"))
		intent.set(&"melee", true)
		for i in 30:
			await u.frames(1)
			g45 += 1
			if int(mission.get("step")) == 5 and bool(mission.get("slowmo_active")) and not slow_seen:
				slow_seen = true
				slow_scale = Engine.time_scale
				var t_slow := Time.get_ticks_usec()
				u.data["shot_step5"] = await u.screenshot("d38_train_05_armor")
				u.check(overlay.get("highlight_id") == &"armor" and (overlay.get("highlight_rect") as Rect2).size.x > 1.0, "step 5 highlight box frames the armour bar")
				u.check(float(player.get("armor")) > armor_before, "the melee kill restored armour")
				while bool(mission.get("slowmo_active")):
					await process_frame
				slow_real_ms = float(Time.get_ticks_usec() - t_slow) / 1000.0
				await create_timer(0.4, true, false, true).timeout
				u.check(is_equal_approx(Engine.time_scale, 1.0), "time_scale back to 1.0 after the step-5 slow motion")
			if int(mission.get("step")) == 4 and i == 0:
				pass
	u.data["slowmo_scale"] = slow_scale
	u.data["slowmo_real_ms"] = snappedf(slow_real_ms, 0.1)
	u.check(slow_seen and slow_scale <= 0.31, "first melee kill in step 5 runs in slow motion (0.3)")
	u.check(int(mission.get("step")) == 6, "chainsword kills + armour + empty pen complete steps 4 and 5")
	u.data["melee_kills"] = int((mission.get("stats") as Dictionary).get("melee_kills", 0))
	u.data["health_after_pen"] = float(player.get("health"))
	u.check(float(player.get("health")) >= 1.0 and bool(player.get("alive")), "the marine survives the pen (training safety)")

	# ---------- Step 6 (D40-TRAIN2): parry a blue charged pounce ----------
	var cues: Array = []
	var bus: Node = root.get_node("/root/CombatEvents")
	bus.connect(&"enemy_cue", func(e: Node3D, cue: StringName) -> void: cues.append([e, cue]))
	player.connect(&"defence_event", func(result: StringName, attacker: Node3D) -> void: defence.append([result, attacker]))
	u.check(int(mission.get("step")) == 6, "steps 4-5 lead into the parry step")
	await u.frames(4)
	var blue: Node3D = mission.get("drill_xeno")
	u.check(blue != null and bool(blue.get("charger")) and not bool(blue.get("red_pounce")), "step 6 releases one blue (charged-pounce) drill xeno")
	_check_step(mission, objective, cursor, &"train_parry", blue)
	u.check(_hint_text().begins_with("Q 格挡"), "D40-RANGE: step 6 control line shows Q (%s)" % _hint_text())
	_check_path(nav_map, player.global_position, blue.global_position, "step 6")
	u.check(String(overlay.get("big_key")) == "Q", "step 6 big Q keycap")
	u.check(String(overlay.get("subtitle_text")).contains("蓝光亮起时点 Q"), "step 6 subtitle: hold Q to block, tap on blue to parry")
	# Off-screen arrow: face away from the drill xeno.
	var away6 := player.global_position - blue.global_position
	player.rotation.y = atan2(-away6.x, -away6.z)
	await u.frames(3)
	await process_frame
	await RenderingServer.frame_post_draw
	_check_edge_arrow(hud, objective, "step 6", 0.0)
	# Wrong defence 1: a held block through the whole pounce (no parry window) -> blocked, no advance.
	_aim(blue.call(&"aim_point"))
	intent.set(&"block", true)
	var r1 := await _await_defence(mission, blue, 360)
	u.data["parry_wrong_block"] = str(r1)
	u.check(r1 == &"blocked" and int(mission.get("step")) == 6, "a held block (late window) is only a block: step 6 stays (%s)" % r1)
	u.check(String(overlay.get("subtitle_text")).contains("那是格挡"), "the early block earns a correction line")
	intent.set(&"block", false)
	await u.frames(40)
	# Wrong defence 2: dodge the blue pounce -> no advance.
	var r2 := await _defend_on_telegraph(mission, blue, &"telegraph_parry", &"dodge", cues)
	u.data["parry_wrong_dodge"] = str(r2)
	u.check((r2 == &"dodged" or r2 == &"perfect_dodge" or r2 == &"hit") and int(mission.get("step")) == 6, "dodging the blue pounce does not advance step 6 (%s)" % r2)
	await u.frames(60)
	# Right defence: tap Q when the blue telegraph lights -> parried -> step 7.
	blue = mission.get("drill_xeno")
	var r3: StringName = &""
	for attempt in 4:
		if int(mission.get("step")) != 6:
			break
		blue = mission.get("drill_xeno")
		if blue == null:
			await u.frames(90)
			continue
		r3 = await _defend_on_telegraph(mission, blue, &"telegraph_parry", &"block", cues)
		await u.frames(30)
	u.data["parry_right"] = str(r3)
	u.check(r3 == &"parried" and int(mission.get("step")) == 7, "a real parry (defence_event parried) completes step 6 (%s)" % r3)
	u.data["shot_step6"] = await u.screenshot("d40_train2_06_parry")
	u.check(float(player.get("health")) >= 1.0, "the marine survives the parry drill (training safety)")

	# ---------- Step 7 (D40-TRAIN2): dodge a red pounce ----------
	await u.frames(4)
	var red: Node3D = mission.get("drill_xeno")
	u.check(red != null and red != blue and bool(red.get("red_pounce")), "step 7 releases one red-pounce drill xeno")
	u.check(blue == null or not is_instance_valid(blue) or blue.is_queued_for_deletion() or not bool(blue.call(&"is_alive")), "the blue drill xeno leaves with its lesson")
	_check_step(mission, objective, cursor, &"train_dodge", red)
	u.check(_hint_text().begins_with("Space 闪避"), "D40-RANGE: step 7 control line shows Space (%s)" % _hint_text())
	u.check(String(overlay.get("big_key")) == "Space", "step 7 big Space keycap")
	u.check(String(overlay.get("subtitle_text")).contains("红光挡不住"), "step 7 subtitle: red cannot be blocked, dodge")
	var away7 := player.global_position - red.global_position
	player.rotation.y = atan2(-away7.x, -away7.z)
	await u.frames(3)
	await process_frame
	await RenderingServer.frame_post_draw
	_check_edge_arrow(hud, objective, "step 7", 0.0)
	# Wrong defence: block the red pounce -> hit through the guard, no advance.
	var w := await _defend_on_telegraph(mission, red, &"telegraph_unblockable", &"block", cues)
	u.data["dodge_wrong_block"] = str(w)
	u.check(w == &"hit" and int(mission.get("step")) == 7, "blocking the red pounce is a hit: step 7 stays (%s)" % w)
	u.check(String(overlay.get("subtitle_text")).contains("红光挡不住——按空格"), "blocking red earns a correction line")
	u.check(float(player.get("health")) >= 1.0 and bool(player.get("alive")), "the red hit never takes the marine below 1 health")
	intent.set(&"block", false)
	await u.frames(50)
	var d: StringName = &""
	for attempt in 4:
		if int(mission.get("step")) != 7:
			break
		red = mission.get("drill_xeno")
		if red == null:
			await u.frames(90)
			continue
		d = await _defend_on_telegraph(mission, red, &"telegraph_unblockable", &"dodge", cues)
		await u.frames(40)
	u.data["dodge_right"] = str(d)
	u.check((d == &"dodged" or d == &"perfect_dodge") and int(mission.get("step")) == 8, "a real dodge of the red pounce completes step 7 (%s)" % d)
	u.data["shot_step7"] = await u.screenshot("d40_train2_07_dodge")
	await _settle_time()

	# ---------- Step 6: E on the console ----------
	var console: Node3D = level.find_child("ExitConsole", true, false)
	_check_step(mission, objective, cursor, &"train_gate", console)
	u.check(_hint_text() == "E 互动", "D40-RANGE: step 8 control line shows E (%s)" % _hint_text())
	_check_path(nav_map, player.global_position, console.global_position, "step 6")
	intent.set(&"interact", true)
	await u.frames(5)
	u.check(int(mission.get("step")) == 8, "E far from the console does not advance step 6")
	# Face south: the console is behind the player.
	player.rotation.y = PI
	await u.frames(4)
	await process_frame
	await RenderingServer.frame_post_draw
	_check_edge_arrow(hud, objective, "step 6", 0.0)
	await _walk_to(intent, console.global_position + Vector3(-0.6, 0, 1.6), 0.5)
	_aim(console.call(&"aim_point"))
	await u.frames(3)
	var prompt: String = String((hud.get("prompt_label") as Label).text)
	u.data["gate_prompt"] = prompt
	intent.set(&"interact", true)
	await u.frames(3)
	u.check(int(mission.get("step")) == 9, "E on the console completes step 6")

	# ---------- Step 7: exit staging -> mission ----------
	u.check(bool(mission.get("staging_active")) and stage_cam.current, "step 7 exit staging owns the camera")
	var events: Array = mission.get("staging_events")
	await u.frames(60)
	u.data["shot_exit"] = await u.screenshot("d38_train_07_exit")
	var gaps2: Array[float] = []
	var last2 := Time.get_ticks_usec()
	var switch_index := -1
	for i in 400:
		await process_frame
		var now2 := Time.get_ticks_usec()
		gaps2.append(snappedf(float(now2 - last2) / 1000.0, 0.1))
		last2 = now2
		var lvl: Node = game.get("level")
		if switch_index < 0 and lvl != null and String(lvl.get("level_id")) == "d54_belfry":
			switch_index = i
		if switch_index >= 0 and i >= switch_index + 30:
			break
	u.check(switch_index >= 0, "training completion enters the mission")
	u.check(_hint_text().begins_with("左键 开火 · R 换弹 · F 链锯剑"), "D40-RANGE: the full control line is back in the mission (%s)" % _hint_text())
	if switch_index >= 0:
		u.data["switch_frame_ms"] = gaps2[switch_index]
		u.data["switch_next_frame_ms"] = gaps2[mini(switch_index + 1, gaps2.size() - 1)]
		var window := gaps2.slice(maxi(0, switch_index - 1), gaps2.size())
		u.data["switch_max_gap_ms"] = window.max()
		u.data["switch_over_500ms"] = window.filter(func(g: float) -> bool: return g > 500.0).size()
	u.check(bool(settings.get("training_done")), "completion writes training_done = true")
	u.check(bool(game.call(&"v2_intro_playing")), "the mission intro shot plays after training")
	u.data["staging_events"] = str(events)
	u.check(events == [true, false, true, false], "staging signals come in true/false pairs")
	u.check(is_equal_approx(Engine.time_scale, 1.0), "time_scale 1.0 in the mission")

	# ---------- Second entry: fresh state, hold T to skip ----------
	settings.call(&"set_value", &"training_done", false)
	game.call(&"open_main_menu")
	await process_frame
	game.call(&"start_v2_training")
	await u.frames(5)
	var level2: Node = game.get("level")
	var mission2: Node = level2.get_node("Mission")
	u.check(level2 != level and int(mission2.get("step")) == 0, "second entry starts at step 0")
	u.check(_alive_count(level2.get_node("Enemies/Targets")) == 3 and _alive_count(level2.get_node("Enemies/Pen")) == 5, "second entry: all targets and pen xenos alive")
	u.check(not bool(level2.get_node("PenGate").get("is_open")) and not bool(level2.find_child("ExitConsole", true, false).get("armed")), "second entry: pen gate closed, console not armed")
	u.check(is_equal_approx(float(player.get("armor")), 40.0), "second entry: armour back to 40")
	var result: Array = []
	mission2.connect(&"completed", func(stats: Dictionary) -> void: result.append(stats))
	var skip_t := Time.get_ticks_usec()
	_key(KEY_T, true)
	var g7 := 0
	while result.is_empty() and g7 < 180:
		await u.frames(1)
		g7 += 1
	var held_ms := float(Time.get_ticks_usec() - skip_t) / 1000.0
	_key(KEY_T, false)
	u.data["skip_frames"] = g7
	u.check(not result.is_empty() and bool((result[0] as Dictionary).get("skipped", false)), "holding T emits completed(skipped = true)")
	u.check(g7 >= 55, "the skip needs about 1 s of holding T (%d frames)" % g7)
	u.data["skip_held_ms"] = snappedf(held_ms, 0.1)
	await u.frames(3)
	var level3: Node = game.get("level")
	u.check(level3 != null and String(level3.get("level_id")) == "d54_belfry", "skipping enters the mission")
	u.check(bool(settings.get("training_done")), "skipping writes training_done = true")
	u.check(is_equal_approx(Engine.time_scale, 1.0), "time_scale 1.0 after the skip")
	settings.call(&"set_value", &"training_done", original_done)
	u.finish("V2_TRAINING_RESULT")


# ---------- Helpers ----------

func _check_step(mission: Node, objective: Node, cursor: Node3D, id: StringName, target: Node3D) -> void:
	var info: Dictionary = mission.call(&"objective_info")
	var label := String(id)
	u.check(info.get("id") == id and objective.get("step_id") == id, "%s is the current objective (%s)" % [label, str(objective.get("step_id"))])
	u.check(not String(objective.get("text")).is_empty() and String(objective.get("text")) == String(info.get("text")), "%s objective text on the HUD" % label)
	if target == null:
		u.check(not cursor.visible, "%s has no world target (HUD highlight instead)" % label)
		return
	u.check(info.get("target") == target and objective.get("target") == target, "%s objective target" % label)
	u.check(cursor.visible and cursor.global_position.distance_to(target.global_position) <= 0.5, "%s world cursor on the target (%.2f m)" % [label, cursor.global_position.distance_to(target.global_position)])


func _check_path(map: RID, from: Vector3, to: Vector3, label: String) -> void:
	var path := NavigationServer3D.map_get_path(map, from, to, true)
	var end_gap := INF if path.is_empty() else Vector2(path[path.size() - 1].x - to.x, path[path.size() - 1].z - to.z).length()
	u.check(not path.is_empty() and end_gap <= 2.0, "%s target reachable on the navmesh (end gap %.2f m)" % [label, end_gap])


## `expect_x`: -1 the arrow must point left, +1 right, 0 any side (only consistency is checked).
func _check_edge_arrow(hud: Control, objective: Node, label: String, expect_x: float) -> void:
	var arrow: Control = hud.get("edge_arrow")
	var shown: bool = bool(arrow.get_meta(&"shown", false))
	var dir: Vector2 = arrow.get_meta(&"direction", Vector2.ZERO)
	var pos: Vector2 = arrow.get_meta(&"position", Vector2(-1, -1))
	var cam := player.get("camera") as Camera3D
	var world: Vector3 = objective.call(&"target_position")
	var local := cam.global_transform.affine_inverse() * world
	var expected := Vector2(local.x, -local.y).normalized()
	var rect := hud.get_viewport_rect()
	u.check(shown and rect.has_point(pos), "%s off-screen arrow visible inside the screen" % label)
	u.check(dir.dot(expected) > 0.7, "%s arrow points toward the target (dot %.2f)" % [label, dir.dot(expected)])
	if expect_x != 0.0:
		u.check(signf(dir.x) == signf(expect_x), "%s arrow on the expected side (x %.2f)" % [label, dir.x])
	u.data["arrow_" + label.replace(" ", "_")] = {"dir": str(dir), "pos": str(pos)}


func _aim(point: Vector3) -> void:
	var eye: Vector3 = player.call(&"eye_position")
	var d := point - eye
	player.rotation.y = atan2(-d.x, -d.z)
	var pitch := atan2(d.y, Vector2(d.x, d.z).length())
	player.set(&"pitch", pitch)
	(player.get("head") as Node3D).rotation.x = pitch


func _walk_to(intent: Object, to: Vector3, radius: float) -> void:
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
		u.data["walk_fallback"] = str(to)
		player.global_position = Vector3(to.x, player.global_position.y, to.z)
	await u.frames(2)


func _nearest_alive(root: Node) -> Node3D:
	var best: Node3D = null
	var best_d := INF
	for n in root.get_children():
		if n.has_method(&"is_alive") and bool(n.call(&"is_alive")):
			var d := (n as Node3D).global_position.distance_to(player.global_position)
			if d < best_d:
				best_d = d
				best = n
	return best


func _alive_count(root: Node) -> int:
	var count := 0
	for n in root.get_children():
		if n.has_method(&"is_alive") and bool(n.call(&"is_alive")):
			count += 1
	return count


func _key(code: Key, pressed: bool) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = code
	ev.keycode = code
	ev.pressed = pressed
	Input.parse_input_event(ev)


## D40-RANGE: text of the V2 HUD bottom control line.
func _hint_text() -> String:
	var hud: Node = game.get_node("HudLayer/V2Hud")
	var label := hud.find_child("ControlsHint", true, false) as Label
	return label.text if label != null else ""


## Wait for the next defence_event from `attacker` (real attacks); returns its result.
func _await_defence(mission: Node, attacker: Node3D, frames: int) -> StringName:
	var before: int = defence.size()
	for i in frames:
		await u.frames(1)
		for k in range(before, defence.size()):
			if defence[k][1] == attacker:
				return defence[k][0]
		if attacker == null or not is_instance_valid(attacker):
			break
	return &""


## On the attacker's telegraph cue, `action` (&"block" tapped and held through the hit, or &"dodge"
## backwards) and return the attack's defence result.
func _defend_on_telegraph(mission: Node, attacker: Node3D, cue: StringName, action: StringName, cues: Array) -> StringName:
	var intent: Object = player.get("intent")
	var start := cues.size()
	var seen := false
	for i in 420:
		_aim(attacker.call(&"aim_point") if is_instance_valid(attacker) else player.global_position)
		await u.frames(1)
		for k in range(start, cues.size()):
			if cues[k][0] == attacker and cues[k][1] == cue:
				seen = true
		if seen or not is_instance_valid(attacker):
			break
	if not seen:
		return &""
	var windup: float = float(attacker.get("windup_time"))
	var before: int = defence.size()
	if action == &"block":
		# Press so the parry window (0.33 s) covers the hit at the end of the windup.
		await u.frames(maxi(0, int(windup * 60.0) - 12))
		intent.set(&"block", true)
	else:
		await u.frames(maxi(0, int(windup * 60.0) - 6))
		intent.set(&"dodge", true)
	var result: StringName = &""
	for i in 60:
		await u.frames(1)
		for k in range(before, defence.size()):
			if defence[k][1] == attacker:
				result = defence[k][0]
		if result != &"":
			break
	intent.set(&"block", false)
	return result


func _settle_time() -> void:
	var guard := 0
	while Engine.time_scale < 0.999 and guard < 200:
		await u.frames(1)
		guard += 1


func _tap_key(code: Key) -> void:
	_key(code, true)
	await u.frames(2)
	_key(code, false)
	await u.frames(3)
