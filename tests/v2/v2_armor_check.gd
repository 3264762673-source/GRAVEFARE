extends SceneTree
## D40-ARMOR / D40-AC-10 (docs/design_v2.md §18.2, docs/execution/D40-ARMOR.md), rendered, from the
## real entry scene: power-armour stages Mk.I–Mk.V, unlock on a campaign win (saved), the stage
## values actually used by defence / mission code, the one-time upgrade card and teaching hint,
## the HUD stage badge, Mk.V zeal (gain, X start, 8 s effects, clear), classic X = overclock, old
## settings files (missing keys = 1, other keys kept) and the five-mission campaign table.
## Settings: the game's GameSettings is pointed at user://d40_armor_fixture/ for the whole run and
## re-read from the real file at the end without saving, so the real settings file is never written.
##   engine-cli check run --project <game> --script <game>/tests/v2/v2_armor_check.gd \
##       --label D40-ARM-check
## Prints V2_ARMOR_RESULT checks=N failures=M.

const Util = preload("res://tests/doom/check_util.gd")
const SettingsScript := preload("res://game/hud/game_settings.gd")
const DRILL_XENO := "res://game/v2/training/TrainingXeno.tscn"
const FIXTURE_DIR := "user://d40_armor_fixture"
## Expected stage values (design §18.2): max armour, melee kill armour, parry armour, block
## multiplier, dodge distance, dodge cooldown, perfect-dodge melee multiplier, zeal.
const EXPECT := {
	1: [100.0, 6.0, 15.0, 0.2, 4.0, 0.6, 1.0, false],
	2: [100.0, 6.0, 30.0, 0.15, 4.0, 0.6, 1.0, false],
	3: [150.0, 10.0, 30.0, 0.15, 4.0, 0.6, 1.0, false],
	4: [150.0, 10.0, 30.0, 0.15, 6.0, 0.4, 2.0, false],
	5: [150.0, 10.0, 30.0, 0.15, 6.0, 0.4, 2.0, true],
}

var u: Util
var game: Node
var menus: Node
var settings: Node
var player: CharacterBody3D
var intent: Object
var tiers: Resource
var notices: Array = []
var hits: Array = []
var home := Vector3(30, 0.05, 40.5)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	await u.enter_main(false)
	game = u.game_root()
	menus = game.get_node("MenuLayer/Menus")
	settings = game.get_node("GameSettings")
	player = game.get("player")
	intent = player.get("intent")
	tiers = game.get("armor_tiers")
	var bus: Node = root.get_node("/root/CombatEvents")
	bus.connect(
			&"hit_landed",
			func(info: Object) -> void: hits.append([info.get("target"), float(info.get("damage"))])
	)
	root.get_node("/root/GameState").connect(
			&"notice",
			func(key: StringName, text: String) -> void: notices.append([key, text])
	)
	DirAccess.make_dir_recursive_absolute(FIXTURE_DIR)
	_old_settings_check()
	_isolate_settings()
	game.set("v2_intro_enabled", false)
	await _campaign_table_check()
	await _first_mission()
	await _stage_values()
	await _win_unlocks()
	await _upgrade_card()
	await _top_stage()
	await _zeal()
	await _classic_x()
	_restore_settings()
	u.finish("V2_ARMOR_RESULT")


# ---------- settings ----------


