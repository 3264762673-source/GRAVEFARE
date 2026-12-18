extends SceneTree
## D47-FEEL check: V2 kill feel (docs/execution/D47-FEEL.md).
## Drives real kills through CombatRules.resolve in the real V2 mission, then asserts the
## presentation-only streak counter/threshold, elite/execution hit-stop, camera kick, kill cue,
## one-shot final-kill slow motion, time-scale recovery, the HUD "连杀 ×N" callout, the retained
## GameStudio audio receipts and the extra gore layer. Screenshots: d47_kill, d47_streak,
## d47_finisher.
##   engine-cli check run --project <game> --script <game>/tests/v2/d47_feel_check.gd \
##     --resolution 1280x720 --label D47-FEEL

const Util = preload("res://tests/doom/check_util.gd")
const XENO := "res://game/v2/enemies/Xeno.tscn"
const BRUTE := "res://game/v2/enemies/XenoBrute.tscn"
const HOME := Vector3(30, 0.05, 40.5)

var u: Util
var game: Node
var player: CharacterBody3D
var intent: Object
var level: Node3D
var enemies: Node3D
var v2_hud: Control
var feel: Node
var audio: Node
var feedback: Node
var camera: Camera3D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	await u.enter_main(false)
	game = u.game_root()
	game.get_node("MenuLayer/Menus").call(&"start_mission")
	await u.frames(40)
	level = game.get("level") as Node3D
	var intro: Node = level.get_node_or_null("IntroShot")
	if intro != null:
		intro.call(&"skip")
	await u.frames(4)
	player = game.get("player") as CharacterBody3D
	intent = player.get("intent")
	camera = player.get("camera") as Camera3D
	enemies = level.get_node("Enemies") as Node3D
	feedback = game.get_node("FeedbackDirector")
	v2_hud = game.get_node("HudLayer/V2Hud") as Control
	feel = v2_hud.get_node_or_null("V2FeelDirector")
	audio = get_first_node_in_group(&"audio_director")
	# Keep the fixture deterministic: no swarm director spawns, no player damage.
	var mission: Node = level.get_node_or_null("Mission")
	if mission != null:
		mission.set_process(false)
		mission.set_physics_process(false)
	player.call(&"set_input_owner", &"script")
	player.set(&"invulnerable", true)
	for node: Node in enemies.get_children():
		node.queue_free()
	await u.frames(6)
	# Let the 2 s mission title card finish so the screenshots show the HUD callout cleanly.
	await u.frames(140)

	_check_wiring()
	await _elite_kill_check()
	await _streak_check()
	await _final_kill_check()
	await _finisher_check()

	u.check(is_equal_approx(Engine.time_scale, 1.0), "time scale back to 1.0 at the end")
	u.finish("D47_FEEL_RESULT")


# ---------- checks ----------

func _check_wiring() -> void:
	u.check(feel != null, "V2 HUD creates the V2 feel node")
	u.check(feel != null and feel.is_in_group(&"v2_feel"), "feel node is in the v2_feel group")
	u.check(feedback != null, "base FeedbackDirector present")
	u.check(audio != null, "AudioDirector present")
	u.check(audio != null and bool(audio.call(&"has_cue", &"kill_confirm")), "existing kill_confirmation cue present")
	u.check(audio != null and bool(audio.call(&"has_cue", &"hit_flesh_heavy")), "existing heavy-flesh impact cue present")
	u.check(
			FileAccess.file_exists("res://audio/d47/evidence/d47_elite_impact.json"),
			"GameStudio elite-impact recall/generation receipt retained"
	)
	u.check(
			FileAccess.file_exists("res://audio/d47/evidence/d47_streak_cue.json"),
			"GameStudio streak-cue recall/generation receipt retained"
	)
	u.check(ResourceLoader.exists("res://audio/sfx/impact/kill_confirm_01.wav"), "kill cue stream resource exists")
	u.check(v2_hud != null and bool(v2_hud.call(&"streak_visible")) == false, "streak callout starts hidden")
	u.check(int(feel.get(&"streak")) == 0, "streak starts at 0")
	u.check(int(feel.get(&"gore_layers")) == 0, "no extra gore layers before a kill")


