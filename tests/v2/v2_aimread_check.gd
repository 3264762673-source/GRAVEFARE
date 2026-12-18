extends SceneTree
## D40-AIMREAD (docs/execution/D40-AIMREAD.md; PT-D40D fix), rendered, from the real entry scene:
## V2 crosshair aim read and the training step-2 shooting cues, with real bolter shots in the
## training room. The crosshair turns red (1.35x) on a live target, yellow on a head, back to white
## off it, and never tints on a wall or a dead target; the step-2 ring is small, pulses off target
## and stops (solid red) on target; two misses in a row show the miss hint once, a miss flashes the
## grey tick, a hit resets the streak; the target health bar shows while wounded and hides on death;
## classic chapters keep the white, unscaled crosshair.
##   engine-cli check run --project <game> --script <game>/tests/v2/v2_aimread_check.gd --label D40-AIMREAD
## Prints V2_AIMREAD_RESULT checks=N failures=M.

const Util = preload("res://tests/doom/check_util.gd")
const HINT_DEFAULT := "没打中——把准星移到靶子身上，准星变红再开火"

var u: Util
var game: Node
var player: CharacterBody3D
var intent: Object
var level: Node
var mission: Node
var overlay: Node
var tint: Node
var crosshair: Control
var hits: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	await u.enter_main(false)
	game = u.game_root()
	player = game.get("player")
	var bus: Node = root.get_node("/root/CombatEvents")
	bus.connect(&"hit_landed", func(_info: Object) -> void: hits += 1)
	game.set("v2_intro_enabled", false)
	game.call(&"start_v2_training")
	await _frames(10)
	level = game.get("level")
	mission = level.get_node("Mission")
	overlay = level.get_node("Overlay")
	mission.call(&"_end_staging")
	mission.call(&"_enter", 2)
	player.call(&"set_input_owner", &"script")
	player.set(&"invulnerable", true)
	intent = player.get("intent")
	var v2_hud: Node = game.get("v2_hud")
	tint = v2_hud.call(&"crosshair_tint")
	crosshair = game.get_node("HudLayer/Hud/Crosshair") as Control
	u.check(
			tint != null and crosshair != null,
			"V2 HUD carries the crosshair tint and the classic crosshair exists"
	)
	var t0: Node3D = level.get_node("Enemies/Targets/Target_0")
	var t1: Node3D = level.get_node("Enemies/Targets/Target_1")
	var wall_point := t0.global_position + Vector3(0, 7.0, -8.0)
	# --- Off target (wall): white, 1x, ring pulses small.
	_aim(wall_point)
	await _frames(6)
	u.check(String(tint.get("state")) == "", "wall: no aim state (%s)" % String(tint.get("state")))
	u.check(
			_is_white(),
			"wall: crosshair stays white at 1x (%s, %s)"
			% [str(crosshair.modulate), str(crosshair.scale)]
	)
	var radii := await _ring_radii(20)
	u.check(not bool(overlay.get("ring_on_target")), "off target: the ring reads off-target")
	u.check(
			radii.max() - radii.min() > 0.5,
			"off target: the ring pulses (%.1f-%.1f px)" % [radii.min(), radii.max()]
	)
	u.check(
			radii.max() <= 21.0,
			"the ring stays small: radius <= 21 px, inside the 42 px PT-D40D miss (%.1f)"
			% radii.max()
	)
	u.data["shot_off_target"] = await u.screenshot("d40_aimread_off_target")
	# Probe: what the zero-spread ray sees at torso heights from the spawn (behind the rail).
	var probe: Array = []
	for h in [0.8, 1.05, 1.4]:
		_aim(t0.global_position + Vector3(0, h, 0))
		await _frames(2)
		var q: Dictionary = player.get("weapons").call(&"aim_query")
		probe.append("%.2f:%s" % [h, str(q.get("collider", "none"))])
	u.data["aim_probe_from_spawn"] = probe
	# Stand at the firing line like a tester (the rail's 1.4 m blocker covers low aim from the spawn).
	player.global_position = Vector3(9.0, 0.0, 24.9)
	player.velocity = Vector3.ZERO
	await _frames(4)
	# --- On a live target (torso): red, 1.35x, ring solid red without pulse.
	_aim(t0.global_position + Vector3(0, 1.05, 0))
	await _frames(6)
	u.check(
			String(tint.get("state")) == "enemy",
			"live target: aim state enemy (%s)" % String(tint.get("state"))
	)
	u.check(
			crosshair.modulate.is_equal_approx(tint.get("enemy_color")) and crosshair.scale.x > 1.2,
			"live target: crosshair red and larger (%s, %s)"
			% [str(crosshair.modulate), str(crosshair.scale)]
	)
	radii = await _ring_radii(20)
	u.check(bool(overlay.get("ring_on_target")), "on target: the ring reads on-target")
	u.check(
			radii.max() - radii.min() < 0.01,
			"on target: the ring stops pulsing (%.1f-%.1f px)" % [radii.min(), radii.max()]
	)
	u.data["shot_on_target"] = await u.screenshot("d40_aimread_on_target")
	# --- Head (weak point): yellow.
	_aim((t1.get_node("HeadHitbox") as Node3D).global_position)
	await _frames(6)
	u.check(
			String(tint.get("state")) == "weak"
			and crosshair.modulate.is_equal_approx(tint.get("weak_color")),
			"head: crosshair yellow (%s)" % String(tint.get("state"))
	)
	# --- Moving off again: back to white.
	_aim(wall_point)
	await _frames(6)
	u.check(
			_is_white() and String(tint.get("state")) == "",
			"moved off: crosshair back to white at 1x"
	)
	# --- Misses: the first flashes the tick only, the second says the hint once.
	var ticks0 := int(overlay.get("miss_ticks"))
	await _shoot()
	u.check(
			int(mission.get("miss_streak")) == 1 and not bool(mission.get("miss_hint_shown")),
			"one miss: streak 1, no hint yet"
	)
	u.check(int(overlay.get("miss_ticks")) == ticks0 + 1, "a miss flashes the grey tick")
	u.check(
			float(overlay.get("miss_tick_time")) <= 0.12
			and float(overlay.get("miss_tick_left")) <= 0.0,
			"the miss tick lasts <= 0.12 s and is gone after the shot (%.3f)"
			% float(overlay.get("miss_tick_time"))
	)
	await _shoot()
	var hint := i18n.text("v2.train.miss_hint", HINT_DEFAULT, {})
	u.check(
			bool(mission.get("miss_hint_shown")) and int(mission.get("miss_streak")) == 2,
			"two misses: the hint is shown"
	)
	u.check(
			String(overlay.get("subtitle_text")) == hint,
			"the hint is the instructor line (%s)" % String(overlay.get("subtitle_text"))
	)
	u.data["shot_miss_hint"] = await u.screenshot("d40_aimread_miss_hint")
	# --- PT-D40E: a hit on a drill target while the hint is up swaps it for "命中！" at once.
	var t2: Node3D = level.get_node("Enemies/Targets/Target_2")
	var confirm := i18n.text("v2.train.hit_confirm", "命中！", {})
	var hit_frame := -1
	var clear_frame := -1
	var hint_up_before := false
	for attempt in 5:
		_aim(t2.global_position + Vector3(0, 1.25, 0))
		await _frames(4)
		hint_up_before = String(overlay.get("subtitle_text")) == hint and bool(overlay.call(&"subtitle_visible"))
		var watched: Array[int] = await _shoot_watch(hint)
		hit_frame = watched[0]
		clear_frame = watched[1]
		if hit_frame >= 0:
			break
	u.data["hint_hit_frames"] = [hit_frame, clear_frame]
	u.check(hint_up_before and hit_frame >= 0, "the hint is still up when the target is hit (frame %d)" % hit_frame)
	u.check(
			clear_frame >= 0 and clear_frame - hit_frame <= 1,
			"a hit clears the miss hint the same or next frame (hit %d, cleared %d)" % [hit_frame, clear_frame]
	)
	u.check(
			String(overlay.get("subtitle_text")) == confirm and bool(overlay.call(&"subtitle_visible")),
			"the miss hint is replaced by the short hit line (%s)" % String(overlay.get("subtitle_text"))
	)
	u.check(bool(mission.get("miss_hint_shown")), "the miss hint stays one-shot after the hit")
	u.data["shot_hit_confirm"] = await u.screenshot("d40_aimread_hit_confirm")
	await _frames(80)
	u.check(not bool(overlay.call(&"subtitle_visible")), "the hit line is gone after about 1 s")
	_aim(wall_point)
	await _frames(4)
	await _shoot()
	await _shoot()
	u.check(
			int(mission.get("miss_streak")) >= 2 and String(overlay.get("subtitle_text")) != hint,
			"the hint is said only once (two more misses stay quiet)"
	)
	# --- A body hit resets the streak and shows the health bar.
	u.check(not bool(t0.call(&"health_bar_visible")), "an unhurt target shows no health bar")
	var hit_before := hits
	for attempt in 4:
		_aim(t0.global_position + Vector3(0, 1.05, 0))
		await _frames(4)
		await _shoot()
		if hits > hit_before:
			break
	u.check(hits > hit_before and bool(t0.call(&"is_alive")), "body hit lands, target alive")
	u.check(int(mission.get("miss_streak")) == 0, "a hit resets the miss streak")
	await _frames(2)
	u.check(
			bool(t0.call(&"health_bar_visible")) and float(t0.call(&"health_fraction")) < 0.999,
			"wounded target shows its health bar (%.2f)" % float(t0.call(&"health_fraction"))
	)
	u.check(not bool(t1.call(&"health_bar_visible")), "an unhurt neighbour shows no health bar")
	u.data["shot_health_bar"] = await u.screenshot("d40_aimread_health_bar")
	# --- Kill: the bar goes, and the dead target never tints the crosshair.
	for attempt in 4:
		if not bool(t0.call(&"is_alive")):
			break
		_aim(t0.global_position + Vector3(0, 1.05, 0))
		await _frames(4)
		await _shoot()
	u.check(not bool(t0.call(&"is_alive")), "the target dies")
	await _frames(2)
	u.check(not bool(t0.call(&"health_bar_visible")), "a dead target hides its health bar")
	_aim(t0.global_position + Vector3(0, 1.05, 0))
	await _frames(6)
	u.check(String(tint.get("state")) == "" and _is_white(), "dead target: crosshair stays white")
	_aim(t0.global_position + Vector3(0, 0.3, 0))
	await _frames(6)
	u.check(
			String(tint.get("state")) == "" and _is_white(),
			"dead target (low): crosshair stays white"
	)
	await _classic_check()
	u.finish("V2_AIMREAD_RESULT")