func _old_settings_check() -> void:
	var old_path := FIXTURE_DIR.path_join("old.cfg")
	var old := ConfigFile.new()
	old.set_value("meta", "version", 1)
	old.set_value("audio", "Master", 0.35)
	old.set_value("input", "mouse_sensitivity", 1.7)
	old.set_value("progress", "training_done", true)
	old.set_value("progress", "campaign_unlocked", 3)
	old.set_value("progress", "campaign_best", { "v2_hall": 210.0 })
	old.set_value("custom", "keep", "yes")
	old.save(old_path)
	var gs: Node = SettingsScript.new()
	gs.set("path", old_path)
	root.add_child(gs)
	u.check(
			int(gs.get("armor_tier")) == 1 and int(gs.get("armor_tier_seen")) == 1,
			"old file: missing armor_tier / armor_tier_seen read 1"
	)
	u.check(int(gs.get("campaign_unlocked")) == 3, "old file: campaign_unlocked 3 stays valid")
	u.check(bool(gs.call(&"unlock_armor_tier", 3)), "unlock_armor_tier raises 1 -> 3")
	u.check(not bool(gs.call(&"unlock_armor_tier", 2)), "unlock_armor_tier never lowers")
	gs.call(&"mark_armor_tier_seen", 2)
	var saved := ConfigFile.new()
	saved.load(old_path)
	u.check(
			int(saved.get_value("progress", "armor_tier", 0)) == 3
			and int(saved.get_value("progress", "armor_tier_seen", 0)) == 2,
			"saved: armor_tier 3, armor_tier_seen 2"
	)
	u.check(
			String(saved.get_value("custom", "keep", "")) == "yes"
			and is_equal_approx(float(saved.get_value("audio", "Master", 0.0)), 0.35)
			and is_equal_approx(float(saved.get_value("input", "mouse_sensitivity", 0.0)), 1.7)
			and int(saved.get_value("progress", "campaign_unlocked", 0)) == 3
			and bool(saved.get_value("progress", "training_done", false))
			and is_equal_approx(
					float(
							(
									saved.get_value("progress", "campaign_best", {}) as Dictionary
							).get("v2_hall", 0.0)
					),
					210.0
			)
			and int(saved.get_value("meta", "version", 0)) == 1,
			"saved: other keys, unknown section and VERSION 1 kept"
	)
	gs.call(&"set_value", &"armor_tier", 9)
	u.check(int(gs.get("armor_tier")) == 5, "armor_tier clamps to 5")
	gs.call(&"set_value", &"campaign_unlocked", 5)
	u.check(int(gs.get("campaign_unlocked")) == 5, "campaign_unlocked accepts 5")
	gs.queue_free()


func _isolate_settings() -> void:
	var fresh_path := FIXTURE_DIR.path_join("play.cfg")
	var fresh := ConfigFile.new()
	fresh.set_value("meta", "version", 1)
	fresh.set_value("progress", "training_done", true)
	fresh.save(fresh_path)
	settings.set("path", fresh_path)
	settings.call(&"load_settings")
	u.check(
			int(settings.get("armor_tier")) == 1 and int(settings.get("campaign_unlocked")) == 1,
			"isolated settings: fresh progress (tier 1, mission 1)"
	)


func _restore_settings() -> void:
	settings.set("path", String(SettingsScript.PATH))
	settings.call(&"load_settings")


func _saved() -> ConfigFile:
	var f := ConfigFile.new()
	f.load(String(settings.get("path")))
	return f


# ---------- campaign table ----------


func _campaign_table_check() -> void:
	var campaign: Resource = game.get("campaign")
	u.check(int(campaign.call(&"count")) == 5, "campaign has 5 missions")
	var m4: Resource = campaign.call(&"mission", 3)
	var m5: Resource = campaign.call(&"mission", 4)
	u.check(
			m4.get("id") == &"v2_foundry"
			and String(m4.get("scene_path")) == "res://game/v2/foundry/V2Foundry.tscn"
			and String(m4.call(&"display_name")) == "熔炉圣殿",
			"M4 v2_foundry 熔炉圣殿"
	)
	u.check(
			m5.get("id") == &"v2_spire"
			and String(m5.get("scene_path")) == "res://game/v2/spire/V2Spire.tscn"
			and String(m5.call(&"display_name")) == "异巢尖塔"
			and is_equal_approx(float(m5.get("par_time")), 600.0),
			"M5 v2_spire 异巢尖塔 par 600"
	)
	var furthest := -1
	for i in 5:
		if bool(campaign.call(&"available", i)):
			furthest = i
	u.check(
			int(campaign.call(&"continue_index", 5)) == furthest,
			"continue (5 unlocked) = furthest existing mission %d" % furthest
	)
	settings.call(&"set_value", &"campaign_unlocked", 5)
	game.call(&"open_main_menu")
	await _frames(3)
	var page: Control = menus.call(&"mission_select")
	for i in [3, 4]:
		var exists := bool(campaign.call(&"available", i))
		var row: Button = page.call(&"mission_button", i)
		u.check(
				row != null
				and row.get_parent().visible
				and (exists or (row.disabled and String(page.call(&"info_text", i)) == "制作中")),
				"mission select row %d: %s" % [i + 1, "playable" if exists else "制作中, disabled"]
		)
	var summary: Dictionary = game.call(&"campaign_summary")
	u.check(
			(summary.get("rows", []) as Array).size() == 5,
			"campaign-complete table lists 5 missions"
	)
	settings.call(&"set_value", &"campaign_unlocked", 1)


