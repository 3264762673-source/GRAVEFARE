extends "res://tests/induction/field_phone.gd"
## Keep the live rig, stick, lamp and camera. Freeze only the encounter so
## the same walk can be repeated with the hand receiver closed or open.

const TICKET: Script = preload("res://game/greyline/wayfinding/route_tag.gd")

var _hand: Node3D
var _finger: MeshInstance3D
var _sleeve: MeshInstance3D
var _room: Node
var _book: Array[Dictionary] = []
var _pictures: bool
var _showing: int
var _bad_anchors: int
var _overlaps: int
var _light: String
var _cover: Array[int] = []
var _original: Material


func _run() -> void:
	var out: String = OS.get_environment("CHECK_OUT")
	var home: String = OS.get_environment("HOME")
	if (
			DisplayServer.get_name() == "headless"
			or not out.is_absolute_path()
			or home != out.path_join("home")
			or not OS.get_user_data_dir().begins_with(home + "/")
	):
		push_error("Use a fixed rendered clock with an isolated profile.")
		quit(2)
		return
	RenderingServer.frame_pre_draw.connect(_cover_glove)
	await _enter_phone()
	RenderingServer.frame_pre_draw.disconnect(_cover_glove)
	u.check(_cover == [3, 4, 5, 12], "single covered draw and normal follow-up")
	u.data["cover"] = _cover
	mission.set_physics_process(false)
	mission.set_process(false)
	player.invulnerable = true
	_hand = game.get_node("RelayCast/HandOff")
	_finger = _hand.get_node("Wrist/Palm/Glove")
	_sleeve = _hand.get_node("Wrist/Sleeve")
	_room = _hand.get_node("RoomLight")
	_light = _arg("variant", "open")
	_pictures = _arg("images", "on") == "on"
	_face(player.eye_position() + Vector3.FORWARD * 4.2)
	game.settings.set_value(&"camera_strength", 0.0)
	var quiet: bool = OS.get_cmdline_user_args().has("quiet")
	if quiet:
		game.settings.set_value(&"flash_strength", 0.0)
	await u.frames(6)
	u.check(game.graphics.tier == StringName(_arg("tier", "low")), "requested tier")
	u.check(_room.region == u.data.chapter and _room.enabled, "local hand receiver")
	var coat: ShaderMaterial = _finger.material_override
	u.check(
			coat.resource_local_to_scene and coat.get_shader_parameter(&"vertex_paint"),
			"glove paint"
	)
	u.check(coat.get_shader_parameter(&"alloy_region") == u.data.chapter, "glove follows room")
	u.check(
			coat != _sleeve.material_override and coat != _hand.lamp.material_override,
			"distinct finishes"
	)
	u.data["tier"] = game.graphics.tier
	u.data["mode"] = _light
	u.data["quiet"] = quiet
	u.data["rate"] = _arg("hz", "30").to_int()
	u.data["images"] = _pictures
	_select()
	var held: Vector2 = _point(&"throw")
	var stick: Vector2 = pad._resting_stick_center()
	_tap(4, held, true)
	await u.frames(11)
	u.check(_hand.holding and _hand.lifted > 0.99, "full lift")
	u.check(not quiet or _hand.signal_strength == 0.0, "flash preference retained")
	_tap(0, stick, true)
	var prev: Vector2 = Vector2.ZERO
	var start: float = _hand._elapsed
	var drift: float = 0.0
	var goal: float = 23.18 if u.data.chapter == 2 else 30.14
	var prior: Vector3 = player.global_position
	var largest: float = 0.0
	for i: int in 330:
		var dx: float = goal - player.global_position.x
		var v: Vector2 = (
				Vector2(clampf(dx * 2.4, -1.0, 1.0), -0.4 if dx > 0.46 else -1.0).normalized()
				* 65.0
		)
		_drag(0, stick + v, v - prev)
		prev = v
		await RenderingServer.frame_post_draw
		var at: Vector3 = player.global_position
		drift = maxf(drift, absf((_hand._elapsed - start) * u.data.rate - float(i + 1)))
		largest = maxf(largest, at.distance_to(prior))
		prior = at
		_inspect_guide()
		if i % 8 == 0 or (at.z < 36.9 and at.z > 30.1):
			_shot(i)
		if at.z < 29.4 or film.active:
			break
	_tap(0, stick + prev, false)
	_tap(4, held, false, true)
	await u.frames(12)
	u.check(not _hand.visible and not game.get_node("RelayCast").lamp.airborne, "cancelled")
	u.check(
			not film.active and prior.z < 29.4 and absf(prior.x - goal) < 0.08,
			"crossed both edges"
	)
	u.check(largest < 0.4 and _book.size() > 24, "continuous stick motion")
	u.check(_showing > 20 and _bad_anchors == 0, "every available direction drawn")
	u.check(_overlaps == 0, "direction badge clear of lamp")
	u.data["rows"] = _book
	u.data["guidance"] = [_showing, _bad_anchors, _overlaps]
	u.data["step"] = largest
	u.check(drift < 0.01, "uniform rendered interval during hold")
	u.data["drift"] = drift
	_room.set_window_enabled(true)
	_finger.material_override = coat
	game.open_main_menu()
	await u.frames(6)
	u.finish("DAY_GLOVE_RESULT")


