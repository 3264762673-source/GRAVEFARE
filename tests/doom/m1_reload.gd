extends SceneTree
## RELOAD-01: every holdable weapon answers R. Firearms keep their Tarkov-style reloads in
## m0_weapons/m1_weapons; this check covers the tactical axe and laser axe energy calibration,
## its real event order, cancellation by switch/death/overclock end, repeat presses, HUD progress
## and the existing cue dispatch. No fantasy ammo, damage or cooldown benefits are allowed.
##   engine-cli check run --project <game> --script <game>/tests/doom/m1_reload.gd --label RELOAD-01 --headless

const Util = preload("res://tests/doom/check_util.gd")

var u: Object
var bus: Node
var game: Node
var player: Node3D
var level: Node3D
var weapons: Node
var intent: Object
var view_model: Node3D
var hud: Node
var audio: Node

var started: Array = []
var steps: Array = []
var finished: Array = []
var swings: Array = []
var fired: Array = []
var cues: Array = []
var timeline: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	bus = root.get_node("CombatEvents")
	bus.reload_started.connect(func(id: StringName, empty: bool) -> void:
		started.append([id, empty])
		timeline.append(["started", String(id), empty]))
	bus.reload_step.connect(func(id: StringName, step: StringName) -> void:
		steps.append([id, step])
		timeline.append(["step", String(id), String(step)]))
	bus.reload_finished.connect(func(id: StringName) -> void:
		finished.append(id)
		timeline.append(["finished", String(id)]))
	bus.melee_swung.connect(func(id: StringName) -> void:
		swings.append(id)
		timeline.append(["swung", String(id)]))
	bus.weapon_fired.connect(func(id: StringName, _m: Transform3D) -> void:
		fired.append(id)
		timeline.append(["fired", String(id)]))

	await u.enter_main(true, &"root")
	game = u.game_root()
	player = game.get("player") as Node3D
	level = game.get("level") as Node3D
	weapons = player.get_node("Weapons")
	view_model = player.get_node("Head/Camera/ViewModel") as Node3D
	hud = game.get("hud") as Node
	audio = game.get_node_or_null("AudioDirector") as Node
	intent = player.get("intent")
	player.call(&"set_input_owner", &"script")
	var tutorial: Node = game.get("tutorial") as Node
	if tutorial != null and bool(tutorial.get("active")):
		tutorial.call(&"stop")
	for enemy in level.call(&"members", &"enemy"):
		(enemy as Node3D).global_position = Vector3(90, 0, 90)
		(enemy as Node).set("target", null)
	await u.frames(4)
	if audio != null:
		audio.connect(&"cue_played", func(id: StringName, _at: Vector3, _pos: bool) -> void: cues.append(id))

	await _test_axe_complete()
	await _test_repeat_and_fire_commit()
	await _test_switch_cancel()
	await _test_touch_reload()
	await _test_death_and_respawn()
	await _test_laser_overclock()
	await _test_overclock_start_cancel()
	await _test_level_switch_cancel()
	u.data["events"] = timeline.size()
	u.finish("M1_RELOAD_RESULT")


