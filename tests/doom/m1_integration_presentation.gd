extends SceneTree
## M1 presentation wiring: FX-02/FX-03 modules and AUD-03 components are mounted in the real
## directors and respond to real level events (weapon fire, explosion, cues, damage, voice).
##   engine-cli check run --project <game> --script <game>/tests/doom/m1_integration_presentation.gd --label IMP-05 --headless

const Util = preload("res://tests/doom/check_util.gd")

var held: Array = []
var voices: Array = []
var lines: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	await u.enter_main(true, &"root")
	var game: Node = u.game_root()
	var level: Node3D = game.get("level")
	var player: Node3D = game.get("player")
	player.call(&"set_input_owner", &"script")
	var effects: Node = game.get_node("EffectsDirector")
	var audio: Node = game.get_node("AudioDirector")
	var weapon_fx: Node = effects.get_node_or_null("WeaponFX")
	var explosion_fx: Node = effects.get_node_or_null("ExplosionFX")
	var laser_fx: Node = effects.get_node_or_null("LaserAxeFX")
	var glitch_shards: Node = effects.get_node_or_null("GlitchShards")
	var overclock_screen: Node = effects.get_node_or_null("OverclockScreen")
	var execution_screen: Node = effects.get_node_or_null("ExecutionScreen")
	var damage_screen: Node = effects.get_node_or_null("DamageScreen")
	u.check(weapon_fx != null and explosion_fx != null and laser_fx != null, "FX-03 modules are mounted in EffectsDirector")
	u.check(glitch_shards != null and overclock_screen != null and execution_screen != null and damage_screen != null, "FX-02 modules are mounted in EffectsDirector")
	for event in [&"weapon_fired", &"surface_hit", &"explosion", &"melee_swung", &"hit_landed"]:
		u.check(int(effects.call(&"handler_count", event)) > 0, "EffectsDirector has a handler for %s" % event)
	u.check(bool(effects.call(&"has_provider", &"glitch_shards")), "GlitchShards registers the FX-02 provider")
	# Real weapon fire and surface hit in C1M1.
	var before: Dictionary = weapon_fx.call(&"stats")
	player.rotation.y = 0.0
	player.set(&"pitch", -0.7)
	(player.get_node("Head") as Node3D).rotation.x = -0.7
	var intent: Object = player.get(&"intent")
	intent.set(&"fire_pressed", true)
	await u.frames(8)
	intent.set(&"fire_pressed", false)
	var after: Dictionary = weapon_fx.call(&"stats")
	u.data["weapon_stats"] = after
	u.check(int(after["fired"]) > int(before["fired"]), "WeaponFX responds to a real shot")
	u.check(int(after["surface_hits"]) > int(before["surface_hits"]), "WeaponFX responds to a real surface hit")
	# Real explosion from the cabinet.
	var boxes: Array = level.call(&"members", &"power_box")
	var expl_before: Dictionary = explosion_fx.call(&"stats")
	if not boxes.is_empty():
		var info: Object = load("res://game/core/hit_info.gd").new()
		info.set("damage", 30.0)
		info.set("attacker", player)
		info.set("target", boxes[0])
		(boxes[0] as Node).call(&"receive_hit", info)
	await u.frames(4)
	var expl_after: Dictionary = explosion_fx.call(&"stats")
	u.data["explosion_stats"] = expl_after
	u.check(int(expl_after["played"]) > int(expl_before["played"]), "ExplosionFX responds to a real power-cabinet blast")
	# Laser axe fan and screen layers respond to their bus events.
	var swings_before := int((laser_fx.call(&"stats") as Dictionary).get("swings", 0))
	root.get_node("CombatEvents").melee_swung.emit(&"laser_axe")
	await u.frames(3)
	u.check(int((laser_fx.call(&"stats") as Dictionary).get("swings", 0)) > swings_before, "LaserAxeFX responds to a laser-axe swing")
	root.get_node("CombatEvents").overclock_started.emit()
	await u.frames(5)
	u.check(bool(overclock_screen.get(&"active")) and float(overclock_screen.get(&"level")) > 0.0, "OverclockScreen starts on overclock_started")
	root.get_node("CombatEvents").overclock_ended.emit()
	await u.frames(2)
	u.check(not bool(overclock_screen.get(&"active")), "OverclockScreen stops on overclock_ended")
	root.get_node("CombatEvents").player_damaged.emit(12.0, Vector3.FORWARD, &"check")
	await u.frames(2)
	u.check(float(damage_screen.get(&"hit")) > 0.0, "DamageScreen responds to player_damaged")
	# Feedback cues: heavy step, explosion slow motion, and T2 presentation hold.
	var feedback: Node = game.get_node("FeedbackDirector")
	var enemies: Array = level.call(&"members", &"enemy")
	if not enemies.is_empty():
		var enemy := enemies[0] as Node3D
		enemy.global_position = player.global_position + Vector3(3, 0, 0)
		root.get_node("CombatEvents").enemy_cue.emit(enemy, &"heavy_step")
		await u.frames(1)
		u.check(String((feedback.get(&"last_cue") as Dictionary).get("kind", "")) == "heavy_step", "FeedbackDirector handles heavy_step by distance")
	root.get_node("CombatEvents").explosion.emit(player.global_position + Vector3(2, 0, 0), 4.0)
	await u.frames(1)
	var explosion_cue: Dictionary = feedback.get(&"last_cue")
	var slow: Dictionary = feedback.get(&"last_time_effect")
	u.check(String(explosion_cue.get("kind", "")) == "explosion" and float(explosion_cue.get("amplitude", 0.0)) > 0.0, "FeedbackDirector shakes for a nearby explosion")
	u.check(int(slow.get("tier", 0)) == 4 and float(slow.get("scale", 1.0)) < 1.0, "explosion reuses the tier-4 slow motion")
	Engine.time_scale = 1.0
	effects.connect(&"hold_requested", func(seconds: float) -> void: held.append(seconds))
	var tier2: Object = load("res://game/core/hit_info.gd").new()
	tier2.set("tier", 2)
	root.get_node("CombatEvents").hit_landed.emit(tier2)
	await u.frames(1)
	u.check(not held.is_empty() and float(held[0]) > 0.0, "T2 hit calls EffectsDirector.hold, not a global time scale")
	# Quality setting reaches the effects budget.
	game.get_node("GraphicsQuality").call(&"apply", &"low")
	u.check(StringName(effects.get(&"quality_level")) == &"low" and is_equal_approx(float(effects.get(&"budget_scale")), 0.5), "graphics quality sets the effects budget")
	game.get_node("GraphicsQuality").call(&"apply", &"high")
	# AUD-03: both slot groups are occupied and react to the real level.
	var ambience: Node = audio.get_node_or_null("AmbienceSlot/AmbiencePlayer")
	var enemy_voices: Node = audio.get_node_or_null("AmbienceSlot/EnemyVoices")
	var voice_player: Node = audio.get_node_or_null("VoiceSlot/VoicePlayer")
	u.check(ambience != null and enemy_voices != null and voice_player != null, "AUD-03 components sit in AudioDirector slots")
	u.check(int(ambience.get(&"chapter")) == 1 and ambience.call(&"current_bed") != null, "AmbiencePlayer follows C1M1 and has a bed")
	enemy_voices.connect(&"voice_played", func(kind: StringName, family: StringName, _pos: Vector3) -> void: voices.append([kind, family]))
	if not enemies.is_empty():
		(enemies[0] as Node).call(&"_set_state", &"windup")
	await u.frames(12)
	u.data["voices"] = voices
	u.check(not voices.is_empty(), "EnemyVoices responds to a real enemy windup")
	voice_player.set(&"start_delay_s", 0.0)
	voice_player.connect(&"line_started", func(who: StringName, line_id: StringName, text: String) -> void: lines.append([who, line_id, text]))
	root.get_node("CombatEvents").level_started.emit(&"c1_m1", 1)
	await u.frames(5)
	u.data["lines"] = lines
	u.check(not lines.is_empty(), "VoicePlayer starts a protagonist line on level_started")
	u.check(not execution_screen.is_queued_for_deletion(), "ExecutionScreen stays mounted in the level graph")
	u.finish("M1_INTEGRATION_PRESENTATION_RESULT")
