extends "res://tests/induction/field_through.gd"
## A10 real-time pass. Use the actual throughline pilot with screenshots off.
## No teleport, fixed timestep, extra camera, scene skip or direct damage.
## Run with fresh HOME and CHECK_OUT under tmp/answer/budget.
const BUDGET_RESULT := "FIELD_BUDGET_RIDE_RESULT"
const DIRECTORY := "res://tmp/answer/budget/"
const LIGHT_LIMIT: int = 32

var _device: RID
var _previous: int
var _track: Dictionary = {}
var _visible_lamps: Array[Light3D] = []
var _current_map: Node
var _watch_orders: Node
var _controller: Node
var _selection: StringName
var _use_displays: bool = true
var _batch_checks: int = 0
var _shot_events: int
var _shot_total: int
var _highest: int
var _blocked: int
var _overhead: Array[float] = []
var _late: Array[Dictionary] = []
var _peaks: Dictionary = {}
var _in_view: Array[Light3D] = []


func _run() -> void:
	u = Util.new(self)
	var home: String = OS.get_environment("HOME")
	var own: String = ProjectSettings.globalize_path(DIRECTORY)
	if (
			not home.begins_with(own)
			or not OS.get_user_data_dir().begins_with(home + "/")
			or not u.out_dir.begins_with(own)
	):
		push_error("Use a fresh HOME and CHECK_OUT under " + DIRECTORY)
		quit(2)
		return
	_rendered = DisplayServer.get_name() != "headless"
	if not _rendered or OS.get_cmdline_args().has("--fixed-fps"):
		u.check(false, "rendered wall clock required")
		u.finish(BUDGET_RESULT)
		return
	_selection = StringName(_arg("tier", "low"))
	_use_displays = _arg("displays", "on") != "off"
	_guide = true
	_film = _arg("cuts", "skip") == "watch"
	order.assign(
			[&"low", &"high"] if _arg("order", "high_low") == "low_high" else [&"high", &"low"]
	)
	rng.seed = int(_arg("seed", "5402"))
	_device = root.get_viewport_rid()
	var start: int = Time.get_ticks_usec()
	await preload("res://tests/induction/film_audio.gd").enter(self, u)
	game = u.game_root()
	menus = game.menus
	objective = game.objective
	for tick: int in 1800:
		if not game.boot_loading():
			break
		await process_frame
	u.check(not game.boot_loading(), "boot complete")
	u.data["boot_ms"] = snappedf((Time.get_ticks_usec() - start) / 1000.0, 0.01)
	game.graphics.apply(_selection)
	game.touch.force_visible = true
	game.touch.safe_insets_override = Vector4(68, 0, 68, 24)
	await u.frames(36)
	_before = _snapshot()
	u.data["profiles"] = { "launch": _before }
	u.data["viewport"] = [root.size.x, root.size.y]
	u.data["device"] = RenderingServer.get_video_adapter_name()
	u.data["tier"] = String(_selection)
	u.data["displays_enabled"] = _use_displays
	u.data["timeline"] = _timeline
	u.data["over_50_ms"] = _late
	u.data["visible_at_peak"] = _peaks
	u.data["levels"] = _started
	u.data["voices"] = _voices
	var bus: Node = root.get_node("CombatEvents")
	bus.weapon_fired.connect(_discharge.unbind(2))
	bus.melee_swung.connect(_discharge.unbind(1))
	for light: Light3D in root.find_children("*", "Light3D", true, false):
		_add_lamp(light)
	node_added.connect(_add_lamp)
	node_removed.connect(_remove_lamp)
	RenderingServer.viewport_set_measure_render_time(_device, true)
	RenderingServer.frame_post_draw.connect(_record_frame)
	_previous = Time.get_ticks_usec()
	await _play()
	RenderingServer.frame_post_draw.disconnect(_record_frame)
	RenderingServer.viewport_set_measure_render_time(_device, false)
	node_added.disconnect(_add_lamp)
	node_removed.disconnect(_remove_lamp)
	u.check(_started == ["field_belfry", "field_foundry"], "both chapter starts")
	u.check(_highest <= LIGHT_LIMIT, "peak visible light count")
	u.check(_blocked == 0, "selected quality retained")
	u.check(_batch_checks == 2, "display treatment verified in both maps")
	for label: String in ["station_play", "works_play", "bridge_guard", "hatch"]:
		u.check(_track.has(label) and _track[label].calls.size() > 6, "sampled " + label)
	u.check(_track.has("bridge_guard") and _track.bridge_guard.events > 0, "real bridge combat")
	var report: Dictionary = {}
	for name: String in _track:
		var group: Dictionary = _track[name]
		report[name] = {
			"frames": group.calls.size(),
			"calls": _percentiles(group.calls),
			"lights": group.lights.max(),
			"events": group.events,
			"cpu_ms": _percentiles(group.cpu),
			"wall_ms": _percentiles(group.wall),
		}
		print("BUDGET_RIDE ", name, " ", JSON.stringify(report[name]))
	u.data["groups"] = report
	u.data["peak"] = _highest
	u.data["monitor_ms"] = _percentiles(_overhead)
	u.data["events"] = _shot_total
	u.finish(BUDGET_RESULT)


func _shot(_label: String) -> void:
	# Reading back main viewport pixels stalls this timing pass.
	pass


func _add_lamp(node: Node) -> void:
	if not _use_displays and node.name == &"DisplayBatches":
		node.enabled = false
	if node is Light3D and not node is DirectionalLight3D:
		_visible_lamps.append(node)