func _test_axe_complete() -> void:
	await _select_axe()
	_clear_logs()
	var reserve_before: Dictionary = (weapons.get("reserve") as Dictionary).duplicate(true)
	var magazine_before: Dictionary = (weapons.get("magazine") as Dictionary).duplicate(true)
	var melee_cooldown_before: float = float(weapons.get("_melee_cooldown"))
	intent.set(&"reload", true)
	await u.frames(2)
	var data: Resource = weapons.get("current") as Resource
	u.data["axe_start"] = {
		"id": String(data.get("id")) if data != null else "",
		"reloading": bool(weapons.get("reloading")),
		"calibrating": bool(weapons.get("calibrating")),
		"left": float(weapons.get("reload_left")),
		"total": float(weapons.get("_reload_total")),
		"events": started.size(),
	}
	u.check(data != null and String(data.get("id")) == "axe", "R is pressed while holding the tactical axe")
	u.check(bool(weapons.get("reloading")) and bool(weapons.get("calibrating")), "R starts the axe energy calibration")
	u.check(started.size() == 1 and started[0][0] == &"axe" and started[0][1] == false, "axe calibration announces reload_started(axe, false)")
	u.check(is_equal_approx(float(weapons.get("_reload_total")), float(data.get("calibration_time"))), "calibration length comes from the axe data")
	var ring: Control = hud.get("reload_ring") as Control
	u.data["axe_hud"] = {"active": bool(ring.call(&"is_active")), "progress": float(ring.call(&"progress"))}
	u.check(ring != null and bool(ring.call(&"is_active")), "the reload ring is active during axe calibration")
	u.check(float(weapons.get("calibration_left")) > 0.0, "calibration has real remaining time")
	u.check(float(view_model.get("_calibrate_t")) >= 0.0 and not bool(view_model.get("_calibrate_laser")), "view model plays the axe calibration pose")

	# A held or freshly pressed trigger must not turn the committed calibration into a swing.
	var swings_before := swings.size()
	intent.set(&"fire_pressed", true)
	intent.set(&"fire", true)
	await u.frames(3)
	intent.set(&"fire", false)
	u.check(swings.size() == swings_before and bool(weapons.get("calibrating")), "firing during calibration does not swing or cancel it")

	var frames := await _wait_calibration(150)
	u.data["axe_frames"] = frames
	u.data["axe_timeline"] = timeline.duplicate()
	u.check(frames > 0 and not bool(weapons.get("reloading")) and not bool(weapons.get("calibrating")), "axe calibration finishes on its own")
	u.check(steps.size() == 1 and steps[0][0] == &"axe" and steps[0][1] == &"calibrate", "axe calibration emits exactly one calibrate step")
	u.check(finished.size() == 1 and finished[0] == &"axe", "axe calibration emits reload_finished(axe)")
	var order_ok := timeline.size() >= 3
	if order_ok:
		order_ok = timeline[0][0] == "started" and timeline[1][0] == "step" and timeline[2][0] == "finished"
	u.check(order_ok, "axe order is started -> calibrate -> finished")
	var reserve_after: Dictionary = weapons.get("reserve") as Dictionary
	var magazine_after: Dictionary = weapons.get("magazine") as Dictionary
	u.check(reserve_after == reserve_before and magazine_after == magazine_before, "axe calibration creates or spends no ammunition")
	u.check(swings.is_empty() and fired.is_empty(), "axe calibration never swings, fires or deals damage")
	u.check(float(weapons.get("_melee_cooldown")) <= melee_cooldown_before + 0.001, "axe calibration does not reset the swing cooldown")
	u.check(String(data.get("id")) == "axe" and float(view_model.get("_calibrate_t")) < 0.0, "the axe stays in hand and its pose clears after finishing")
	u.data["axe_cues"] = cues.duplicate()
	u.check(cues.has(&"calibrate_axe_start") and cues.has(&"calibrate_axe_step") and cues.has(&"calibrate_axe_done"), "axe calibration dispatches its dedicated start, step and finish cues")
	u.check(not bool(ring.call(&"is_active")), "the reload ring clears after axe calibration")


func _test_repeat_and_fire_commit() -> void:
	await _select_axe()
	_clear_logs()
	intent.set(&"reload", true)
	await u.frames(2)
	for i in 8:
		intent.set(&"reload", true)
		await u.frames(1)
	u.check(started.size() == 1 and bool(weapons.get("calibrating")), "repeat R presses do not stack a second calibration")
	await _wait_calibration(150)
	u.check(finished.size() == 1 and steps.size() == 1, "the repeated presses still finish exactly one calibration")
	u.check(float(weapons.get("calibration_left")) == 0.0, "calibration remaining time ends at zero")

	# After completion the next R starts a fresh, complete calibration.
	_clear_logs()
	intent.set(&"reload", true)
	await u.frames(2)
	u.check(started.size() == 1 and bool(weapons.get("calibrating")), "R starts again after the previous calibration completed")
	await _wait_calibration(150)
	u.check(finished.size() == 1 and steps.size() == 1, "the second calibration also runs to completion")


