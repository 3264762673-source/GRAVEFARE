extends SceneTree
## D48-AUDIO check: the three GameStudio-recalled V2 SFX (execution_impact, streak_10, mk2_core).
## Verifies delivered bytes/durations/CC0 licence/SHA receipts, the V2FeelDirector playback
## counters, the 10-kill and execution-contact hooks, the ArmorCore pickup event, the
## inactive-HUD skip, and the missing-stream fallback to the existing library cue.
##   engine-cli check run --project <game> --script <game>/tests/v2/d48_audio_check.gd \
##     --resolution 1280x720 --label D48-AUDIO --timeout 300
## Prints D48_AUDIO_RESULT checks=N failures=M.

const Util = preload("res://tests/doom/check_util.gd")
const XENO := "res://game/v2/enemies/Xeno.tscn"
const BRUTE := "res://game/v2/enemies/XenoBrute.tscn"
const HOME := Vector3(30, 0.05, 40.5)
const D48_DIR := "res://audio/d48/final"
const D48_EVIDENCE := "res://audio/d48/evidence"
const D48_SOURCES := "res://audio/d48/sources.json"
const HANDOFF := "res://audio/d48/handoff.json"
## asset id -> [min_seconds, max_seconds] design window
const ASSETS := {
	"execution_impact": [0.2, 0.5],
	"streak_10": [0.25, 0.9],
	"mk2_core": [1.0, 1.5],
}

var u: Util
var game: Node
var player: CharacterBody3D
var intent: Object
var level: Node3D
var enemies: Node3D
var v2_hud: Control
var feel: Node
var audio: Node


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	_check_assets()
	_check_sources()
	await _enter_mission()
	if feel == null or player == null:
		u.finish("D48_AUDIO_RESULT")
		return
	await _check_streak()
	await _check_execution()
	await _check_armor_core()
	await _check_skip_and_fallback()
	u.finish("D48_AUDIO_RESULT")


# ---------------------------------------------------------------- delivered assets

func _check_assets() -> void:
	for id: String in ASSETS:
		var path: String = D48_DIR.path_join(id + ".wav")
		u.check(FileAccess.file_exists(path), "delivered %s.wav exists" % id)
		u.check(ResourceLoader.exists(path), "delivered %s.wav imports as a resource" % id)
		var stream := load(path) as AudioStreamWAV
		u.check(stream != null, "%s is a WAV stream" % id)
		if stream == null:
			continue
		var seconds: float = stream.get_length()
		u.data[id + "_seconds"] = snappedf(seconds, 0.01)
		u.check(seconds >= float(ASSETS[id][0]) and seconds <= float(ASSETS[id][1]),
			"%s duration is %.2f s (design %.2f-%.2f)" % [id, seconds, ASSETS[id][0], ASSETS[id][1]])
		u.check(stream.mix_rate == 44100, "%s is 44.1 kHz" % id)
		u.check(stream.loop_mode == AudioStreamWAV.LOOP_DISABLED, "%s is a one-shot" % id)
		u.check(stream.stereo == false, "%s is mono" % id)

		var evidence_path: String = D48_EVIDENCE.path_join(id + ".json")
		u.check(FileAccess.file_exists(evidence_path), "%s production evidence retained" % id)
		var evidence: Dictionary = _json(evidence_path)
		u.check(not evidence.is_empty(), "%s evidence parses" % id)
		if evidence.is_empty():
			continue
		u.check(String(evidence.get("status", "")) == "delivered", "%s status is delivered" % id)
		var licence: Dictionary = evidence.get("output_license", {})
		u.check(String(licence.get("status", "")) == "reported", "%s output licence is reported" % id)
		u.check(String(licence.get("license", "")) == "CC0-1.0", "%s licence is CC0-1.0" % id)
		u.data[id + "_license"] = String(licence.get("license", ""))
		u.check(String(licence.get("sha256", "")) == String(evidence.get("sha256", "")),
			"%s licence record matches the delivered SHA" % id)
		u.check(String(evidence.get("sha256", "")) == FileAccess.get_sha256(path),
			"%s delivered bytes match the recorded SHA-256" % id)
		var source: Dictionary = evidence.get("source", {})
		var source_path: String = String(source.get("path", ""))
		u.check(not source_path.is_empty() and FileAccess.file_exists(source_path),
			"%s original recalled source retained" % id)
		var source_sha: String = String(source.get("sha256", ""))
		u.check(source_sha.length() == 64, "%s original source SHA-256 recorded" % id)
		u.check(String(source.get("license_status", "")) == "reported", "%s source licence is reported" % id)
		var catalog: Dictionary = source.get("source", {})
		u.check(not String(catalog.get("name", "")).is_empty(), "%s source name retained" % id)
		u.check(not String(catalog.get("author", "")).is_empty(), "%s source author retained" % id)
		u.check(String(catalog.get("license_code", "")) == "CC0-1.0", "%s catalog licence is CC0-1.0" % id)
		u.check(String(catalog.get("license_code", "")) != "unknown", "%s licence is not unknown" % id)

	var handoff: Dictionary = _json(HANDOFF)
	u.check(not handoff.is_empty(), "batch handoff.json exists")
	var assets: Dictionary = handoff.get("assets", {})
	for id: String in ASSETS:
		var record: Dictionary = assets.get(id, {})
		u.check(String(record.get("status", "")) == "delivered", "handoff marks %s delivered" % id)
		u.check(String(record.get("final_path", "")).ends_with(id + ".wav"), "handoff final path points at %s" % id)


