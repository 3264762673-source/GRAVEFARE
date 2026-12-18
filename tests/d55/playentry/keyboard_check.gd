extends SceneTree
## Rendered check of the actual manual scene. Only this separate runner emits keys.

const ENTRY := "res://tests/d55/playentry/PlayEntry.tscn"
const Util = preload("res://tests/doom/check_util.gd")
const EXPECTED := {
	"M6": [&"d55_ashen_causeway", &"m6_tower_a"],
	"M7": [&"d55_silent_arsenal", &"power"],
	"M8": [&"d55_siege_lift", &"yard"],
	"M9": [&"d55_broodheart", &"outer"],
}


func _initialize() -> void:
	_check_entry.call_deferred()


func _check_entry() -> void:
	var u := Util.new(self)
	var expected_mission := "M6"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--mission="):
			expected_mission = arg.trim_prefix("--mission=")
	var save_path := u.out_dir.path_join("d55_playentry.cfg")
	u.check(not u.out_dir.is_empty() and not FileAccess.file_exists(save_path), "fresh check save")
	if not u.failures.is_empty() or not EXPECTED.has(expected_mission):
		u.check(EXPECTED.has(expected_mission), "known mission")
		u.finish("D55_PLAYENTRY_KEYS")
		return
	change_scene_to_file(ENTRY)
	while current_scene == null or not current_scene.get(&"playable"):
		await process_frame
	var entry := current_scene
	var game := entry.get_node("GameRoot")
	var player := game.get_node("Player") as CharacterBody3D
	var hud := game.get_node("HudLayer/V2Hud") as Control
	var mission: Node = game.get("level").get_node("Mission")
	await u.frames(12)
	var info: Dictionary = mission.call(&"objective_info")
	var objective_text: String = hud.call(&"objective_text")
	var expected: Array = EXPECTED[expected_mission]
	u.check(
			game.get("level").get("level_id") == expected[0] and game.get("campaign_index") == -1,
			"selected standalone level"
	)
	u.check(
			info.get("id") == expected[1]
			and not objective_text.is_empty()
			and objective_text == info.get("text")
			and hud.is_visible_in_tree(),
			"visible mission-specific HUD objective"
	)
	u.check(
			not paused
			and not game.has_node("BootVeil")
			and not game.get_node("MenuLayer/Menus").call("is_open"),
			"no menu or veil"
	)
	u.check(game.get_node("GameSettings").get("path") == save_path, "settings isolated")
	var start := player.global_position
	var forward := -player.global_basis.z
	var desktop := player.get_node("DesktopInput")
	var owns_all_frames: bool = (
			player.get("input_owner") == &"desktop"
			and not desktop.get("blocked")
	)
	_send_w(true)
	for frame in 24:
		await physics_frame
		(
				owns_all_frames
		) = (
				owns_all_frames
				and player.get("input_owner") == &"desktop"
				and not desktop.get("blocked")
		)
	var pressing: bool = (
			Input.is_action_pressed("move_forward")
			and player.get("intent").get("move").y > 0.5
	)
	var end := player.global_position
	_send_w(false)
	await u.frames(5)
	var released: bool = (
			not Input.is_action_pressed("move_forward")
			and player.get("intent").get("move").is_zero_approx()
	)
	var distance := Vector2(
			end.x - start.x,
			end.z - start.z
	).dot(Vector2(forward.x, forward.z).normalized())
	u.check(
			owns_all_frames and player.get("input_owner") == &"desktop",
			"desktop owned every sampled input tick"
	)
	u.check(
			pressing and distance > 0.5 and released,
			"physical W down/up moved player forward then cleared movement intent"
	)
	u.data.merge(
			{
				"mission": expected_mission,
				"level_id": expected[0],
				"objective_id": info.get("id"),
				"hud_text": objective_text,
				"boot_ms": entry.get("boot_ms"),
				"entry_draw_ms": entry.get("entry_ms"),
				"input_owner": player.get("input_owner"),
				"w_pressed": pressing,
				"w_released": released,
				"start": str(start),
				"end": str(end),
				"forward_m": distance,
				"save_path": save_path,
			}
	)
	await u.screenshot("entry")
	u.finish("D55_PLAYENTRY_KEYS")


func _send_w(down: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_W
	event.physical_keycode = KEY_W
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()
