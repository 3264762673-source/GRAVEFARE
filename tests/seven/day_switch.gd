extends "res://tests/induction/field_phone.gd"
## Follow the preview, the accepted item, the first render and the next touch.
## Pixel mode replays fixed poses with the held mesh hidden for one draw.
## Clock mode never pauses, captures an image or reads the frame buffer.

var _kit: Node
var _view: Node3D
var _rig: Skeleton3D
var _motion: SkeletonModifier3D
var _pixels: bool
var _serial: int
var _start_us: int
var _accepted_step: int
var _last_present: int
var _prior: Vector3
var _receipts: Array[Dictionary] = []
var _poses: Array[Dictionary] = []
var _masks: Array[Dictionary] = []
var _pending_draw: bool
var _covered_updates: int
var _sample_size: Vector2i
var _wrong_size: bool


func _run() -> void:
	var home: String = OS.get_environment("HOME")
	var out: String = OS.get_environment("CHECK_OUT")
	_sample_size = Vector2i(_arg("width", "844").to_int(), _arg("height", "390").to_int())
	_pixels = "pixels" in OS.get_cmdline_user_args()
	if (
			DisplayServer.get_name() == "headless"
			or (not _pixels and (OS.get_cmdline_args().has("--fixed-fps") or Engine.max_fps <= 0))
			or OS.get_cmdline_args().has("--write-movie")
			or not out.is_absolute_path()
			or home != out.path_join("home")
			or not OS.get_user_data_dir().begins_with(home + "/")
	):
		push_error("Use an isolated HOME and rendered play. Supply --max-fps for clock runs.")
		quit(2)
		return
	process_frame.connect(_expect_draw)
	RenderingServer.frame_post_draw.connect(_confirm_draw)
	await _enter_phone()
	mission.set_physics_process(false)
	mission.set_process(false)
	player.invulnerable = true
	_kit = player.weapons
	_view = player.view_model
	_rig = _view.hands.get_node("Model/Skeleton3D")
	_motion = _rig.get_node("Performance")
	var bus: Node = root.get_node("CombatEvents")
	bus.weapon_switched.connect(_accepted)
	bus.weapon_fired.connect(_fired)
	bus.melee_swung.connect(_swung)
	var fov: float = _arg("fov", str(game.settings.fov)).to_float()
	game.settings.set_value(&"fov", fov)
	var muted: bool = "quiet" in OS.get_cmdline_user_args()
	if muted:
		game.settings.set_volume(&"Master", 0.0)
		game.settings.set_value(&"camera_strength", 0.0)
		game.settings.set_value(&"flash_strength", 0.0)
		game.settings.set_value(&"impact_detail", false)
	await u.frames(40)
	u.check(AudioServer.is_bus_mute(0) == muted, "sound preference active")
	u.check(is_equal_approx(player.camera.base_fov, fov), "requested view angle")
	u.data["fov"] = player.camera.base_fov
	u.check(game.graphics.tier == StringName(_arg("tier", "medium")), "requested entry tier")
	u.data["tier"] = game.graphics.tier
	u.data["quiet"] = muted
	u.data["pixels"] = _pixels
	for turn in 6:
		await _change(turn, turn >= 3 and not _pixels)
	process_frame.disconnect(_expect_draw)
	RenderingServer.frame_post_draw.disconnect(_confirm_draw)
	u.data["covered_updates"] = _covered_updates
	u.check(not _wrong_size, "all selection draws at the requested resolution")
	u.check(_covered_updates > 0 and not _pending_draw, "unbroken draw coverage")
	bus.weapon_switched.disconnect(_accepted)
	bus.weapon_fired.disconnect(_fired)
	bus.melee_swung.disconnect(_swung)
	u.data["receipts"] = _receipts
	u.data["poses"] = _poses
	u.data["masks"] = _masks
	game.open_main_menu()
	await u.frames(6)
	u.finish("DAY_SWITCH_RESULT")


## Physics and process callbacks can continue with a fully occluded window.
## A skipped draw invalidates both the first-visible test and the wall clock.
func _expect_draw() -> void:
	if not is_instance_valid(film):
		return
	if _pending_draw:
		u.data["covered_updates"] = _covered_updates
		u.data["can_draw"] = DisplayServer.window_can_draw()
		u.data["title_step"] = film._lead_frame
		u.data["viewport"] = str(root.size)
		u.check(false, "update without a draw, discard the switch measurement")
		u.finish("DAY_SWITCH_RESULT")
		return
	_pending_draw = true


