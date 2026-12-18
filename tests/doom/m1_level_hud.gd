extends SceneTree
## HUD per chapter and portrait states (AC-10 wiring, AC-V1): chapter 1 floating / chapter 2
## status bar with the same data (health %, ammo "17+1", score, floor, key slots); portrait priority
## dead > berserk > smirk > pain > hit > grit > idle (pure rules), plus live wiring: weapon pickup
## event -> smirk, overclock_started -> berserk, holding fire > 1.5 s -> grit, damage overlay tiers;
## a full overclock gauge makes the portrait glow and shows the hint once.
##   engine-cli check run --project <game> --script <game>/tests/doom/m1_level_hud.gd --label IMP-04 --headless

const Util = preload("res://tests/doom/check_util.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	# Pure expression rules first.
	var rules: Object = load("res://game/hud/portrait_state.gd").new()
	u.check(rules.call(&"expression", false, true) == &"dead", "dead beats everything")
	u.check(rules.call(&"expression", true, true) == &"berserk", "berserk beats smirk/pain/hit")
	rules.call(&"on_smirk")
	rules.call(&"on_damaged", 30.0)
	u.check(rules.call(&"expression", true, false) == &"smirk", "smirk beats pain")
	rules.set("smirk_left", 0.0)
	u.check(rules.call(&"expression", true, false) == &"pain", "pain (>= 25 damage) beats hit")
	rules.set("pain_left", 0.0)
	u.check(rules.call(&"expression", true, false) == &"hit", "hit beats grit")
	rules.set("hit_left", 0.0)
	rules.call(&"update", 1.6, true)
	u.check(rules.call(&"expression", true, false) == &"grit", "firing over 1.5 s -> grit")
	var levels := [[95.0, 0], [70.0, 1], [50.0, 2], [30.0, 3], [10.0, 4]]
	var tiers_ok := true
	for pair in levels:
		if int(load("res://game/hud/portrait_state.gd").call(&"damage_level", pair[0])) != int(pair[1]):
			tiers_ok = false
	u.check(tiers_ok, "damage overlay tiers 80+/60+/40+/20+/<20 map to 0..4")

	await u.enter_main(true, &"root")
	var game: Node = u.game_root()
	var hud: Control = game.get_node("HudLayer/Hud")
	var player: Node3D = game.get("player")
	await u.frames(3)
	u.check(hud.call(&"layout_name") == "floating" and not (hud.get_node("%StatusBar") as Control).visible, "chapter 1: floating HUD, no status bar")
	u.check((hud.get_node("%FloatingHud") as Control).visible, "chapter 1: floating HUD group visible")
	u.check((hud.get_node("%ReadoutBar") as Control).visible and (hud.get_node("%Utility") as Control).visible and (hud.get_node("%WeaponList") as Control).visible, "chapter 1: readout bar, battery/cooldowns and weapon list visible")
	# Keys light their slots.
	u.check(not bool(hud.call(&"key_slot_lit", &"red")), "red key slot dark before pickup")
	root.get_node("GameState").call(&"give_key", &"red")
	await u.frames(2)
	u.check(bool(hud.call(&"key_slot_lit", &"red")), "red key slot lights after pickup (chapter 1)")
	# Live portrait wiring.
	var portrait := hud.get_node("%PortraitImage") as TextureRect
	var bus: Node = root.get_node("CombatEvents")
	bus.pickup_collected.emit(&"weapon_ak74n", 1)
	await u.frames(3)
	u.check(portrait.texture.resource_path.ends_with("smirk.png"), "weapon pickup event -> smirk portrait")
	await u.frames(90)
	bus.overclock_started.emit()
	await u.frames(3)
	u.check(portrait.texture.resource_path.ends_with("berserk.png"), "overclock_started -> berserk portrait")
	bus.overclock_ended.emit()
	await u.frames(3)
	u.check(not portrait.texture.resource_path.ends_with("berserk.png"), "overclock_ended -> leaves berserk")
	player.call(&"set_input_owner", &"script")
	var intent: Object = player.get("intent")
	intent.set(&"fire", true)
	await u.frames(100)
	u.check(portrait.texture.resource_path.ends_with("grit.png"), "holding fire for 1.5 s+ -> grit portrait")
	intent.set(&"fire", false)
	# Overclock full -> glow + one-time hint.
	var notices: Array = []
	root.get_node("GameState").notice.connect(func(k: StringName, _t: String) -> void: notices.append(k))
	player.set("overclock", float((player.get("balance") as Resource).get("overclock_max")))
	await u.frames(4)
	u.check(bool(hud.call(&"overclock_ready")), "full gauge reads as overclock ready")
	var glow: Control = hud.get_node("%Glow")
	u.check(glow.visible and glow.modulate.a > 0.0, "portrait frame glow turns on when overclock is ready")
	u.check(notices.count(&"hint.overclock") == 1, "overclock hint shows once")
	u.data["start_overclock_available"] = player.has_method(&"start_overclock")
	# Tapping the ID card is still the overclock entry.
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var card_center: Vector2 = root.get_final_transform() * (hud.get_node("%PortraitPanel") as Control).get_global_rect().get_center()
	var tap := InputEventScreenTouch.new()
	tap.index = 0
	tap.position = card_center
	tap.pressed = true
	Input.parse_input_event(tap)
	await u.frames(2)
	tap = InputEventScreenTouch.new()
	tap.index = 0
	tap.position = card_center
	tap.pressed = false
	Input.parse_input_event(tap)
	await u.frames(2)
	u.check(bool(player.call(&"overclock_active")), "tapping the badge starts overclock")
	player.call(&"_update_overclock", 999.0)
	await u.frames(2)
	player.set("overclock", 0.0)

	# Chapter 2: status bar with the same data.
	game.call(&"start_level", load("res://game/levels/C2M1.tscn"))
	await u.frames(5)
	u.check(hud.call(&"layout_name") == "status_bar" and (hud.get_node("%StatusBar") as Control).visible, "chapter 2: status bar HUD")
	u.check(not (hud.get_node("%FloatingHud") as Control).visible, "chapter 2: floating HUD hidden")
	u.check((hud.get_node("%BarBadge") as Node).get_parent() == hud.get_node("%PortraitSlot"), "chapter 2: badge sits centred in the status bar")
	u.check((hud.get_node("%BarPortraitPanel") as Node).get_parent() == hud.get_node("%BarBadge"), "chapter 2: badge card is part of the status-bar badge")
	var bar_list: Control = hud.get_node("%BarWeaponList")
	u.check(String(bar_list.call(&"row_text", 0)) == "17" and String(bar_list.call(&"row_chamber_text", 0)) == "+1", "status bar weapon list shows 17 +1")
	u.check((hud.get_node("%BarHealthValue") as Label).text == "100", "status bar health shows 100")
	u.check((hud.get_node("%FloorValue") as Label).text == "2", "status bar floor shows 2")
	player.call(&"take_damage", 36.0, player.global_position + Vector3(1, 0, 0), &"scroller")
	await u.frames(3)
	u.check((hud.get_node("%BarHealthValue") as Label).text == "64", "status bar health follows damage (64)")
	u.check(not bool(hud.call(&"key_slot_lit", &"blue")), "keys reset on a new level (blue dark)")
	root.get_node("GameState").call(&"give_key", &"blue")
	await u.frames(2)
	u.check(bool(hud.call(&"key_slot_lit", &"blue")), "blue key slot lights in the status bar")
	root.get_node("GameState").call(&"add_score", 250)
	await u.frames(2)
	u.check((hud.get_node("%ScoreValue") as Label).text == "250", "status bar score follows GameState.score")
	# Back to chapter 1 restores the floating layout.
	game.call(&"start_level", load("res://game/levels/C1M1.tscn"))
	await u.frames(5)
	u.check(hud.call(&"layout_name") == "floating" and (hud.get_node("%PortraitPanel") as Node).get_parent() == hud.get_node("FloatingHud/Badge"), "chapter 1 again: floating layout and badge restored")
	u.finish("M1_LEVEL_HUD_RESULT")