func _test_switch_cancel() -> void:
	# Make the Glock reloadable so a leaked buffered R would visibly start a reload after switching.
	var mags: Dictionary = weapons.get("magazine") as Dictionary
	mags[&"glock17"] = 10
	await _select_axe()
	_clear_logs()
	intent.set(&"reload", true)
	await u.frames(3)
	u.check(bool(weapons.get("calibrating")), "calibration is running before the switch")
	intent.set(&"weapon_slot", 2)
	intent.set(&"reload", true)
	await u.frames(4)
	var current: Resource = weapons.get("current") as Resource
	u.data["switch_cancel"] = {
		"current": String(current.get("id")) if current != null else "",
		"reloading": bool(weapons.get("reloading")),
		"calibrating": bool(weapons.get("calibrating")),
		"finished": finished.size(),
	}
	u.check(current != null and String(current.get("id")) == "glock17", "slot 2 switches away from the axe during calibration")
	u.check(not bool(weapons.get("reloading")) and not bool(weapons.get("calibrating")), "switching cancels the calibration state")
	u.check(not bool(weapons.get("reloading")), "the buffered R does not leak into a firearm reload after the switch")
	u.check(finished.is_empty(), "a cancelled calibration does not emit reload_finished")
	u.check(float(weapons.get("_reload_total")) == 0.0 and float(weapons.get("reload_left")) == 0.0, "a cancelled calibration clears its HUD timing")
	await u.frames(80)
	u.check(finished.is_empty(), "no late reload_finished arrives after cancellation")

	# Cycle (mouse wheel / touch swap) takes the same cancellation path.
	await _select_axe()
	_clear_logs()
	intent.set(&"reload", true)
	await u.frames(3)
	intent.set(&"weapon_cycle", 1)
	await u.frames(4)
	u.check(not bool(weapons.get("calibrating")) and finished.is_empty(), "cycle-switching also cancels without a finish event")

	# A firearm reload is also cancelled by switching, without a late finish event.
	weapons.call(&"select_slot", 2)
	await u.frames(20)
	var gun_mags: Dictionary = weapons.get("magazine") as Dictionary
	gun_mags[&"glock17"] = 8
	_clear_logs()
	intent.set(&"reload", true)
	await u.frames(3)
	u.check(bool(weapons.get("reloading")) and not bool(weapons.get("calibrating")), "the Glock reload is running before switching to the axe")
	intent.set(&"weapon_slot", 1)
	await u.frames(5)
	u.check(not bool(weapons.get("reloading")) and String((weapons.get("current") as Resource).get("id")) == "axe", "switching to the axe cancels the firearm reload")
	u.check(finished.is_empty(), "the firearm reload cancelled by a switch emits no reload_finished")
	await u.frames(80)
	u.check(finished.is_empty(), "no late firearm reload_finished arrives after the switch")


func _test_death_and_respawn() -> void:
	await _select_axe()
	_clear_logs()
	intent.set(&"reload", true)
	await u.frames(3)
	u.check(bool(weapons.get("calibrating")), "calibration is running before death")
	player.call(&"take_damage", 1000.0, player.global_position + Vector3(1.0, 0.0, 0.0), &"reload01")
	await u.frames(2)
	u.check(not bool(player.get("alive")), "the death fixture kills the player")
	u.check(not bool(weapons.get("calibrating")) and not bool(weapons.get("reloading")), "death cancels the calibration instead of freezing it")
	u.check(finished.is_empty(), "death does not emit reload_finished")
	var spawn: Transform3D = level.call(&"spawn_transform")
	player.call(&"respawn", spawn)
	await u.frames(3)
	u.check(bool(player.get("alive")) and not bool(weapons.get("reloading")) and not bool(weapons.get("calibrating")), "respawn leaves weapon state clean")
	await _select_axe()
	_clear_logs()
	intent.set(&"reload", true)
	await u.frames(2)
	await _wait_calibration(150)
	u.check(finished.size() == 1 and finished[0] == &"axe", "calibration works again after respawn")