func _confirm_draw() -> void:
	if _pending_draw:
		if is_instance_valid(_kit) and root.size != _sample_size:
			_wrong_size = true
		_covered_updates += 1
		_pending_draw = false


func _change(turn: int, follow: bool) -> void:
	await RenderingServer.frame_post_draw
	var target: StringName = _kit.cycle_target().id
	var initial: int = _receipts.size()
	var rounds: int = _kit.magazine.get(target, 0)
	var finger: bool = false
	var held: bool = false
	var cancelled: bool = not follow and not _pixels and target != &"chainsword"
	var visible_at: int = -1
	var draw: int = 0
	var first_pose: int = _poses.size()
	_serial = turn
	_accepted_step = -1
	_prior = _wrist()
	u.check(pad._preview == target, "advertised item " + target)
	_start_us = Time.get_ticks_usec()
	_last_present = _start_us
	_press(&"swap")
	for frame in 120:
		await RenderingServer.frame_post_draw
		if _accepted_step < 0:
			continue
		var age: int = Engine.get_physics_frames() - _accepted_step
		if age > 56:
			break
		_sample(draw, age)
		if draw == 0:
			u.check(
					_view.weapon_model.is_visible_in_tree() and _kit.current.id == target,
					"new grip"
			)
			u.check(pad._preview == _kit.cycle_target().id, "preview advances once")
			u.check(_kit.rounds() == rounds, "selection preserves inventory")
			u.check(_poses.back().wrist_step < 0.30, "bounded handoff")
			u.check(_poses.back().pose == &"draw", "presentation starts with the draw")
		if _pixels and draw <= 8 and (visible_at < 0 or draw == 2):
			var stamp: Dictionary = await _silhouette(target, draw)
			if visible_at < 0 and stamp.visible:
				visible_at = draw
		if held and _receipts.size() >= initial + 3:
			_tap(4, _point(&"fire"), false)
			held = false
		if (follow or cancelled) and not finger and age >= 10:
			finger = true
			# A field firearm clears queued shots on release. First try
			# lifting during the draw, then hold through the first shot.
			if cancelled:
				_press(&"fire")
			else:
				_mark(&"press", target)
				if target == &"chainsword":
					_press(&"fire")
				else:
					held = true
					_tap(4, _point(&"fire"), true)
		draw += 1
	if held:
		_tap(4, _point(&"fire"), false)
	if cancelled:
		u.check(finger and _kit.rounds() == rounds and not player.intent.fire, "early release cancels the pending shot")
	u.check(_accepted_step >= 0 and draw > 0, "switch event and rendered model")
	u.check(_receipts.size() == initial + (3 if follow else 1), "no repeated receipts")
	if _accepted_step < 0:
		return
	u.check(
			_receipts[initial].event == &"accept" and _receipts[initial].id == target,
			"correct grip"
	)
	u.check(pad.button(&"aim").visible == (target != &"chainsword") and player.can_use_scope() == (target == &"rail"), "gun sights and sniper optic")
	if _pixels:
		u.check(visible_at == 0, "visible silhouette on the first draw of " + target)
		if is_equal_approx(root.get_process_delta_time(), 1.0 / 15.0):
			_check_catch(first_pose, target)
	elif follow and _receipts.size() == initial + 3:
		var melee: bool = target == &"chainsword"
		var response: Dictionary = _receipts.back()
		var age: int = response.step - _accepted_step
		var pressed: int = _receipts[initial + 1].step
		u.check(
				response.id == target and response.event == (&"swing" if melee else &"shot"),
				"action"
		)
		u.check(_kit.rounds() == rounds - (0 if melee else 1), "one action cost")
		u.check(pressed < response.step, "early press received before action")
		u.check(response.step == pressed + 1 if melee else age in [15, 16], "action tick")


