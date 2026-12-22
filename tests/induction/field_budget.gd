extends "res://tests/d54/m1_check.gd"
## Fixed presentation controls. These shots hold the simulation, use the real
## scene instances and exercise the real movers. They do not certify a route.
## For a profile: --disable-vsync --audio-driver Dummy --resolution 844x390
## -- --v2-seed=54 --language=zh frames=100 tier=all chapter=both

const RESULT := "FIELD_BUDGET_RESULT"
const RIG_PATH := "res://tests/induction/field_visual.tscn"
const SIGHTS: Dictionary = {
	"station": [Vector3(28.5, 1.61, 43.5), Vector3(29.78, 2.18, 11.8), 74.0],
	"platform": [Vector3(27, 1.6, 36), Vector3(30, 5.61, 10), 62.0],
	"aisle": [Vector3(13, 1.63, 39.5), Vector3(10.4, 2, 26), 67.0],
	"winch": [Vector3(11, 1.65, 29.5), Vector3(14, 0.2, 25.5), 70.0],
	"bell": [Vector3(30, 1.6, 23), Vector3(30, 5.64, 8), 53.0],
	"relay": [Vector3(30, 1.66, 12), Vector3(29, 3, 38), 72.0],
	"bridge": [Vector3(30, 1.66, 29), Vector3(30, 1, 19), 70.0],
	"works": [Vector3(20, 3.65, 48), Vector3(20, 3.65, 15), 63.0],
	"furnace": [Vector3(17.1, 3.7, 30.1), Vector3(18, 5.4, 15.2), 47.0],
	"tunnel": [Vector3(-3.5, 1.65, 23.5), Vector3(-3, 1.65, 7), 63.0],
	"pump": [Vector3(-2.5, 1.65, 7.75), Vector3(4.5, 1.5, 5.5), 63.0],
	"gallery": [Vector3(34, 6.65, 46), Vector3(34, 6.65, 13.5), 63.0],
	"deck": [Vector3(20.9, 2.65, 25.45), Vector3(27.8, 2, 22), 47.0],
	"door": [Vector3(18.05, 1.61, 22.7), Vector3(18, 1.5, 17.3), 47.0],
}
const STATION: Array[String] = ["station", "platform", "aisle", "winch", "bell", "relay", "bridge"]
const WORKS: Array[String] = ["works", "furnace", "tunnel", "pump", "gallery", "deck", "door"]
const TIERS: Array[StringName] = [&"low", &"medium", &"high"]
const OLD_STARTS: Dictionary[String, float] = {
	"BalconyWash": 12.0,
	"Candle_*": 10.0,
	"ChapterGlow": 16.0,
	"PierWash_*": 16.0,
	"PitGlow_*": 12.0,
	"Window_*": 14.0,
}

var _lens: Camera3D
var _chapter: int
var _views: Dictionary = {}
var _samples: int
var _selected: String
var _audit: bool
var _shots: bool
var _compare: bool
var _batcher: Node
var _authored: Dictionary[OmniLight3D, float] = {}
var _trimmed: Dictionary[OmniLight3D, float] = {}
var _vp: RID


