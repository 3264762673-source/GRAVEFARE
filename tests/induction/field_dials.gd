extends "res://tests/induction/field_actions.gd"
## Render-only HUD inspection, isolated in its own fresh profile. The weapon
## cycle uses real touch events. The state sheet then drives presentation
## setters on the same buttons without advancing the mission.

const TAG: String = "FIELD_DIALS_RESULT"

var _renders: Dictionary = {}
var _geometry: Dictionary = {}


func _run() -> void:
	u = Util.new(self)
	if DisplayServer.get_name() == "headless" or u.out_dir.is_empty():
		push_error("Supply CHECK_OUT and run with a rendered viewport")
		quit(2)
		return
	await u.enter_main(false)
	game = u.game_root()
	menus = game.menus
	for tick: int in 1800:
		if not game.boot_loading():
			break
		await process_frame
	u.check(not game.boot_loading(), "menu ready")
	pad = game.touch
	pad.force_visible = true
	pad.safe_insets_override = Vector4(68, 0, 68, 24)
	for chapter: int in [1, 2]:
		await _chapter(chapter)
		game.open_main_menu()
		await u.frames(5)
	await _enter(false)
	await u.frames(8)
	u.check(not pad.field_mode and pad.button(&"block").visible, "classic controls return")
	for action: StringName in pad.SLOTS:
		var b: Button = pad.button(action)
		u.check(not b._field_face and not b._preview, "classic " + action)
	await _capture("campaign")
	u.data["renders"] = _renders
	u.data["buttons"] = _geometry
	u.finish(TAG)


func _chapter(chapter: int) -> void:
	game.start_induction(chapter)
	level = game.level
	mission = level.get_node("Mission")
	player = game.player
	intent = player.get("intent")
	film = level.get_node("Orders")
	# The opening movie is optional on direct chapter entry. In either
	# case the player camera and the real controls must be live.
	if film.active or film.preparing:
		for i: int in 240:
			if film.active and not film.preparing:
				break
			await RenderingServer.frame_post_draw
		u.check(film.active and not film.preparing, "film ready for skip")
		film.skip()
	else:
		u.check(player.camera.current and not paused, "direct field entry")
	await u.frames(16)
	u.check(player.field_mode and pad.field_mode and pad.visible, "field controls enabled")
	_geometry.clear()
	for action: StringName in pad.SLOTS:
		var b: Button = pad.button(action)
		var extent: float = pad.SLOTS[action][1]
		u.check(b.size.is_equal_approx(Vector2(extent, extent)), "slot diameter " + action)
		u.check(b.focus_mode == Control.FOCUS_NONE and b._field_face, "field face " + action)
		u.check(b._has_point(b.size * 0.5) and not b._has_point(Vector2.ZERO), "circle " + action)
		_geometry[action] = str(b.get_global_rect())
	await _capture("entry%d" % chapter)
	if chapter == 1:
		await _cycle()
	await _sheet(chapter)


func _cycle() -> void:
	for name: StringName in [&"bolter", &"rail", &"chainsword"]:
		var preview: Resource = player.weapons.cycle_target()
		u.check(player.weapons.current.id == name, "active equipment " + name)
		u.check(pad.button(&"aim").visible == (name != &"chainsword"), "aim offer " + name)
		u.check(pad._preview == preview.id and pad.button(&"swap")._preview != null, "next icon")
		await _capture(String(name))
		if name == &"rail":
			var aim: Button = pad.button(&"aim")
			var point: Vector2 = aim.get_global_rect().get_center()
			_tap(3, point, true)
			await u.frames(18)
			u.check(aim._field_status == &"focused" and aim.visual_state() == &"pressed", "focus")
			await _capture("focused")
			_tap(3, point, false)
			await u.frames(14)
		_press(&"swap")
		await u.frames(24)
		u.check(player.weapons.current == preview, "switch matches offer")
	var fire: Button = pad.button(&"fire")
	var target: Vector2 = fire.get_global_rect().get_center()
	_tap(1, target, true)
	await u.frames(3)
	u.check(fire.visual_state() == &"pressed", "held fire")
	await _capture("pressed")
	_tap(1, target, false)
	await u.frames(14)
	u.check(fire.visual_state() == &"normal", "lift")
	_press(&"dodge")
	await u.frames(9)
	u.check(pad.button(&"dodge").cooldown_ratio > 0.0, "real dash cooldown")
	await _capture("dash")
	await u.frames(30)


func _sheet(chapter: int) -> void:
	var use: Button = pad.button(&"interact")
	var melee: Button = pad.button(&"melee")
	var dash: Button = pad.button(&"dodge")
	var reload: Button = pad.button(&"reload")
	var fire: Button = pad.button(&"fire")
	paused = true
	pad.set_physics_process(false)
	use.show()
	use.set_dimmed(false)
	dash.set_cooldown(0.0)
	melee.set_cooldown(0.0)
	reload.set_field_status(&"low")
	await _capture("low%d" % chapter)
	pad._show_execution(true)
	u.check(melee._field_status == &"execute" and fire._field_status != &"execute", "finisher offer")
	await _capture("offer%d" % chapter)
	for progress: float in [0.0, 0.25, 0.50, 0.75, 0.999]:
		reload.set_field_status(&"loading", progress)
		dash.set_cooldown(1.0 - progress)
		melee.set_cooldown(progress)
		var key: String = "arcs%d_%03d" % [chapter, roundi(progress * 100.0)]
		u.check(is_equal_approx(reload._field_fill, progress), key + " fill")
		u.check(is_equal_approx(1.0 - dash.cooldown_ratio, progress), key + " charge")
		await _capture(key)
		var image: Image = root.get_texture().get_image()
		_meter(image, reload, progress)
		_meter(image, dash, progress)
		_meter(image, melee, 1.0 - progress)
	pad._show_execution(false)
	fire.disabled = true
	use.set_dimmed(true)
	reload.set_field_status(&"idle")
	await _capture("muted%d" % chapter)
	for name: StringName in pad.SLOTS:
		var b: Button = pad.button(name)
		u.check(str(b.get_global_rect()) == _geometry[name], "same circle " + name)
	fire.disabled = false
	dash.set_cooldown(0.0)
	melee.set_cooldown(0.0)
	pad.set_physics_process(true)
	paused = false


func _capture(key: String) -> void:
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var view: Image = root.get_texture().get_image()
	u.check(view.save_png(u.out_dir.path_join(key + ".png")) == OK, "captured " + key)
	var metric: int = Viewport.RENDER_INFO_TYPE_CANVAS
	var draws: int = root.get_render_info(metric, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
	var geometry: int = root.get_render_info(metric, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)
	_renders[key] = [draws, geometry, view.get_width(), view.get_height()]


func _meter(view: Image, button: Button, fill: float) -> void:
	if button.cooldown_ratio < 0.0011 and button._field_status != &"loading":
		return
	# Check one point inside each quadrant, between the four tested stops.
	# A reversed meter, obstruction or a full-ring flash should all fail.
	var center: Vector2 = button.get_global_rect().get_center()
	var scale: Vector2 = Vector2(view.get_size()) / pad.size
	var radius: float = button.circle_radius() - 4.0
	for step: int in 4:
		var turn: float = (float(step) + 0.5) / 4.0
		var ray: Vector2 = Vector2.from_angle(turn * TAU - PI * 0.5)
		var point: Vector2 = (center + ray * radius) * scale
		var sample: Color = view.get_pixel(int(point.x), int(point.y))
		var bright: bool = sample.g > 0.55 and sample.b > 0.62
		u.check(bright == (turn < fill), "%s rendered %f at %d" % [button.name, fill, step])
