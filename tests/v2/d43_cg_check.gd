extends SceneTree
## D-43 CG cutscenes (docs/execution/D43-CG.md): the two generated clips, the fullscreen
## CutscenePlayer, the M1 first-entry handoff and the M5 witch reveal. Rendered check:
##   engine-cli check run --project <game> --script <game>/tests/v2/d43_cg_check.gd \
##       --resolution 1280x720 --realtime --timeout 300 --label D43-CG
## Covers: OGV/MP4 exist; OGV duration 5-10 s and decodes (frames change); the first M1 entry
## plays the intro CG while the mission waits; the clip ends naturally -> mission starts in first
## person; any key skips; a missing clip falls back to the authored 3D IntroShot; M5's first
## `boss` phase plays the witch CG (fight paused behind it) and skips back into the fight; the
## boss CG is consumed once. Screenshots are saved for visual review.

const Util = preload("res://tests/doom/check_util.gd")
const M5_PATH := "res://game/v2/spire/V2Spire.tscn"
const INTRO_CG := "res://assets/video/intro_cg_v2.ogv"
const BOSS_CG := "res://assets/video/boss_cg_v2.ogv"
const INTRO_MP4 := "res://assets/video/intro_cg_v2.mp4"
const BOSS_MP4 := "res://assets/video/boss_cg_v2.mp4"
const MISSING_CG := "res://assets/video/d43_missing_clip.ogv"