# ---------- M1 at Mk.I ----------


func _first_mission() -> void:
	game.call(&"start_campaign_mission", 0)
	await _frames(4)
	_clear_enemies()
	player.call(&"set_input_owner", &"script")
	u.check(
			int(player.get("armor_tier")) == 1 and int(game.call(&"current_armor_tier")) == 1,
			"fresh M1 plays Mk.I"
	)
	u.check(is_equal_approx(float(player.get("max_armor")), 100.0), "Mk.I armour 100")
	var badge: Control = (game.get("v2_hud") as Node).call(&"armor_tier_badge")
	await _frames(2)
	u.check(String(badge.call(&"numeral_text")) == "I", "badge shows I")
	var track: Control = badge.get_parent().get_child(badge.get_index() + 1) as Control
	u.check(
			badge.is_visible_in_tree()
			and badge.get_global_rect().end.x <= track.get_global_rect().position.x + 0.5
			and absf(
					badge.get_global_rect().get_center().y - track.get_global_rect().get_center().y
			)
			< 3.0,
			"badge sits left of the armour bar"
	)
	await _wait(3.2)
	var card: Control = game.call(&"armor_upgrade_card")
	u.check(not bool(card.call(&"showing")), "no upgrade card at Mk.I")
	var zeal_bar: Control = (game.get("v2_hud") as Node).call(&"zeal_bar")
	u.check(not zeal_bar.visible, "no zeal gauge below Mk.V")
	u.data["shot_badge_1"] = await u.screenshot("d40_armor_badge_I")


# ---------- every stage's values in use ----------