func _remove_lamp(node: Node) -> void:
	if node is Light3D and not node is DirectionalLight3D:
		_visible_lamps.erase(node)


func _discharge() -> void:
	_shot_events += 1
	_shot_total += 1


func _percentiles(values: Array) -> Array:
	if values.is_empty():
		return []
	values.sort()
	var n: int = values.size()
	return [values[n >> 1], values[int(n * 0.95)], values[int(n * 0.99)], values.back()]


func _visible_count(cam: Camera3D) -> int:
	_in_view.clear()
	var planes: Array[Plane] = cam.get_frustum()
	var eye: Vector3 = cam.global_position
	for lamp: Light3D in _visible_lamps:
		if not lamp.is_visible_in_tree() or lamp.light_energy <= 0.0 or lamp.get_viewport() != root:
			continue
		var spot: Vector3 = lamp.global_position
		if (
				lamp.distance_fade_enabled
				and spot.distance_to(eye) > lamp.distance_fade_begin + lamp.distance_fade_length
		):
			continue
		var dist: float = lamp.omni_range if lamp is OmniLight3D else lamp.spot_range
		var inside: bool = true
		for plane: Plane in planes:
			if plane.distance_to(spot) > dist:
				inside = false
				break
		if inside:
			_in_view.append(lamp)
	return _in_view.size()


func _capture_peak(label: String, eye: Camera3D) -> void:
	if _peaks.has(label) and _in_view.size() <= _peaks[label].lights.size():
		return
	var result: Array[Dictionary] = []
	for lamp: Light3D in _in_view:
		result.append(
				{
					"path": str(_current_map.get_path_to(lamp)),
					"distance": snappedf(
							lamp.global_position.distance_to(eye.global_position),
							0.01
					),
					"cutoff": (
							lamp.distance_fade_begin
							+ lamp.distance_fade_length
					) if lamp.distance_fade_enabled
					else -1.0,
					"energy": snappedf(lamp.light_energy, 0.01),
					"mask": lamp.layers & eye.cull_mask,
				}
		)
	(
			_peaks[label]
	) = { "lights": result, "eye": str(eye.global_position), "ms": Time.get_ticks_msec() }


func _record_frame() -> void:
	var now: int = Time.get_ticks_usec()
	var delta_ms: float = snappedf((now - _previous) * 0.001, 0.01)
	_previous = now
	var events: int = _shot_events
	_shot_events = 0
	if (
			not game.is_field_level()
			or game.menus.v2_menu_visible()
			or not game.last_results.is_empty()
	):
		return
	var eye: Camera3D = root.get_camera_3d()
	if not is_instance_valid(eye):
		return
	if not is_instance_valid(_current_map) or _current_map != game.level:
		_current_map = game.level
		_watch_orders = _current_map.get_node("Orders")
		_controller = _current_map.get_node("Mission")
	if game.graphics.tier != _selection:
		_blocked += 1
	var lamps: int = _visible_count(eye)
	_highest = maxi(_highest, lamps)
	var calls: int = root.get_render_info(
			Viewport.RENDER_INFO_TYPE_VISIBLE,
			Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME
	)
	var cpu: float = snappedf(RenderingServer.viewport_get_measured_render_time_cpu(_device), 0.01)
	var station: bool = game.level_path == game.induction_path
	var prefix: String = "station" if station else "works"
	_capture_peak(prefix, eye)
	var part: String = "play"
	if _watch_orders.active:
		part = "title" if _watch_orders.preparing else "film"
	if part == "play" and not u.data.has(prefix + "_displays"):
		var batcher: Node = _current_map.get_node("FieldQuality/DisplayBatches")
		var count: int = batcher.batches.size() + batcher.baked_displays
		u.data[prefix + "_displays"] = count
		if _selection == &"low" and _use_displays:
			_batch_checks += int(count == (13 if station else 6))
		else:
			_batch_checks += int(count == 0)
	if not u.data.has(prefix + "_first"):
		var first := { "calls": calls, "lamps": lamps, "wall_ms": delta_ms, "part": part }
		u.data[prefix + "_first"] = first
	if part == "play" and delta_ms > 50.0:
		_late.append(
				{
					"chapter": prefix,
					"wall_ms": delta_ms,
					"cpu_ms": cpu,
					"elapsed": Time.get_ticks_msec(),
					"step": _controller.step,
					"calls": calls,
					"lamps": lamps,
					"events": events,
					"position": str(eye.global_position),
				}
		)
	_append(prefix + "_" + part, lamps, calls, cpu, delta_ms, events)
	if station:
		if (
				part == "play"
				and _controller.phase == &"relay"
				and _controller.bridge_down
				and _controller._left(&"bridgehead") > 0
		):
			_append("bridge_guard", lamps, calls, cpu, delta_ms, events)
	elif _controller.core_door.is_moving():
		_append("hatch", lamps, calls, cpu, delta_ms, events)
	_overhead.append(snappedf((Time.get_ticks_usec() - now) * 0.001, 0.001))


func _append(
		label: String,
		lamps: int,
		calls: int,
		cpu: float,
		elapsed: float,
		events: int
) -> void:
	if not _track.has(label):
		_track[label] = { "calls": [], "wall": [], "cpu": [], "lights": [], "events": 0 }
	var group: Dictionary = _track[label]
	group.calls.append(calls)
	group.cpu.append(cpu)
	group.wall.append(elapsed)
	group.lights.append(lamps)
	group.events += events
