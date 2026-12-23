extends "res://tests/induction/field_grade.gd"
## Keep the playable architecture and light lists. An independent inspection
## camera and private environment remove HUD, camera kick, grading and bloom
## without altering the authored map or moving the player in the mission.

const SUN_RESULT := "SUN_ROUTE_RESULT"
const REFERENCES := preload("res://tests/seven/sun_reference.tscn")
const CLAY := preload("res://tests/seven/sun_clay.gdshader")
const WEST_CAMERAS := {
	"door": [Vector3(30, 1.61, 49.3), Vector3(30, 1.74, 10), 74.0],
	# Retain the original hall viewpoint for prior-image and reflection comparisons.
	"spawn": [Vector3(28.5, 1.61, 43.5), Vector3(28.5, 1.61, 10), 74.0],
	"return": [Vector3(30.6, 1.61, 39.5), Vector3(30, 1.75, 48.5), 69.0],
	"window": [Vector3(28.6, 1.61, 37.9), Vector3(18.0, 7.76, 39.5), 64.0],
	"runner": [Vector3(30, 1.61, 38.65), Vector3(30.5, 0.37, 32.8), 66.0],
	"pier": [Vector3(31.77, 1.61, 33.5), Vector3(36.47, 0.91, 29.9), 64.0],
	"shadow": [Vector3(40.6, 1.61, 32.31), Vector3(39.76, 0.39, 28.23), 60.0],
	"side": [Vector3(22.5, 1.61, 40.15), Vector3(7, 1.52, 40.47), 63.0],
	"gallery": [Vector3(11.17, 1.61, 26.54), Vector3(10.56, 1.37, 13.14), 64.0],
	"bank": [Vector3(30.25, 1.61, 29.78), Vector3(30, 1.96, 10), 67.0],
	"north": [Vector3(30, 1.61, 20.34), Vector3(30, 1.2, 10), 68.0],
	"step": [Vector3(31.79, 1.58, 15.54), Vector3(31.89, 0.08, 13.43), 55.0],
	"relay": [Vector3(30.25, 1.61, 13.39), Vector3(30, 1.95, 10), 57.0],
	"standards": [Vector3(31.41, 1.61, 36.22), Vector3(30, 0.43, 33.26), 37.0],
}
const PINS := {
	"door": {
		"threshold": Vector3(30, 0.02, 42.07),
		"inside": Vector3(30, 0.01, 45.91),
	},
	"return": {
		"depth": Vector3(30, 2.0, 50.96),
		"reveal": Vector3(32.97, 1.34, 47.0),
		"face": Vector3(34.4, 1.89, 44.98),
	},
	"spawn": {
		"altar": Vector3(30.0, 2.01, 10.06),
		"runner": Vector3(30.0, 0.022, 38.25),
		"left": Vector3(22.5, 2.13, 36.36),
	},
	"window": {
		"pane": Vector3(18.02, 7.84, 39.5),
		"apron": Vector3(18.03, 4.61, 39.5),
	},
	"runner": {
		"lit": Vector3(30.0, 0.022, 33.26),
		"shade": Vector3(30.0, 0.022, 35.93),
		"paving": Vector3(32.58, 0.01, 31.92),
		"slot": Vector3(30.79, 0.022, 33.16),
	},
	"pier": {
		"front": Vector3(35.98, 0.73, 29.92),
		"return": Vector3(36.45, 0.69, 30.02),
		"foot": Vector3(35.47, 0.01, 30.43),
	},
	"shadow": {
		"behind": Vector3(39.74, 0.01, 28.19),
		"east": Vector3(39.01, 0.64, 28.74),
	},
	"side": {
		"left": Vector3(18.025, 1.8, 42.7),
		"right": Vector3(18.025, 1.8, 38.31),
		"wall": Vector3(6.1, 1.68, 39.76),
	},
	"gallery": {
		"rear": Vector3(10.16, 1.43, 12.01),
		"side": Vector3(6.03, 1.4, 21.6),
	},
	"step": {
		"tread": Vector3(31.89, 0.06, 13.28),
		"rise": Vector3(31.89, 0.03, 13.51),
		"foot": Vector3(31.89, 0.01, 13.84),
	},
	"relay": {
		"idle": Vector3(30.0, 2.01, 10.06),
	},
	"standards": {
		"grey": Vector3(29.09, 0.36, 33.7332),
		"metal": Vector3(30.0, 0.392, 33.26),
		"white": Vector3(30.91, 0.392, 32.7868),
	},
}