var u: Util
var game: Node
var player: CharacterBody3D
var menus: Node
var intro_level: Node3D
var intro: Node
var intro_cg: Node


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	await u.enter_main(false)
	game = u.game_root()
	player = game.get("player")
	menus = game.get_node("MenuLayer/Menus")

	# ---- Assets: both CGs shipped as MP4 + Godot OGV.
	u.check(FileAccess.file_exists(INTRO_MP4) and FileAccess.file_exists(BOSS_MP4), "both CG MP4 originals exist")
	u.check(ResourceLoader.exists(INTRO_CG) and ResourceLoader.exists(BOSS_CG), "both CG OGV clips are loadable by Godot")
	u.check(_file_size(INTRO_CG) > 65536 and _file_size(BOSS_CG) > 65536, "both OGV clips are non-trivial files")
	var intro_stream := load(INTRO_CG) as VideoStream
	var boss_stream := load(BOSS_CG) as VideoStream
	u.check(intro_stream != null and boss_stream != null, "both OGV clips load as VideoStream resources")
	# VideoStreamTheora has no get_length(); the player derives the length from the stream.
	var length_probe := VideoStreamPlayer.new()
	root.add_child(length_probe)
	length_probe.stream = intro_stream
	var intro_len := length_probe.get_stream_length()
	length_probe.stream = boss_stream
	var boss_len := length_probe.get_stream_length()
	root.remove_child(length_probe)
	length_probe.queue_free()
	u.data["intro_len"] = snappedf(intro_len, 0.01)
	u.data["boss_len"] = snappedf(boss_len, 0.01)
	u.check(intro_len >= 5.0 and intro_len <= 10.0, "intro CG duration is 5-10 s (%.2f)" % intro_len)
	u.check(boss_len >= 5.0 and boss_len <= 10.0, "boss CG duration is 5-10 s (%.2f)" % boss_len)

	# ---- M1 first entry: the CG owns the screen, the mission waits, the clip decodes and moves.
	# Let the cold-launch veil finish: its staged frames would otherwise be judged as the CG.
	for i in 900:
		if not bool(game.call(&"boot_loading")):
			break
		await process_frame
	menus.call(&"hide_all")
	paused = false
	game.call(&"_set_gameplay_blocked", false)
	game.call(&"_set_gameplay_hud_visible", true)
	game.call(&"start_v2_mission")
	for i in 180:
		if bool(game.call(&"v2_intro_playing")):
			break
		await process_frame
	u.check(bool(game.call(&"v2_intro_playing")), "the intro plays on the first M1 entry")
	u.check(bool(game.call(&"boot_loading")) == false, "the boot veil is gone before the CG is judged")
	intro_level = game.get("level") as Node3D
	var mission: Node = intro_level.get_node("Mission")
	intro = intro_level.get_node_or_null("IntroShot")
	u.check(intro != null, "the M1 level keeps its IntroShot node")
	if intro == null:
		_finish()
		return
	intro_cg = intro.call(&"cutscene_player") as Node
	u.check(intro_cg != null and bool(intro.call(&"cg_available")), "the intro CG player is present and the OGV is available")
	u.check(mission.get("phase") == &"idle", "the mission waits during the intro CG")
	u.check(intro_cg != null and bool(intro_cg.get(&"active")), "the CG is active, not the bare 3D shot")
	if intro_cg != null:
		u.check(String(intro_cg.get(&"last_path")).ends_with("intro_cg_v2.ogv"), "the intro plays intro_cg_v2.ogv")
		u.check(is_equal_approx(float(intro_cg.call(&"duration")), intro_len), "the player reports the OGV length")
		u.check(bool(intro_cg.get(&"visible")), "the CG layer is visible")
	await create_timer(0.9).timeout
	var shot_a: Dictionary = await _sample("d43_intro_cg_1")
	await create_timer(2.2).timeout
	var shot_b: Dictionary = await _sample("d43_intro_cg_2")
	await create_timer(2.2).timeout
	var shot_c: Dictionary = await _sample("d43_intro_cg_3")
	u.data["intro_mean"] = [shot_a.get("mean"), shot_b.get("mean"), shot_c.get("mean")]
	u.data["intro_max"] = [shot_a.get("max"), shot_b.get("max"), shot_c.get("max")]
	u.check(float(shot_a.get("mean", 0.0)) > 0.015 and float(shot_b.get("mean", 0.0)) > 0.015, "the intro CG decodes a lit image (not black)")
	u.check(float(shot_a.get("max", 0.0)) > 0.25 and float(shot_b.get("max", 0.0)) > 0.25, "the intro CG has visible highlights")
	u.check(float(shot_a.get("spread", 0.0)) > 0.015, "the intro CG has image structure (not a flat fill)")
	var motion := _grid_diff(shot_a.get("grid", PackedFloat32Array()), shot_b.get("grid", PackedFloat32Array()))
	u.data["intro_motion"] = snappedf(motion, 0.0001)
	u.check(motion > 0.001, "the intro CG is moving between samples (%.4f)" % motion)

	# Natural end -> mission starts in first person (the authored 3D shot finishes underneath).
	for i in 720:
		if not bool(intro.get(&"active")):
			break
		await process_frame
	u.check(not bool(intro.get(&"active")), "the intro CG ends by itself")
	u.check(not bool(game.call(&"v2_intro_playing")), "the intro hook is finished after the CG")
	u.check(mission.get("phase") == &"approach", "the mission starts after the CG")
	u.check((player.get("camera") as Camera3D).current, "the first-person camera is back after the CG")
	u.check(not bool(intro_cg.get(&"active")), "the CG player is hidden after finishing")
	await u.screenshot("d43_intro_handoff")

	# ---- Missing-clip fallback: the authored 3D IntroShot runs and reports finished.
	var fallback: Array[bool] = []
	intro.connect(&"finished", func(_skipped: bool) -> void: fallback.append(true))
	var keep_path := String(intro.get(&"intro_cg_path"))
	intro.set(&"intro_cg_path", MISSING_CG)
	u.check(not bool(intro.call(&"cg_available")), "a missing OGV is detected before playback")
	var missing_player := (load("res://game/v2/cutscene/CutscenePlayer.tscn") as PackedScene).instantiate()
	root.add_child(missing_player)
	var missing_ok := bool(missing_player.call(&"play", MISSING_CG, true))
	u.check(not missing_ok and not bool(missing_player.get(&"active")), "CutscenePlayer refuses a missing clip")
	missing_player.queue_free()
	intro.call(&"play", player)
	u.check(bool(intro.get(&"active")), "the 3D IntroShot fallback starts without a CG")
	for i in 600:
		if not bool(intro.get(&"active")):
			break
		await process_frame
	u.check(not fallback.is_empty(), "the 3D fallback reports finished")
	u.check((player.get("camera") as Camera3D).current, "the fallback hands the camera back")
	intro.set(&"intro_cg_path", keep_path)

	# ---- M5 first boss phase: the witch CG plays, the fight pauses, skip returns to the fight.
	menus.call(&"hide_all")
	paused = false
	game.call(&"_set_gameplay_blocked", false)
	game.call(&"_set_gameplay_hud_visible", true)
	player.set(&"invulnerable", true)
	game.call(&"start_level", load(M5_PATH) as PackedScene, false)
	for i in 240:
		await process_frame
		if game.get("level") != null and (game.get("level") as Node).get_node_or_null("Mission") != null:
			break
	var spire: Node3D = game.get("level") as Node3D
	var spire_mission: Node = spire.get_node("Mission") as Node
	u.check(String(spire.get("level_id")) == "v2_spire", "M5 is loaded for the boss CG check")
	u.check(spire_mission.get("phase") == &"plaza", "M5 starts in the plaza before the reveal")
	spire_mission.call(&"_start_boss")
	await process_frame
	var boss_cg: Node = game.call(&"v2_boss_cutscene_player") as Node
	u.check(bool(game.call(&"v2_boss_cutscene_playing")), "the first M5 boss phase plays the witch CG")
	u.check(boss_cg != null and String(boss_cg.get(&"last_path")).ends_with("boss_cg_v2.ogv"), "the boss CG plays boss_cg_v2.ogv")
	u.check(paused, "the fight is paused behind the witch CG")
	u.check(spire_mission.get("boss_state") == &"fighting", "the witch is spawned while the CG covers the reveal")
	u.check(spire_mission.get("witch") != null, "the witch node exists for the reveal")
	if boss_cg != null:
		await create_timer(1.6).timeout
		var boss_shot: Dictionary = await _sample("d43_boss_cg_1")
		u.data["boss_mean"] = boss_shot.get("mean")
		u.data["boss_max"] = boss_shot.get("max")
		u.check(float(boss_shot.get("mean", 0.0)) > 0.015, "the boss CG decodes a lit image (not black)")
		u.check(float(boss_shot.get("max", 0.0)) > 0.25, "the boss CG has visible highlights")
		u.check(float(boss_shot.get("spread", 0.0)) > 0.015, "the boss CG has image structure")
		var frame: Vector2 = boss_cg.call(&"frame_size")
		u.data["boss_frame"] = [frame.x, frame.y]
		u.check(frame.x >= 640.0 and frame.y >= 360.0, "the boss CG decodes a 720p-class frame")
	# Any key skips the CG and resumes the fight.
	_key(KEY_SPACE)
	await u.frames(4)
	u.check(not bool(game.call(&"v2_boss_cutscene_playing")), "any key skips the witch CG")
	u.check(bool(game.get("last_boss_cg_skipped")), "the skipped witch CG reports skipped=true")
	u.check(not paused, "the fight resumes after the skip")
	u.check(spire_mission.get("boss_state") == &"fighting", "the boss fight continues after the CG")
	u.check(bool(game.call(&"v2_boss_cutscene_seen")), "the witch CG is marked seen for the session")
	u.check(not bool(game.call(&"play_v2_boss_cutscene")), "the witch CG does not replay on later phases")

	_finish()


