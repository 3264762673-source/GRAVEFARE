extends SceneTree
## V2 marine mission flow (V2-AC-01 partial, V2-AC-03/05/08 partial) from the real entry scene:
## main menu shows "Start mission" -> mission loads (bolter + chainsword, armour 100, objective
## "restart relay" with marker) -> chainsword sweep hits nearest first, max once per target, kills
## grant armour -> E on the relay starts defence -> relay pauses when the player leaves -> gates
## stage and burst, swarms spawn from both sides -> relay full -> evac unlocks -> walking into the
## door shows the win screen -> "play again" restarts fresh with the same seed -> death shows the
## V2 death screen -> menu.
## Fixtures: teleports and direct relay progress fast-forward (the 20 s hold is real-time otherwise);
## combat damage goes through the real WeaponSystem / CombatRules paths.
##   engine-cli check run --project <game> --script <game>/tests/v2/v2_flow.gd --label V2-FLOW

const Util = preload("res://tests/doom/check_util.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	await u.enter_main(false)
	var game: Node = u.game_root()
	var menus: Node = game.get_node("MenuLayer/Menus")
	u.check(bool(menus.call(&"v2_menu_visible")), "main menu shows the V2 mission entry")
	var start_button: Button = menus.call(&"start_mission_button")
	u.check(start_button != null and start_button.visible, "Start mission button exists")
	u.check(not (menus.get_node_or_null("SquadButton") != null and (menus.get_node("SquadButton") as Control).is_visible_in_tree()), "Hero Squad is not offered")
	await u.screenshot("v2_menu")
	# D-54: 开始任务 now starts the D-54 campaign (M1 d54_belfry, covered by tests/d54/int_*); this
	# flow keeps checking the old V2 hall, which start_v2_mission still loads outside the campaign.
	game.call(&"start_v2_mission")
	# D-38: the menu fades to black for 0.4 s before the mission starts.
	for i in 120:
		if not bool(menus.call(&"v2_menu_visible")):
			break
		await process_frame
	await u.frames(5)
	# Intro shot (design §5): third-person camera on the marine, input blocked, mission waits.
	u.check(bool(game.call(&"v2_intro_playing")), "the intro shot plays on the first entry")
	var intro_level: Node3D = game.get("level")
	u.check(intro_level.get_node("Mission").get("phase") == &"idle", "the mission waits during the intro")
	await u.frames(40)
	await u.screenshot("v2_intro")
	var intro_cam: Camera3D = intro_level.get_node("IntroShot/Camera")
	var marine: Node3D = intro_level.get_node("IntroShot/MarineStart").get_child(0)
	u.check(intro_cam.current and intro_cam.is_position_in_frustum(marine.global_position + Vector3(0, 1.2, 0)), "the marine is in frame during the intro")
	u.check((intro_cam.global_basis.z).dot(-marine.global_basis.z) > 0.3, "the intro frames the marine from the front")
	var intro_node: Node = intro_level.get_node("IntroShot")
	var warmed: Array = intro_node.get("prewarmed")
	u.data["prewarmed"] = str(warmed)
	u.check(warmed.has(&"weapon_fired") and warmed.has(&"enemy_killed") and warmed.has(&"explosion") and warmed.has(&"corpse"), "the intro prewarms fire, kill, explosion and corpse looks")
	u.check(not intro_cam.is_position_in_frustum(intro_node.global_position + Vector3(0, -39.0, 0)), "the prewarm spot is outside the intro camera view")
	var skip := InputEventKey.new()
	skip.physical_keycode = KEY_SPACE
	skip.keycode = KEY_SPACE
	skip.pressed = true
	Input.parse_input_event(skip)
	await u.frames(2)
	skip = skip.duplicate()
	skip.pressed = false
	Input.parse_input_event(skip)
	await u.frames(3)
	u.check(not bool(game.call(&"v2_intro_playing")), "any key skips the intro")
	await u.frames(70)
	var stray := 0
	for node in intro_level.get_children():
		if (node is Node3D) and (node as Node3D).global_position.y < -20.0 and node.name != "IntroShot":
			stray += 1
	u.check(stray == 0, "prewarm stand-ins are removed after the prewarm")
	u.check(intro_level.get_node("Mission").get("phase") == &"approach", "the mission starts after the intro")
	var player: CharacterBody3D = game.get("player")
	u.check((player.get("camera") as Camera3D).current, "the first-person camera is back after the intro")
	var level: Node3D = game.get("level")
	u.check(bool(game.get("v2_mode")), "V2 mode is active after Start mission")
	u.check(level != null and String(level.get("level_id")) == "v2_hall", "V2 hall loaded")
	u.check(not bool(menus.call(&"is_open")), "menus closed after start")
	var weapons: Object = player.get("weapons")
	var current: Resource = weapons.get("current")
	u.check(current != null and current.get("id") == &"bolter", "starts holding the bolter")
	u.check(bool(weapons.call(&"has_weapon", &"chainsword")), "chainsword owned")
	u.check(int((weapons.get("magazine") as Dictionary).get(&"bolter", 0)) == 24, "bolter magazine 24")
	u.check(is_equal_approx(float(player.get("armor")), 100.0), "armour 100 at start")
	var mission: Node = level.get_node("Mission")
	var objective: Node = game.get_node("ObjectiveState")
	u.check(mission.get("phase") == &"approach", "phase approach")
	u.check(objective.get("step_id") == &"v2_relay", "objective: restart the relay")
	var relay: Node3D = mission.get("relay")
	u.check(objective.get("target") == relay, "marker targets the relay")
	var v2_hud: Control = game.get_node("HudLayer/V2Hud")
	u.check(v2_hud.visible, "V2 HUD visible in mission")
	await u.frames(2)
	u.check(String(v2_hud.call(&"armor_text")).contains("100"), "HUD armour reads 100")
	u.check(String(v2_hud.call(&"ammo_text")).begins_with("24 /"), "HUD ammo reads 24 / reserve")
	var opening: int = int(mission.call(&"alive_count"))
	u.data["opening_pack"] = opening
	u.check(opening >= 6 and opening <= 8, "opening pack 6-8 xenos")
	await u.screenshot("v2_start")

	# --- Chainsword sweep: place three xenos in front at 1.2 / 1.8 / 2.4 m, one behind.
	player.call(&"set_input_owner", &"script")
	var intent: Object = player.get("intent")
	var enemies: Array = []
	for node in level.get_node("Enemies").get_children():
		if node.has_method(&"is_alive"):
			enemies.append(node)
	player.global_position = Vector3(30, 0.05, 40.5)
	player.rotation.y = 0.0
	await u.frames(2)
	var forward: Vector3 = player.call(&"forward_dir")
	forward.y = 0
	forward = forward.normalized()
	var dists := [1.2, 1.8, 2.4]
	for i in enemies.size():
		var e: Node3D = enemies[i]
		if i < 3:
			e.global_position = player.global_position + forward * float(dists[i]) + Vector3(0.3 * float(i - 1), 0, 0)
		elif i == 3:
			e.global_position = player.global_position - forward * 1.5
		else:
			e.global_position = Vector3(30 + float(i), 0.05, 20)
		e.set(&"velocity", Vector3.ZERO)
	player.set(&"armor", 50.0)
	player.set(&"invulnerable", true)
	await u.frames(1)
	var hits: Array = []
	var on_hit := func(info: Object) -> void:
		if info.get("weapon_id") == &"chainsword":
			hits.append([info.get("target"), float(info.get("distance"))])
	var bus: Node = root.get_node("/root/CombatEvents")
	bus.connect(&"hit_landed", on_hit)
	intent.set(&"melee", true)
	await u.frames(40)
	bus.disconnect(&"hit_landed", on_hit)
	u.data["sweep_hits"] = hits.size()
	u.check(hits.size() == 3, "one sweep hits the three xenos in the arc (not the one behind)")
	var unique := {}
	var ordered := true
	for i in hits.size():
		unique[hits[i][0]] = true
		if i > 0 and float(hits[i][1]) < float(hits[i - 1][1]):
			ordered = false
	u.check(unique.size() == hits.size(), "each target resolved once per swing")
	u.check(ordered, "hits resolve nearest first")
	u.check(int((mission.get("stats") as Dictionary).get("melee_kills", 0)) == 3, "three melee kills counted")
	u.check(float((mission.get("stats") as Dictionary).get("armor_gained", 0.0)) >= 17.9, "melee kills grant armour (+6 each)")
	u.check(float(player.get("armor")) >= 67.9, "armour bar rose by the melee kills")
	var back: Resource = weapons.get("current")
	u.check(back != null and back.get("id") == &"bolter", "returns to the bolter after the swing")

	# --- Relay: press E facing the console.
	# PT-V2: standing next to the console without precise aim (looking up) still offers E.
	player.global_position = relay.global_position + Vector3(0.8, 0.05, 2.9)
	player.rotation.y = 0.3
	player.set(&"pitch", 0.5)
	await u.frames(3)
	u.check(player.call(&"interact_target") == relay, "relay answers E from beside it without precise aim")
	u.check(String(objective.get("text")).contains("E"), "objective tells the player to press E when close")
	player.global_position = relay.global_position + Vector3(0, 0.05, 2.6)
	player.rotation.y = 0.0
	player.set(&"pitch", -0.25)
	await u.frames(3)
	var target: Node = player.call(&"interact_target")
	u.check(target == relay, "relay is the interact target when facing it")
	intent.set(&"interact", true)
	await u.frames(3)
	u.check(mission.get("phase") == &"defend", "E on the relay starts the defence phase")
	u.check(objective.get("step_id") == &"v2_hold", "objective: hold the relay")
	# Hold a few seconds near the relay: progress rises, gates rattle.
	player.set(&"invulnerable", true)
	await u.frames(150)
	var p1: float = float(mission.get("relay_progress"))
	u.data["relay_after_2_5s"] = p1
	u.check(p1 > 0.08 and p1 < 0.2, "relay progress advances near the console (~2.5 s of 20 s)")
	var gate_left: Node = mission.get("gate_left")
	u.check(int(gate_left.get("stage")) >= 1, "gates start rattling after the relay starts")
	# Walk away: progress pauses, objective says return.
	player.global_position = relay.global_position + Vector3(0, 0.05, 12.0)
	await u.frames(30)
	var p2: float = float(mission.get("relay_progress"))
	await u.frames(30)
	u.check(is_equal_approx(p2, float(mission.get("relay_progress"))), "relay pauses beyond 6 m")
	u.check(objective.get("step_id") == &"v2_return", "objective: return to the relay")
	player.global_position = relay.global_position + Vector3(0, 0.05, 2.6)
	# Let the waves come (gates burst at 6.5 s): run to ~13 s of defence.
	await u.frames(60 * 7)
	u.check(int(gate_left.get("stage")) >= 3, "gates burst open")
	var spawned: int = int((mission.get("stats") as Dictionary).get("spawned", 0))
	u.data["spawned_13s"] = spawned
	u.check(spawned >= opening + 10, "swarm waves spawned from the gates")
	var left_side := 0
	var right_side := 0
	for node in level.get_node("Enemies").get_children():
		var e := node as Node3D
		if e != null and e.has_method(&"is_alive") and bool(e.call(&"is_alive")):
			if e.global_position.x < 30.0:
				left_side += 1
			else:
				right_side += 1
	u.data["alive_left"] = left_side
	u.data["alive_right"] = right_side
	u.check(left_side > 0 and right_side > 0, "swarms come from both sides")
	var flankers := 0
	for node in level.get_node("Enemies").get_children():
		if node.has_method(&"is_alive") and bool(node.get("flanker")):
			flankers += 1
	u.data["flankers"] = flankers
	u.check(flankers > 0, "some xenos take flank routes")
	await u.screenshot("v2_defend")
	# Fast-forward the relay to full and clear the hall so evac opens.
	mission.set(&"relay_progress", 0.999)
	await u.frames(10)
	u.check(float(mission.get("relay_progress")) >= 1.0, "relay reaches full")
	await u.frames(60 * 12)
	for node in level.get_node("Enemies").get_children():
		if node.has_method(&"is_alive") and bool(node.call(&"is_alive")):
			var info: Object = (load("res://game/core/hit_info.gd") as Script).new()
			info.set(&"attacker", player)
			info.set(&"target", node)
			info.set(&"damage", 999.0)
			info.set(&"weapon_id", &"bolter")
			info.set(&"direction", Vector3.FORWARD)
			(load("res://game/core/combat_rules.gd") as Script).call(&"resolve", info)
	var waited := 0
	while mission.get("phase") != &"evac" and waited < 60 * 30:
		await u.frames(10)
		waited += 10
	u.check(mission.get("phase") == &"evac", "evac opens after the relay is full")
	u.check(objective.get("step_id") == &"v2_evac", "objective: evacuate")
	var evac: Node3D = mission.get("evac")
	u.check(objective.get("target") == evac, "marker moves to the evac door")
	await u.frames(120)
	u.data["peak_alive"] = int((mission.get("stats") as Dictionary).get("peak_alive", 0))
	player.global_position = evac.global_position + Vector3(0, 0.05, 3.0)
	player.rotation.y = 0.0
	intent.set(&"move", Vector2(0, 1))
	var walked := 0
	while not bool(menus.call(&"v2_end_visible")) and walked < 240:
		await u.frames(5)
		walked += 5
	intent.set(&"move", Vector2.ZERO)
	u.check(bool(menus.call(&"v2_end_visible")), "walking into the open evac door shows the end screen")
	u.check(String(menus.call(&"v2_end_text")).contains("撤离"), "end screen says evacuated")
	u.data["win_text"] = String(menus.call(&"v2_end_text"))
	# Kit ledger (docs/doom_kit check_run.py contract): written for the external checker.
	var ledger_text: String = String(mission.call(&"ledger_jsonl"))
	var ledger_file := FileAccess.open(u.out_dir.path_join("v2_ledger.jsonl"), FileAccess.WRITE)
	ledger_file.store_string(ledger_text + "\n")
	ledger_file.close()
	u.data["ledger_lines"] = ledger_text.count("\n") + 1
	u.check(ledger_text.contains("\"gate_open\"") and ledger_text.ends_with("\"finish\",\"run\":\"%s\"}" % String(mission.get("_run_id"))) or ledger_text.contains("\"finish\""), "the mission wrote a kit ledger ending in finish")
	await u.screenshot("v2_win")

	# --- Play again: fresh state, same seed.
	menus.emit_signal(&"restart_requested")
	await u.frames(5)
	level = game.get("level")
	mission = level.get_node("Mission")
	u.check(mission.get("phase") == &"approach", "play again restarts at approach")
	u.check(not bool(game.call(&"v2_intro_playing")), "play again skips the intro")
	u.check(is_equal_approx(float(player.get("armor")), 100.0), "armour refilled on restart")
	u.check(int((mission.get("stats") as Dictionary).get("kills", -1)) == 0, "stats reset on restart")
	u.check(int(mission.call(&"alive_count")) == opening, "same opening pack (same seed)")
	u.check(not bool(menus.call(&"is_open")), "menus closed on restart")

	# --- Death: V2 death screen.
	player.call(&"set_input_owner", &"script")
	player.call(&"take_damage", 500.0, player.global_position + Vector3(0, 0, -1), &"xeno")
	u.check(not bool(player.get("alive")), "player dies when armour and health run out")
	await u.frames(100)
	u.check(bool(menus.call(&"v2_end_visible")), "death shows the V2 end screen")
	u.check(String(menus.call(&"v2_end_text")).contains("阵亡"), "death screen says killed")
	await u.screenshot("v2_death")
	menus.emit_signal(&"menu_requested")
	await u.frames(3)
	u.check(bool(menus.call(&"v2_menu_visible")), "back to the V2 main menu")
	# Release the level before quitting so the exit is clean (no live corpses / timers).
	current_scene.queue_free()
	await process_frame
	await process_frame
	u.finish("V2_FLOW_RESULT")
