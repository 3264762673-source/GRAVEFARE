extends SceneTree
## IMP-11 portrait-state and HUD-motion checks: six new expressions with priority/fallback and
## independent damage overlays, badge hit/bounce/idle motion scaled by camera strength, health
## flash and trailing bar, ammo/weapon/reload feedback, push/hit/objective pulses, full-battery
## flow, zero-strength motion, and pause stopping gameplay motion.
##   engine-cli check run --project <game> --script <game>/tests/doom/m1_ui_motion.gd --label IMP-11 --headless

const Util = preload("res://tests/doom/check_util.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	await u.enter_main(true, &"root")
	var game: Node = u.game_root()
	var hud: Control = game.get_node("HudLayer/Hud")
	var player: Node3D = game.get("player")
	var weapons: Node = player.get("weapons")
	var bus: Node = root.get_node("CombatEvents")
	var feedback: Node = game.get_node("FeedbackDirector")
	var level: Node3D = game.get("level")
	var HitInfoScript: Script = load("res://game/core/hit_info.gd")
	var PortraitScript: Script = load("res://game/hud/portrait_state.gd")
	for e in level.call(&"members", &"enemy"):
		(e as Node3D).process_mode = Node.PROCESS_MODE_DISABLED
	# D-30: an enemy-opened door can spring a closet and fire door_opened (interact face); this check is about
	# the HUD portrait only, so closets are disabled.
	for c in root.get_tree().get_nodes_in_group(&"closet"):
		c.set(&"fired", true)
	await u.frames(3)

	# Pure state machine: trigger windows and the documented priority order.
	var rules: RefCounted = PortraitScript.new()
	u.check(rules.call(&"expression", true, false) == &"idle", "default portrait expression is idle")
	rules.call(&"update", 0.05, false, true, false, 100.0)
	u.check(rules.call(&"expression", true, false, true, false, 100.0) == &"focus", "aiming asks for focus")
	rules.call(&"update", 0.05, false, false, true, 100.0)
	u.check(rules.call(&"expression", true, false, false, true, 100.0) == &"reload", "reloading asks for reload and outranks focus")
	rules.call(&"on_kill")
	rules.call(&"on_execute")
	rules.call(&"on_surprise")
	rules.call(&"on_smirk")
	rules.call(&"on_damaged", 30.0)
	u.check(rules.call(&"expression", true, false, false, true, 20.0) == &"execute", "execute outranks kill/surprise/pain/reload/low")
	rules.set(&"execute_left", 0.0)
	u.check(rules.call(&"expression", true, false, false, true, 20.0) == &"kill", "kill outranks surprise/smirk/pain/reload/low")
	rules.set(&"kill_left", 0.0)
	u.check(rules.call(&"expression", true, false, false, true, 20.0) == &"surprise", "surprise outranks smirk/pain/reload/low")
	rules.set(&"surprise_left", 0.0)
	u.check(rules.call(&"expression", true, false, false, true, 20.0) == &"smirk", "new-weapon smirk outranks pain and reload")
	rules.set(&"smirk_left", 0.0)
	u.check(rules.call(&"expression", true, false, false, true, 20.0) == &"pain", "heavy pain outranks hit and reload")
	rules.set(&"pain_left", 0.0)
	u.check(rules.call(&"expression", true, false, false, true, 20.0) == &"hit", "hit outranks reload and low health")
	rules.set(&"hit_left", 0.0)
	u.check(rules.call(&"expression", true, false, false, true, 20.0) == &"reload", "reload outranks low health and focus")
	u.check(rules.call(&"expression", true, false, true, false, 20.0) == &"low", "low health outranks focus")
	u.check(rules.call(&"expression", true, false, true, false, 30.0) == &"low", "health 30 still uses the low-health face")
	u.check(rules.call(&"expression", true, false, true, false, 31.0) == &"focus", "health 31 leaves focus visible")
	u.check(rules.call(&"expression", true, false, false, false, 100.0) == &"idle", "plain idle comes back after timers")
	u.check(rules.call(&"expression", true, true, true, true, 1.0) == &"berserk", "berserk cannot be overridden by any new state")
	u.check(rules.call(&"expression", false, true, true, true, 1.0) == &"dead", "death outranks berserk and everything else")
	u.check(int(PortraitScript.damage_level(50.0)) == 2, "damage overlay level stays independent at 50 HP")
	u.check(PortraitScript.fallback_expression(&"focus") == &"idle", "missing focus falls back to idle")
	u.check(PortraitScript.fallback_expression(&"reload") == &"grit", "missing reload falls back to grit")
	u.check(PortraitScript.fallback_expression(&"kill") == &"smirk", "missing kill falls back to smirk")
	u.check(PortraitScript.fallback_expression(&"execute") == &"smirk", "missing execute falls back to smirk")
	u.check(PortraitScript.fallback_expression(&"surprise") == &"hit", "missing surprise falls back to hit")
	u.check(PortraitScript.fallback_expression(&"low") == &"pain", "missing low falls back to pain")
	u.check(PortraitScript.fallback_chain(&"execute").size() >= 2, "fallback chain keeps trying older faces")

	# HUD art wiring: exact D-15 texture when the file exists, otherwise the mapped old face.
	var new_faces: Array[StringName] = [&"focus", &"reload", &"kill", &"execute", &"surprise", &"low"]
	var native_faces: Array[String] = []
	for expr in new_faces:
		var texture: Texture2D = hud.call(&"expression_texture", expr)
		u.check(texture != null, "HUD resolves a texture for %s" % String(expr))
		var expected: StringName = expr
		if not bool(hud.call(&"expression_is_native", expr)):
			expected = PortraitScript.fallback_expression(expr)
			if not bool(hud.call(&"expression_is_native", expected)):
				for candidate in PortraitScript.fallback_chain(expr):
					if bool(hud.call(&"expression_is_native", candidate)):
						expected = candidate
						break
		if texture != null:
			u.check(texture.resource_path.get_file().get_basename() == String(expected), "%s resolves to %s" % [String(expr), String(expected)])
		if bool(hud.call(&"expression_is_native", expr)):
			native_faces.append(String(expr))
	u.data["native_new_faces"] = native_faces

	# Real signal path: aim -> focus, reload -> reload, kill -> kill, execute -> execute.
	player.call(&"set_input_owner", &"script")
	player.get("intent").set(&"aim", true)
	await u.frames(3)
	u.check(hud.call(&"current_expression") == &"focus", "HUD shows focus from the real aim intent")
	var magazine: Dictionary = weapons.get("magazine")
	var held: Object = weapons.get("current")
	var held_id: StringName = held.get("id")
	magazine[held_id] = 10
	weapons.emit_signal(&"ammo_changed")
	var reload_started := bool(weapons.call(&"start_reload"))
	u.check(reload_started, "reload starts for the HUD check")
	await u.frames(3)
	u.check(hud.call(&"current_expression") == &"reload", "HUD prefers reload over aim through real WeaponSystem state")
	var ring: Control = hud.get_node("%ReloadRing")
	u.check(bool(ring.call(&"is_active")), "reload ring is active")
	u.check(float(ring.call(&"progress")) > 0.0, "reload ring reports progress")
	await u.frames(90)
	u.check(not bool(ring.call(&"is_active")), "reload ring ends with the reload")
	u.check(hud.call(&"current_expression") == &"focus", "focus returns after reload when still aiming")
	player.get("intent").set(&"aim", false)
	await u.frames(2)

	var kill_info: Object = HitInfoScript.new()
	kill_info.set("attacker", player)
	kill_info.set("killed", true)
	bus.emit_signal(&"enemy_killed", player, kill_info)
	await u.frames(2)
	u.check(hud.call(&"current_expression") == &"kill", "enemy_killed drives the kill face")
	var kill_badge_offset: Vector2 = hud.call(&"badge_motion_offset")
	u.check(kill_badge_offset.length() > 0.05, "kill gives the badge a short hop")
	var execute_info: Object = HitInfoScript.new()
	execute_info.set("attacker", player)
	bus.emit_signal(&"execution_started", player)
	await u.frames(2)
	u.check(hud.call(&"current_expression") == &"execute", "execution started drives the execute face over kill")
	await u.frames(2)
	bus.emit_signal(&"execution_finished", player)
	await u.frames(1)
	u.check(hud.call(&"current_expression") == &"execute", "execution finished also refreshes the execute face")
	await u.frames(60)
	bus.emit_signal(&"secret_found", 1)
	await u.frames(2)
	u.check(hud.call(&"current_expression") == &"surprise", "surprise appears after the execute window")

	# Low health, damage overlay and bars.
	await u.frames(65)
	player.set("health", 50.0)
	player.emit_signal(&"health_changed", 50.0, 100.0)
	await u.frames(2)
	u.check(bool((hud.get_node("%PortraitOverlay") as TextureRect).visible), "damage overlay remains visible on top of the expression")
	u.check(int(hud.get("_damage_level")) == 2, "50 HP uses damage overlay 2")
	player.set("health", 28.0)
	player.emit_signal(&"health_changed", 28.0, 100.0)
	await u.frames(2)
	u.check(hud.call(&"current_expression") == &"low", "health at 28 shows the low face")
	player.get("intent").set(&"aim", true)
	await u.frames(2)
	u.check(hud.call(&"current_expression") == &"low", "low health still outranks aim")
	player.get("intent").set(&"aim", false)

	# Damage readout: red flash, quick fill drop and a slower trailing bar.
	var before_ratio := float(hud.call(&"health_ratio"))
	player.call(&"take_damage", 10.0, player.global_position + Vector3(1, 0, 0), &"test")
	await u.frames(2)
	u.check(float(hud.call(&"health_flash_left")) > 0.0, "damage starts the red health flash")
	var hit_badge_offset: Vector2 = hud.call(&"badge_motion_offset")
	u.check(hit_badge_offset.length() > 0.05, "damage shoves the badge")
	u.check(float(hud.call(&"health_ratio")) < before_ratio, "health fill follows the damage")
	u.check(float(hud.call(&"health_trail_ratio")) > float(hud.call(&"health_ratio")), "health trail lags behind the lost segment")
	var particle_free := (hud.get_node("%HealthMeter") as Control).get_child_count() == 3
	u.check(particle_free, "health meter reuses its three scene nodes")
	await u.frames(60)
	u.check(float(hud.call(&"health_flash_left")) <= 0.0, "red health flash is short")
	u.check(absf(float(hud.call(&"health_trail_ratio")) - float(hud.call(&"health_ratio"))) < 0.02, "health trail catches up")
	player.call(&"heal", 20.0, &"test")
	await u.frames(2)
	u.check((hud.get_node("%HealthFill") as ColorRect).color.g > 0.5, "heal turns the health fill green briefly")
	u.check((hud.get_node("%HealthValue") as Label).scale.x > 1.0, "heal pulses the health digits")

	# Ammo emphasis, weapon switch fade and the full-battery flow.
	var list: Control = hud.get_node("%WeaponList")
	weapons.call(&"give_weapon", &"ak74n")
	await u.frames(3)
	weapons.call(&"select_slot", 4)
	await u.frames(2)
	u.check(float(list.call(&"switch_pulse_strength")) > 0.2, "weapon switch pops the new row")
	for i in 6:
		bus.emit_signal(&"weapon_fired", &"ak74n", Transform3D.IDENTITY)
	await u.frames(1)
	u.check(float(list.call(&"fire_pulse_strength")) > 0.2, "firing pulses the ammo digits")
	u.check(float(list.call(&"fire_pulse_strength")) <= 1.001, "rapid fire caps the ammo pulse")
	await u.frames(30)
	u.check(float(list.call(&"fire_pulse_strength")) <= 0.001, "ammo pulse settles after the burst")
	player.set("overclock", 100.0)
	await u.frames(3)
	var battery: Control = hud.get_node("%Battery")
	u.check(bool(battery.call(&"is_full")), "full gauge marks the battery ready")
	u.check((battery.get_node("ReadyLabel") as Label).visible, "full battery shows its ready prompt")
	var flow_a := float(battery.call(&"flow_phase"))
	await u.frames(4)
	u.check(not is_equal_approx(flow_a, float(battery.call(&"flow_phase"))), "battery charge highlight keeps flowing")
	player.set("overclock", 0.0)
	await u.frames(2)

	# Push card slides from the right and leaves upward; objective marker pulses once.
	var card: PanelContainer = hud.get_node("%NotificationCard")
	for i in 500:
		if not card.visible and int(card.call(&"queue_size")) == 0:
			break
		await u.frames(1)
	u.check(not card.visible and int(card.call(&"queue_size")) == 0, "earlier tutorial notices are drained before the push check")
	root.get_node("GameState").call(&"notify", &"hint.test", "测试推送", {})
	await u.frames(1)
	u.check(card.visible, "push card appears")
	u.check(card.offset_right > -19.0 + 4.0, "push card starts to the right of its resting slot")
	await u.frames(18)
	u.check(absf(card.offset_right + 19.0) < 0.6, "push card settles at the top-right")
	var pulse_before := int(hud.call(&"objective_pulse_count"))
	hud.call(&"trigger_objective_pulse")
	await u.frames(1)
	u.check(int(hud.call(&"objective_pulse_count")) == pulse_before + 1, "objective change increments the marker pulse")
	u.check(float(hud.call(&"objective_pulse_left")) > 0.0, "objective marker pulse is visible")
	await u.frames(35)
	u.check(float(hud.call(&"objective_pulse_left")) <= 0.0, "objective marker pulse is short")
	var slid_up := false
	for i in 140:
		if card.visible and card.offset_top < 19.5:
			slid_up = true
			break
		await u.frames(1)
	u.check(slid_up, "push card slides upward on exit")
	await u.frames(20)
	u.check(not card.visible, "push card fades away after its stay time")

	# Hit marker: quick grow, then fade; burst hits cap the pop instead of stacking.
	var marker: Control = hud.get_node("%HitMarker")
	var hit: Object = HitInfoScript.new()
	hit.set("attacker", player)
	hit.set("damage", 1.0)
	hit.set("tier", 2)
	bus.emit_signal(&"hit_landed", hit)
	await u.frames(1)
	u.check(bool(marker.call(&"hit_visible")), "hit marker is visible")
	u.check(float(marker.call(&"marker_draw_scale")) > float(marker.call(&"marker_scale")), "hit marker grows after the hit")
	for i in 6:
		bus.emit_signal(&"hit_landed", hit)
	await u.frames(1)
	u.check(float(marker.call(&"marker_draw_scale")) <= float(marker.call(&"marker_scale")) * 1.36 + 0.001, "rapid hits cap marker scale")
	await u.frames(12)
	u.check(not bool(marker.call(&"hit_visible")), "hit marker fades out")
	var kill_hit: Object = HitInfoScript.new()
	kill_hit.set("attacker", player)
	kill_hit.set("tier", 3)
	kill_hit.set("killed", true)
	bus.emit_signal(&"hit_landed", kill_hit)
	await u.frames(1)
	u.check(float(marker.call(&"marker_scale")) > 1.3, "kill marker is stronger than a normal hit")
	await u.frames(12)

	# Zero camera strength: color feedback may remain, but the badge has no positional motion.
	feedback.set(&"camera_strength", 0.0)
	await u.frames(3)
	var badge: Control = hud.get_node("%Badge")
	u.check(float(badge.call(&"motion_strength")) <= 0.001, "badge receives zero motion strength")
	bus.emit_signal(&"player_damaged", 12.0, Vector3.RIGHT, &"test")
	bus.emit_signal(&"enemy_killed", player, kill_info)
	await u.frames(3)
	var zero_offset: Vector2 = hud.call(&"badge_motion_offset")
	u.check(zero_offset.length() <= 0.001, "zero strength gives zero badge offset")
	u.check(absf(badge.rotation) <= 0.001, "zero strength gives zero badge sway")
	u.check(is_equal_approx(badge.scale.x, 1.0) and is_equal_approx(badge.scale.y, 1.0), "zero strength gives zero breathing scale")

	# Pause: gameplay-driven HUD motion freezes (menus are outside this check).
	feedback.set(&"camera_strength", 1.0)
	await u.frames(3)
	badge.call(&"play_bounce", 6.0)
	await u.frames(2)
	var offset_before: Vector2 = hud.call(&"badge_motion_offset")
	var glow_before := float(hud.get("_glow_t"))
	paused = true
	for i in 12:
		await process_frame
	var paused_offset: Vector2 = hud.call(&"badge_motion_offset")
	u.check(paused_offset.distance_to(offset_before) <= 0.001, "paused HUD stops badge motion")
	u.check(is_equal_approx(float(hud.get("_glow_t")), glow_before), "paused HUD stops its gameplay pulse timer")
	paused = false
	await u.frames(2)

	# Restore a neutral state for later checks in the same process.
	player.set("alive", true)
	player.set("health", 100.0)
	player.set("overclock", 0.0)
	player.emit_signal(&"health_changed", 100.0, 100.0)
	await u.frames(60)
	u.check(hud.call(&"current_expression") == &"idle", "portrait returns to idle after the state check")
	u.finish("M1_UI_MOTION_RESULT")