## Capture the root viewport during the CG and measure that it is lit, structured and non-flat.
func _sample(shot_name: String) -> Dictionary:
	if DisplayServer.get_name() == "headless":
		return {"mean": 0.0, "max": 0.0, "spread": 0.0, "grid": PackedFloat32Array()}
	await RenderingServer.frame_post_draw
	var image: Image = root.get_viewport().get_texture().get_image()
	if not u.out_dir.is_empty():
		image.save_png(u.out_dir.path_join(shot_name + ".png"))
	var width := image.get_width()
	var height := image.get_height()
	var values := PackedFloat32Array()
	var total := 0.0
	var maximum := 0.0
	var count := 0
	for y in range(0, height, 16):
		for x in range(0, width, 16):
			var color := image.get_pixel(x, y)
			var luma := 0.2126 * color.r + 0.7152 * color.g + 0.0722 * color.b
			values.append(luma)
			total += luma
			maximum = maxf(maximum, luma)
			count += 1
	var mean := total / float(maxi(count, 1))
	var variance := 0.0
	for value in values:
		variance += (value - mean) * (value - mean)
	variance /= float(maxi(count, 1))
	return {
		"mean": snappedf(mean, 0.0001),
		"max": snappedf(maximum, 0.0001),
		"spread": snappedf(sqrt(variance), 0.0001),
		"grid": values,
	}


func _grid_diff(a: PackedFloat32Array, b: PackedFloat32Array) -> float:
	if a.is_empty() or b.is_empty() or a.size() != b.size():
		return 0.0
	var total := 0.0
	for i in a.size():
		total += absf(a[i] - b[i])
	return total / float(a.size())


func _file_size(path: String) -> int:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return 0
	var size := file.get_length()
	file.close()
	return size


func _key(code: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = true
	Input.parse_input_event(event)
	var up := event.duplicate()
	up.pressed = false
	Input.parse_input_event(up)


func _finish() -> void:
	u.data["intro_cg"] = INTRO_CG
	u.data["boss_cg"] = BOSS_CG
	u.finish("D43_CG_RESULT")