func _is_white() -> bool:
	return (
			crosshair.modulate.is_equal_approx(Color.WHITE)
			and crosshair.scale.is_equal_approx(Vector2.ONE)
	)


## Ring radii over `n` rendered frames.
func _ring_radii(n: int) -> Array[float]:
	var out: Array[float] = []
	for i in n:
		await process_frame
		out.append(float(overlay.get("ring_radius")))
	return out


## One bolter round, then wait out the cooldown and the end-of-frame miss judgement.
func _shoot() -> void:
	intent.set(&"fire_pressed", true)
	await process_frame
	await process_frame
	intent.set(&"fire_pressed", false)
	await _frames(30)


## One round, watched frame by frame: [frame of the first hit or -1, first frame the subtitle is no
## longer `hint` or -1] (frames counted from the trigger press).
func _shoot_watch(hint: String) -> Array[int]:
	var before := hits
	var hit_at := -1
	var clear_at := -1
	intent.set(&"fire_pressed", true)
	for i in 32:
		await process_frame
		if i == 1:
			intent.set(&"fire_pressed", false)
		if hit_at < 0 and hits > before:
			hit_at = i
		if hit_at >= 0 and clear_at < 0 and String(overlay.get("subtitle_text")) != hint:
			clear_at = i
	return [hit_at, clear_at]


