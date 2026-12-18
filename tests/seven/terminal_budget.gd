extends "res://tests/seven/alloy_budget.gd"
## Uncaptured, fixed camera pairs. Keep the alloy receivers active in both
## passes. Only the terminal changes, including the original machine's lamp.

const Meter = preload("res://tests/seven/terminal_check.gd")


func _run() -> void:
	var args: PackedStringArray = OS.get_cmdline_args()
	if (
			DisplayServer.get_name() == "headless"
			or args.has("--fixed-fps")
			or args.has("--write-movie")
	):
		push_error("Run this study with an uncaptured real-time display")
		quit(2)
		return
	u = Util.new(self)
	var scratch: String = ProjectSettings.globalize_path("res://tmp/seven/terminal/")
	if not u.out_dir.begins_with(scratch) or not OS.get_user_data_dir().begins_with(scratch):
		push_error("Set HOME and CHECK_OUT under " + scratch)
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	_viewport = root.get_viewport_rid()
	_draw = true
	await u.enter_main(false)
	game = u.game_root()
	for tick: int in 1500:
		if not game.boot_loading():
			break
		await process_frame
	u.check(not game.boot_loading(), "boot complete")
	game.settings.camera_strength = 0.0
	game.settings.changed.emit(&"camera_strength")
	var canvas: int = root.canvas_cull_mask
	RenderingServer.viewport_set_measure_render_time(_viewport, true)
	for chapter: int in [1, 2]:
		if not await _enter_field(chapter):
			break
		if chapter == 1:
			await _station("relay", mission.relay, RELAY_STAND)
		else:
			await _station("high_valve", mission.valves.high, Vector3(27.0, 5.0, 11.6))
			await _station("low_valve", mission.valves.low, Vector3(4.5, 0.0, 3.4))
		_lens.environment = null
		root.canvas_cull_mask = canvas
		game.open_main_menu()
		await u.frames(6)
	RenderingServer.viewport_set_measure_render_time(_viewport, false)
	u.data["blocks"] = _budget
	u.data["samples_per_block"] = SAMPLES
	u.data["warmup_frames"] = WARM
	u.data["renderer"] = RenderingServer.get_current_rendering_method()
	u.data["device"] = RenderingServer.get_video_adapter_name()
	u.data["size"] = [root.size.x, root.size.y]
	u.data["vsync"] = DisplayServer.window_get_vsync_mode()
	u.data["max_fps"] = Engine.max_fps
	u.check(_budget.size() == 9, "three terminals on three tiers")
	u.finish("TERMINAL_BUDGET_RESULT")


func _station(label: String, machine: Node3D, stand: Vector3) -> void:
	var reader: MeshInstance3D = Meter.acquire(machine, u)
	await _teleport(stand, reader.global_position if label == "relay" else machine.aim_point())
	await u.frames(16)
	paused = true
	var camera: Transform3D = _lens.global_transform
	for tier: StringName in [&"low", &"medium", &"high"]:
		Meter.configure(game, u, tier)
		var blocks: Array[Dictionary] = []
		for on: bool in [false, true, true, false]:
			reader.set_enabled(on)
			var data: Dictionary = await _batch(on)
			u.check(data.calls > 0 and data.wall_ms.median > 0.0, label + " measured")
			u.check(reader.is_visible_in_tree() == on, label + " visible variant")
			u.check(camera.is_equal_approx(_lens.global_transform), label + " camera fixed")
			u.check(_hands.enabled, label + " original arm receiver active")
			blocks.append(data)
		_budget[label + "_" + tier] = {
			"blocks": blocks,
			"scale": root.scaling_3d_scale,
			"msaa": root.msaa_3d,
		}
	reader.set_enabled(true)
	paused = false
