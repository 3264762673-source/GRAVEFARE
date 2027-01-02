extends SceneTree
## HUD v2 data contract (design.md HUD 与特效 v2, AC-03/AC-10/AC-V1):
## readout matches health/overclock, weapon list shows magazine "+1"/reserve and "∞" during
## overclock, push notices queue and carry a type, hit markers appear/disappear and follow
## weak-point/kill rules, the voice subtitle binds a line_started node and fades, and the camera
## roll is off at zero camera strength. Also checks the chapter-2 status-bar variants.
##   engine-cli check run --project <game> --script <game>/tests/doom/m1_hud_v2.gd --label IMP-06 --headless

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
	var hints: Node = game.get_node_or_null("TutorialHints")
	if hints != null:
		hints.process_mode = Node.PROCESS_MODE_DISABLED
	for e in level.call(&"members", &"enemy"):
		(e as Node3D).process_mode = Node.PROCESS_MODE_DISABLED
	await u.frames(3)

	var badge_label := hud.get_node("%BadgeBandLabel") as Label
	var bar_badge_label := hud.get_node("%BarBadgeBandLabel") as Label
	var root_badge := GameText.text("hud.badge.root", "ROOT ACCESS")
	var sudo_badge := GameText.text("hud.badge.sudo", "SUDO ACCESS")
	u.check(badge_label.text == root_badge, "chapter 1 badge band shows localized Root access")
	root.get_node("GameState").call(&"set_protagonist", &"sudo")
	await u.frames(2)
	u.check(badge_label.text == sudo_badge, "badge band follows the chosen protagonist")
	u.check(bar_badge_label.text == sudo_badge, "chapter 2 badge band follows the protagonist")

	var list: Control = hud.get_node("%WeaponList")
	u.check(int(list.call(&"row_count")) == 3, "weapon list has pistol/rifle/shotgun rows")
	player.call(&"set_input_owner", &"script")
	player.get("intent").set(&"aim", true)
	await u.frames(3)
	u.check(hud.call(&"current_expression") == &"focus", "aiming drives the D-15 focus portrait")
	player.get("intent").set(&"aim", false)
	await u.frames(2)
	u.check(bool(list.call(&"row_owned", 0)) and not bool(list.call(&"row_owned", 1)) and not bool(list.call(&"row_owned", 2)), "only the starting Glock row is owned")
	u.check(String(list.call(&"row_text", 0)) == "17" and String(list.call(&"row_chamber_text", 0)) == "+1", "weapon list shows 17 +1")
	u.check(String(list.call(&"row_reserve_text", 0)) == "51", "current weapon row shows reserve ammunition")
	u.check(bool(list.call(&"row_highlighted", 0)) and not bool(list.call(&"row_highlighted", 1)), "held Glock row is highlighted")
	player.call(&"set_input_owner", &"script")
	player.get("intent").set(&"melee", true)
	weapons.set(&"kick_cooldown_left", 0.4)
	await u.frames(2)
	u.check(float(hud.get_node("%MeleeCooldown").call(&"cooldown_ratio")) > 0.2, "melee cooldown icon follows the swing timer")
	u.check(float(hud.get_node("%KickCooldown").call(&"cooldown_ratio")) > 0.4, "kick cooldown icon follows the kick timer")
	await u.frames(40)
	weapons.set(&"kick_cooldown_left", 0.0)
	await u.frames(1)

	player.call(&"take_damage", 36.0, player.global_position + Vector3(1, 0, 0), &"scroller")
	await u.frames(3)
	u.check((hud.get_node("%HealthValue") as Label).text == "64", "readout health follows damage (64)")
	u.check((hud.get_node("%BarHealthValue") as Label).text == "64", "status-bar health follows damage (64)")

	weapons.call(&"give_weapon", &"ak74n")
	await u.frames(2)
	u.check(bool(list.call(&"row_owned", 1)) and String(list.call(&"row_text", 1)) == "30", "giving the AK adds its bright row with 30 rounds")
	weapons.call(&"add_reserve", &"5.45x39", 30)
	weapons.call(&"select_slot", 4)
	await u.frames(3)
	u.check(bool(list.call(&"row_highlighted", 1)) and not bool(list.call(&"row_highlighted", 0)), "switching to the AK moves the highlight")
	u.check(String(list.call(&"row_reserve_text", 1)) == "30", "AK row shows its caliber reserve")
	u.check(float(list.call(&"switch_pulse_strength")) > 0.2, "weapon switch animates the new row")

	# Push card: all GameState notices use it, the first stays readable, the next queues.
	var card: PanelContainer = hud.get_node("%NotificationCard")
	var label: Label = card.get_node("Body/Text")
	var state := root.get_node("GameState")
	var red := GameText.text("v2.key.red", "red")
	var token_params := {"color": func() -> String: return GameText.text("v2.key.red", "red")}
	var token_text := GameText.text("key.collected", "", {"color": red})
	var secret_text := GameText.text("secret.found", "")
	state.call(&"notify", &"key.collected", "Got the {color} access token", token_params)
	await u.frames(2)
	u.check(card.visible and String(card.call(&"notice_type")) == "token", "token notice shows in the push card with a token icon type")
	u.check(not red.is_empty() and token_text.contains(red) and not token_text.contains("{color}")
			and label.is_visible_in_tree() and label.text == token_text
			and hud.current_notice() == token_text and card.current_key() == &"key.collected",
			"push card shows the localized token color and notice text")
	u.check(String(card.get_node("Body/IconBox/TypeIcon").get("kind")) == "token", "token notice draws the token glyph")
	state.call(&"notify", &"key.collected", "Got the {color} access token", token_params)
	await u.frames(2)
	u.check(int(card.call(&"queue_size")) == 0, "identical notice inside the repeat guard does not queue")
	state.call(&"notify", &"secret.found", "Secret found!", {})
	await u.frames(2)
	u.check(card.queue_size() == 1, "second notice queues behind the first")
	u.check(card.current_key() == &"key.collected" and label.text == token_text
			and hud.current_notice() == token_text, "queued notice does not replace the token early")
	await u.frames(125)
	u.check(card.queue_size() == 0 and card.current_key() == &"secret.found"
			and card.notice_type() == &"secret", "queued secret notice advances exactly once")
	u.check(not secret_text.is_empty() and label.is_visible_in_tree() and label.text == secret_text
			and hud.current_notice() == secret_text, "queued secret notice shows its localized text")
	u.check(String(card.get_node("Body/IconBox/TypeIcon").get("kind")) == "secret", "secret notice draws the secret glyph")
	await u.frames(125)
	u.check(not card.visible, "push card hides after its stay time")

	player.set("overclock", 62.0)
	await u.frames(2)
	u.check((hud.get_node("%OverclockValue") as Label).text == "62%", "readout overclock shows the gauge percentage")
	u.check(absf(float(hud.get_node("%Battery").call(&"fill_ratio")) - 0.62) < 0.02, "vertical battery fills to the gauge ratio")
	player.set("overclock", 100.0)
	await u.frames(3)
	u.check(bool(hud.call(&"overclock_ready")), "full gauge reads as overclock ready")
	u.check(bool(hud.get_node("%Battery").call(&"is_full")), "vertical battery reads full at 100%")
	var started := bool(player.call(&"start_overclock"))
	u.check(started, "overclock starts at a full gauge")
	await u.frames(3)
	var oc_text := (hud.get_node("%OverclockValue") as Label).text
	u.check(oc_text.ends_with("s") and not oc_text.ends_with("%"), "readout switches to the remaining seconds while overclock runs")
	u.check(bool(hud.get_node("%Battery").call(&"is_active")), "battery drains on the overclock timer")
	weapons.call(&"select_slot", 4)
	await u.frames(3)
	u.check(String(list.call(&"row_text", 1)) == "∞", "weapon list shows ∞ while overclock runs")
	player.call(&"_update_overclock", 999.0)
	await u.frames(3)
	u.check(not bool(player.call(&"overclock_active")), "overclock ends after the timer")
	u.check(String(list.call(&"row_text", 1)) != "∞", "∞ is replaced by finite rounds after overclock")

	# Hit marker: weak point uses the chapter accent, kill grows 1.4x, enemy hits are ignored.
	var marker: Control = hud.get_node("%HitMarker")
	var HitInfoScript: Script = load("res://game/core/hit_info.gd")
	var hit: Object = HitInfoScript.new()
	hit.set("attacker", player)
	hit.set("damage", 1.0)
	hit.set("tier", 2)
	hit.set("is_weakpoint", true)
	bus.emit_signal(&"hit_landed", hit)
	await u.frames(1)
	u.check(bool(marker.call(&"hit_visible")), "hit marker appears after a player hit")
	u.check(bool(marker.call(&"marker_is_weakpoint")), "weak-point hit marker knows it is a weak point")
	await u.frames(10)
	u.check(not bool(marker.call(&"hit_visible")), "hit marker disappears after 0.12 s")
	var kill: Object = HitInfoScript.new()
	kill.set("attacker", player)
	kill.set("tier", 3)
	kill.set("killed", true)
	bus.emit_signal(&"hit_landed", kill)
	await u.frames(1)
	u.check(is_equal_approx(float(marker.call(&"marker_scale")), 1.4), "kill marker grows 1.4x")
	await u.frames(10)
	var foreign: Object = HitInfoScript.new()
	foreign.set("attacker", null)
	foreign.set("damage", 1.0)
	foreign.set("tier", 2)
	bus.emit_signal(&"hit_landed", foreign)
	await u.frames(1)
	u.check(not bool(marker.call(&"hit_visible")), "enemy-caused hit events do not show the player hit marker")

	var subtitle := hud.get_node("%Subtitle") as Label
	var real_voice: Node = get_first_node_in_group(&"voice_player")
	if real_voice != null:
		real_voice.remove_from_group(&"voice_player")
	var voice: Node = load("res://tests/doom/fake_voice.gd").new()
	voice.name = "FakeVoice"
	game.add_child(voice)
	voice.add_to_group(&"voice_player")
	subtitle.call(&"find_voice")
	voice.emit_signal(&"line_started", &"root", &"test", "测试字幕")
	await u.frames(2)
	u.check(subtitle.visible and subtitle.text == "测试字幕", "voice line_started fills the subtitle")
	await u.frames(140)
	u.data["subtitle_alpha"] = subtitle.modulate.a
	u.data["subtitle_left"] = float(subtitle.get(&"_left"))
	u.data["subtitle_voice"] = bool(subtitle.call(&"has_voice"))
	u.check(not subtitle.visible, "subtitle fades out after about 2 s")
	voice.queue_free()
	if real_voice != null:
		real_voice.add_to_group(&"voice_player")

	# Camera roll: zero camera strength produces exactly zero; with strength it kicks and returns.
	var cam: Camera3D = player.get("camera")
	feedback.set(&"camera_strength", 0.0)
	bus.emit_signal(&"player_damaged", 30.0, Vector3.RIGHT, &"test")
	bus.emit_signal(&"explosion", player.global_position + Vector3(2, 0, 0), 4.0)
	var roll_hit: Object = HitInfoScript.new()
	roll_hit.set("attacker", player)
	roll_hit.set("tier", 4)
	bus.emit_signal(&"hit_landed", roll_hit)
	await u.frames(4)
	u.check(absf(float(cam.call(&"roll_degrees"))) < 0.01, "camera roll stays 0 at camera strength 0")
	feedback.set(&"camera_strength", 1.0)
	bus.emit_signal(&"explosion", player.global_position + Vector3(1, 0, 0), 4.0)
	await u.frames(2)
	u.check(absf(float(cam.call(&"roll_degrees"))) > 0.4, "explosion adds a short camera roll")
	await u.frames(150)
	u.check(absf(float(cam.call(&"roll_degrees"))) < 0.2, "camera roll springs back to level")

	# Chapter 2: same data in the status bar, 12-segment battery.
	game.call(&"start_level", load("res://game/levels/C2M1.tscn"))
	await u.frames(6)
	u.check(hud.call(&"layout_name") == "status_bar" and not bool((hud.get_node("%FloatingHud") as Control).visible), "chapter 2 shows the status bar only")
	var bar_list: Control = hud.get_node("%BarWeaponList")
	u.check(int(bar_list.call(&"row_count")) == 3 and String(bar_list.call(&"row_text", 0)) == "17", "chapter 2 weapon list mirrors the held weapon")
	player.set("overclock", 50.0)
	await u.frames(2)
	u.check(int(hud.get_node("%BarBattery").call(&"lit_segments")) == 6, "12-segment chapter 2 battery lights 6/12 at 50%")
	var notice_rect: Rect2 = card.get_global_rect()
	u.check(notice_rect.position.x > root.get_visible_rect().size.x * 0.5, "push card stays in the top-right")
	u.finish("M1_HUD_V2_RESULT")