func _run() -> void:
	u = Util.new(self)
	var own: String = ProjectSettings.globalize_path("res://tmp/answer/budget/")
	var home: String = OS.get_environment("HOME")
	if (
			not home.begins_with(own)
			or not OS.get_user_data_dir().begins_with(home + "/")
			or not u.out_dir.begins_with(own)
	):
		push_error("Use a fresh HOME and CHECK_OUT under " + own)
		quit(2)
		return
	if (
			DisplayServer.get_name() == "headless"
			or OS.get_cmdline_args().has("--fixed-fps")
	):
		u.check(false, "rendered wall clock and CHECK_OUT required")
		u.finish(RESULT)
		return
	_samples = clampi(int(_arg("frames", "48")), 4, 480)
	_selected = _arg("tier", "all")
	_audit = _arg("audit", "off") == "on"
	_shots = _arg("shots", "on") == "on"
	_compare = _arg("compare", "off") == "on"
	if _compare and _selected not in ["all", "low"]:
		u.check(false, "display comparison requires tier=low or tier=all")
		u.finish(RESULT)
		return
	_vp = root.get_viewport_rid()
	var stage: String = _arg("chapter", "both")
	RenderingServer.viewport_set_measure_render_time(_vp, true)
	u.data["device"] = RenderingServer.get_video_adapter_name()
	u.data["size"] = [root.size.x, root.size.y]
	u.data["renderer"] = RenderingServer.get_current_rendering_method()
	u.data["samples"] = _samples
	var start: int = Time.get_ticks_usec()
	await u.enter_main(false)
	game = u.game_root()
	for tick: int in 1800:
		if not game.boot_loading():
			break
		await process_frame
	u.check(not game.boot_loading(), "menu ready")
	u.data["boot_ms"] = _since(start)
	var original: StringName = game.graphics.setting
	game.touch.force_visible = true
	for chapter: int in [1, 2]:
		if stage != "both" and stage != str(chapter):
			continue
		_chapter = chapter
		var boot_tier: StringName = &"low" if _selected == "all" else StringName(_selected)
		game.graphics.apply(boot_tier)
		await _enter_map()
		await _record_chapter()
		paused = false
		game.open_main_menu()
		await u.frames(5)
	game.graphics.apply(original)
	RenderingServer.viewport_set_measure_render_time(_vp, false)
	u.check(not _views.is_empty(), "sampled at least one sightline")
	u.data["views"] = _views
	await preload("res://tests/induction/film_audio.gd").release_mix(self)
	u.finish(RESULT)


func _since(start: int) -> float:
	return snappedf((Time.get_ticks_usec() - start) * 0.001, 0.01)