func _test_touch_reload() -> void:
	await _select_axe()
	_clear_logs()
	var touch: Node = game.get("touch") as Node
	var button: Button = touch.call(&"button", &"reload") as Button
	u.check(button != null, "the touch layout exposes a reload button")
	if button == null:
		return
	button.emit_signal(&"button_down")
	await u.frames(2)
	button.emit_signal(&"button_up")
	u.data["touch"] = {"started": started.duplicate(), "calibrating": bool(weapons.get("calibrating"))}
	u.check(bool(weapons.get("calibrating")) and started.size() == 1 and started[0][0] == &"axe", "touch reload enters the same axe calibration state")
	await _wait_calibration(150)
	u.check(finished.size() == 1 and finished[0] == &"axe", "touch reload completes the same calibration")
	player.call(&"set_input_owner", &"script")
	await u.frames(2)


func _test_laser_overclock() -> void:
	await _select_axe()
	player.set(&"overclock", float((player.get("balance") as Object).get("overclock_max")))
	var began: bool = bool(player.call(&"start_overclock"))
	await u.frames(3)
	var current: Resource = weapons.get("current") as Resource
	u.check(began and bool(player.call(&"overclock_active")), "overclock starts for the laser calibration")
	u.check(current != null and String(current.get("id")) == "laser_axe", "overclock equips the laser axe")
	_clear_logs()
	var laser_damage: float = float(current.get("damage"))
	intent.set(&"reload", true)
	await u.frames(2)
	u.data["laser_start"] = {
		"calibrating": bool(weapons.get("calibrating")),
		"total": float(weapons.get("_reload_total")),
		"started": started.duplicate(),
	}
	u.check(bool(weapons.get("calibrating")), "R calibrates the laser axe during overclock")
	u.check(started.size() == 1 and started[0][0] == &"laser_axe" and started[0][1] == false, "laser calibration announces reload_started(laser_axe, false)")
	u.check(is_equal_approx(float(weapons.get("_reload_total")), 0.9), "laser calibration uses the laser axe data")
	u.check(float(view_model.get("_calibrate_t")) >= 0.0 and bool(view_model.get("_calibrate_laser")), "view model plays the heavier laser calibration pose")
	var swings_before := swings.size()
	intent.set(&"fire_pressed", true)
	await u.frames(2)
	u.check(swings.size() == swings_before, "firing during laser calibration does not swing the axe")
	await _wait_calibration(180)
	u.check(not bool(weapons.get("calibrating")) and bool(player.call(&"overclock_active")), "laser calibration completes without ending overclock")
	u.check(steps.size() == 1 and steps[0][0] == &"laser_axe" and steps[0][1] == &"calibrate", "laser calibration emits its calibrate step")
	u.check(finished.size() == 1 and finished[0] == &"laser_axe", "laser calibration emits reload_finished(laser_axe)")
	u.check(is_equal_approx(float((weapons.get("current") as Resource).get("damage")), laser_damage), "laser calibration does not change the axe damage")
	u.check(String((weapons.get("current") as Resource).get("id")) == "laser_axe", "the laser axe stays in hand after calibration")
	u.data["laser_cues"] = cues.duplicate()
	u.check(cues.has(&"calibrate_laser_start") and cues.has(&"calibrate_laser_step") and cues.has(&"calibrate_laser_done"), "laser calibration dispatches its dedicated energy cues")

	# Overclock ending mid-calibration must cancel cleanly and return the last gun.
	_clear_logs()
	intent.set(&"reload", true)
	await u.frames(4)
	u.check(bool(weapons.get("calibrating")), "a second laser calibration is running before overclock ends")
	player.set(&"overclock_remaining", 0.01)
	await u.frames(6)
	var back: Resource = weapons.get("current") as Resource
	u.data["laser_end"] = {
		"overclock": bool(player.call(&"overclock_active")),
		"current": String(back.get("id")) if back != null else "",
		"calibrating": bool(weapons.get("calibrating")),
		"finished": finished.duplicate(),
	}
	u.check(not bool(player.call(&"overclock_active")), "overclock ends on its timer")
	u.check(not bool(weapons.get("calibrating")) and not bool(weapons.get("reloading")), "overclock end cancels the laser calibration")
	u.check(finished.is_empty(), "the cancelled laser calibration emits no reload_finished")
	u.check(back != null and String(back.get("id")) == "glock17", "overclock end returns the last firearm instead of leaving slot 1")
	await u.frames(80)
	u.check(finished.is_empty(), "no late laser reload_finished arrives after the overclock")


