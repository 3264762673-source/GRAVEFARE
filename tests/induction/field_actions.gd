extends "res://tests/induction/field_touch.gd"
## Exercise field-only actions through the real touch layer and the shared player.

var _shots: int = 0
var _reloads: Array[StringName] = []
var _executions: int = 0


## The Belfry now draws more than twenty poses under the loading cover.
## A live radio entry (Foundry) is playable without a cinematic skip.
func _skip_opening_when_ready() -> void:
	var deadline := Time.get_ticks_usec() + 30000000
	while film.active and Time.get_ticks_usec() < deadline:
		if not film.preparing and film.elapsed >= film.skip_guard + 0.04:
			film.skip()
			break
		await process_frame
	await u.frames(5)
	u.check(not film.active and not film.preparing and not menus.field_loading, "opening released the field")


func _run() -> void:
	u = Util.new(self)
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/oath/actions")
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
	await game.start_induction()
	level = game.level
	mission = level.get_node("Mission")
	player = game.player
	intent = player.get("intent")
	film = level.get_node("Orders")
	await _skip_opening_when_ready()
	u.check(player.field_mode and pad.field_mode and pad.visible, "field controls enabled")
	var events: Node = root.get_node("CombatEvents")
	events.weapon_fired.connect(func(_id: StringName, _at: Transform3D) -> void: _shots += 1)
	events.reload_started.connect(func(id: StringName, _empty: bool) -> void: _reloads.append(id))
	events.execution_started.connect(func(_enemy: Node3D) -> void: _executions += 1)
	await _movement()
	await _weapon_cycle()
	await _reload_cases()
	await _execution_button()
	_press(&"dodge")
	await u.frames(3)
	u.check(player.is_dodging(), "dash button still dodges")
	await _enter(false)
	await u.frames(5)
	u.check(not player.field_mode and not pad.field_mode, "campaign exits field mode")
	u.check(player.weapons.current.id == &"bolter" and not player.weapons.has_weapon(&"rail"), "campaign loadout restored")
	u.check(pad.button(&"block").visible and pad.button(&"aim").visible, "campaign buttons restored")
	intent.block = true
	await u.frames(3)
	u.check(player.is_blocking(), "campaign guard works")
	intent.block = false
	intent.aim = true
	await u.frames(12)
	u.check(intent.aim and player.camera.aim_amount() > 0.0, "campaign rifle still aims")
	u.finish("FIELD_ACTIONS_RESULT")


func _press(action: StringName) -> void:
	var at: Vector2 = pad.button(action).get_global_rect().get_center()
	_tap(1, at, true)
	_tap(1, at, false)


func _movement() -> void:
	_tap(0, Vector2(220, 420), true)
	_drag(0, Vector2(220, 300), Vector2(0, -120))
	await u.frames(3)
	u.check(not intent.sprint and intent.move.y > 0.95, "full stick does not sprint")
	_tap(0, Vector2(220, 300), false)
	intent.block = true
	await u.frames(3)
	u.check(not pad.button(&"block").visible and not intent.block and not player.is_blocking(), "field guard unavailable")
	u.check(pad.button(&"dodge").label_text in ["冲刺", "Dash"], "dash label")
	intent.block = false


func _weapon_cycle() -> void:
	var weapons: Node = player.weapons
	var order: Array[StringName] = [&"bolter", &"rail", &"chainsword"]
	for i in order.size():
		var data: Resource = weapons.current
		var scoped: bool = order[i] == &"rail"
		u.check(data.id == order[i] and data.sniper_scope == scoped, "loadout %s" % order[i])
		var preview: Resource = weapons.cycle_target()
		var previous: Resource = weapons.cycle_target(-1)
		u.check(preview != null and preview.id == order[(i + 1) % 3] and weapons.current == data, "preview %s" % order[i])
		u.check(previous != null and previous.id == order[(i + 2) % 3], "reverse preview %s" % order[i])
		u.check(pad.button(&"swap").label_text in ["切枪", "Swap"], "swap action label %s" % order[i])
		var aim: Button = pad.button(&"aim")
		u.check(aim.visible == (data.id != &"chainsword") and player.can_use_scope() == scoped, "scope eligibility %s" % order[i])
		if scoped:
			data.sniper_scope = false
			intent.aim = true
			await u.frames(3)
			u.check(not aim.visible and not intent.aim, "rail requires scope capability")
			data.sniper_scope = true
			await u.frames(3)
			_tap(2, aim.get_global_rect().get_center(), true)
			await u.frames(15)
			u.check(intent.aim and player.camera.aim_amount() > 0.0, "touch opens scope")
			u.check(film.get_node("HudLayer/FieldOptic").visible, "scope overlay opens")
			await u.screenshot("rail_scope")
		elif data.id == &"bolter":
			_tap(2, aim.get_global_rect().get_center(), true)
			await u.frames(18)
			u.check(intent.aim and player.camera.aim_amount() > 0.0, "rifle sights")
			u.check(not film.get_node("HudLayer/FieldOptic").visible, "no sniper mask on rifle")
		else:
			intent.aim = true
			await u.frames(3)
			u.check(not intent.aim, "reject aim intent %s" % order[i])
		_press(&"swap")
		await u.frames(20)
		u.check(weapons.current == preview and not intent.aim, "swap follows preview and releases aim")
		u.check(not film.get_node("HudLayer/FieldOptic").visible, "scope overlay hidden after switch")
		if data.id != &"chainsword":
			_tap(2, aim.get_global_rect().get_center(), false)
	u.check(weapons.current.id == &"bolter", "cycle returns to rifle")


