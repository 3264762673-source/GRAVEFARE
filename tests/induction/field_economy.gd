extends "res://tests/induction/field_actions.gd"
## Isolate the opening lessons and stage a gallery boundary. Only the boundary,
## test inventory quantities and target placement are injected. The real touch
## layer, combat hooks, loadout, pickup pads and encounter clock resolve actions.

var _kit: Node
var _guide: Control
var _hint: Label


func _run() -> void:
	u = Util.new(self)
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/answer/economy/lessons")
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	await u.enter_main(false)
	game = u.game_root()
	menus = game.menus
	if DisplayServer.get_name() == "headless":
		game.open_main_menu()
	else:
		for frame in 800:
			if not game.boot_loading():
				break
			await process_frame
	pad = game.touch
	pad.force_visible = true
	pad.easy_fire = false
	await _begin_run()
	await _early_switch()
	await _early_refill()
	_pickup_options()
	await _ignore_or_interrupt(false)
	await _ignore_or_interrupt(true)
	await _last_round_swing()
	game.open_main_menu()
	await u.frames(4)
	u.finish("FIELD_ECONOMY_RESULT")


func _begin_run() -> void:
	game.start_induction()
	level = game.level
	mission = level.get_node("Mission")
	player = game.player
	intent = player.intent
	film = level.get_node("Orders")
	_kit = player.weapons
	_guide = film.get_node("HudLayer/Guidance")
	_hint = film.get_node("%Hint")
	await _resume_lesson(0)


## Reproduce the report from the packaged contact frame. The equipped blade
## borrows a slot while the HUD also knows which empty weapon will return.
func _last_round_swing() -> void:
	await _begin_run()
	mission.set_physics_process(false)
	film.restore(10)
	var item: Resource = _kit.current
	_kit.magazine[item.id] = 1
	_kit.reserve[item.caliber] = 48
	_press(&"fire")
	await u.frames(2)
	_press(&"melee")
	await u.frames(8)
	u.check(_kit.swinging and not _kit.reloading, "empty return item waits for the blade")
	u.check(_kit.current != item and _kit.cycle_target(0) == item, "return item known")
	u.check(not _guide.visible, "no reload prompt over the contact")
	await u.screenshot("swing")
	for frame: int in 110:
		await process_frame
		if _kit.current == item and _kit.reloading:
			break
	await u.frames(3)
	u.check(_guide.visible and _kit.reloading, "guide follows the actual automatic refill")
	u.check(film._last_action == &"refilling", "refill message when hands return")
	await u.screenshot("returned")


func _resume_lesson(index: int) -> void:
	for frame in 100:
		await process_frame
		if film.active and film.index == index and film.elapsed > 0.25:
			film.skip()
			break
	await u.frames(4)
	u.check(not paused and not film.active and film.index == index, "resumed order %d" % index)


func _early_switch() -> void:
	_press(&"swap")
	await u.frames(20)
	u.check(_kit.current.id == &"rail", "early switch from the starting item")
	_press(&"swap")
	await u.frames(20)
	mission._begin(1)
	await _resume_lesson(1)
	u.check(_kit.current.id == &"chainsword", "blade carried across the first encounter cut")
	u.check(_guide.action == &"swap", "guide offers an available ranged item")
	u.check(
			_hint.text in ["切到有弹药的远程武器", "Switch to a loaded weapon"],
			"language of switch hint"
	)
	await u.screenshot("early_blade")
	_kit.magazine[&"bolter"] = 0
	_kit.reserve[&"bolt"] = 0
	_kit.magazine[&"rail"] = 0
	_kit.reserve[&"cell"] = 0
	await u.frames(4)
	u.check(_guide.action == &"melee", "all ammunition gone still offers a valid action")
	_kit.reset_loadout()
	_press(&"swap")
	await u.frames(20)
	u.check(_guide.action == &"fire", "reacquired ranged item restores guidance")
	var foe: Node3D = mission._spawn_enemy(
			player.global_position + Vector3.FORWARD * 4.0,
			&"xeno",
			&"gallery",
			false
	)
	await u.frames(4)
	_face(foe.aim_point())
	# The rail can pierce the practice target and a feeding scout behind it.
	var scouts: int = mission.alive_in(&"rim")
	_press(&"fire")
	await u.frames(4)
	var pierced: int = scouts - mission.alive_in(&"rim")
	u.check(_kit.rounds() == 4 and mission.alive_in(&"gallery") == 0, "practice target down")
	u.check(mission.stats.kills == 1 + pierced, "every pierced target accounted for")
	u.check(film._result == &"fire", "first contact acknowledged on the early switch")
	await u.screenshot("early_contact")