func _stage_values() -> void:
	var mission: Node = (game.get("level") as Node).get_node("Mission")
	var enemies: Node = (game.get("level") as Node).get_node("Enemies")
	var dummy := Node3D.new()
	dummy.name = "ArmorProbe"
	enemies.add_child(dummy)
	dummy.global_position = home + Vector3(0, 0, -1.5)
	for t in [1, 2, 3, 4, 5]:
		var e: Array = EXPECT[t]
		player.call(&"apply_armor_tier", t, tiers)
		_place()
		await _frames(2)
		u.check(
				is_equal_approx(float(player.get("max_armor")), e[0])
				and is_equal_approx(float(player.get("armor")), e[0]),
				"Mk.%d: armour capacity %d, filled" % [t, int(e[0])]
		)
		# Melee kill armour through the M1 mission's kill handler.
		player.set(&"armor", 20.0)
		var info: Object = load("res://game/core/hit_info.gd").new()
		info.set("is_melee", true)
		info.set("weapon_id", &"chainsword")
		info.set("killed", true)
		root.get_node("/root/CombatEvents").emit_signal(&"enemy_killed", dummy, info)
		u.check(
				is_equal_approx(float(player.get("armor")), 20.0 + e[1]),
				"Mk.%d: M1 melee kill +%d armour (%.1f)"
				% [t, int(e[1]), float(player.get("armor")) - 20.0]
		)
		# Perfect parry armour.
		await _release_block()
		player.set(&"armor", 20.0)
		intent.set(&"block", true)
		await u.frames(2)
		var r := String(player.call(&"resolve_enemy_attack", dummy, 20.0, &"parry", &"xeno"))
		u.check(
				r == "parried"
				and is_equal_approx(float(player.get("armor")), minf(e[0], 20.0 + e[2])),
				"Mk.%d: parry +%d armour (%s, %.1f)"
				% [t, int(e[2]), r, float(player.get("armor")) - 20.0]
		)
		await _settle()
		# Block multiplier (hold past the parry window).
		await u.frames(30)
		player.set(&"armor", 50.0)
		player.set(&"health", 100.0)
		var pool := _pool()
		r = String(player.call(&"resolve_enemy_attack", dummy, 20.0, &"normal", &"xeno"))
		u.check(
				r == "blocked" and absf(pool - _pool() - 20.0 * e[3]) < 0.01,
				"Mk.%d: block lets %.0f%% through (%s, %.2f)" % [t, e[3] * 100.0, r, pool - _pool()]
		)
		await _release_block()
		# Dodge distance and cooldown.
		_place()
		await u.frames(2)
		var start := player.global_position
		intent.set(&"dodge", true)
		await u.frames(40)
		var moved := Vector2(
				player.global_position.x - start.x,
				player.global_position.z - start.z
		).length()
		u.check(absf(moved - e[4]) < 0.6, "Mk.%d: dodge travels %.1f m (%.2f)" % [t, e[4], moved])
		u.check(
				is_equal_approx(float(player.get("_dodge_cooldown_total")), e[5]),
				"Mk.%d: dodge cooldown %.1f s" % [t, e[5]]
		)
		u.check(
				is_equal_approx(float(player.get("perfect_dodge_melee_mult")), e[6])
				and bool(player.get("zeal_enabled")) == e[7],
				"Mk.%d: perfect-dodge melee x%.0f, zeal %s" % [t, e[6], str(e[7])]
		)
		await u.frames(30)
	await _perfect_dodge_melee(dummy)
	dummy.queue_free()
	player.call(&"apply_armor_tier", 1, tiers)
	await _frames(2)
	u.check(mission.get("phase") != &"idle", "M1 mission running during the stage checks")


## Mk.IV: after a perfect dodge the next melee swing deals x2; the swing after it is normal; Mk.III
## gets no bonus.
func _perfect_dodge_melee(dummy: Node3D) -> void:
	var damages: Array[float] = []
	for t in [4, 4, 3]:
		player.call(&"apply_armor_tier", t, tiers)
		_place()
		await u.frames(2)
		if damages.size() != 1:
			intent.set(&"dodge", true)
			await u.frames(3)
			var r := String(player.call(&"resolve_enemy_attack", dummy, 10.0, &"normal", &"xeno"))
			u.check(r == "perfect_dodge", "Mk.%d: early dodge is a perfect dodge (%s)" % [t, r])
			u.check(
					(float(player.get("melee_bonus_left")) > 1.0) == (t == 4),
					"Mk.%d: melee bonus window %s" % [t, "open" if t == 4 else "closed"]
			)
			await _settle(30)
		var x: Node3D = (load(DRILL_XENO) as PackedScene).instantiate()
		x.set(&"stationary", true)
		(game.get("level") as Node).get_node("Enemies").add_child(x)
		x.global_position = player.global_position + Vector3(0, 0, -1.4)
		await u.frames(2)
		hits.clear()
		(player.get("weapons") as Node).call(&"start_swing", game.get("v2_chainsword"))
		await u.frames(50)
		var dealt := 0.0
		for h in hits:
			if h[0] == x:
				dealt = maxf(dealt, float(h[1]))
		damages.append(dealt)
		if is_instance_valid(x):
			x.queue_free()
		await u.frames(10)
	u.data["perfect_dodge_melee"] = damages
	u.check(
			damages[0] > 0.0 and absf(damages[0] - 2.0 * damages[1]) < 0.01,
			"Mk.IV: melee after a perfect dodge x2 (%.1f vs %.1f)" % [damages[0], damages[1]]
	)
	u.check(
			damages[2] > 0.0 and absf(damages[2] - damages[1]) < 0.01,
			"Mk.III: no perfect-dodge melee bonus (%.1f)" % damages[2]
	)