func _enter_map() -> void:
	var start: int = Time.get_ticks_usec()
	game.start_induction(_chapter)
	var cost: float = _since(start)
	await RenderingServer.frame_post_draw
	var cold: Dictionary = {
		"start_ms": cost,
		"first_ms": _since(start),
		"first_calls": _count(Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME),
	}
	level = game.level
	_batcher = level.get_node("FieldQuality/DisplayBatches")
	mission = level.get_node("Mission")
	player = game.player
	var film: Node = level.get_node("Orders")
	var stage: Node = level.get_node("LoadStager")
	for tick: int in 240:
		if not cold.has("scene_ms") and _count(Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME) > 0:
			cold["scene_ms"] = _since(start)
			cold["scene_calls"] = _count(Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
			cold["scene_lights"] = _lights_in_view(root.get_camera_3d())[0]
		# Direct camera entry can precede the final geometry batch.
		if not film.active and stage.is_done():
			break
		await process_frame
		if film.active:
			film.skip()
	await RenderingServer.frame_post_draw
	u.check(not film.blocks_play(), "reached gameplay")
	u.check(stage.is_done(), "scene completely visible")
	cold["ready_ms"] = _since(start)
	cold["ready_calls"] = _count(Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
	cold["ready_lights"] = _lights_in_view(player.camera)[0]
	cold["tier"] = game.graphics.tier
	u.data["entry_%d" % _chapter] = cold
	game._set_gameplay_hud_visible(false)
	game._set_gameplay_blocked(true)
	var rig: Node3D = (load(RIG_PATH) as PackedScene).instantiate()
	level.add_child(rig)
	_lens = rig.get_node("Camera")
	_lens.make_current()
	paused = true
	if _compare:
		_validate_batches()
		_collect_lamps()
	if _audit:
		_inventory()


func _record_chapter() -> void:
	var labels: Array[String] = STATION if _chapter == 1 else WORKS
	for label: String in labels:
		if label == "bridge":
			mission.bridge.sync_to_physics = false
			mission._set_bridge(true)
			var fighter: Node3D = mission._spawn_enemy(
					Vector3(30, 0, 24),
					&"xeno",
					&"inspection",
					false
			)
			fighter.set_charger(true)
			fighter._set_state(&"windup")
			u.check(
					mission.bridge.is_open() and fighter.telegraph_kind() != &"",
					"open bridge with live warning"
			)
		elif label == "door":
			await _open()
		var view: Array = SIGHTS[label]
		_lens.look_at_from_position(view[0], view[1], Vector3.UP)
		_lens.fov = view[2]
		if label in ["furnace", "deck", "door"]:
			_lens.rotate_object_local(Vector3.UP, 0.115)
		for tier: StringName in TIERS:
			if _selected == "all" or tier == _selected:
				game.graphics.apply(tier)
				await _record(label, tier)
	if _compare:
		game.graphics.apply(&"low")
		var props: Dictionary = (
				{
					"projection": "Arsenal/Pickup_glock17/Pad/WeaponAnchor",
					"miniature": "Arsenal/Pickup_rail/Pad/WeaponAnchor",
					"bench": "Generated/Navigation/Props/Pew_2/Seat",
				} if _chapter == 1
				else { "case": "Pickups/Item_0/Model/Model", "valve": "Machines/Valve_high/Wheel" }
		)
		if _chapter == 2:
			mission.valves[&"high"].set_state(0.46, true)
			_validate_batches()
		for piece: String in props:
			var pivot: Node3D = level.get_node(props[piece])
			var center: Vector3 = pivot.global_position
			_lens.look_at_from_position(center + Vector3(1.64, 0.52, 1.27), center, Vector3.UP)
			_lens.fov = 48.0
			await _record(piece, &"low")
		if _chapter == 1:
			var stand: Area3D = level.get_node("Arsenal/Pickup_glock17")
			var display := stand.get_node("Pad/WeaponAnchor/NightPass/Exhibit") as MeshInstance3D
			u.check(display.is_visible_in_tree() and display.mesh.get_surface_count() == 1, "baked sidearm visible")
			u.check(stand.monitoring and not stand.get_node("Shape").disabled, "stand still live")
			u.check(is_instance_valid(display) and stand.try_collect(player), "original collection")
			await process_frame
			await process_frame
			u.check(
					not is_instance_valid(display) and not is_instance_valid(stand),
					"display retired"
			)
			game.graphics.apply(&"high")
			game.graphics.apply(&"low")


func _open() -> void:
	# As in field_grade, let the actual admission and physics ticks
	# complete the quench and door travel before freezing the view.
	for id: StringName in [&"low", &"high"]:
		mission.valves[id].mark_open()
		mission._apply_valve_effect(id, true)
	player.invulnerable = true
	mission._start_core()
	for tick in 180:
		await process_frame
		if mission.core_state == &"cooling":
			break
	u.check(mission.core_state == &"cooling", "cooling admitted")
	if mission.core_state != &"cooling":
		return
	_lens.make_current()
	game._set_gameplay_hud_visible(false)
	game._set_gameplay_blocked(true)
	var door: AnimatableBody3D = mission.core_door
	paused = false
	for tick in 600:
		await physics_frame
		if door.is_open():
			break
	paused = true
	u.check(
			mission.core_state == &"open"
			and door.global_transform.is_equal_approx(door.open_global_transform()),
			"unsealed core"
	)


func _record(label: String, tier: StringName) -> void:
	var key: String = "%s_%s" % [tier, label]
	if _compare:
		var correct: bool = true
		for part: MeshInstance3D in _batcher.sources:
			correct = correct and part.visible == (tier != &"low")
		for batch: MeshInstance3D in _batcher.batches:
			correct = correct and batch.visible == (tier == &"low")
		u.check(correct, key + " quality selection")
	var before: Dictionary = {}
	if _compare and tier == &"low":
		_batcher.enabled = false
		_batcher._apply_tier(tier, 1.0)
		before = await _sample()
		var old: Image = root.get_texture().get_image()
		_batcher.enabled = true
		_batcher._apply_tier(tier, 1.0)
		await RenderingServer.frame_post_draw
		var next: Image = root.get_texture().get_image()
		if _shots:
			old.save_png(u.out_dir.path_join(key + "_original.png"))
			next.save_png(u.out_dir.path_join(key + "_combined.png"))
		before["error"] = _difference(old, next)
		u.check(before.error[0] < 0.002 and before.error[1] < 0.003, key + " luminance stability")
	var result: Dictionary = await _sample()
	if _compare and _chapter == 1 and label in STATION:
		result["lamps"] = await _check_lamps(key)
	if not before.is_empty():
		result["original"] = before
		u.check(result.calls <= before.calls, key + " draw count")
		u.check(result.prim < 1.06 * before.prim, key + " bounded geometry cost")
	_views[key] = result
	var lights: Array = _lights_in_view(_lens)
	result["lights"] = lights[0]
	result["scale"] = root.scaling_3d_scale
	u.check(lights[0] <= 32, key + " within Compatibility light limit")
	u.check(result.calls > 0 and result.prim > 0, key + " visible geometry")
	if _shots:
		await u.screenshot(key)
	print("BUDGET_VIEW ", key, " ", JSON.stringify(result))


func _collect_lamps() -> void:
	_authored.clear()
	_trimmed.clear()
	if _chapter != 1:
		return
	var close_range: bool = true
	for group: String in ["V2Lights", "Generated/Lights", "Belfry/M1Lights"]:
		for key: String in OLD_STARTS:
			for lamp: OmniLight3D in level.get_node(
					group
			).find_children(key, "OmniLight3D", true, false):
				_authored[lamp] = OLD_STARTS[key]
				_trimmed[lamp] = lamp.distance_fade_begin
				close_range = close_range and lamp.distance_fade_begin >= lamp.omni_range
	u.check(close_range and _authored.size() == 33, "all nearby light pools at full energy")


func _check_lamps(key: String) -> Dictionary:
	for lamp: OmniLight3D in _authored:
		lamp.distance_fade_begin = _authored[lamp]
	await RenderingServer.frame_post_draw
	var old: Image = root.get_texture().get_image()
	var count: int = _lights_in_view(_lens)[0]
	for lamp: OmniLight3D in _trimmed:
		lamp.distance_fade_begin = _trimmed[lamp]
	await RenderingServer.frame_post_draw
	var new: Image = root.get_texture().get_image()
	if _shots:
		old.save_png(u.out_dir.path_join(key + "_lamps_before.png"))
		new.save_png(u.out_dir.path_join(key + "_lamps_after.png"))
	return { "before": count, "error": _difference(old, new) }


func _difference(a: Image, b: Image) -> Array[float]:
	var total: float = 0.0
	var large: int = 0
	var n: int = 0
	for y: int in range(0, a.get_height(), 2):
		for x: int in range(0, a.get_width(), 2):
			var d: float = absf(
					a.get_pixel(x, y).get_luminance() - b.get_pixel(x, y).get_luminance()
			)
			total += d
			large += int(d > 0.08)
			n += 1
	return [total / n, float(large) / n]


func _validate_batches() -> void:
	var expected: Dictionary = {}
	var actual: Dictionary = {}
	var correct: bool = true
	for part: MeshInstance3D in _batcher.sources:
		correct = correct and not part.visible
		_parts(part, expected)
	for batch: MeshInstance3D in _batcher.batches:
		correct = correct and batch.visible
		_parts(batch, actual)
	correct = correct and expected.size() == actual.size()
	for key: Array in expected:
		if not actual.has(key) or expected[key].size() != actual[key].size():
			correct = false
			continue
		for index: int in expected[key].size():
			if expected[key][index].distance_to(actual[key][index]) > 0.0002:
				correct = false
				break
	var models: int = _batcher.batches.size() + _batcher.baked_displays
	u.check(_batcher.baked_displays == (9 if _chapter == 1 else 0), "single-surface exhibits")
	var parts: int = _batcher.sources.size()
	u.data["displays_%d" % _chapter] = { "sources": parts, "models": models }
	u.check(models == (13 if _chapter == 1 else 6), "expected static displays")
	u.check(correct, "world triangles, masks, materials and shadows")
	print("BUDGET_DISPLAYS ", _chapter, " ", parts, " -> ", models)


func _parts(part: MeshInstance3D, by_material: Dictionary) -> void:
	for i: int in part.mesh.get_surface_count():
		var mat: Array = [part.get_active_material(i), part.layers, part.cast_shadow]
		if not by_material.has(mat):
			by_material[mat] = []
		var arrays: Array = part.mesh.surface_get_arrays(i)
		var vertices: PackedVector3Array = part.global_transform * arrays[Mesh.ARRAY_VERTEX]
		if arrays[Mesh.ARRAY_INDEX] == null:
			by_material[mat].append_array(Array(vertices))
		else:
			for j: int in arrays[Mesh.ARRAY_INDEX]:
				by_material[mat].append(vertices[j])


func _count(field: Viewport.RenderInfo) -> int:
	return root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, field)


func _sample() -> Dictionary:
	var wall: Array[float] = []
	var cpu: Array[float] = []
	var gpu: Array[float] = []
	var calls: Array[int] = []
	var prim: Array[int] = []
	for k: int in 8:
		await RenderingServer.frame_post_draw
	var last: int = Time.get_ticks_usec()
	for k: int in _samples:
		await RenderingServer.frame_post_draw
		var now: int = Time.get_ticks_usec()
		wall.append(snappedf((now - last) * 0.001, 0.01))
		last = now
		cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(_vp))
		gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(_vp))
		calls.append(_count(Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME))
		prim.append(_count(Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME))
	calls.sort()
	prim.sort()
	return {
		"calls": calls[_samples >> 1],
		"prim": prim[_samples >> 1],
		"wall": _summary(wall),
		"cpu": _summary(cpu),
		"gpu": _summary(gpu),
	}