func _elite_kill_check() -> void:
	_place_player()
	var elite := _spawn(BRUTE, "D47Elite", Vector3(0, 0, -3.2))
	await u.frames(4)
	u.check(bool(elite.call(&"is_alive")), "elite spawned alive")
	u.check(feel.get(&"streak") == 0, "streak still 0 before the first kill")
	_kill(elite, Vector3.FORWARD)
	# Read the clock and the writer's live kick synchronously: the presentation node applies both
	# inside the event, before the next idle frame.
	var clock: float = Engine.time_scale
	var writer_kick: Vector2 = feedback.call(&"active_kick")
	await u.frames(1)
	var effect: Dictionary = feel.get(&"last_time_effect")
	u.check(String(effect.get("kind", "")) == "elite_kill", "elite kill applies the elite hit-stop")
	var stop: float = float(effect.get("seconds", 0.0))
	u.check(stop >= 0.04 and stop <= 0.06, "elite hit-stop is 0.04-0.06 s (%.3f)" % stop)
	u.check(clock < 0.5, "elite kill freezes the clock briefly (%.2f)" % clock)
	u.check(int(feel.get(&"elite_kills")) == 1, "elite kill counted once")
	u.check(float(feel.get(&"last_camera_kick")) > 0.0, "elite kill kicked the camera")
	u.check(writer_kick.length() > 0.0, "camera kick reached the base feedback writer")
	var cue: Dictionary = feel.get(&"last_cue")
	u.check(String(cue.get("tag", "")) == "elite_impact", "elite kill chose the low impact cue")
	u.check(bool(audio.call(&"has_cue", StringName(cue.get("id", "")))), "elite cue id exists in the audio library")
	u.check(int(feel.get(&"gore_layers")) == 1, "elite kill added one existing-gore layer")
	u.check(int(feel.get(&"streak")) == 1, "elite kill starts the streak at 1")
	# Let the kill flash finish so the still reads the gore, not a white frame.
	await u.frames(8)
	var shot: String = await u.screenshot("d47_kill")
	u.data["d47_kill"] = shot
	await _wait_time_scale(1.0, 40)
	u.check(is_equal_approx(Engine.time_scale, 1.0), "elite hit-stop restores time scale")


func _streak_check() -> void:
	_place_player()
	var mobs: Array[Node3D] = []
	for i in 11:
		var angle := float(i) * TAU / 11.0
		mobs.append(_spawn(XENO, "D47Mob%d" % i, Vector3(cos(angle) * 3.2, 0, sin(angle) * 3.2)))
	await u.frames(5)
	var base: int = int(feel.get(&"streak"))
	for i in 9:
		_kill(mobs[i], Vector3.FORWARD)
		await u.frames(1)
	u.check(int(feel.get(&"streak")) == 10, "ten kills counted in the V2 feel node")
	u.check(int(feel.get(&"streak_events")) == 1, "first streak triggers exactly once at 10")
	u.check(int(feel.get(&"streak")) - base == 9, "nine mob kills advanced the streak by nine")
	var effect: Dictionary = feel.get(&"last_time_effect")
	u.check(String(effect.get("kind", "")) == "streak", "streak step applies its hit-stop")
	u.check(is_equal_approx(float(effect.get("seconds", 0.0)), 0.03), "streak hit-stop is 0.03 s")
	u.check(bool(v2_hud.call(&"streak_visible")), "HUD streak callout is visible")
	var text: String = String(v2_hud.call(&"streak_text"))
	u.check(text.contains("10"), "HUD streak callout reads the kill count (%s)" % text)
	u.check(float(v2_hud.call(&"streak_alpha")) > 0.9, "HUD callout starts fully opaque")
	var cue: Dictionary = feel.get(&"last_cue")
	u.check(String(cue.get("tag", "")) == "streak", "streak plays the raised kill cue")
	u.check(float(cue.get("pitch", 1.0)) > 1.0, "streak kill cue is pitched up")
	u.check(is_equal_approx(float(cue.get("pitch", 0.0)), pow(2.0, 1.0 / 12.0)), "streak cue is one semitone up")
	await u.frames(6)
	var shot: String = await u.screenshot("d47_streak")
	u.data["d47_streak"] = shot
	# 2 s fade: wait real seconds, not scaled time.
	for i in 140:
		await process_frame
	u.check(not bool(v2_hud.call(&"streak_visible")), "HUD streak callout fades out after 2 s")
	u.data["mobs_alive"] = mobs.size() - 9
	u.data["streak_after_fade"] = int(feel.get(&"streak"))


func _final_kill_check() -> void:
	var alive: Array[Node3D] = []
	for node: Node in enemies.get_children():
		if node is Node3D and node.has_method(&"is_alive") and bool(node.call(&"is_alive")):
			alive.append(node as Node3D)
	u.check(alive.size() == 2, "two mobs remain for the final-kill beat (%d)" % alive.size())
	if alive.size() < 2:
		return
	u.check(not bool(feel.get(&"final_slowmo_triggered")), "no final slow motion while another enemy lives")
	_kill(alive[0], Vector3.FORWARD)
	await u.frames(2)
	u.check(not bool(feel.get(&"final_slowmo_triggered")), "killing one of two does not trigger the final beat")
	_kill(alive[1], Vector3.FORWARD)
	await u.frames(2)
	u.check(bool(feel.get(&"final_slowmo_triggered")), "last living enemy triggers the final slow motion")
	var effect: Dictionary = feel.get(&"last_time_effect")
	u.check(String(effect.get("kind", "")) == "final_kill", "final beat uses its own time effect")
	u.check(is_equal_approx(float(effect.get("seconds", 0.0)), 0.12), "final slow motion lasts 0.12 s")
	u.check(Engine.time_scale < 0.5, "final beat slows the game clock")
	u.check(String((feel.get(&"last_cue") as Dictionary).get("tag", "")) == "final_impact", "final beat plays a low impact cue")
	# The slow motion restores immediately after 0.12 real seconds.
	for i in 14:
		await process_frame
	u.check(is_equal_approx(Engine.time_scale, 1.0), "final slow motion restores time scale to 1.0")
	u.check(int(feel.get(&"time_effects_applied")) >= 3, "elite + streak + final time effects were applied")


