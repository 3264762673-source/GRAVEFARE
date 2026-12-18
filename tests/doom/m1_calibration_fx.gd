extends SceneTree
## ROLE-05-ART: in-world melee calibration effect on the real event chain.
##   engine-cli check run --project <game> --script <game>/tests/doom/m1_calibration_fx.gd --label ROLE-05-ART --headless
## Covers: axe and laser-axe lifecycles, the single 55% step, completion vs cancel, watchdog,
## switch/death/overclock/level-clear cleanup, firearms being ignored, chapter tint and budget.
## Presentation only: the check also proves no ammo, damage or cooldown value changes.

const Util = preload("res://tests/doom/check_util.gd")

var u: Object
var game: Node
var player: CharacterBody3D
var weapons: Node
var director: Node
var fx: Node3D
var intent: Object
var bus: Node
var feedback: Node
var hud: Node

var damage_events: Array = []
var anchor_children_start: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	bus = root.get_node("CombatEvents")
	bus.player_damaged.connect(func(_amount: float, _dir: Vector3, _src: StringName) -> void:
		damage_events.append(1))
	await u.enter_main(true, &"root")
	game = u.game_root()
	player = game.get("player") as CharacterBody3D
	weapons = player.get_node("Weapons")
	intent = player.get("intent")
	player.call(&"set_input_owner", &"script")
	hud = game.get("hud") as Node
	feedback = game.get_node_or_null("FeedbackDirector") as Node
	var tutorial: Node = game.get("tutorial") as Node
	if tutorial != null and bool(tutorial.get("active")):
		tutorial.call(&"stop")
	director = game.get_node("EffectsDirector") as Node
	fx = director.get_node_or_null("CalibrationFX") as Node3D
	var level: Node3D = game.get("level") as Node3D
	for enemy in level.call(&"members", &"enemy"):
		(enemy as Node3D).global_position = Vector3(90, 0, 90)
		(enemy as Node).set("target", null)
	await u.frames(4)

	_check_mount()
	await _check_axe_lifecycle()
	await _check_laser_flow()
	await _check_switch_cancel()
	await _check_overclock_cancel()
	await _check_watchdog()
	await _check_firearms_ignored()
	await _check_chapter_tint()
	await _check_camera_strength_zero()
	await _check_level_clear()
	await _check_death_cancel()

	u.data["damage_events"] = damage_events.size()
	u.check(damage_events.is_empty(), "calibration presentation never damages the player")
	var anchor: Node = fx.get_node("Anchor")
	u.check(anchor.get_child_count() == anchor_children_start, "calibration adds no nodes at runtime")
	u.finish("M1_CALIBRATION_FX_RESULT")


func _check_mount() -> void:
	u.check(fx != null, "CalibrationFX is mounted under EffectsDirector")
	if fx == null:
		return
	anchor_children_start = fx.get_node("Anchor").get_child_count()
	u.check(anchor_children_start == 4, "calibration scene holds ring, core, flow and motes only")
	var budget: Dictionary = fx.call(&"budget")
	u.data["budget"] = budget
	u.check(int(budget["mesh_instances"]) == 4, "calibration uses four mesh instances")
	u.check(int(budget["materials"]) == 2, "calibration uses two materials")
	u.check(int(budget["mote_instances"]) == 6, "calibration motes stay at six")
	u.check(String(fx.get("phase")) == "idle" and not bool(fx.get("active")), "calibration starts idle")
	u.check(not fx.visible, "the effect is hidden while idle")