func _cover_glove() -> void:
	if not is_instance_valid(film) or not film.preparing:
		return
	var step: int = film._lead_frame
	if step not in [3, 4, 5, 12]:
		return
	_cover.append(step)
	var sample: MeshInstance3D = film.get_node("Camera/SurfaceProof/Light")
	var glove: MeshInstance3D = game.get_node("RelayCast/HandOff/Wrist/Palm/Glove")
	if step == 3:
		_original = sample.material_override
	if step == 4:
		u.check(paused and film.get_node("HudLayer/Film/Shutter").color.a >= 0.999, "covered")
		u.check(
				sample.material_override == glove.material_override and sample.visible,
				"live finish"
		)
		u.check(
				not glove.is_visible_in_tree() and not game.get_node("RelayCast").hand.holding,
				"no input"
		)
	else:
		u.check(sample.material_override == _original and _original != null, "restored surface")
		u.check(sample.visible == (step == 12), "scout sample schedule")


func _select() -> void:
	u.check(_light in ["open", "dark", "mask", "stock", "stock_dark"], "known material")
	if _light.ends_with("dark"):
		_room.set_window_enabled(false)
	if _light.begins_with("stock"):
		var index: int = _room._meshes.find(_finger)
		u.check(index >= 0, "original hand available")
		_finger.material_override = _room._stock[index]
	elif _light == "mask":
		var flat: StandardMaterial3D = StandardMaterial3D.new()
		flat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		flat.albedo_color = Color.GREEN
		_finger.material_override = flat


func _inspect_guide() -> void:
	var hud: Control = game.hud
	var state: Dictionary = hud.objective_screen_state()
	if not state.has_target:
		return
	_showing += 1
	var at: Vector2 = Vector2.INF
	if state.on_screen:
		var kind: StringName = TICKET.symbol(hud.objective.target, hud.objective.step_id)
		at = TICKET.anchor(hud, state, state.point, kind)
	elif hud.edge_arrow.get_meta(&"shown", false):
		at = hud.edge_arrow.get_meta(&"position")
	if not at.is_finite():
		_bad_anchors += 1
		return
	var lamp: MeshInstance3D = _hand.lamp
	var hull: AABB = lamp.get_aabb()
	var pane := Rect2(player.camera.unproject_position(lamp.global_position), Vector2.ZERO)
	for corner: int in 8:
		(
				pane
		) = pane.expand(player.camera.unproject_position(lamp.to_global(hull.get_endpoint(corner))))
	if pane.intersects(Rect2(at - Vector2.ONE * 58.0, Vector2.ONE * 116.0)):
		_overlaps += 1


func _shot(i: int) -> void:
	var label: String = "f%03d" % i
	u.check(_hand.holding and _finger.is_visible_in_tree() and _sleeve.is_visible_in_tree(), label)
	if _pictures:
		var im: Image = root.get_texture().get_image()
		u.check(
				im.get_size() == root.size
				and im.save_png(u.out_dir.path_join(label + ".png")) == OK,
				"image " + label
		)
	_book.append(
			{
				"tick": i,
				"id": label,
				"pos": str(player.global_position),
				"p": str(_finger.global_position),
				"z": player.global_position.z,
				"lamp": str(_hand.lamp.global_position),
				"stamp": _hand._elapsed,
				"calls": Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
			}
	)
