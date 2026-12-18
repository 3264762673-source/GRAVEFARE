extends SceneTree
## IMP-11 rendered evidence: focus, reload, kill, execute, secret, low health and berserk in both
## chapters, push/hit adjacent frames, and a mobile-landscape group. Also asserts HUD blocks stay
## inside the viewport and clear of the crosshair.
##   engine-cli check run --project <game> --script <game>/tests/doom/m1_ui_motion_look.gd --label IMP-11 [--resolution WxH]

const Util = preload("res://tests/doom/check_util.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	await u.enter_main(false)
	var game: Node = u.game_root()
	var menus: Node = game.get_node("MenuLayer/Menus")
	var bus: Node = root.get_node("CombatEvents")
	var HitInfoScript: Script = load("res://game/core/hit_info.gd")
	var shots: Array[String] = []
	root.get_node("GameState").call(&"mark_hint", &"overclock")

	menus.call(&"choose_and_start", &"root", "c1_m1")
	await u.frames(24)
	var hud: Control = game.get_node("HudLayer/Hud")
	var player: Node3D = game.get("player")
	var weapons: Node = player.get("weapons")
	var level: Node3D = game.get("level")
	for e in level.call(&"members", &"enemy"):
		(e as Node3D).process_mode = Node.PROCESS_MODE_DISABLED
	player.call(&"set_input_owner", &"script")
	u.check(_all_new_faces(hud), "both D-15 portrait sets are loaded")
	u.check(_hud_clear(hud), "chapter-1 HUD blocks stay inside the view and clear of the crosshair")

	player.get("intent").set(&"aim", true)
	await u.frames(8)
	shots.append(await u.screenshot("c1_focus"))
	player.get("intent").set(&"aim", false)
	await u.frames(2)
	var magazine: Dictionary = weapons.get("magazine")
	var held: Object = weapons.get("current")
	magazine[held.get("id")] = 7
	weapons.emit_signal(&"ammo_changed")
	weapons.call(&"start_reload")
	await u.frames(14)
	shots.append(await u.screenshot("c1_reload"))
	await u.frames(90)

	var info: Object = HitInfoScript.new()
	info.set("attacker", player)
	info.set("killed", true)
	bus.emit_signal(&"enemy_killed", player, info)
	await u.frames(2)
	shots.append(await u.screenshot("c1_kill"))
	bus.emit_signal(&"execution_started", player)
	await u.frames(2)
	shots.append(await u.screenshot("c1_execute"))
	await u.frames(60)
	bus.emit_signal(&"secret_found", 1)
	await u.frames(2)
	shots.append(await u.screenshot("c1_secret"))
	await u.frames(70)
	player.set("health", 25.0)
	player.emit_signal(&"health_changed", 25.0, 100.0)
	await u.frames(3)
	shots.append(await u.screenshot("c1_low"))
	player.set("overclock", 100.0)
	await u.frames(3)
	player.call(&"start_overclock")
	await u.frames(45)
	shots.append(await u.screenshot("c1_berserk"))
	player.call(&"_update_overclock", 999.0)
	await u.frames(4)
	player.set("overclock", 0.0)

	await _drain_notices(u, hud)
	root.get_node("GameState").call(&"notify", &"secret.found", "发现秘密！", {})
	shots.append(await u.screenshot("c1_push_in_a"))
	await u.frames(1)
	shots.append(await u.screenshot("c1_push_in_b"))
	await u.frames(20)
	shots.append(await u.screenshot("c1_push_settled"))
	var hit: Object = HitInfoScript.new()
	hit.set("attacker", player)
	hit.set("tier", 2)
	hit.set("is_weakpoint", true)
	bus.emit_signal(&"hit_landed", hit)
	await u.frames(1)
	shots.append(await u.screenshot("c1_hit_a"))
	await u.frames(1)
	shots.append(await u.screenshot("c1_hit_b"))

	menus.call(&"choose_and_start", &"sudo", "c2_m1")
	await u.frames(24)
	hud = game.get_node("HudLayer/Hud")
	player = game.get("player")
	weapons = player.get("weapons")
	level = game.get("level")
	for e in level.call(&"members", &"enemy"):
		(e as Node3D).process_mode = Node.PROCESS_MODE_DISABLED
	player.call(&"set_input_owner", &"script")
	u.check(_hud_clear(hud), "chapter-2 HUD blocks stay inside the view and clear of the crosshair")
	u.check(_all_new_faces(hud), "the Sudo D-15 portrait set is loaded")
	await _drain_notices(u, hud)

	player.get("intent").set(&"aim", true)
	await u.frames(8)
	shots.append(await u.screenshot("c2_focus"))
	player.get("intent").set(&"aim", false)
	await u.frames(2)
	weapons.call(&"select_slot", 4)
	await u.frames(2)
	var magazine2: Dictionary = weapons.get("magazine")
	var held2: Object = weapons.get("current")
	magazine2[held2.get("id")] = 8
	weapons.emit_signal(&"ammo_changed")
	weapons.call(&"start_reload")
	await u.frames(14)
	shots.append(await u.screenshot("c2_reload"))
	await u.frames(90)
	info = HitInfoScript.new()
	info.set("attacker", player)
	info.set("killed", true)
	bus.emit_signal(&"enemy_killed", player, info)
	await u.frames(2)
	shots.append(await u.screenshot("c2_kill"))
	bus.emit_signal(&"execution_started", player)
	await u.frames(2)
	shots.append(await u.screenshot("c2_execute"))
	await u.frames(60)
	bus.emit_signal(&"secret_found", 1)
	await u.frames(2)
	shots.append(await u.screenshot("c2_secret"))
	await u.frames(70)
	player.set("health", 25.0)
	player.emit_signal(&"health_changed", 25.0, 100.0)
	await u.frames(3)
	shots.append(await u.screenshot("c2_low"))
	player.set("overclock", 100.0)
	await u.frames(3)
	player.call(&"start_overclock")
	await u.frames(45)
	shots.append(await u.screenshot("c2_berserk"))
	player.call(&"_update_overclock", 999.0)
	await u.frames(4)
	player.set("overclock", 0.0)

	await _drain_notices(u, hud)
	root.get_node("GameState").call(&"notify", &"weapon.new", "获得新武器", {})
	shots.append(await u.screenshot("c2_push_in_a"))
	await u.frames(1)
	shots.append(await u.screenshot("c2_push_in_b"))
	await u.frames(20)
	shots.append(await u.screenshot("c2_push_settled"))
	hit = HitInfoScript.new()
	hit.set("attacker", player)
	hit.set("tier", 3)
	hit.set("killed", true)
	bus.emit_signal(&"hit_landed", hit)
	await u.frames(1)
	shots.append(await u.screenshot("c2_hit_a"))
	await u.frames(1)
	shots.append(await u.screenshot("c2_hit_b"))

	# Mobile landscape group on the chapter-2 status bar.
	root.size = Vector2i(844, 390)
	await u.frames(5)
	var touch: Control = game.get_node("HudLayer/TouchControls")
	touch.set(&"force_visible", true)
	touch.visible = true
	touch.call(&"refresh_layout")
	await u.frames(4)
	u.check(_hud_clear(hud), "mobile-landscape HUD blocks stay inside the view and clear of the crosshair")
	await _drain_notices(u, hud)
	player.set("health", 100.0)
	player.emit_signal(&"health_changed", 100.0, 100.0)
	player.get("intent").set(&"aim", true)
	await u.frames(6)
	shots.append(await u.screenshot("mobile_c2_focus"))
	player.get("intent").set(&"aim", false)
	await u.frames(2)
	magazine2 = weapons.get("magazine")
	held2 = weapons.get("current")
	magazine2[held2.get("id")] = 9
	weapons.emit_signal(&"ammo_changed")
	weapons.call(&"start_reload")
	await u.frames(14)
	shots.append(await u.screenshot("mobile_c2_reload"))
	await u.frames(90)
	info = HitInfoScript.new()
	info.set("attacker", player)
	info.set("killed", true)
	bus.emit_signal(&"enemy_killed", player, info)
	await u.frames(2)
	shots.append(await u.screenshot("mobile_c2_kill"))
	bus.emit_signal(&"execution_started", player)
	await u.frames(2)
	shots.append(await u.screenshot("mobile_c2_execute"))
	await u.frames(60)
	bus.emit_signal(&"secret_found", 1)
	await u.frames(2)
	shots.append(await u.screenshot("mobile_c2_secret"))
	await u.frames(70)
	player.set("health", 25.0)
	player.emit_signal(&"health_changed", 25.0, 100.0)
	await u.frames(3)
	shots.append(await u.screenshot("mobile_c2_low"))
	player.set("overclock", 100.0)
	await u.frames(3)
	player.call(&"start_overclock")
	await u.frames(45)
	shots.append(await u.screenshot("mobile_c2_berserk"))
	player.call(&"_update_overclock", 999.0)
	await u.frames(4)
	player.set("overclock", 0.0)

	await _drain_notices(u, hud)
	root.get_node("GameState").call(&"notify", &"secret.found", "发现秘密！", {})
	shots.append(await u.screenshot("mobile_c2_push_a"))
	await u.frames(1)
	shots.append(await u.screenshot("mobile_c2_push_b"))
	hit = HitInfoScript.new()
	hit.set("attacker", player)
	hit.set("tier", 2)
	bus.emit_signal(&"hit_landed", hit)
	await u.frames(1)
	shots.append(await u.screenshot("mobile_c2_hit_a"))
	await u.frames(1)
	shots.append(await u.screenshot("mobile_c2_hit_b"))

	u.data["shots"] = shots
	u.finish("M1_UI_MOTION_LOOK_RESULT")


func _drain_notices(u: RefCounted, hud: Control) -> void:
	var card: Control = hud.get_node("%NotificationCard")
	for i in 500:
		if not card.visible and int(card.call(&"queue_size")) == 0:
			return
		await u.frames(1)


func _all_new_faces(hud: Control) -> bool:
	for expr in [&"focus", &"reload", &"kill", &"execute", &"surprise", &"low"]:
		if not bool(hud.call(&"expression_is_native", expr)):
			return false
	return true


func _hud_clear(hud: Control) -> bool:
	var view := root.get_visible_rect().grow(1.0)
	var center := root.get_visible_rect().size * 0.5
	var names: Array[String] = ["%ObjectiveLabel", "%Badge", "%ReadoutBar", "%Utility", "%WeaponList", "%HealthMeter", "%ReloadRing", "%NotificationCard"]
	if hud.call(&"layout_name") == "status_bar":
		names = ["%ObjectiveLabel", "%StatusBar", "%BarBadge", "%BarWeaponList", "%BarBattery", "%ReloadRing", "%NotificationCard"]
	for node_name in names:
		var control := hud.get_node_or_null(node_name) as Control
		if control == null:
			continue
		if control.is_visible_in_tree() and not view.encloses(control.get_global_rect()):
			return false
		if control.is_visible_in_tree() and control.get_global_rect().has_point(center):
			return false
	return true
