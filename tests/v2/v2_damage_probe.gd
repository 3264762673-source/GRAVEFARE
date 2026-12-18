extends SceneTree
## Diagnosis for PT-V2 finding 1 ("lost armour/health walking to the relay, could not see who"):
## replays a similar approach (walk forward ~7 s from spawn, firing at the crosshair now and then)
## and logs every player_damaged event with the attacker's camera-space angle, distance and
## whether it was inside the view frustum. Prints V2_DAMAGE_PROBE_RESULT.
##   engine-cli check run --project <game> --script <game>/tests/v2/v2_damage_probe.gd --label V2-DMG
## `-- walkthrough`: PT-V2R2 path instead (walk straight 4 s without firing, glance right/left,
## walk 3 s more), to see where the armour went before the relay was started.

const Util = preload("res://tests/doom/check_util.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	await u.enter_main(false)
	var game: Node = u.game_root()
	game.get_node("MenuLayer/Menus").call(&"start_mission")
	await u.frames(10)
	var intro: Node = (game.get("level") as Node).get_node_or_null("IntroShot")
	if intro != null:
		intro.call(&"skip")
	await u.frames(2)
	var player: CharacterBody3D = game.get("player")
	var level: Node3D = game.get("level")
	player.call(&"set_input_owner", &"script")
	var intent: Object = player.get("intent")
	var cam: Camera3D = player.get("camera")
	var hud: Control = game.get_node("HudLayer/Hud")
	var behind_cue: Control = hud.get_node("%BehindCue")
	var events: Array = []
	var bus: Node = root.get_node("/root/CombatEvents")
	var on_dmg := func(amount: float, _dir: Vector3, source: StringName) -> void:
		var best: Node3D = null
		var best_d := INF
		for e in level.get_node("Enemies").get_children():
			if e.has_method(&"is_alive") and bool(e.call(&"is_alive")):
				var d: float = (e as Node3D).global_position.distance_to(player.global_position)
				if d < best_d:
					best_d = d
					best = e
		var entry := {"t": snappedf(float(Engine.get_physics_frames()) / 60.0, 0.01), "amount": amount, "source": String(source)}
		# The HUD connected to player_damaged first, so its cues for this hit already exist.
		entry["hud_arcs"] = (hud.get("_arcs") as Array).size()
		entry["behind_cue"] = bool(behind_cue.call(&"showing"))
		if best != null:
			var aim: Vector3 = best.call(&"aim_point")
			var local := cam.global_basis.inverse() * (aim - cam.global_position)
			entry["dist"] = snappedf(best_d, 0.01)
			entry["yaw_deg"] = snappedf(rad_to_deg(atan2(local.x, -local.z)), 1.0)
			entry["pitch_deg"] = snappedf(rad_to_deg(atan2(local.y, Vector2(local.x, local.z).length())), 1.0)
			entry["in_frustum"] = cam.is_position_in_frustum(aim)
			entry["screen"] = cam.unproject_position(aim) if cam.is_position_in_frustum(aim) else Vector2(-1, -1)
			entry["state"] = String(best.get("state"))
		events.append(entry)
	bus.connect(&"player_damaged", on_dmg)
	var walkthrough := OS.get_cmdline_user_args().has("walkthrough")
	if walkthrough:
		var marks: Array = []
		intent.set(&"move", Vector2(0, 1))
		for i in 4:
			await u.frames(60)
			marks.append({"t": snappedf(float(Engine.get_physics_frames()) / 60.0, 0.01), "z": snappedf(player.global_position.z, 0.1), "armor": float(player.get("armor"))})
		intent.set(&"move", Vector2.ZERO)
		await u.screenshot("walk_at_relay")
		player.rotation.y -= 0.9
		await u.frames(30)
		await u.screenshot("walk_look_right")
		player.rotation.y += 1.8
		await u.frames(30)
		await u.screenshot("walk_look_left")
		player.rotation.y -= 0.9
		intent.set(&"move", Vector2(0, 1))
		for i in 3:
			await u.frames(60)
			marks.append({"t": snappedf(float(Engine.get_physics_frames()) / 60.0, 0.01), "z": snappedf(player.global_position.z, 0.1), "armor": float(player.get("armor"))})
		u.data["walk_marks"] = marks
	else:
		intent.set(&"move", Vector2(0, 1))
		for i in 7:
			intent.set(&"fire_pressed", true)
			intent.set(&"fire", true)
			await u.frames(4)
			intent.set(&"fire", false)
			await u.frames(56)
			if i == 3:
				await u.screenshot("probe_walk")
	intent.set(&"move", Vector2.ZERO)
	await u.screenshot("probe_stop")
	await u.frames(60)
	bus.disconnect(&"player_damaged", on_dmg)
	var in_view := 0
	var cued := 0
	for e in events:
		if bool(e.get("in_frustum", false)):
			in_view += 1
		elif int(e.get("hud_arcs", 0)) > 0:
			cued += 1
	u.data["events"] = events
	u.data["hits"] = events.size()
	u.data["hits_in_view"] = in_view
	u.data["hits_off_view_cued"] = cued
	u.data["armor"] = float(player.get("armor"))
	u.data["health"] = float(player.get("health"))
	u.data["player_z"] = player.global_position.z
	var mission: Node = level.get_node("Mission")
	u.data["relay_dist"] = player.global_position.distance_to((mission.get("relay") as Node3D).global_position)
	u.data["alive"] = int(mission.call(&"alive_count"))
	# PT-V2 fixes: the opening pack feeds until the marine is close, bites come from in front.
	var first_hit_t: float = float(events[0]["t"]) if not events.is_empty() else 99.0
	u.data["first_hit_t"] = first_hit_t
	u.check(events.size() <= 10, "approach costs at most ~10 bites in 7 s (was 18)")
	u.check(in_view + cued == events.size(), "every bite is either visible or marked by the HUD direction arc")
	u.check(float(player.get("health")) >= 90.0, "armour absorbs the approach (health stays >= 90)")
	current_scene.queue_free()
	await process_frame
	await process_frame
	u.finish("V2_DAMAGE_PROBE_RESULT")