func _summary(samples: Array[float]) -> Array[float]:
	samples.sort()
	return [
		snappedf(samples[_samples >> 1], 0.01),
		snappedf(samples[int(_samples * 0.95)], 0.01),
		snappedf(samples[int(_samples * 0.99)], 0.01),
	]


func _inventory() -> void:
	# Group by source paths in post-analysis. Capture all, including hidden
	# LODs, so a diagnosis can distinguish repeated and unique resources.
	var inventory: Array[Dictionary] = []
	for child: Node in level.find_children("*", "GeometryInstance3D", true, false):
		var model: GeometryInstance3D = child as GeometryInstance3D
		var mesh: Mesh
		var copies: int = 1
		if model is MeshInstance3D:
			mesh = model.mesh
		elif model is MultiMeshInstance3D and model.multimesh != null:
			mesh = model.multimesh.mesh
			copies = model.multimesh.instance_count
		if mesh == null:
			continue
		var bounds: AABB = model.global_transform * model.get_aabb()
		var materials: Array[String] = []
		for i: int in mesh.get_surface_count():
			var mat: Material = model.material_override
			if model is MeshInstance3D:
				mat = model.get_active_material(i)
			if mat == null:
				mat = mesh.surface_get_material(i)
			materials.append(
					(
							mat.resource_path if not mat.resource_path.is_empty()
							else str(mat)
					) if mat != null
					else ""
			)
		inventory.append(
				{
					"path": str(level.get_path_to(model)),
					"draws": mesh.get_surface_count(),
					"bounds": [
						bounds.position.x,
						bounds.position.y,
						bounds.position.z,
						bounds.size.x,
						bounds.size.y,
						bounds.size.z,
					],
					"mesh": mesh.resource_path if not mesh.resource_path.is_empty() else str(mesh),
					"copies": copies,
					"materials": materials,
					"visible": model.is_visible_in_tree(),
				}
		)
	var file: FileAccess = FileAccess.open(
			u.out_dir.path_join("geometry%d.json" % _chapter),
			FileAccess.WRITE
	)
	file.store_string(JSON.stringify(inventory))
	file.close()