func _lesson_boundary() -> void:
	# Stage the end of the second pack. The mission owns all subsequent delays.
	mission.spawned_segments[&"gallery2"] = true
	mission._beat_at[&"gallery2"] = mission._clock - mission.beat_min_gap - 0.1
	await _resume_lesson(3)


func _early_refill() -> void:
	await _lesson_boundary()
	var before: float = mission._clock
	u.check(mission._needs_reload() and _guide.action == &"reload", "second item has practice time")
	_press(&"melee")
	await u.frames(8)
	u.check(_kit.swinging and _kit.current.id == &"chainsword", "quick attack borrows blade")
	u.check(_guide.action != &"reload", "no pulse on a temporary blade")
	await u.frames(28)
	u.check(
			not mission.spawned_segments.has(&"gallery3") and _guide.action == &"reload",
			"the borrowed blade never spends the remaining practice window"
	)
	_press(&"reload")
	await u.frames(26)
	u.check(_kit.reloading and _guide.action == &"", "in-progress refill has no button pulse")
	u.check(
			_hint.text in ["换弹中，留意通道", "Reloading. Watch the passage"],
			"language of reload hint"
	)
	await u.screenshot("refilling")
	u.check(not mission.spawned_segments.has(&"gallery3"), "no third pack during the reload")
	await u.frames(133)
	u.check(_kit.rounds() == 5 and _kit.reserve_for(&"cell") == 14, "one unit spent from reserve")
	u.check(mission._reloaded and film._result == &"reload", "same action confirmed once")
	u.check(
			mission.spawned_segments.has(&"gallery3")
			and mission._clock - before < mission.reload_practice_seconds,
			"contact resumes before the timeout"
	)
	u.data["practice_s"] = mission._beat_at[&"gallery3"] - mission._reload_start
	await u.screenshot("settled")


func _pickup_options() -> void:
	var pickup: Area3D = level.get_node("Arsenal/Pickup_glock17")
	u.check(pickup.try_collect(player) and _kit.has_weapon(pickup.weapon_id), "field pickup")
	_kit.select_weapon_id(pickup.weapon_id)
	var item: Resource = _kit.current
	u.check(item.chamber and not mission._needs_reload(), "initial chamber is full")
	_kit.magazine[item.id] = item.magazine_size
	u.check(mission._needs_reload(), "one available chamber counts as refillable")
	_kit.reserve[item.caliber] = 0
	u.check(not mission._needs_reload(), "empty reserve never holds the wave")
	_kit.select_weapon_id(&"chainsword")
	u.check(not mission._needs_reload(), "deliberate blade selection never holds the wave")


func _ignore_or_interrupt(interrupt: bool) -> void:
	await _begin_run()
	_press(&"swap")
	await u.frames(20)
	_kit.magazine[&"rail"] = 3
	await _lesson_boundary()
	if interrupt:
		_press(&"reload")
		await u.frames(16)
		u.check(_kit.reloading, "reload started before the interruption")
		_press(&"swap")
		await u.frames(6)
		u.check(_kit.current.id == &"chainsword" and not _kit.reloading, "switch cancelled reload")
		u.check(_guide.action == &"swap", "next wave suggests a ranged item")
	else:
		await u.frames(ceili(mission.reload_practice_seconds * Engine.physics_ticks_per_second))
	u.check(not mission._reloaded and _kit.magazine[&"rail"] == 3, "no unearned reload credit")
	u.check(mission.spawned_segments.has(&"gallery3"), "the practice window always ends")
	if mission.spawned_segments.has(&"gallery3"):
		var elapsed: float = mission._beat_at[&"gallery3"] - mission._reload_start
		var expected: float = mission.reload_practice_seconds
		if interrupt:
			u.check(elapsed < 1.0, "leaving the item releases the wave promptly")
		else:
			u.check(absf(elapsed - expected) < 0.02, "ignoring input keeps the full window")
		u.data["cancel_s" if interrupt else "timeout_s"] = elapsed
