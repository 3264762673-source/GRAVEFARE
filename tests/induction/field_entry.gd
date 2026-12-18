extends "res://tests/d54/m1_check.gd"
## Measure entry in a new rendered process. Capture the first complete actor
## image separately from the full entry call and the first playable frame.

var _rows: Array[Dictionary] = []
var _lamp_draws: Array[int] = []


func _watch_lamps(shot: Node, shutter: ColorRect, pair: Array[OmniLight3D]) -> void:
	var active: int = 0
	for lamp: OmniLight3D in pair:
		if not lamp.distance_fade_enabled:
			active += 1
	if active > 0:
		_lamp_draws.append(shot._lead_frame)
		u.check(
				active == 2 and shot.preparing and paused and shutter.color.a >= 0.999,
				"both entrance lamps under the closed shutter"
		)


func _run() -> void:
	u = Util.new(self)
	var tag: String = _arg("tag", "cold").validate_filename()
	u.out_dir = ProjectSettings.globalize_path("res://tmp/oath/entry").path_join(tag)
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	if DisplayServer.get_name() == "headless" or OS.get_cmdline_args().has("--fixed-fps"):
		u.check(false, "requires real-time rendering")
		u.finish("FIELD_ENTRY_RESULT")
		return
	await u.enter_main(false)
	game = u.game_root()
	while game.boot_loading():
		await process_frame
	game.touch.force_visible = true
	var selected: StringName = StringName(_arg("tier", "low"))
	game.graphics.apply(selected)
	await u.frames(36)
	var view: RID = root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(view, true)
	var start: int = Time.get_ticks_usec()
	game.start_induction()
	var call_ms: float = (Time.get_ticks_usec() - start) * 0.001
	level = game.level
	player = game.player
	var shot: Node = level.get_node("Orders")
	var stages: Node = level.get_node("LoadStager")
	var proof: Node = level.get_node("MonsterPrewarm")
	var ready_frame: int = -1
	var live: int = 0
	var shutter: ColorRect = shot.get_node("HudLayer/Film/Shutter")
	var pair: Array[OmniLight3D] = [
		level.get_node("Generated/Lights/Light_8_5/ChapterGlow"),
		level.get_node("Generated/Lights/Light_5_2/ChapterGlow"),
	]
	var watch: Callable = _watch_lamps.bind(shot, shutter, pair)
	RenderingServer.frame_pre_draw.connect(watch)
	var score: AudioStreamPlayer = level.get_node("FieldScore")
	var lens: Camera3D = shot.get_node("Camera")
	var samples: Array[Node] = lens.get_node("SurfaceProof").get_children()
	var proofs: Array[StringName] = []
	var light: MeshInstance3D = lens.get_node("SurfaceProof/Light")
	var original_light: Material = light.material_override
	var glove: MeshInstance3D = game.get_node("RelayCast/HandOff/Wrist/Palm/Glove")
	var original_far: float = lens.far
	var original_mask: int = lens.cull_mask
	var held: int = 0
	var exposed: int = 0
	var flank_draws: int = 0
	var restored_draws: int = 0
	var play_lens: Transform3D
	var last: int = Time.get_ticks_usec()
	var present: float = -1.0
	var first_action: int = -1
	var first_walk: float = -1.0
	var actor_peak: float = 0.0
	var control_peak: float = 0.0
	var max_index: int = 0
	var opening_peak: float = 0.0
	var cut_peak: float = 0.0
	var running: int = 0
	var progress: float = -1.0
	var step_ready: int = -1
	for i in 960:
		await RenderingServer.frame_post_draw
		var tick: int = Time.get_ticks_usec()
		var gap: float = (tick - last) * 0.001
		last = tick
		var total: float = (tick - start) * 0.001
		var done: bool = stages.is_done()
		if ready_frame == -1:
			for sample: Node in proof._spawned:
				if sample.can_process() or sample.is_in_group(&"enemy"):
					live += 1
			if proof.done:
				ready_frame = i
				u.check(shot.preparing and paused, "samples retired under the title")
		var drawn: int = 0
		for sample: MeshInstance3D in samples:
			if sample.is_visible_in_tree():
				drawn += 1
				# The relay hand borrows the scout quad for one earlier draw.
				if sample == light and shot._lead_frame == 4:
					u.check(
							sample.material_override != null
							and sample.material_override == glove.material_override
							and not glove.is_visible_in_tree(),
							"covered glove without a live gesture"
					)
					proofs.append(&"Glove")
				else:
					if sample == light:
						u.check(
								shot._lead_frame == 12 and light.material_override == original_light,
								"scout finish restored"
						)
					proofs.append(sample.name)
		if drawn > 0:
			u.check(
					shot.preparing and shutter.color.a >= 0.999 and drawn == 1,
					"only one material swatch under an opaque title"
			)
		if step_ready < 0 and done:
			step_ready = i
		if shot.active:
			if shot.preparing:
				held += 1
				if shutter.color.a < 0.999 or not paused or not score.stream_paused:
					exposed += 1
				if shot._lead_frame == 11:
					flank_draws += 1
					play_lens = player.camera.global_transform
					u.check(lens.is_current() and lens != player.camera, "covered film camera")
					for path: String in ["Gallery/Corner", "ReactiveYard/PierImpeller"]:
						var part: MeshInstance3D = level.get_node(path)
						var point: Vector3 = part.to_global(part.get_aabb().get_center())
						u.check(
								part.is_visible_in_tree() and lens.is_position_in_frustum(point)
								and (part.layers & lens.cull_mask) != 0,
								"first turn under the seal " + path
						)
				if shot._lead_frame == 12:
					restored_draws += 1
					u.check(
							lens.global_transform.is_equal_approx(player.camera.global_transform)
							and play_lens.is_equal_approx(player.camera.global_transform),
							"next draw returns to the unchanged player view"
					)
			if present > 0 and shot.elapsed > 0.42:
				cut_peak = maxf(cut_peak, gap)
			if gap > opening_peak:
				max_index = i
				opening_peak = gap
			if shutter.color.a < 0.25 and present < 0.0:
				present = total
				progress = score.get_playback_position() - shot.elapsed
				u.check(
						done
						and lens.cull_mask == original_mask
						and is_equal_approx(lens.far, original_far),
						"set and lens ready before reveal"
				)
				var actor: Node3D = shot.get_node("Stage/Marine/Model/Armature/Skeleton3D")
				for part: String in [
					"Helm/Lantern",
					"Plate/Belltower",
					"Plate/Pennant/Cloth",
					"Helm/Head/Enamel",
					"Plate/Chest/Enamel",
					"Harness/Fittings",
					"Gorget/Enamel",
					"char1",
				]:
					u.check(actor.get_node(part).is_visible_in_tree(), "visible fitting " + part)
				for item: String in ["BolterAttach/Grip/Bolter", "SwordAttach/Grip/Chainsword"]:
					u.check(
							actor.has_node(item) and not actor.get_node(item).is_visible_in_tree(),
							"free hands on the first call " + item
					)
				u.check(shot.get_node("Stage/Footing").is_visible_in_tree(), "footing restored")
				u.check(
						not score.stream_paused and score.playing,
						"performer and score revealed together"
				)
			if present > 0 and shutter.color.a < 0.25:
				actor_peak = maxf(actor_peak, gap)
			if shot.elapsed >= 1.92:
				shot.skip()
		else:
			if first_action < 0:
				first_action = i
				first_walk = total
			control_peak = maxf(control_peak, gap)
			running += 1
		_rows.append(
				{
					"frame": i,
					"ms": snappedf(gap, 0.01),
					"elapsed": snappedf(total, 0.1),
					"done": done,
					"stage": shot.active,
					"opacity": snappedf(shutter.color.a, 0.01),
					"cpu": snappedf(
							RenderingServer.viewport_get_measured_render_time_cpu(view),
							0.01
					),
					"calls": root.get_render_info(
							Viewport.RENDER_INFO_TYPE_VISIBLE,
							Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME
					),
				}
		)
		if running > 60:
			break
	RenderingServer.viewport_set_measure_render_time(view, false)
	u.check(first_walk > present and present > 0 and running > 60, "entry and gameplay frames")
	RenderingServer.frame_pre_draw.disconnect(watch)
	u.check(_lamp_draws == [12], "one lit draw on the unchanged entrance camera")
	for lamp: OmniLight3D in pair:
		u.check(
				lamp.distance_fade_enabled
				and is_equal_approx(lamp.distance_fade_begin + lamp.distance_fade_length, 18.5),
				"entrance lamp fade restored"
		)
	u.check(step_ready >= 0 and step_ready < first_action, "all stage groups restored before play")
	u.check(not paused and player.camera.current and player.alive, "returned to live camera")
	u.check(not score.playing, "opening score released")
	u.check(held > 0 and exposed == 0, "title covers every staging frame")
	u.check(flank_draws == 1 and restored_draws == 1, "single covered turn and return")
	u.check(
			proofs == [
				&"Glove", &"Dial", &"Flank", &"Arc", &"Footprint", &"Chitin",
				&"Light", &"Heavy", &"Seal"
			],
			"one covered draw for each glove, optic, cue and enemy shell"
	)
	u.check(ready_frame >= 0 and ready_frame < first_action, "prepared before combat")
	u.check(live == 0 and proof._spawned.is_empty(), "no live enemy samples")
	u.check(proof.drawn.size() == proof.scene_paths.size() + proof.FX_PATHS.size(), "all samples")
	u.check(not proof.is_processing() and not proof._light.visible, "no idle proof lighting")
	u.check(proof._view.render_target_update_mode == SubViewport.UPDATE_DISABLED, "proof view off")
	u.data["proofs"] = proofs
	u.data["summary"] = {
		"proof_frame": ready_frame,
		"tier": selected,
		"entry_ms": call_ms,
		"first_actor_ms": present,
		"opening_max_ms": opening_peak,
		"opening_max_index": max_index,
		"actor_max_ms": actor_peak,
		"cut_peak_ms": cut_peak,
		"first_title_ms": _rows[0].elapsed,
		"gameplay_max_ms": control_peak,
		"first_control_ms": first_walk,
		"audio_delta_s": progress,
		"stage_ready_frame": step_ready,
		"covered_frames": held,
		"viewport": str(root.size),
	}
	u.data["frames"] = _rows
	print("FIELD_ENTRY ", JSON.stringify(u.data["summary"]))
	game.open_main_menu()
	await u.frames(5)
	u.finish("FIELD_ENTRY_RESULT")