func _check_catch(start: int, target: StringName) -> void:
	var sequence: Array[StringName] = []
	for index: int in range(start, _poses.size()):
		var row: Dictionary = _poses[index]
		if sequence.is_empty() or sequence.back() != row.pose:
			sequence.append(row.pose)
		if target == &"chainsword" and row.pose == &"brace":
			u.check(row.draw == 2 and row.curl > 0.23, "weight transfers on the third draw")
			u.check(row.grip > 0.10 and row.wrist_step < 0.035, "firm grip with a bounded wrist")
	u.check(sequence == [&"draw", &"brace", &"settle", &"ready"], "one catch before rest")


func _mark(event: StringName, id: StringName) -> void:
	var row: Dictionary = {
		"turn": _serial,
		"event": event,
		"id": id,
		"step": Engine.get_physics_frames(),
	}
	if not _pixels:
		row.ms = (Time.get_ticks_usec() - _start_us) * 0.001
	_receipts.append(row)


func _accepted(id: StringName) -> void:
	_accepted_step = Engine.get_physics_frames()
	_mark(&"accept", id)


func _fired(id: StringName, _transform: Transform3D) -> void:
	_mark(&"shot", id)


func _swung(id: StringName) -> void:
	_mark(&"swing", id)


func _wrist() -> Vector3:
	var bone: Transform3D = _rig.get_bone_global_pose(_motion._right_wrist)
	return player.camera.to_local((_rig.global_transform * bone).origin)


func _sample(draw: int, age: int) -> void:
	var now: int = Time.get_ticks_usec()
	var hand: Vector3 = _wrist()
	var tip: Vector3 = _view.weapon_model.get_node("Muzzle").global_position
	var row: Dictionary = {
		"turn": _serial,
		"draw": draw,
		"age": age,
		"id": _kit.current.id,
		"pose": _motion.action,
		"wrist_step": hand.distance_to(_prior),
		"tip_in": player.camera.is_position_in_frustum(tip),
	}
	if not _pixels:
		row.ms = (now - _start_us) * 0.001
		row.gap = (now - _last_present) * 0.001
	else:
		row.curl = _motion._curl
		row.grip = _motion._squeeze
	_last_present = now
	_prior = hand
	_poses.append(row)


func _silhouette(id: StringName, draw: int) -> Dictionary:
	var prop: Node3D = _view.weapon_model
	var pose: Transform3D = prop.global_transform
	var live: Image = root.get_texture().get_image()
	var canvas: int = root.canvas_cull_mask
	paused = true
	root.canvas_cull_mask = 0
	prop.hide()
	await RenderingServer.frame_post_draw
	var base: Image = root.get_texture().get_image()
	prop.show()
	await RenderingServer.frame_post_draw
	var shown: Image = root.get_texture().get_image()
	u.check(pose.is_equal_approx(prop.global_transform), "isolated grip pose")
	root.canvas_cull_mask = canvas
	paused = false
	var w: int = base.get_width()
	var h: int = base.get_height()
	var centre := Vector2(w, h) * 0.5
	var changed: int = 0
	var uncovered: int = 0
	var middle: int = 0
	for y in h:
		for x in range(w / 3, w):
			var delta: Color = shown.get_pixel(x, y) - base.get_pixel(x, y)
			if maxf(absf(delta.r), maxf(absf(delta.g), absf(delta.b))) < 0.10:
				continue
			changed += 1
			var cover: Color = live.get_pixel(x, y) - shown.get_pixel(x, y)
			if maxf(absf(cover.r), maxf(absf(cover.g), absf(cover.b))) < 0.04:
				uncovered += 1
			middle += int(Vector2(x, y).distance_to(centre) < h * 0.09)
	var row: Dictionary = {
		"turn": _serial,
		"id": id,
		"draw": draw,
		"changed": changed,
		"middle": middle,
		"uncovered": uncovered,
		"visible": uncovered >= 0.001 * h * h,
	}
	_masks.append(row)
	if draw == 0:
		u.check(uncovered >= 0.01 * h * h, "readable above the touch layer")
	if id == &"chainsword":
		u.check(middle < 0.0001 * h * h, "blade clears the sight during draw")
	if "save" in OS.get_cmdline_user_args():
		var path: String = u.out_dir.path_join("%02d-%s-%02d.png" % [_serial, id, draw])
		u.check(live.save_png(path) == OK, "saved live frame")
	return row