var _stage: Node3D
var _glass: Node3D
var _clay: bool
var _disable_key: bool
var _standard: Node3D
var _casts: Dictionary[int, ShaderMaterial] = {}
var _originals: Dictionary[GeometryInstance3D, Material] = {}
var _hidden: Array[Node3D] = []
var _toggle_count: int
var _prior: String


func _run() -> void:
	u = Util.new(self)
	var scratch: String = ProjectSettings.globalize_path("res://tmp/seven/sun/")
	if u.out_dir.is_empty():
		u.out_dir = scratch.path_join("read")
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	_clay = OS.get_cmdline_user_args().has("clay")
	_disable_key = OS.get_cmdline_user_args().has("dark")
	_timed = OS.get_cmdline_user_args().has("timed")
	_tier = &"low"
	for tier_name: StringName in [&"medium", &"high"]:
		if String(tier_name) in OS.get_cmdline_user_args():
			_tier = tier_name
	for choice: String in OS.get_cmdline_user_args():
		if choice.begins_with("prior="):
			var tag: String = choice.trim_prefix("prior=")
			if tag.is_valid_identifier():
				_prior = scratch.path_join(tag)
	_preflight()
	if DisplayServer.get_name() == "headless":
		u.finish(SUN_RESULT)
		return
	var home: String = OS.get_environment("HOME")
	if (
			not (
					home.begins_with(scratch)
					and OS.get_user_data_dir().begins_with(home + "/")
					and u.out_dir.begins_with(scratch)
			)
	):
		u.check(false, "Use an isolated HOME and CHECK_OUT under " + scratch)
		u.finish(SUN_RESULT)
		return
	await u.enter_main(false)
	game = u.game_root()
	for frame: int in 1500:
		if not game.boot_loading():
			break
		await process_frame
	u.check(not game.boot_loading(), "title complete")
	var old_quality: StringName = game.graphics.setting
	game.graphics.apply(_tier)
	u.check(game.graphics.tier == _tier, "chosen quality loaded")
	if OS.get_cmdline_user_args().has("entry"):
		game.touch.force_visible = true
	game.start_induction(1)
	_room = game.level
	_orders = _room.get_node("Orders")
	_glass = _room.get_node("GlassHall")
	_mission = _room.get_node("Mission")
	for i: int in 540:
		await process_frame
		_orders.skip()
		if not _orders.active:
			break
	await u.frames(4)
	u.check(not _orders.active and game.player.camera.current, "actual field handoff")
	u.check(_room.spawn_transform().origin.is_equal_approx(Vector3(30, 0, 60)), "fixed spawn")
	if OS.get_cmdline_user_args().has("entry"):
		await u.screenshot("live_entry")
	game._set_gameplay_hud_visible(false)
	game._set_gameplay_blocked(true)
	paused = true
	_rid = root.get_viewport_rid()
	var mask: int = root.canvas_cull_mask
	root.canvas_cull_mask = 0
	_stage = REFERENCES.instantiate()
	_room.add_child(_stage)
	_standard = _stage.get_node("Standards")
	_lens = _stage.get_node("Camera")
	_lens.make_current()
	_post = game._v2_post_fx
	_post.grade_enabled = false
	_post._apply_grade()
	_air = _room.get_node("WorldEnvironment").environment.duplicate()
	_air.glow_enabled = false
	_air.adjustment_enabled = false
	_lens.environment = _air
	await _strip()
	if _clay:
		await _section(0.02, "floor")
		await _section(1.34, "arm")
	u.data["exposure"] = _air.tonemap_exposure
	u.data["mapper"] = _air.tonemap_mode
	u.data["tier"] = _tier
	u.data["quality_scale"] = root.scaling_3d_scale
	u.data["msaa"] = root.msaa_3d
	u.data["screen_aa"] = root.screen_space_aa
	u.data["hdr_2d"] = root.use_hdr_2d
	u.data["renderer"] = RenderingServer.get_current_rendering_method()
	u.data["device"] = RenderingServer.get_video_adapter_name()
	u.data["viewport"] = str(root.size)
	u.data["clay"] = _clay
	u.data["window"] = not _disable_key
	u.check(root.canvas_cull_mask == 0 and not _post._grade_rect.visible, "UI and grade off")
	u.check(
			_lens.attributes == null and not _air.glow_enabled and not _air.adjustment_enabled,
			"fixed lens"
	)
	if _timed:
		u.check(not OS.get_cmdline_args().has("--fixed-fps"), "timings require real time")
		RenderingServer.viewport_set_measure_render_time(_rid, true)
	if OS.get_cmdline_user_args().has("walk"):
		await _route()
		await _sweep()
	for key: String in WEST_CAMERAS:
		if (
				OS.get_cmdline_user_args().has("short")
				and key not in ["door", "spawn", "window", "runner", "pier", "step"]
		):
			continue
		await _read(key)
	_standard.hide()
	if _timed:
		RenderingServer.viewport_set_measure_render_time(_rid, false)
	u.data["views"] = _records
	u.check(is_equal_approx(_air.tonemap_exposure, u.data.exposure), "fixed throughout the sweep")
	_restore()
	root.canvas_cull_mask = mask
	paused = false
	game.open_main_menu()
	await u.frames(5)
	if OS.get_cmdline_user_args().has("restart"):
		await _restart()
	game.graphics.apply(old_quality)
	u.finish(SUN_RESULT)