# ---------- win -> unlock ----------


func _win_unlocks() -> void:
	var mission: Node = (game.get("level") as Node).get_node("Mission")
	mission.emit_signal(&"completed", _stats())
	await _frames(3)
	u.check(int(settings.get("armor_tier")) == 2, "M1 win: armor_tier 2")
	var f := _saved()
	u.check(
			int(f.get_value("progress", "armor_tier", 0)) == 2
			and int(f.get_value("progress", "campaign_unlocked", 0)) == 2,
			"M1 win written: armor_tier 2 with campaign_unlocked 2"
	)
	var text := String(menus.call(&"v2_end_text"))
	u.check(text.contains("解锁：甲阶 II 招架回甲"), "result screen: 解锁：甲阶 II 招架回甲")
	u.data["shot_result"] = await u.screenshot("d40_armor_result_unlock")


# ---------- upgrade card once ----------


func _upgrade_card() -> void:
	notices.clear()
	game.call(&"start_campaign_mission", 0)
	await _frames(4)
	_clear_enemies()
	player.call(&"set_input_owner", &"script")
	u.check(int(player.get("armor_tier")) == 2, "replaying M1 uses the highest stage Mk.II")
	u.check(
			is_equal_approx(float(player.get("parry_armor")), 30.0),
			"replay: Mk.II parry armour 30"
	)
	var card: Control = game.call(&"armor_upgrade_card")
	await _wait(1.0)
	u.check(not bool(card.call(&"showing")), "upgrade card waits for the title card")
	await _wait(1.6)
	u.check(bool(card.call(&"showing")), "upgrade card shows after the title card")
	u.check(
			String(card.call(&"heading_text")) == "护甲升级：甲阶 II 招架回甲",
			"card heading (%s)" % String(card.call(&"heading_text"))
	)
	u.check(
			int(settings.get("armor_tier_seen")) == 2
			and int(_saved().get_value("progress", "armor_tier_seen", 0)) == 2,
			"armor_tier_seen 2 saved"
	)
	u.check(
			card.mouse_filter == Control.MOUSE_FILTER_IGNORE,
			"card ignores the mouse (does not block input)"
	)
	u.data["shot_card"] = await u.screenshot("d40_armor_upgrade_card")
	_key(KEY_W)
	await _wait(0.6)
	u.check(not bool(card.call(&"showing")), "any key closes the card")
	# Teaching hint: the first blue telegraph after the card.
	var bus: Node = root.get_node("/root/CombatEvents")
	bus.emit_signal(&"enemy_cue", player, &"telegraph_parry")
	bus.emit_signal(&"enemy_cue", player, &"telegraph_parry")
	var teach := notices.filter(func(n: Array) -> bool: return String(n[1]).begins_with("甲阶 II"))
	u.check(
			teach.size() == 1,
			"Mk.II teaching hint once on the first blue telegraph (%d)" % teach.size()
	)
	# Again: no card.
	game.call(&"start_campaign_mission", 0)
	await _frames(4)
	_clear_enemies()
	await _wait(3.0)
	u.check(
			not bool((game.call(&"armor_upgrade_card") as Control).call(&"showing")),
			"card not shown again for a seen stage"
	)
	# A win that does not raise the stage has no unlock line.
	((game.get("level") as Node).get_node("Mission")).emit_signal(&"completed", _stats())
	await _frames(3)
	u.check(
			not String(menus.call(&"v2_end_text")).contains("解锁："),
			"no unlock line when the stage does not rise"
	)
	u.check(int(settings.get("armor_tier")) == 2, "armor_tier stays 2")


# ---------- Mk.III / Mk.V badge ----------