func _check_sources() -> void:
	u.check(FileAccess.file_exists(D48_SOURCES), "audio/d48/sources.json retained")
	var sources: Dictionary = _json(D48_SOURCES)
	u.check(not sources.is_empty(), "sources.json parses")
	for id: String in ASSETS:
		var row: Dictionary = sources.get(id, {})
		u.check(not row.is_empty(), "sources.json lists %s" % id)
		u.check(String(row.get("license", "")) == "CC0-1.0", "sources.json %s is CC0-1.0" % id)
		u.check(String(row.get("source_sha256", "")).length() == 64, "sources.json %s source SHA" % id)
		u.check(String(row.get("final_sha256", "")).length() == 64, "sources.json %s final SHA" % id)


# ---------------------------------------------------------------- runtime wiring

func _enter_mission() -> void:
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
	enemies = level.get_node("Enemies") as Node3D
	v2_hud = game.get_node("HudLayer/V2Hud") as Control
	feel = v2_hud.get_node_or_null("V2FeelDirector")
	audio = get_first_node_in_group(&"audio_director")
	u.check(feel != null, "V2 HUD creates the V2 feel node")
	u.check(feel != null and feel.has_method(&"play_d48_cue"), "feel node exposes D48 playback")
	u.check(feel != null and feel.has_method(&"play_armor_core"), "feel node exposes the armor-core cue")
	u.check(audio != null and bool(audio.call(&"has_cue", &"kill_confirm")), "existing kill_confirm cue is kept")
	var mission: Node = level.get_node_or_null("Mission")
	if mission != null:
		mission.set_process(false)
		mission.set_physics_process(false)
	player.call(&"set_input_owner", &"script")
	player.set(&"invulnerable", true)
	for node: Node in enemies.get_children():
		node.queue_free()
	await u.frames(6)
	# Let the 2 s mission title card finish so the gameplay HUD (and its feel node) is visible.
	await u.frames(140)
	u.data["v2_mode"] = bool(game.get(&"v2_mode"))
	u.data["level_id"] = str(level.get(&"level_id"))
	u.data["hud_visible"] = v2_hud.visible
	u.data["feel_visible_parent"] = feel.call(&"visible_parent") != null
	u.data["mission_present"] = level.get_node_or_null("Mission") != null
	u.data["d48_audio_active"] = bool(feel.get(&"d48_audio_active"))
	u.check(v2_hud.visible, "V2 gameplay HUD is visible after the title card")


func _check_streak() -> void:
	_place_player()
	var base: int = int(feel.get(&"streak"))
	var need: int = 10 - (base % 10)
	var mobs: Array[Node3D] = []
	# Two extra mobs stay alive so this threshold check never rolls into the one-shot final beat.
	for i in need + 2:
		var angle := float(i) * TAU / float(maxi(need + 2, 1))
		mobs.append(_spawn(XENO, "D48Mob%d" % i, Vector3(cos(angle) * 3.2, 0, sin(angle) * 3.2)))
	await u.frames(4)
	var before: int = int((feel.get(&"d48_play_counts") as Dictionary).get("streak_10", 0))
	for i in need:
		_kill(mobs[i], Vector3.FORWARD)
		await u.frames(1)
	await u.frames(1)
	u.check(int(feel.get(&"streak")) >= 10, "ten-kill threshold reached")
	u.check(int((feel.get(&"d48_play_counts") as Dictionary).get("streak_10", 0)) == before + 1,
		"streak_10 plays exactly once at the threshold")
	var last: Dictionary = feel.get(&"last_d48_cue")
	u.check(String(last.get("id", "")) == "streak_10", "last D48 cue is streak_10")
	u.check(String((feel.get(&"last_cue") as Dictionary).get("tag", "")) == "streak",
		"existing kill_confirm streak cue still plays")
	u.check(int(feel.get(&"d48_played")) >= 1, "D48 playback was requested")


func _check_execution() -> void:
	_place_player()
	var brute := _spawn(BRUTE, "D48FinisherBrute", Vector3(0, 0, -2.6))
	await u.frames(4)
	brute.call(&"stagger_for", 3.0)
	brute.call(&"open_finisher_window", 3.0)
	await u.frames(2)
	var before: int = int((feel.get(&"d48_play_counts") as Dictionary).get("execution_impact", 0))
	player.call(&"start_execution", brute)
	var guard: int = 0
	while int(feel.get(&"execution_contacts")) < 1 and guard < 180:
		await u.frames(1)
		guard += 1
	await u.frames(1)
	u.check(int(feel.get(&"execution_contacts")) >= 1, "execution reached its blade contact")
	u.check(int((feel.get(&"d48_play_counts") as Dictionary).get("execution_impact", 0)) == before + 1,
		"execution_impact plays once on the contact frame")
	u.check(String((feel.get(&"last_d48_cue") as Dictionary).get("id", "")) == "execution_impact",
		"last D48 cue is execution_impact")
	guard = 0
	while bool(player.get(&"locked")) and guard < 240:
		await u.frames(1)
		guard += 1