func _preflight() -> void:
	var rig: Node3D = REFERENCES.instantiate()
	var holders: Node3D = rig.get_node("Standards")
	u.check(not holders.visible and holders.get_child_count() == 3, "three optional standards")
	u.check(CLAY.get_shader_uniform_list().size() == 2, "single light switch and surface type")
	for node: Node3D in holders.get_children():
		var p: Vector3 = node.position
		var hit: Vector2 = Vector2(p.z, p.y) + (p.x - 18.0) * Vector2(0.52, 0.49)
		u.check(
				absf(hit.x - 39.5) < 0.005 and hit.y > 5.5 and hit.y < 10.0,
				"window projection " + str(node.name)
		)
	for key: String in WEST_CAMERAS:
		var pose: Array = WEST_CAMERAS[key]
		u.check(pose[0].distance_to(pose[1]) > 1.0, "view separation " + key)
	rig.free()


func _strip() -> void:
	var shaft: Node3D = _glass.get_node("Lightwell")
	u.check(shaft.visible == (_tier != &"low"), "authored lightwell budget")
	var keep_shaft: bool = not _clay and OS.get_cmdline_user_args().has("shaft")
	if shaft.visible and not keep_shaft:
		shaft.hide()
		_hidden.append(shaft)
	for kind: String in ["GPUParticles3D", "CPUParticles3D"]:
		for node: Node3D in _room.find_children("*", kind, true, false):
			if (
					node.is_visible_in_tree()
					and not _room.get_node("MonsterPrewarm").is_ancestor_of(node)
			):
				node.hide()
				_hidden.append(node)
	if _glass.has_method("set_window_enabled"):
		_glass.window_changed.connect(_changed)
		_glass.set_window_enabled(false)
		_glass.set_window_enabled(false)
		_glass.set_window_enabled(true)
		u.check(_toggle_count == 2, "notify on changes only")
		_glass.set_window_enabled(not _disable_key)
		u.check(_glass.window_enabled != _disable_key, "key switch")
	elif _disable_key and not _clay:
		u.check(false, "no window toggle on this revision")
	u.data["shaft"] = shaft.visible
	for node: MeshInstance3D in _standard.get_children():
		node.material_override.set_shader_parameter(&"relay_window", not _disable_key)
	if _clay:
		for node: GeometryInstance3D in _room.find_children("*", "GeometryInstance3D", true, false):
			if (
					not node.is_visible_in_tree()
					or _room.get_node("MonsterPrewarm").is_ancestor_of(node)
					or not (node is MeshInstance3D or node is MultiMeshInstance3D)
			):
				continue
			var kind: int = 0
			if node.get_parent() == _glass:
				kind = 1 if node.name in [&"WestWindows", &"EastWindows", &"Roof"] else 3
			elif node.name in [&"Carpet", &"CarpetNorth"]:
				kind = 2
			elif _glass.is_ancestor_of(node):
				kind = 3
			_originals[node] = node.material_override
			if not _casts.has(kind):
				var material := ShaderMaterial.new()
				material.shader = CLAY
				material.set_shader_parameter(&"surface", kind)
				material.set_shader_parameter(&"relay_window", not _disable_key)
				_casts[kind] = material
			node.material_override = _casts[kind]
		u.check(_originals.size() > 50 and _casts.size() == 4, "clay geometry isolated")
	u.data["neutral_surfaces"] = _originals.size()
	await _draws(4)