func _top_stage() -> void:
	var badge: Control = (game.get("v2_hud") as Node).call(&"armor_tier_badge")
	settings.call(&"set_value", &"armor_tier", 3)
	game.call(&"start_campaign_mission", 0)
	await _frames(4)
	_clear_enemies()
	await _frames(2)
	u.check(
			String(badge.call(&"numeral_text")) == "III"
			and is_equal_approx(float(player.get("max_armor")), 150.0),
			"Mk.III: badge III, armour 150"
	)
	u.data["shot_badge_3"] = await u.screenshot("d40_armor_badge_III")
	settings.call(&"set_value", &"armor_tier", 5)
	game.call(&"start_campaign_mission", 0)
	await _frames(4)
	_clear_enemies()
	player.call(&"set_input_owner", &"script")
	await _frames(2)
	u.check(
			String(badge.call(&"numeral_text")) == "V"
			and int(game.call(&"current_armor_tier")) == 5,
			"Mk.V: badge V"
	)
	var zeal_bar: Control = (game.get("v2_hud") as Node).call(&"zeal_bar")
	u.check(zeal_bar.is_visible_in_tree(), "Mk.V: zeal gauge visible")
	var track: Control = badge.get_parent().get_child(badge.get_index() + 1) as Control
	u.check(
			zeal_bar.get_global_rect().position.y >= track.get_global_rect().end.y - 0.5,
			"zeal gauge sits under the armour bar"
	)
	await _wait(2.6)
	var card: Control = game.call(&"armor_upgrade_card")
	u.check(
			bool(card.call(&"showing"))
			and String(card.call(&"heading_text")).contains("甲阶 V 战意涌流"),
			"Mk.V card shows"
	)
	u.data["shot_badge_5"] = await u.screenshot("d40_armor_badge_V_card")
	await _wait(2.0)


# ---------- Mk.V zeal ----------


func _zeal() -> void:
	var enemies: Node = (game.get("level") as Node).get_node("Enemies")
	var dummy := Node3D.new()
	enemies.add_child(dummy)
	_place()
	dummy.global_position = home + Vector3(0, 0, -1.5)
	await u.frames(2)
	# Below Mk.V nothing builds.
	player.call(&"apply_armor_tier", 4, tiers)
	await _release_block()
	intent.set(&"block", true)
	await u.frames(2)
	player.call(&"resolve_enemy_attack", dummy, 10.0, &"parry", &"xeno")
	u.check(is_equal_approx(float(player.get("zeal")), 0.0), "Mk.IV: a parry builds no zeal")
	await _settle()
	player.call(&"apply_armor_tier", 5, tiers)
	await _release_block()
	intent.set(&"block", true)
	await u.frames(2)
	player.call(&"resolve_enemy_attack", dummy, 10.0, &"parry", &"xeno")
	u.check(
			is_equal_approx(float(player.get("zeal")), 20.0),
			"Mk.V: perfect parry +20 zeal (%.0f)" % float(player.get("zeal"))
	)
	await _settle()
	await _release_block()
	var info: Object = load("res://game/core/hit_info.gd").new()
	info.set("killed", true)
	info.set("is_melee", true)
	info.set("weapon_id", &"chainsword")
	info.set("distance", 99.0)
	player.call(&"on_hit_dealt", info, true)
	u.check(
			is_equal_approx(float(player.get("zeal")), 60.0),
			"execution +40 zeal (%.0f)" % float(player.get("zeal"))
	)
	player.call(&"on_hit_dealt", info, false)
	u.check(
			is_equal_approx(float(player.get("zeal")), 65.0),
			"melee kill +5 zeal (%.0f)" % float(player.get("zeal"))
	)
	player.call(&"add_zeal", 50.0)
	u.check(is_equal_approx(float(player.get("zeal")), 100.0), "zeal caps at 100")
	var zeal_bar: Control = (game.get("v2_hud") as Node).call(&"zeal_bar")
	await _frames(3)
	u.check(
			bool(zeal_bar.call(&"is_full_pulse"))
			and String(zeal_bar.call(&"caption_text")) == "X 战意",
			"full gauge pulses with X 战意"
	)
	u.data["shot_zeal_full"] = await u.screenshot("d40_armor_zeal_full")
	# X (real key through DesktopInput) starts it; overclock stays off in V2.
	player.call(&"set_input_owner", &"desktop")
	player.set(&"overclock", 999.0)
	_key(KEY_X)
	await u.frames(3)
	u.check(
			bool(player.get("zeal_active")) and not bool(player.get("overclock_on")),
			"V2: X starts zeal, never overclock"
	)
	player.call(&"set_input_owner", &"script")
	u.check(is_equal_approx(float(player.call(&"damage_multiplier")), 1.5), "zeal: damage x1.5")
	player.set(&"armor", 50.0)
	player.call(&"take_damage", 20.0, dummy.global_position, &"xeno")
	u.check(
			is_equal_approx(float(player.get("armor")), 40.0),
			"zeal: damage taken x0.5 (%.1f)" % (50.0 - float(player.get("armor")))
	)
	await u.frames(60)
	u.check(
			absf(float(player.get("armor")) - 45.0) < 0.3,
			"zeal: armour +5 per second (%.2f)" % float(player.get("armor"))
	)
	u.check(
			absf(float(player.get("zeal_left")) - 6.95) < 0.15,
			"zeal lasts 8 s (%.2f left after ~1 s)" % float(player.get("zeal_left"))
	)
	await u.frames(430)
	u.check(
			not bool(player.get("zeal_active")) and is_equal_approx(float(player.get("zeal")), 0.0),
			"zeal ends after 8 s and clears the gauge"
	)
	u.check(is_equal_approx(float(player.call(&"damage_multiplier")), 1.0), "after zeal: damage x1")
	await _frames(2)
	u.check(String(zeal_bar.call(&"caption_text")) == "", "gauge caption hidden after zeal")
	dummy.queue_free()