func _reload_cases() -> void:
	var weapons: Node = player.weapons
	var rifle: Resource = weapons.current
	weapons.magazine[rifle.id] = rifle.magazine_size
	weapons.reserve[rifle.caliber] = 48
	_press(&"reload")
	await u.frames(25)
	u.check(_reloads.is_empty() and not weapons.reloading, "full magazine ignores reload")
	weapons.magazine[rifle.id] = 1
	weapons.reserve[rifle.caliber] = 0
	_press(&"fire")
	await u.frames(40)
	u.check(_shots == 1 and weapons.rounds() == 0 and _reloads.is_empty(), "no reserve, no reload")
	weapons.reserve[rifle.caliber] = 48
	for interrupt_early: bool in [true, false]:
		weapons.magazine[rifle.id] = 1
		weapons.magazine[&"rail"] = 3
		_reloads.clear()
		_press(&"fire")
		await u.frames(2)
		u.check(not intent.fire and weapons.rounds() == 0, "last shot registered on immediate lift")
		if not interrupt_early:
			await u.frames(35)
			u.check(weapons.reloading and _reloads == [&"bolter"], "empty rifle reloads once after lift")
		_press(&"swap")
		await u.frames(45)
		u.check(weapons.current.id == &"rail" and weapons.rounds() == 3 and not weapons.reloading
				and not _reloads.has(&"rail"), "swap cancels pending or active rifle reload")
		weapons.magazine[rifle.id] = rifle.magazine_size
		weapons.select_weapon_id(rifle.id)
		await u.frames(20)


func _execution_button() -> void:
	var fire: Button = pad.button(&"fire")
	var normal: String = fire.label_text
	var origin: Vector3 = player.global_position
	var foe: Node3D = mission._spawn_enemy(origin + Vector3.FORWARD * 1.9, &"xeno", &"gallery", false)
	_face(foe.aim_point())
	foe.stagger_for(6.0)
	var easy: bool = pad.easy_fire
	var shots: int = _shots
	pad.easy_fire = false
	await u.frames(5)
	u.check(foe.is_executable() and player.find_execution_target() == foe, "staggered xeno in reach")
	u.check(fire.label_text == normal and pad.button(&"melee")._field_status == &"execute", "only melee offers the finisher")
	var at := fire.get_global_rect().get_center()
	_tap(1, at, true)
	await u.frames(22)
	_tap(1, at, false)
	u.check(_shots >= shots + 2 and _executions == 0, "automatic fire continues through a finisher offer")
	await u.frames(15)
	if foe.is_alive():
		foe.queue_free()
	foe = mission._spawn_enemy(origin + Vector3.FORWARD * 1.9, &"xeno", &"gallery", false)
	foe.stagger_for(6.0)
	_face(foe.aim_point())
	await u.frames(5)
	shots = _shots
	await u.screenshot("execute_prompt")
	# Isolate the out-of-range UI test. Assisted fire is expected at six metres.
	pad.easy_fire = false
	foe.global_position = origin + Vector3.FORWARD * 6.0
	await u.frames(4)
	u.check(fire.label_text == normal and player.find_execution_target() == null, "out of reach restores fire")
	foe.global_position = origin + Vector3.FORWARD * 1.9
	await u.frames(4)
	player.armor = 0.0
	var before: int = player.weapons.rounds()
	print("FIELD_EXECUTE_OFFER assist=", easy, " shots=", _shots, " baseline=", shots, " rounds=", before)
	_press(&"melee")
	await u.frames(3)
	u.check(_executions == 1 and player.execution_target == foe, "manual touch executes the offered target")
	await u.frames(19)
	u.check(foe.is_alive() and player.armor == 0.0, "windup grants no early reward")
	var contact: float = -1.0
	for tick in 8:
		await physics_frame
		if contact < 0.0 and not foe.is_alive():
			contact = 1.0 - player._execution_left / player._execution_total
			u.check(player.armor > 0.0, "armour lands on the kill tick")
	u.check(contact >= 0.53 and contact <= 0.56, "contact follows hand strike")
	print("FIELD_CONTACT fraction=", contact, " armor=", player.armor)
	u.check(player.locked and player.invulnerable and not foe.is_alive() and player.armor > 0.0, "impact resolves during protected recovery")
	var granted: float = player.armor
	await u.frames(60)
	u.check(not player.invulnerable and player.armor == granted, "no duplicate settlement at unlock")
	pad.easy_fire = easy
	print("FIELD_EXECUTE_FINISH count=", _executions, " shots=", _shots, " rounds=", player.weapons.rounds())
	u.check(_executions == 1 and _shots == shots and player.weapons.rounds() == before, "one execution, no shot")
	u.check(not player.locked and fire.label_text == normal and not intent.fire, "fire restored after execution")