func _changed(_state: bool) -> void:
	_toggle_count += 1


func _restore() -> void:
	for node: GeometryInstance3D in _originals:
		if is_instance_valid(node):
			node.material_override = _originals[node]
	_originals.clear()
	for node: Node3D in _hidden:
		if is_instance_valid(node):
			node.show()
	if _glass.has_method("set_window_enabled"):
		_glass.set_window_enabled(true)
	_post.grade_enabled = true
	_post._apply_grade()
	_stage.free()


func _route() -> void:
	# Follow both accessible banks at the actual walk speed. The inspection
	# camera never traverses the closed bridge or teleports the player.
	var speed: float = game.player.balance.walk_speed
	var spans: Array[Vector2] = [Vector2(49.3, 29.74), Vector2(20.34, 13.35)]
	var route: Array[Dictionary] = []
	for span: Vector2 in spans:
		var distance: float = span.x - span.y
		var frames: int = ceili(distance * 60.0 / speed)
		var samples: Array[float] = []
		for frame: int in frames + 1:
			var here := Vector3(30, 1.61, maxf(span.y, span.x - frame * speed / 60.0))
			_lens.look_at_from_position(here, Vector3(30, 1.76, 10.0), Vector3.UP)
			await RenderingServer.frame_post_draw
			if frame % 15 == 0:
				var image: Image = root.get_texture().get_image()
				samples.append(_grey(image)[1])
				var name: String = "walk_%d_%03d.jpg" % [route.size(), frame]
				u.check(image.save_jpg(u.out_dir.path_join(name), 0.91) == OK, name)
		route.append({ "z": str(span), "seconds": distance / speed, "centre": samples })
	u.data["walk"] = { "speed": speed, "sections": route }


func _sweep() -> void:
	var eye := Vector3(30, 1.61, 37.4)
	var start := Transform3D(Basis.IDENTITY, eye)
	var toward: Transform3D = start.looking_at(Vector3(18.02, 7.84, 39.5), Vector3.UP)
	var grey: Array[float] = []
	for i: int in 41:
		_lens.global_transform = start.interpolate_with(toward, 1.0 - absf(i - 20.0) / 20.0)
		await RenderingServer.frame_post_draw
		if i % 20 == 0:
			var image: Image = root.get_texture().get_image()
			grey.append(_grey(image)[1])
			var name: String = "sweep_%02d.jpg" % i
			u.check(image.save_jpg(u.out_dir.path_join(name), 0.93) == OK, name)
	u.data["sweep"] = grey
	u.check(absf(grey[0] - grey[2]) < 2.0, "stable return from window")


func _read(key: String) -> void:
	var pose: Array = WEST_CAMERAS[key]
	_standard.visible = key == "standards"
	_lens.fov = pose[2]
	_lens.look_at_from_position(pose[0], pose[1], Vector3.UP)
	await _draws(4)
	u.check(
			root.get_camera_3d() == _lens and _lens.global_position.is_equal_approx(pose[0]),
			key + " fixed viewpoint"
	)
	await _shoot("west_" + key, false)
	var row: Dictionary = _records["west_" + key]
	var image: Image = root.get_texture().get_image()
	var pins: Dictionary = {}
	for pin: String in PINS.get(key, {}):
		var radius: int = 1 if key == "step" else (18 if key == "standards" else 4)
		pins[pin] = _patch(image, PINS[key][pin], radius)
	row["pins"] = pins
	if key in ["spawn", "pier", "shadow", "runner"]:
		row["reflection"] = _watch(image, key)
		if not _prior.is_empty():
			var old: Image = Image.load_from_file(_prior.path_join("west_" + key + ".png"))
			u.check(old != null and old.get_size() == image.get_size(), "matched image " + key)
			if old != null:
				row["previous"] = _watch(old, key)
				if key in ["spawn", "pier"]:
					var before: float = row.previous.stand.peak_area
					var after: float = row.reflection.stand.peak_area
					u.check(after < before, "reduced bright area on the stand " + key)

	if key in ["spawn", "north", "relay"]:
		_relay_ray(row)
	if _timed and key in ["spawn", "runner", "side", "north"]:
		var cap: int = Engine.max_fps
		Engine.max_fps = 0
		row.merge(await _sample_window(100))
		Engine.max_fps = cap


