extends SceneTree
## Death and restart (AC-04): the main menu shows at launch and starts C1M1 with the chosen
## protagonist; a Scroller beats the player to 0 health -> death results name the killer, its
## rule and advice; restart puts the player back at the spawn with full health and ammo, revives
## and returns every enemy, and resets the objective.
##   engine-cli check run --project <game> --script <game>/tests/doom/m0_death.gd --label IMP-01 --headless
## Fixture: player health is lowered to 12 before the slap, and the attacking Scroller is placed
## next to the player; the killing blow itself is the Scroller's real attack.

const Util = preload("res://tests/doom/check_util.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	await u.enter_main(true, &"sudo")
	u.check(bool(u.data.get("menu_shown_at_launch", false)), "the main menu shows at launch")
	var game: Node = u.game_root()
	var player: Node3D = game.get("player")
	var level: Node3D = game.get("level")
	var menus: Node = game.get_node("MenuLayer/Menus")
	u.check(root.get_node("GameState").get("protagonist") == &"sudo", "the chosen protagonist (SUDO) is applied")
	u.check(not bool(menus.call(&"is_open")) and not paused, "the menu closes and the game runs after start")
	var hud: Control = game.get_node("HudLayer/Hud")
	var portrait := hud.get_node("%PortraitImage") as TextureRect
	await u.frames(3)
	u.check(portrait.texture != null and portrait.texture.resource_path.contains("/sudo/"), "HUD portrait uses the chosen protagonist")
	var spawn: Vector3 = player.global_position
	player.call(&"set_input_owner", &"script")
	var intent: Object = player.get("intent")
	var enemies: Array = level.call(&"members", &"enemy")
	var homes: Array = []
	for e in enemies:
		homes.append((e as Node3D).global_position)
	# Spend some ammo and kill one enemy so restart has state to reset.
	intent.set(&"fire_pressed", true)
	await u.frames(5)
	var rules: Script = load("res://game/core/combat_rules.gd")
	var victim: Node3D = enemies[enemies.size() - 1]
	var info: Object = load("res://game/core/hit_info.gd").new()
	info.set("attacker", player)
	info.set("target", victim)
	info.set("damage", 999.0)
	info.set("distance", 20.0)
	info.set("weapon_id", &"glock17")
	rules.call(&"resolve", info, false, false)
	await u.frames(2)
	u.check(not bool(victim.call(&"is_alive")), "setup: one Scroller is dead before the restart")

	# A Scroller kills the player.
	var killer: Node3D = enemies[0]
	player.set("health", 12.0)
	var forward := -player.global_basis.z
	forward.y = 0.0
	killer.global_position = player.global_position + forward.normalized() * 1.3
	killer.call(&"hear_noise", player.global_position, player)
	var waited := 0
	while bool(player.get("alive")) and waited < 300:
		await physics_frame
		waited += 1
	u.check(not bool(player.get("alive")), "the Scroller's slap takes the player to 0 health")
	waited = 0
	while not bool(menus.call(&"death_visible")) and waited < 240:
		await process_frame
		waited += 1
	u.check(bool(menus.call(&"death_visible")), "the death results screen appears")
	var text: String = menus.call(&"death_text")
	u.data["death_text"] = text
	u.check(text.contains("刷屏者"), "death results name the killer (刷屏者)")
	u.check(text.contains("扇打") and text.contains("处决"), "death results explain its rule and what to do next")
	u.check(bool(game.get_node("Player/DesktopInput").get("blocked")), "gameplay input is blocked on the death screen")

	# Restart.
	menus.emit_signal(&"restart_requested")
	await u.frames(5)
	level = game.get("level")
	player = game.get("player")
	u.check(not bool(menus.call(&"is_open")), "restart closes the death screen")
	u.check(bool(player.get("alive")) and is_equal_approx(float(player.get("health")), 100.0), "player is alive with full health after restart")
	u.check(player.global_position.distance_to(spawn) < 0.5, "player is back at the spawn point")
	var weapons: Node = player.get_node("Weapons")
	var shown: Dictionary = weapons.call(&"display_rounds")
	u.check(shown.magazine == 17 and shown.chambered and int(shown.reserve) == 51, "ammo is reset to 17+1 / 51")
	var fresh: Array = level.call(&"members", &"enemy")
	var all_alive := fresh.size() == enemies.size()
	var all_home := true
	for i in fresh.size():
		if not bool(fresh[i].call(&"is_alive")):
			all_alive = false
		if (fresh[i] as Node3D).global_position.distance_to(homes[i]) > 0.6:
			all_home = false
	u.check(all_alive, "every enemy is alive again after restart")
	u.check(all_home, "every enemy is back at its spawn point")
	u.check(game.get_node("ObjectiveState").get("step_id") == &"open_door", "the objective chain starts over")
	u.check(int(root.get_node("GameState").get("kills")) == 0, "run statistics are reset")
	u.check(not bool(game.get_node("Player/DesktopInput").get("blocked")), "gameplay input is unblocked after restart")
	u.finish("M0_DEATH_RESULT")