func _check_armor_core() -> void:
	var core: Node = get_first_node_in_group(&"d47_armor_core")
	u.check(core != null, "V2 Hall armor core is present")
	if core == null:
		return
	core.set(&"revealed", true)
	var before: int = int((feel.get(&"d48_play_counts") as Dictionary).get("mk2_core", 0))
	var collected: bool = bool(core.call(&"collect", player))
	await u.frames(2)
	u.check(collected, "armor core grants Mk.II")
	u.check(int((feel.get(&"d48_play_counts") as Dictionary).get("mk2_core", 0)) == before + 1,
		"mk2_core plays once on the ArmorCore pickup event")
	u.check(String((feel.get(&"last_d48_cue") as Dictionary).get("id", "")) == "mk2_core",
		"last D48 cue is mk2_core")
	var again: bool = bool(core.call(&"collect", player))
	await u.frames(1)
	u.check(not again, "a second collect is refused")
	u.check(int((feel.get(&"d48_play_counts") as Dictionary).get("mk2_core", 0)) == before + 1,
		"Mk.II cue is not replayed after the single grant")


func _check_skip_and_fallback() -> void:
	var skip_before: int = int(feel.get(&"d48_skipped"))
	var cue_before: int = int((feel.get(&"d48_play_counts") as Dictionary).get("execution_impact", 0))
	v2_hud.visible = false
	var skipped: bool = bool(feel.call(&"play_d48_cue", &"execution_impact", Vector3.ZERO, 0.0, 1.0, "skip_probe"))
	v2_hud.visible = true
	u.check(not skipped, "inactive V2 HUD skips the cue")
	u.check(int(feel.get(&"d48_skipped")) == skip_before + 1, "skip is counted")
	u.check(int((feel.get(&"d48_play_counts") as Dictionary).get("execution_impact", 0)) == cue_before,
		"a skipped cue does not count as played")

	var fallback_before: int = int(feel.get(&"d48_fallbacks"))
	feel.set(&"d48_stream_dir", "res://audio/d48/__missing__")
	var fallback_ok: bool = bool(feel.call(&"play_d48_cue", &"streak_10", Vector3.ZERO, 0.0, 1.0, "missing_probe"))
	u.check(not fallback_ok, "a missing delivered stream is not reported as played")
	u.check(int(feel.get(&"d48_fallbacks")) == fallback_before + 1, "missing stream is counted as a fallback")
	var fallback: Dictionary = feel.get(&"last_d48_fallback")
	u.check(String(fallback.get("fallback", "")) == "kill_confirm", "missing streak_10 falls back to kill_confirm")
	u.check(String((feel.get(&"last_cue") as Dictionary).get("id", "")) == "kill_confirm",
		"the fallback actually plays the existing library cue")
	feel.set(&"d48_stream_dir", D48_DIR)
	var restored: bool = bool(feel.call(&"play_d48_cue", &"streak_10", Vector3.ZERO, 0.0, 1.0, "restore_probe"))
	u.check(restored, "the delivered stream plays again once the folder is restored")

	# The check runner uses the Dummy audio driver, so the node normally records requests without
	# starting voices. Force the real player path once to prove both pools are wired.
	feel.set(&"d48_audio_active", true)
	var spatial_ok: bool = bool(feel.call(&"play_d48_cue", &"execution_impact",
		player.global_position + Vector3.FORWARD, -1.0, 1.0, "driver_probe"))
	var flat_ok: bool = bool(feel.call(&"play_d48_cue", &"streak_10", Vector3.ZERO, 0.0, 1.0, "driver_probe"))
	feel.set(&"d48_audio_active", false)
	u.check(spatial_ok, "positional playback request succeeds with the driver enabled")
	u.check(flat_ok, "flat playback request succeeds with the driver enabled")
	u.check((feel.get(&"_d48_spatial") as Array).size() >= 1, "execution_impact starts a 3D voice")
	u.check((feel.get(&"_d48_flat") as Array).size() >= 1, "streak_10 starts a flat voice")


# ---------------------------------------------------------------- helpers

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
	info.set(&"normal", -direction)
	info.set(&"weapon_id", &"chainsword")
	info.set(&"is_melee", true)
	info.set(&"tier", 2)
	info.set(&"damage", 9999.0)
	info.set(&"killed", true)
	info.set(&"overkill", false)
	var rules: Object = (load("res://game/core/combat_rules.gd") as Script).new()
	rules.call(&"resolve", info)


func _json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed as Dictionary if parsed is Dictionary else {}