func _patch(image: Image, point: Vector3, radius: int) -> Dictionary:
	var uv: Vector2 = _lens.unproject_position(point) / root.get_visible_rect().size
	var center := Vector2i(uv * Vector2(image.get_size()))
	var bounds := Rect2i(Vector2i(), image.get_size())
	u.check(bounds.has_point(center), "sample on screen " + str(point))
	var min_y: float = 255.0
	var max_y: float = 0.0
	var luma: float = 0.0
	var colour: Color = Color.BLACK
	var total: int = 0
	for y: int in range(center.y - radius, center.y + radius + 1):
		for x: int in range(center.x - radius, center.x + radius + 1):
			if not bounds.has_point(Vector2i(x, y)):
				continue
			var pixel: Color = image.get_pixel(x, y)
			var value: float = 255.0 * pixel.get_luminance()
			min_y = minf(min_y, value)
			max_y = maxf(max_y, value)
			luma += value
			colour += pixel
			total += 1
	colour = colour / float(maxi(1, total))
	return {
		"xy": str(center),
		"min": min_y,
		"max": max_y,
		"mean": luma / maxi(1, total),
		"rgb": colour.to_html(false),
	}


func _relay_ray(row: Dictionary) -> void:
	var relay: Node3D = _room.get_node("Generated/Navigation/Props/Relay")
	var target: Vector3 = relay.global_position + Vector3.UP * 1.96
	var query := PhysicsRayQueryParameters3D.create(
			_lens.global_position,
			target,
			1,
			[game.player.get_rid()]
	)
	var hit: Dictionary = _room.get_world_3d().direct_space_state.intersect_ray(query)
	var body: Node = hit.get("collider") as Node
	var clear: bool = body == null or body == relay or relay.is_ancestor_of(body)
	row["relay_clear"] = clear
	u.check(clear and _lens.is_position_in_frustum(target), "relay silhouette visible")


func _section(height: float, label: String) -> void:
	var plan: SubViewport = _stage.get_node("Plan")
	var pass_material: ShaderMaterial = plan.get_node("Sample").material
	pass_material.set_shader_parameter(&"sample_y", height)
	plan.render_target_update_mode = SubViewport.UPDATE_ONCE
	await _draws(2)
	var image: Image = plan.get_texture().get_image()
	u.check(
			image.save_png(u.out_dir.path_join("section_" + label + ".png")) == OK,
			"section stored"
	)
	var samples: Dictionary = {}
	var points: Dictionary[String, Vector2] = {
		"entry": Vector2(30, 45.35),
		"stripe": Vector2(30, 33.26),
		"pier": Vector2(35.0, 30.66),
		"lee": Vector2(39.7, 28.21),
		"west_shadow": Vector2(30, 32.42),
		"ledge": Vector2(34.25, 30.28),
		"aisle": Vector2(17.3, 40.51),
	}
	for key: String in points:
		var pos := Vector2i((points[key] - Vector2(17, 22)) * 20.0)
		samples[key] = image.get_pixelv(pos).g
	u.data["section_" + label] = samples
	u.check(samples.stripe > 0.9 and samples.pier > 0.84, "light reaches both receiving planes")
	u.check(samples.entry < 0.01 and samples.aisle < 0.01, "bounded at the room walls")
	u.check(samples.lee < 0.01 and samples.west_shadow < 0.01, "both shadowed returns")
	u.check(
			samples.ledge > 0.8 if height > 1.0 else samples.ledge < 0.04,
			"upper rays clear the pier"
	)


func _watch(image: Image, key: String) -> Dictionary:
	var regions: Dictionary = {}
	if key == "spawn":
		regions["glow"] = _rectangle(image, Vector3(26.036, 0.0, 41.036), Vector2(0.24, 0.13))
		regions["stand"] = _rectangle(image, Vector3(25.5, 0.11, 40.5), Vector2(0.58, 0.28))
		(
				regions["bell"]
		) = _rectangle(image, _room.get_node("Belfry/Bell").aim_point(), Vector2(1.66, 1.34))
		regions["stone"] = _rectangle(image, Vector3(27.22, 0.02, 39.64), Vector2(0.45, 0.23))
	elif key == "pier":
		regions["glow"] = _rectangle(image, Vector3(33.766, 0.0, 31.857), Vector2(0.24, 0.13))
		regions["stand"] = _rectangle(image, Vector3(34.2, 0.11, 31.5), Vector2(0.58, 0.28))
		regions["stone"] = _rectangle(image, Vector3(35.47, 0.02, 30.43), Vector2(0.37, 0.18))
	elif key == "shadow":
		regions["stone"] = _rectangle(image, Vector3(39.74, 0.02, 28.19), Vector2(0.43, 0.21))
	else:
		regions["stone"] = _rectangle(image, Vector3(27.3, 0.02, 34.43), Vector2(0.51, 0.18))
	return regions