func _check_axe_lifecycle() -> void:
	await _select_axe()
	var reserve_before: Dictionary = (weapons.get("reserve") as Dictionary).duplicate(true)
	var magazine_before: Dictionary = (weapons.get("magazine") as Dictionary).duplicate(true)
	var cooldown_before: float = float(weapons.get("_melee_cooldown"))
	intent.set(&"reload", true)
	await u.frames(2)
	u.check(bool(fx.get("active")), "axe R starts the in-world calibration effect")
	u.check(String(fx.get("kind")) == "axe", "the axe owns the calibration effect")
	u.check(String(fx.get("phase")) == "run", "the axe effect is running")
	u.check(fx.visible and float(fx.get("ring_alpha")) > 0.0, "the ring is visible during calibration")
	u.check(float(fx.get("ring_scale")) < 0.9, "the ring still grows before the step")
	var ring: Control = hud.get("reload_ring") as Control
	u.check(ring != null and bool(ring.call(&"is_active")), "the authoritative HUD ring is active")

	var step_frames: int = await _wait_for(func() -> bool: return int(fx.get("step_count")) >= 1, 90)
	u.data["step_frames"] = step_frames
	u.check(step_frames > 0 and int(fx.get("step_count")) == 1, "calibration emits exactly one step pulse")
	var step_flash: int = await _wait_for(func() -> bool: return float(fx.get("core_alpha")) > 0.0, 12)
	u.check(step_flash < 12, "the step flashes the white core")
	var step_motes: int = await _wait_for(func() -> bool: return float(fx.get("mote_alpha")) > 0.0, 12)
	u.check(step_motes < 12, "the step releases the energy motes")

	var finish_frames: int = await _wait_for(func() -> bool: return int(fx.get("finish_count")) >= 1, 120)
	u.data["finish_frames"] = finish_frames
	u.check(finish_frames > 0 and int(fx.get("finish_count")) == 1, "axe calibration finishes once")
	u.check(String(fx.get("phase")) == "finish", "the finish flash plays after reload_finished")
	var finish_flash: int = await _wait_for(func() -> bool: return float(fx.get("core_alpha")) > 0.0, 12)
	u.check(finish_flash < 12, "the finish flash has a white core")
	u.check(float(fx.get("flow_alpha")) <= 0.0, "the tactical axe has no laser flow")
	await u.frames(30)
	u.check(String(fx.get("phase")) == "idle" and not fx.visible, "the axe effect clears without residue")
	u.check(float(fx.get("ring_alpha")) <= 0.001 and float(fx.get("core_alpha")) <= 0.001,
		"all axe layers fade to zero")
	u.check(not bool(ring.call(&"is_active")), "the HUD ring clears after the axe calibration")
	var reserve_after: Dictionary = weapons.get("reserve") as Dictionary
	var magazine_after: Dictionary = weapons.get("magazine") as Dictionary
	u.check(reserve_after == reserve_before and magazine_after == magazine_before,
		"the effect creates or spends no ammunition")
	u.check(float(weapons.get("_melee_cooldown")) <= cooldown_before + 0.001,
		"the effect does not change the swing cooldown")
	intent.set(&"reload", false)


func _check_laser_flow() -> void:
	await _select_laser()
	u.check(String((weapons.get("current") as Resource).get("id")) == "laser_axe",
		"the laser axe is in hand")
	var steps_before: int = int(fx.get("step_count"))
	var finishes_before: int = int(fx.get("finish_count"))
	intent.set(&"reload", true)
	await u.frames(2)
	u.check(bool(fx.get("active")) and String(fx.get("kind")) == "laser_axe",
		"laser axe R starts the same effect with its own kind")
	await u.frames(6)
	u.check(float(fx.get("ring_scale")) > 0.0, "the laser ring is growing")
	await _wait_for(func() -> bool: return int(fx.get("step_count")) > steps_before, 150)
	await _wait_for(func() -> bool: return int(fx.get("finish_count")) > finishes_before, 150)
	u.check(int(fx.get("finish_count")) == finishes_before + 1, "laser axe calibration finishes once")
	var flow_seen: int = await _wait_for(func() -> bool: return float(fx.get("flow_alpha")) > 0.0, 12)
	u.check(flow_seen < 12, "the laser axe adds the blade flow ribbon")
	await u.frames(40)
	u.check(String(fx.get("phase")) == "idle" and not fx.visible, "the laser flow clears with the effect")
	intent.set(&"reload", false)
	await _end_overclock()


func _check_switch_cancel() -> void:
	await _select_axe()
	var cancels_before: int = int(fx.get("cancel_count"))
	var finishes_before: int = int(fx.get("finish_count"))
	intent.set(&"reload", true)
	await u.frames(3)
	intent.set(&"reload", false)
	u.check(bool(fx.get("active")), "a fresh axe calibration is running before the switch")
	intent.set(&"weapon_slot", 2)
	await u.frames(3)
	intent.set(&"weapon_slot", 0)
	u.check(int(fx.get("cancel_count")) == cancels_before + 1, "switching cancels the calibration effect")
	u.check(String(fx.get("cancel_reason")) == "switch", "the cancel reason is the weapon switch")
	u.check(int(fx.get("finish_count")) == finishes_before, "a cancelled calibration never plays the finish flash")
	await u.frames(20)
	u.check(not fx.visible and float(fx.get("ring_alpha")) <= 0.001, "the cancelled ring leaves no residue")


func _check_death_cancel() -> void:
	await _select_axe()
	var cancels_before: int = int(fx.get("cancel_count"))
	intent.set(&"reload", true)
	await u.frames(3)
	intent.set(&"reload", false)
	bus.player_died.emit(&"check")
	await u.frames(2)
	u.check(int(fx.get("cancel_count")) == cancels_before + 1, "death cancels the calibration effect")
	u.check(String(fx.get("cancel_reason")) == "death", "the cancel reason is death")
	await u.frames(20)
	u.check(not fx.visible, "death leaves no calibration residue")


func _check_overclock_cancel() -> void:
	await _select_axe()
	var cancels_before: int = int(fx.get("cancel_count"))
	intent.set(&"reload", true)
	await u.frames(3)
	intent.set(&"reload", false)
	bus.overclock_started.emit()
	await u.frames(2)
	u.check(int(fx.get("cancel_count")) == cancels_before + 1, "overclock start cancels the calibration effect")
	u.check(String(fx.get("cancel_reason")) == "overclock", "the cancel reason is overclock")
	bus.overclock_ended.emit()
	await u.frames(20)
	u.check(not fx.visible, "overclock transitions leave no calibration residue")
	# Clear the still-running authoritative calibration so it cannot leak into the next check.
	intent.set(&"weapon_slot", 2)
	await u.frames(4)
	intent.set(&"weapon_slot", 0)
	await u.frames(4)


