extends SceneTree
## IMP-09 rendered evidence: two chapters at opening, full battery, combat, overclock and low
## health, plus the status-bar variants. Run at 1280x720, 2560x1080 and 1024x768.
##   engine-cli check run --project <game> --script <game>/tests/doom/m1_ui_polish_look.gd --label IMP-09 [--resolution WxH]

const Util = preload("res://tests/doom/check_util.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	await u.enter_main(false)
	var game: Node = u.game_root()
	var menus: Node = game.get_node("MenuLayer/Menus")
	var bus: Node = root.get_node("CombatEvents")
	root.get_node("GameState").call(&"mark_hint", &"overclock")
	var HitInfoScript: Script = load("res://game/core/hit_info.gd")
	var shots: Array[String] = []

	menus.call(&"choose_and_start", &"root", "c1_m1")
	await u.frames(30)
	var hud: Control = game.get_node("HudLayer/Hud")
	var player: Node3D = game.get("player")
	var level: Node3D = game.get("level")
	for e in level.call(&"members", &"enemy"):
		(e as Node3D).process_mode = Node.PROCESS_MODE_DISABLED
	shots.append(await u.screenshot("c1_opening"))
	u.check(_hud_inside(hud, &"floating"), "chapter-1 HUD stays inside the window")
	u.check(not (hud.get_node("%Badge") as Control).get_global_rect().has_point(root.get_visible_rect().size * 0.5), "badge does not cover the crosshair")

	player.set("overclock", 100.0)
	await u.frames(3)
	shots.append(await u.screenshot("c1_battery_full"))
	player.set("overclock", 0.0)
	await u.frames(2)

	var weapons: Node = player.get("weapons")
	weapons.call(&"give_weapon", &"ak74n")
	weapons.call(&"give_weapon", &"mp133")
	weapons.call(&"add_reserve", &"5.45x39", 90)
	weapons.call(&"add_reserve", &"12x70", 6)
	weapons.call(&"select_slot", 4)
	player.set("overclock", 62.0)
	await u.frames(3)
	root.get_node("GameState").call(&"notify", &"secret.found", "发现秘密！", {})
	await u.frames(18)
	var marker: Control = hud.get_node("%HitMarker")
	marker.set(&"hit_time", 1.0)
	var hit: Object = HitInfoScript.new()
	hit.set("attacker", player)
	hit.set("tier", 3)
	hit.set("is_weakpoint", true)
	hit.set("killed", true)
	hit.set("position", player.global_position - player.global_basis.z * 4.0)
	bus.emit_signal(&"hit_landed", hit)
	await u.frames(1)
	shots.append(await u.screenshot("c1_combat"))
	marker.set(&"hit_time", 0.12)

	player.set("overclock", 100.0)
	await u.frames(2)
	player.call(&"start_overclock")
	await u.frames(4)
	weapons.call(&"select_slot", 2)
	await u.frames(6)
	shots.append(await u.screenshot("c1_overclock"))
	player.call(&"_update_overclock", 999.0)
	await u.frames(4)
	player.call(&"take_damage", 78.0, player.global_position + Vector3(2, 0, 0), &"scroller")
	await u.frames(5)
	shots.append(await u.screenshot("c1_low_health"))

	menus.call(&"choose_and_start", &"sudo", "c2_m1")
	await u.frames(30)
	hud = game.get_node("HudLayer/Hud")
	player = game.get("player")
	shots.append(await u.screenshot("c2_opening"))
	u.check(_hud_inside(hud, &"status_bar"), "chapter-2 HUD stays inside the window")
	u.check(not (hud.get_node("%BarBadge") as Control).get_global_rect().has_point(root.get_visible_rect().size * 0.5), "chapter-2 badge does not cover the crosshair")

	weapons = player.get("weapons")
	weapons.call(&"give_weapon", &"ak74n")
	weapons.call(&"give_weapon", &"mp133")
	weapons.call(&"add_reserve", &"5.45x39", 90)
	weapons.call(&"add_reserve", &"12x70", 6)
	player.set("health", 87.0)
	player.emit_signal(&"health_changed", 87.0, 100.0)
	root.get_node("GameState").call(&"give_key", &"red")
	root.get_node("GameState").call(&"give_key", &"blue")
	root.get_node("GameState").call(&"add_score", 2400)
	player.set("overclock", 70.0)
	await u.frames(3)
	root.get_node("GameState").call(&"notify", &"weapon.new", "获得新武器", {})
	await u.frames(18)
	marker = hud.get_node("%HitMarker")
	marker.set(&"hit_time", 1.0)
	hit = HitInfoScript.new()
	hit.set("attacker", player)
	hit.set("tier", 3)
	hit.set("killed", true)
	hit.set("position", player.global_position - player.global_basis.z * 4.0)
	bus.emit_signal(&"hit_landed", hit)
	await u.frames(1)
	shots.append(await u.screenshot("c2_combat"))
	marker.set(&"hit_time", 0.12)

	player.set("overclock", 100.0)
	await u.frames(2)
	player.call(&"start_overclock")
	await u.frames(4)
	weapons.call(&"select_slot", 4)
	await u.frames(6)
	shots.append(await u.screenshot("c2_overclock"))

	u.data["shots"] = shots
	u.finish("M1_UI_POLISH_LOOK_RESULT")


func _hud_inside(hud: Control, layout: StringName) -> bool:
	var view := root.get_visible_rect().grow(1.0)
	var names: Array[String] = ["%ObjectiveLabel", "%NotificationCard", "%KeySlots", "%Subtitle"]
	if layout == &"status_bar":
		names.append_array(["%StatusBar", "%BarBadge", "%BarWeaponList", "%BarBattery", "%BadgeWell"])
	else:
		names.append_array(["%Badge", "%ReadoutBar", "%Utility", "%WeaponList"])
	for node_name in names:
		var control := hud.get_node_or_null(node_name) as Control
		if control == null:
			continue
		if not view.encloses(control.get_global_rect()):
			return false
	return true