func _rectangle(image: Image, pin: Vector3, half_size: Vector2) -> Dictionary:
	var scale: Vector2 = Vector2(image.get_size()) / root.get_visible_rect().size
	var mid: Vector2 = _lens.unproject_position(pin) * scale
	var corner: Vector3 = (
			pin
			+ _lens.global_basis.x * half_size.x
			+ _lens.global_basis.y * half_size.y
	)
	var offset: Vector2 = (_lens.unproject_position(corner) * scale - mid).abs()
	var box := Rect2i(Vector2i(mid - offset), Vector2i(offset * 2.0))
	box = box.intersection(Rect2i(Vector2i.ZERO, image.get_size()))
	var above: int = 0
	var values: Array[float] = []
	var total: float = 0.0
	for y: int in range(box.position.y, box.end.y):
		for x: int in range(box.position.x, box.end.x):
			var grey: float = image.get_pixel(x, y).get_luminance() * 255.0
			values.append(grey)
			above += int(grey >= 170.0)
			total += grey
	u.check(not values.is_empty(), "visible survey region " + str(pin))
	if values.is_empty():
		return {}
	return {
		"region": str(box),
		"mean": total / values.size(),
		"percentiles": _quantiles(values),
		"peak_area": float(above) / values.size(),
	}


func _restart() -> void:
	game.start_induction(1)
	_room = game.level
	_orders = _room.get_node("Orders")
	_glass = _room.get_node("GlassHall")
	for i: int in 540:
		await process_frame
		_orders.skip()
		if not _orders.active:
			break
	await u.frames(4)
	u.check(game.player.camera.current and not _orders.active, "fresh handoff")
	u.check(_glass.window_enabled, "default light after a restart")
	for material: ShaderMaterial in [
		_glass.paving,
		_glass.masonry,
		_glass.service_lane,
		_glass.get_node("Roof").material_override,
		_glass.get_node("Lightwell").material_override,
	]:
		u.check(material.get_shader_parameter(&"relay_window") == true, "active receiver")
	u.check(_glass.get_node("Lightwell").visible == (_tier != &"low"), "restart keeps tier")
	var stands: int = 0
	for item: Node in _room.get_node("Arsenal").get_children():
		var plate: MeshInstance3D = item.get_node_or_null("Pad/Meridian")
		if plate != null and plate.material_override == _glass.stand_enamel:
			stands += 1
	u.check(stands == 10, "station stand finish on all ten original displays")
	await u.screenshot("restart_entry")
	if OS.get_cmdline_user_args().has("stride"):
		await _stride()
	game.open_main_menu()
	await u.frames(6)


func _stride() -> void:
	# The second run retains all installed post and view-model layers.
	# Walk the rear passage and cross the same light on foot.
	var actor: Node3D = game.player
	actor.set_input_owner(&"script")
	var marks: Array[float] = [40.4, 37.6, 35.4, 33.45, 31.5]
	var steps: Array[Dictionary] = []
	var approach_ticks := ceili(16.5 * Engine.physics_ticks_per_second / actor.balance.walk_speed)
	for tick: int in 390 + approach_ticks:
		var x: float = actor.global_position.x
		actor.intent.move = Vector2(clampf((30.14 - x) * 2.4, -1.0, 1.0), 0.4 if x < 29.68 else 1.0)
		await physics_frame
		if actor.global_position.z <= marks[steps.size()]:
			var label: String = "stride_%d" % steps.size()
			steps.append({ "eye": str(actor.camera.global_position), "tick": tick })
			await u.screenshot(label)
			if steps.size() == marks.size():
				break
	actor.intent.move = Vector2.ZERO
	u.data["stride"] = steps
	u.check(steps.size() == marks.size(), "crossed the strip with ordinary walking input")
	u.check(actor.alive and actor.camera.current, "player retained the camera")