func _finisher_check() -> void:
	_place_player()
	var brute := _spawn(BRUTE, "D47FinisherBrute", Vector3(0, 0, -2.6))
	await u.frames(4)
	brute.call(&"stagger_for", 3.0)
	brute.call(&"open_finisher_window", 3.0)
	await u.frames(2)
	u.check(bool(brute.call(&"is_executable")), "elite is executable")
	player.call(&"start_execution", brute)
	await u.frames(2)
	u.check(player.get(&"execution_kind") == &"cinematic", "cinematic finisher started")
	u.check(int(feel.get(&"executions")) == 1, "execution_started counted")
	# The cinematic stage's own opening slow motion must survive; our 0.04-0.06 s hit-stop lands
	# on the blade contact below instead of stomping the stage's 0.25 opening.
	u.check(Engine.time_scale < 0.5, "cinematic opening slow motion is preserved (%.2f)" % Engine.time_scale)
	u.check(int(feel.get(&"gore_layers")) >= 2, "execution added a second existing-gore layer")
	u.check(String((feel.get(&"last_cue") as Dictionary).get("tag", "")) == "execution_impact", "execution plays the low impact cue")
	var stage: Node = player.get(&"_execution_stage")
	u.check(stage != null, "FinisherStage is live")
	if stage == null:
		return
	for i in 20:
		await u.frames(1)
	var shot: String = await u.screenshot("d47_finisher")
	u.data["d47_finisher"] = shot
	# Wait for the blade contact (inside the stage) and assert the contact punctuation.
	var guard: int = 0
	while int(stage.get(&"contacts")) < 1 and guard < 120:
		await u.frames(1)
		guard += 1
	await u.frames(1)
	u.check(int(stage.get(&"contacts")) >= 1, "finisher reached a blade contact")
	u.check(int(feel.get(&"execution_contacts")) == 1, "contact callback punctuates the blade hit once")
	var contact_effect: Dictionary = feel.get(&"last_time_effect")
	u.check(String(contact_effect.get("kind", "")) == "execution_contact", "contact uses its own hit-stop record")
	u.check(float(contact_effect.get("seconds", 0.0)) >= 0.04 and float(contact_effect.get("seconds", 0.0)) <= 0.06, "execution contact hit-stop is 0.04-0.06 s")
	u.check(float(feel.get(&"last_applied_scale")) < 0.5, "execution contact applied the slow scale (%.2f)" % float(feel.get(&"last_applied_scale")))
	u.check(int(feel.get(&"gore_layers")) >= 3, "contact added a third existing-gore layer")
	# Finish the shot: player unlocked, time restored, HUD/feel still consistent.
	guard = 0
	while bool(player.get(&"locked")) and guard < 240:
		await u.frames(1)
		guard += 1
	u.check(not bool(player.get(&"locked")), "finisher returned control")
	await _wait_time_scale(1.0, 60)
	u.check(is_equal_approx(Engine.time_scale, 1.0), "time scale back to 1.0 after the finisher")
	u.check(int(feel.get(&"streak")) >= 11, "execution kill continued the streak")


# ---------- helpers ----------

func _place_player() -> void:
	player.global_position = HOME
	player.rotation.y = 0.0
	player.set(&"pitch", 0.0)
	(player.get("head") as Node3D).rotation.x = 0.0
	player.set(&"velocity", Vector3.ZERO)
	intent.call(&"clear")


func _spawn(path: String, node_name: String, offset: Vector3) -> Node3D:
	var enemy := (load(path) as PackedScene).instantiate() as Node3D
	enemy.name = node_name
	enemies.add_child(enemy)
	enemy.global_position = HOME + offset
	var to := HOME - enemy.global_position
	enemy.rotation.y = atan2(-to.x, -to.z) if Vector2(to.x, to.z).length() > 0.01 else 0.0
	return enemy


func _kill(enemy: Node3D, direction: Vector3) -> void:
	if enemy == null or not is_instance_valid(enemy) or not bool(enemy.call(&"is_alive")):
		return
	var info: Object = (load("res://game/core/hit_info.gd") as Script).new()
	info.set(&"attacker", player)
	info.set(&"target", enemy)
	info.set(&"position", enemy.global_position + Vector3.UP * 1.2)
	info.set(&"direction", direction)
	info.set(&"damage", 99999.0)
	info.set(&"weapon_id", &"bolter")
	(load("res://game/core/combat_rules.gd") as Script).call(&"resolve", info)


func _wait_time_scale(wanted: float, limit: int) -> void:
	var guard: int = 0
	while not is_equal_approx(Engine.time_scale, wanted) and guard < limit:
		await process_frame
		guard += 1
