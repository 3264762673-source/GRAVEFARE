extends "res://tests/induction/field_foundry_checkpoint.gd"
## A rendered HUD fixture. Use real Foundry stations, the normal first
## crossing and both branch cuts. Stop the machine clock for paired draws
## and call its own update so the same two percentages can be inspected.

const Ticket := preload("res://game/greyline/wayfinding/route_tag.gd")
var _touch: bool
var _pictures: bool


func _result_marker() -> String:
	return "SHIFT_WHEEL_RESULT"


func _journey() -> void:
	if DisplayServer.get_name() == "headless":
		u.check(false, "rendered fixture required")
		return
	hud = game.hud
	_touch = _arg("touch", "on") == "on"
	_pictures = OS.get_cmdline_user_args().has("images")
	root.size = Vector2i(_arg("width", "640").to_int(), _arg("height", "360").to_int())
	game.touch.force_visible = _touch
	if _touch:
		game.touch.safe_insets_override = Vector4(68, 0, 68, 24)
	game.touch.refresh_layout()
	player.invulnerable = true
	await _skip_cut(20)
	await u.frames(10)
	u.check(hud.is_touch_mode() == _touch, "requested layout")
	u.check(not Ticket.compact_wheel(hud), "fork unaffected")
	if not await _station(order[0]):
		return
	await _skip_cut(21 if order[0] == &"high" else 22)
	if order[0] == &"low":
		for tick in 300:
			if mission.deck.is_open():
				break
			await physics_frame
	_check_first_change()
	u.check(not Ticket.compact_wheel(hud), "first crossing uses the full ticket")
	await _cross()
	if not await _station(order[1]):
		return
	await _skip_cut(23)
	u.check(mission.shut_order == order and checkpoints.size() == 2, "order and checkpoints")
	u.check(not Ticket.compact_wheel(hud), "cooling unaffected")


func _station(id: StringName) -> bool:
	await _at_valve(id)
	var wheel: Node3D = mission.valves[id]
	var lens: Camera3D = player.camera
	var layers: int = lens.cull_mask
	var room: Environment = lens.environment
	var slate := Environment.new()
	slate.background_mode = Environment.BG_COLOR
	slate.background_color = Color("667785")
	# A solid reference under the unchanged canvas makes the old dark
	# distance plate measurable at 360p without sampling world motion.
	lens.cull_mask = 0
	lens.environment = slate
	lens.set_process(false)
	player.set_physics_process(false)
	mission.set_physics_process(false)
	var start: Vector3 = player.global_position
	await _read(String(id) + "_approach", false, false)
	var ok: bool = wheel.interact(player) and mission.active_valve == id
	u.check(ok, String(id) + " engaged")
	if ok:
		await _poses(wheel, start, String(id))
		mission._update_valve(mission._active_valve_seconds)
		u.check(wheel.opened and not Ticket.compact_wheel(hud), String(id) + " closed")
	lens.environment = room
	lens.cull_mask = layers
	lens.set_process(true)
	player.set_physics_process(true)
	mission.set_physics_process(true)
	if not ok:
		return false
	for tick in 60:
		await physics_frame
		if orders.active:
			break
	u.check(orders.active, String(id) + " branch cut")
	return orders.active


func _poses(wheel: Node3D, start: Vector3, tag: String) -> void:
	var span: float = mission._active_valve_seconds
	await _read(tag + "_zero", false, false)
	mission._update_valve(span * 0.51)
	await _read(tag + "_front", _touch, false)
	var eye: Vector3 = player.eye_position()
	_face(eye + (eye - wheel.aim_point()))
	# An older top reading must not steal the current destination.
	game.v2_hud.set_process(false)
	mission._update_valve(span * 0.16)
	await _read(tag + "_stale", false, true, false)
	game.v2_hud.set_process(true)
	await _read(tag + "_rear", _touch, true)
	var fill: ColorRect = game.v2_hud._objective_fill
	fill.hide()
	await _read(tag + "_hidden", false, true)
	fill.show()
	await _read(tag + "_visible", _touch, true)
	player.global_position = start + Vector3.BACK * 5.0
	await _read(tag + "_exit", false, true)
	mission._update_valve(0.2)
	u.check(wheel.paused and is_equal_approx(wheel.progress, 0.67), tag + " hold frozen")
	await _read(tag + "_paused", false, true)
	player.global_position = start
	mission._update_valve(span * 0.01)
	await _read(tag + "_resume", _touch, true)
	u.check(not wheel.paused and is_equal_approx(wheel.progress, 0.68), tag + " automatic return")


func _read(tag: String, compact: bool, rear: bool, fresh: bool = true) -> void:
	await RenderingServer.frame_post_draw
	var state: Dictionary = hud.objective_screen_state()
	u.check(state.has_target and state.on_screen != rear, tag + " projection")
	u.check(Ticket.symbol(objective.target, objective.step_id) == &"wheel", tag + " valve")
	u.check(Ticket.compact_wheel(hud) == compact, tag + " current reading")
	u.check((game.v2_hud.objective_text() == objective.text) == fresh, tag + " top reading")
	var at: Vector2
	if rear:
		at = hud.edge_arrow.get_meta(&"position", Vector2.INF)
		var direction: Vector2 = hud.edge_arrow.get_meta(&"direction", Vector2.ZERO)
		u.check(hud.edge_arrow.get_meta(&"shown", false) and direction.y > 0.95, tag + " U-turn")
	else:
		at = Ticket.anchor(hud, state, state.point, &"wheel")
	u.check(at.is_finite(), tag + " available anchor")
	if not at.is_finite():
		return
	var image: Image = root.get_texture().get_image()
	var scale: Vector2 = Vector2(image.get_size()) / hud.size
	var area := Rect2i(Vector2i(at * scale), Vector2i.ONE).grow(ceili(scale.y * 62.0))
	if _pictures:
		u.check(image.get_region(area).save_png(u.out_dir.path_join(tag + ".png")) == OK, tag)
	var plates: int = 0
	var samples_in_band: int = 0
	var spokes: int = 0
	var bearing: int = 0
	for y in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			var p: Vector2 = (Vector2(x, y) + Vector2.ONE * 0.5) / scale - at
			var color: Color = image.get_pixel(x, y)
			if absf(p.x) >= 25.0 and absf(p.x) <= 33.0 and p.y >= 12.0 and p.y <= 28.0:
				samples_in_band += 1
				if color.r < 0.18 and color.g < 0.22 and color.b < 0.25:
					plates += 1
			if color.g > 0.75 and color.b > 0.72:
				if p.distance_to(Vector2.ZERO if compact else Vector2.UP * 15.0) < 14.0:
					spokes += 1
				if rear and p.y > (21.0 if compact else 41.0):
					bearing += 1
	var cover: float = float(plates) / maxi(1, samples_in_band)
	u.check(samples_in_band >= 20 and (cover < 0.1 if compact else cover > 0.70), tag + " plate")
	u.check(spokes > 5 and (not rear or bearing > 4), tag + " wheel and direction retained")
	u.data[tag] = {
		"at": str(at), "metres": state.distance, "progress": objective.progress,
		"compact": compact, "plate": cover, "wheel": spokes, "turn": bearing,
	}