func _classic_check() -> void:
	game.call(&"start_level", load(String(game.get("default_level_path"))), false)
	paused = false
	game.call(&"_set_gameplay_blocked", false)
	game.call(&"_set_gameplay_hud_visible", true)
	await _frames(10)
	u.check(not bool(game.get("v2_mode")), "classic chapter is not V2 mode")
	var lvl: Node = game.get("level")
	var enemy: Node3D = null
	for e in lvl.find_children("*", "CharacterBody3D", true, false):
		if e.is_in_group(&"enemy") and bool(e.call(&"is_alive")):
			enemy = e
			break
	u.check(enemy != null, "classic chapter has an enemy")
	if enemy != null:
		_aim(enemy.global_position + Vector3(0, 1.0, 0))
	await _frames(6)
	u.check(String(tint.get("state")) == "", "classic chapter: no aim state")
	u.check(
			_is_white(),
			"classic chapter: crosshair untinted and unscaled (%s, %s)"
			% [str(crosshair.modulate), str(crosshair.scale)]
	)
	u.check(crosshair.is_visible_in_tree(), "classic chapter: the crosshair still shows")


func _aim(point: Vector3) -> void:
	var eye: Vector3 = player.call(&"eye_position")
	var d := point - eye
	player.rotation.y = atan2(-d.x, -d.z)
	var pitch := atan2(d.y, Vector2(d.x, d.z).length())
	player.set(&"pitch", pitch)
	(player.get("head") as Node3D).rotation.x = pitch


func _frames(n: int) -> void:
	for i in n:
		await physics_frame