func _check_watchdog() -> void:
	var cancels_before: int = int(fx.get("cancel_count"))
	var finishes_before: int = int(fx.get("finish_count"))
	bus.reload_started.emit(&"axe", false)
	await u.frames(2)
	u.check(bool(fx.get("active")), "a bare start event opens the effect")
	var frames: int = await _wait_for(func() -> bool: return String(fx.get("cancel_reason")) == "watchdog", 90)
	u.data["watchdog_frames"] = frames
	u.check(frames > 0 and int(fx.get("cancel_count")) == cancels_before + 1,
		"an unfinished calibration fades on the 1.0 s watchdog")
	u.check(int(fx.get("finish_count")) == finishes_before, "the watchdog never fakes a finish")
	await u.frames(20)
	u.check(not fx.visible, "the watchdog fade leaves no residue")


func _check_firearms_ignored() -> void:
	var cancels_before: int = int(fx.get("cancel_count"))
	var shots_before: int = int(fx.get("step_count"))
	bus.reload_started.emit(&"glock", false)
	bus.reload_step.emit(&"glock", &"mag_out")
	await u.frames(3)
	u.check(not bool(fx.get("active")) and String(fx.get("phase")) == "idle",
		"firearm reloads do not open the melee calibration effect")
	u.check(int(fx.get("step_count")) == shots_before, "firearm steps never pulse the melee effect")
	u.check(int(fx.get("cancel_count")) == cancels_before, "firearm reloads do not count as cancels")


func _check_chapter_tint() -> void:
	var palette := {
		1: Color(0.271, 0.902, 0.980),
		2: Color(0.984, 0.863, 0.341),
		3: Color(0.941, 0.761, 0.310),
		4: Color(0.949, 0.788, 0.298),
	}
	for chapter: int in [2, 3, 4, 1]:
		director.call(&"set_chapter", chapter)
		await u.frames(2)
		var got: Color = fx.get("chapter_color") as Color
		var want: Color = palette[chapter]
		u.check(absf(got.r - want.r) <= 0.02 and absf(got.g - want.g) <= 0.02
			and absf(got.b - want.b) <= 0.02, "chapter %d tints the calibration ring" % chapter)
	var theme: Resource = load("res://game/data/chapters/c2.tres") as Resource
	director.call(&"set_chapter", 2)
	await u.frames(2)
	var accent: Color = theme.get(&"hud_accent_color") as Color
	var ring_got: Color = fx.get("chapter_color") as Color
	u.check(absf(ring_got.r - accent.r) <= 0.02 and absf(ring_got.g - accent.g) <= 0.02,
		"chapter 2 tint matches ChapterTheme.hud_accent_color")
	director.call(&"set_chapter", 1)
	await u.frames(2)


func _check_camera_strength_zero() -> void:
	if feedback == null:
		return
	var saved: float = float(feedback.get("camera_strength"))
	feedback.set("camera_strength", 0.0)
	await _select_axe()
	var steps_before: int = int(fx.get("step_count"))
	intent.set(&"reload", true)
	await u.frames(3)
	intent.set(&"reload", false)
	await _wait_for(func() -> bool: return int(fx.get("step_count")) > steps_before, 90)
	u.check(absf(float(fx.get("_kick"))) <= 0.0001,
		"camera strength 0 disables the step kick while the ring stays visible")
	u.check(float(fx.get("ring_alpha")) > 0.0, "the ring itself survives camera strength 0")
	await _wait_for(func() -> bool: return String(fx.get("phase")) == "idle", 150)
	feedback.set("camera_strength", saved)


func _check_level_clear() -> void:
	bus.reload_started.emit(&"axe", false)
	await u.frames(3)
	u.check(bool(fx.get("active")), "a calibration is running before the level clear")
	bus.level_started.emit(&"check", 1)
	await u.frames(2)
	u.check(not bool(fx.get("active")) and String(fx.get("phase")) == "idle",
		"level start hard-clears the calibration effect")
	u.check(not fx.visible and float(fx.get("ring_alpha")) <= 0.001,
		"the level clear leaves no transparent residue")


func _select_axe() -> void:
	weapons.call(&"select_slot", 1)
	await u.frames(20)


func _select_laser() -> void:
	player.set(&"overclock", float((player.get("balance") as Object).get("overclock_max")))
	player.call(&"start_overclock")
	await u.frames(6)


func _end_overclock() -> void:
	if bool(player.call(&"overclock_active")):
		player.set(&"overclock_remaining", 0.01)
		await u.frames(8)


func _wait_for(predicate: Callable, max_frames: int) -> int:
	var frames: int = 0
	while frames < max_frames and not bool(predicate.call()):
		await u.frames(1)
		frames += 1
	return frames