func _test_overclock_start_cancel() -> void:
	await _select_axe()
	_clear_logs()
	intent.set(&"reload", true)
	await u.frames(3)
	u.check(bool(weapons.get("calibrating")), "the axe calibration is running before overclock starts")
	player.set(&"overclock", float((player.get("balance") as Object).get("overclock_max")))
	var began: bool = bool(player.call(&"start_overclock"))
	await u.frames(3)
	var current: Resource = weapons.get("current") as Resource
	u.data["overclock_start_cancel"] = {
		"began": began,
		"current": String(current.get("id")) if current != null else "",
		"calibrating": bool(weapons.get("calibrating")),
		"finished": finished.duplicate(),
	}
	u.check(began and bool(player.call(&"overclock_active")), "overclock starts over a running axe calibration")
	u.check(not bool(weapons.get("calibrating")) and not bool(weapons.get("reloading")), "overclock start cancels the axe calibration")
	u.check(finished.is_empty(), "the overclock-cancelled calibration emits no reload_finished")
	u.check(current != null and String(current.get("id")) == "laser_axe", "overclock start draws the laser axe instead of leaving the calibration state")
	player.set(&"overclock_remaining", 0.01)
	await u.frames(6)


func _test_level_switch_cancel() -> void:
	await _select_axe()
	_clear_logs()
	intent.set(&"reload", true)
	await u.frames(3)
	u.check(bool(weapons.get("calibrating")), "the axe calibration is running before the level switch")
	var packed: PackedScene = load("res://game/levels/C1M1.tscn") as PackedScene
	game.call(&"start_level", packed)
	await u.frames(6)
	var current: Resource = weapons.get("current") as Resource
	u.data["level_switch"] = {
		"current": String(current.get("id")) if current != null else "",
		"calibrating": bool(weapons.get("calibrating")),
		"reloading": bool(weapons.get("reloading")),
		"finished": finished.duplicate(),
	}
	u.check(not bool(weapons.get("calibrating")) and not bool(weapons.get("reloading")), "starting a level cancels the calibration")
	u.check(finished.is_empty(), "the level-switch cancellation emits no reload_finished")
	u.check(current != null and String(current.get("id")) == "glock17", "the new level starts on the default slot")


func _select_axe() -> void:
	weapons.call(&"select_slot", 1)
	await u.frames(20)


func _wait_calibration(max_frames: int) -> int:
	var frames := 0
	while bool(weapons.get("reloading")) and frames < max_frames:
		await u.frames(1)
		frames += 1
	return frames


func _clear_logs() -> void:
	started.clear()
	steps.clear()
	finished.clear()
	swings.clear()
	fired.clear()
	cues.clear()
	timeline.clear()