func _classic_x() -> void:
	# Classic rules (overclock on): X opens overclock even with a full zeal gauge; no zeal starts.
	player.call(&"apply_armor_tier", 5, tiers)
	player.call(&"add_zeal", 100.0)
	player.set(&"overclock_enabled", true)
	var balance: Resource = player.get("balance")
	player.set(&"overclock", float(balance.get("overclock_max")))
	player.call(&"set_input_owner", &"desktop")
	_key(KEY_X)
	await u.frames(3)
	u.check(
			bool(player.get("overclock_on")) and not bool(player.get("zeal_active")),
			"classic: X is overclock, not zeal"
	)
	player.call(&"set_input_owner", &"script")
	player.call(&"respawn", player.global_transform)
	player.set(&"overclock_enabled", false)
	# Classic level setup turns the stages off.
	player.call(&"apply_armor_tier", 1, null)
	u.check(
			not bool(player.get("zeal_enabled")) and int(player.get("armor_tier")) == 1,
			"classic setup: Mk.I, no zeal"
	)
	await u.frames(2)


# ---------- helpers ----------


func _place() -> void:
	player.global_position = home
	player.rotation.y = 0.0
	player.set(&"velocity", Vector3.ZERO)
	player.set(&"health", 100.0)
	player.set(&"invulnerable", false)
	intent.call(&"clear")


func _clear_enemies() -> void:
	var level: Node = game.get("level")
	for node in level.get_node("Enemies").get_children():
		node.queue_free()


func _release_block() -> void:
	intent.set(&"block", false)
	await u.frames(24)


func _settle(extra: int = 4) -> void:
	var guard := 0
	while Engine.time_scale < 0.999 and guard < 300:
		await u.frames(1)
		guard += 1
	await u.frames(extra)


func _pool() -> float:
	return float(player.get("armor")) + float(player.get("health"))


func _stats() -> Dictionary:
	return {
		"time": 200.0,
		"kills": 30,
		"melee_kills": 10,
		"damage_taken": 150.0,
		"armor_gained": 40.0,
		"peak_alive": 9,
		"seed": 37,
	}


func _key(physical: Key) -> void:
	for pressed in [true, false]:
		var ev := InputEventKey.new()
		ev.physical_keycode = physical
		ev.pressed = pressed
		Input.parse_input_event(ev)
		await process_frame


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _wait(seconds: float) -> void:
	await create_timer(seconds, true, false, true).timeout
