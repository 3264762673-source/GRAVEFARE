extends "res://tests/induction/field_phone.gd"
## Reproduce same-frame contact, both grip orientations and teardown in the live chapters.
## The render path samples the first presented contact before any physics-frame waits.

const Bearing = preload("res://game/induction/field_bearing.gd")
const LEFT_REAR := Vector3(-2, 0, 2)
var _readout: Control
var _hud: Control
var _post: Node
var _relay: Node
var _target_actor: Node3D
var _finishes: int = 0


func _run() -> void:
	await _enter_phone()
	_hud = game.hud
	_readout = game.get_node("HudLayer/ImpactReadout")
	_post = game._v2_post_fx
	_relay = game.get_node("RelayCast")
	game.get_node("EffectsDirector").set_quality(StringName(_arg("quality", "low")))
	game.settings.impact_detail = true
	game.settings.vibration = false
	player.invulnerable = false
	mission.set_physics_process(false)
	for foe: Node in get_nodes_in_group(&"enemy"):
		foe.queue_free()
	await u.frames(4)
	u.check(_post._field_grade and _readout.visible and _hud.visible, "field stack active")
	var layer: int = game.get_node("HudLayer").layer
	u.check(
			layer > _post.get_node("ScreenLayer").layer
			and layer > _post.get_node("GradeLayer").layer,
			"HUD above screen effects"
	)
	u.check(layer > _post.damage.layer and layer > _post.punch.layer, "HUD above hit feedback")
	var spawn: Vector3 = (
			player.global_position
			- player.global_basis.z * 3.8
			- player.global_basis.x * 1.25
	)
	_target_actor = mission._spawn_enemy(spawn, &"xeno", &"test", false)
	_target_actor.set_physics_process(false)
	await u.frames(3)
	await _orientations()
	_edge_profiles()
	await _contacts()
	await _strike_order()
	await _disruptions()
	await _re_entry()
	u.finish("SPANWATCH_SIGHT_RESULT")


func _orientations() -> void:
	var orientations: Array[String] = ["left", "right"]
	if int(u.data.chapter) == 2:
		orientations.reverse()
	for side: String in orientations:
		(
				pad.safe_insets_override
		) = Vector4(68, 0, 0, 24) if side == "left" else Vector4(0, 0, 68, 24)
		pad.refresh_layout()
		await u.frames(3)
		var stick: Vector2 = pad._resting_stick_center()
		var fire: Vector2 = _point(&"fire")
		_tap(4, stick, true)
		_tap(9, fire, true)
		u.check(pad._contacts.size() == 2, side + " grip through viewport")
		var guidance: Control = film.get_node("HudLayer/Guidance")
		var was_visible := guidance.visible
		for shown: bool in [true, false]:
			guidance.visible = shown
			_check_layout(side + ("_shown" if shown else "_hidden"), stick, fire, shown)
		guidance.visible = was_visible
		_readout._reserve_markers()
		_tap(9, fire, false, true)
		_tap(4, stick, false, true)
		u.check(pad._contacts.is_empty(), side + " releases both contacts")
		for amount: float in [1.0, 0.0]:
			game.settings.flash_strength = amount
			game.settings.changed.emit(&"flash_strength")
			var tag: String = "%s_%d" % [side, int(amount)]
			_restore()
			await u.frames(3)
			if amount > 0.0:
				await u.screenshot(side + "_ready")
			_burst()
			var spill: float = 42.0 if amount == 0.0 else 4.0
			player.take_damage(player.armor + spill, _source(), &"left")
			await _capture_break(tag)
			u.check(_readout._hp_loss == spill, tag + " exact loss on the same frame")
			u.check(_readout._targets.has(_target_actor), tag + " real target under scan")
			await u.frames(2)
			u.check(
					is_zero_approx(_readout._vitals._armor_fill.anchor_right),
					tag + " empty armor track"
			)
			await u.frames(19)
			u.check(_hud._arcs.is_empty() and _readout._life > 0.0, tag + " bearing retires first")
			await u.frames(16)
			u.check(_readout._life == 0.0 and _readout._plate == 0.0, tag + " readout retires")
			_hud.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)


func _check_layout(side: String, stick: Vector2, fire: Vector2, shown: bool) -> void:
	var view: Vector2 = _readout.size
	var mid: Vector2 = view * 0.5
	_readout._reserve_markers()
	var guide: Control = film.get_node("HudLayer/Guidance/Bar")
	var bar: Rect2 = guide.get_global_rect().grow(5.0) if shown else Rect2()
	u.check(guide.is_visible_in_tree() == shown and _readout._guide_bounds() == bar,
			side + " reserve only visible guidance")
	var blocked: Array[Rect2] = [pad.pause_button().get_global_rect(), _hud._field_stick]
	if shown:
		blocked.append(bar)
	for key: StringName in pad.SLOTS:
		blocked.append(pad.button(key).get_global_rect())
	var safe: Rect2 = pad._grip.safe
	var legal: bool = true
	var visible: int = 0
	for x: int in range(0, int(view.x), 29):
		for y: int in range(0, int(view.y), 23):
			var start := Vector2(x, y)
			var place: Vector2 = _readout._marker_position(start)
			if not place.is_finite():
				continue
			visible += 1
			var area := Rect2(place - Vector2(27, 16), Vector2(54, 22))
			(
					legal
			) = legal and place.x == x and start.y - place.y >= 0.0 and start.y - place.y <= 48.0
			legal = legal and safe.encloses(area)
			legal = legal and mid.distance_to(mid.clamp(area.position, area.end)) >= view.y * 0.09
			for bounds: Rect2 in blocked:
				legal = legal and not bounds.intersects(area)
	u.check(legal and visible > 180, side + " scan clears grip, notch, reticle and controls")
	u.data[side + "_visible"] = visible
	u.check(
			not _readout._marker_position(stick).is_finite()
			and not _readout._marker_position(fire).is_finite(),
			side + " no target under resting thumbs"
	)
	var focus: Vector2 = mid + Vector2(-120, -80)
	u.check(_readout._marker_position(focus).is_finite(), side + " open target clear")
	_drag(4, focus, focus - stick)
	_readout._reserve_markers()
	u.check(not _readout._marker_position(focus).is_finite(), side + " roaming contact protected")
	_drag(4, stick, stick - focus)
	for plate: bool in [true, false]:
		var track: Rect2 = _readout._vitals.vital_track(plate)
		var label: Rect2 = _readout._loss_area(track)
		u.check(
				safe.encloses(label) and not label.intersects(_hud._field_stick),
				side + " three-digit loss clears left grip"
		)
		u.check(not label.intersects(bar), side + " three-digit loss clears guidance")
		_drag(4, label.get_center(), label.get_center() - stick)
		var displaced: Rect2 = _readout._loss_area(track)
		u.check(
				not displaced.grow(pad._overlay.OCCLUSION).has_point(label.get_center()),
				side + " loss clears moving thumb"
		)
		u.check(not displaced.intersects(bar), side + " moving loss clears guidance")
		_drag(4, stick, stick - label.get_center())
	var clear: bool = true
	for degrees: int in 360:
		var angle: float = deg_to_rad(degrees)
		var reach: float = _hud.field_bearing_radius(view, angle)
		var dir := Vector2.from_angle(angle)
		var tip: Vector2 = mid + dir * reach
		for point: Vector2 in [
			tip + dir * 24.0,
			tip + dir * 14.0 + dir.orthogonal() * 36.0,
			tip + dir * 14.0 - dir.orthogonal() * 36.0,
		]:
			(
					clear
			) = (
					clear
					and point.distance_to(stick) > pad._overlay.OCCLUSION
					and point.distance_to(fire) > pad._overlay.OCCLUSION
			)
			for bounds: Rect2 in blocked:
				clear = clear and not bounds.grow(4.0).has_point(point)
	u.check(clear, side + " fracture flanks and rear notch clear controls over a full turn")


func _source() -> Vector3:
	return player.global_position + player.global_basis * LEFT_REAR


func _restore() -> void:
	player.add_armor(player.max_armor)
	player.heal(player.balance.max_health, &"test")


func _burst() -> void:
	_relay._pulse(_target_actor.aim_point())
	# A heavy kill may share this presentation frame. These layers are never
	# fabricated by the Relay itself.
	_post._trigger_flash(Color.WHITE, 0.22, 0.16)
	_post._trigger_grain(0.14, 0.15)
	_post._trigger_glitch()


func _peaks() -> Vector3:
	return Vector3(_post.flash_level(), _post.grain_level_now, _post.glitch_level())


func _edge_profiles() -> void:
	var mat: ShaderMaterial = _post._glitch_mat
	for profile: StringName in [&"kill", &"execution", &"streak", &"parry"]:
		var full: float = 0.0
		for strength: float in [1.0, 0.35]:
			game.settings.flash_strength = strength
			_post._trigger_glitch(0.18, 0.12, profile)
			var width: float = mat.get_shader_parameter(&"edge_width")
			if strength == 1.0:
				full = width
			u.check(
					_post.glitch_level() > 0.0
					and width > 0.0
					and width <= 0.17
					and (strength == 1.0 or width < full),
					"%s keeps a narrow lit edge at %.2f" % [profile, strength]
			)
			u.check(
					mat.get_shader_parameter(&"tear_chance") == 0.0
					and mat.get_shader_parameter(&"aberration_px") == 0.0
					and mat.get_shader_parameter(&"scanline_strength") == 0.0,
					"%s leaves the field geometry intact" % profile
			)
			_post._stop_glitch()


func _contacts() -> void:
	var peaks := Vector3.ZERO
	for strength: float in [1.0, 0.35, 0.0]:
		game.settings.flash_strength = strength
		_restore()
		_burst()
		player.take_damage(7.0, _source(), &"left")
		if strength == 1.0:
			peaks = _peaks()
			u.check(peaks.x > 0 and peaks.y > 0 and peaks.z > 0, "baseline effect active")
		u.check(_peaks().is_equal_approx(peaks * strength), "armor hold keeps the original peak")
		u.check(
				_hud._arcs[0].plated and _hud._arcs[0].crack == 0.0 and _post.damage.hit == 0.0,
				"no fracture or health edge on armor"
		)
		_hud.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
		for first: bool in [true, false]:
			_restore()
			var armor: float = player.armor
			if first:
				_burst()
			player.take_damage(armor + 4.0, _source(), &"left")
			if not first:
				_burst()
			u.check(
					_peaks().is_equal_approx(peaks * strength * 0.25),
					"both orders attenuate decoration once"
			)
			u.check(
					is_equal_approx(_post.damage.hit, 0.164 * strength),
					"unscaled loss edge follows flash preference"
			)
			u.check(
					_readout._shield_loss == armor and _readout._hp_loss == 4.0,
					"loss uses actual absorbed armor and health"
			)
			u.check(
					_readout._crack > 0.0 and _hud._arcs.size() == 1 and _hud._arcs[0].crack > 0.0,
					"fracture survives disabled flash"
			)
			var bearing: Vector3 = _hud._arcs[0].dir
			u.check(
					bearing.dot(_source() - player.global_position) > 2.82,
					"rear-left stays attached to attacker"
			)
			await u.frames(3)
			var left: float = _hud._arcs[0].crack
			player.take_damage(2.0, _source(), &"left")
			u.check(
					_hud._arcs.size() == 1
					and _hud._arcs[0].crack == left
					and _readout._hp_loss == 6.0,
					"next hit preserves fracture age"
			)
			player.take_damage(1.0, player.global_position + player.global_basis.x, &"right")
			u.check(
					_hud._arcs.size() == 2 and _hud._arcs[1].crack == 0.0,
					"no copied crack on another side"
			)
			_hud.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	_restore()
	game.settings.flash_strength = 1.0
	_burst()
	player.take_damage(player.armor + 4.0, _source(), &"left")
	u.check(_peaks().x > 0.0 and _post.damage.hit > 0.0, "active before reducing flashes")
	game.settings.flash_strength = 0.0
	game.settings.changed.emit(&"flash_strength")
	u.check(
			_peaks().is_zero_approx() and _post.damage.hit == 0.0,
			"live zero clears decorative layers"
	)
	u.check(_hud._arcs[0].crack > 0.0 and _readout._hp_loss == 4.0, "live zero preserves HUD")
	_hud.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	game.settings.impact_detail = false
	_restore()
	_burst()
	player.take_damage(player.armor, _source(), &"left")
	u.check(
			_hud._arcs.size() == 1 and _hud._arcs[0].crack == 0.0,
			"classic bearing preserved with details off"
	)
	u.check(
			_readout._ping == 0.0 and _readout._plate == 0.0,
			"legacy readout hides extra scan and losses"
	)
	game.settings.impact_detail = true
	game.settings.flash_strength = 1.0
	_hud.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)


func _assert_clear(tag: String) -> void:
	u.check(
			_hud._arcs.is_empty() and _readout._targets.is_empty(),
			tag + " clears bearings and target references"
	)
	u.check(
			_readout._ping == 0.0
			and _readout._plate == 0.0
			and _readout._life == 0.0
			and _readout._crack == 0.0,
			tag + " clears readout"
	)
	u.check(
			_peaks().is_zero_approx()
			and _post.damage.hit == 0.0
			and _post._hit_grade_t >= _post.hit_grade_time,
			tag + " clears temporary layers"
	)
	u.check(
			not _hud.hit_marker.hit_visible()
			and not game.v2_hud.hit_marker().hit_visible()
			and not _post.execution._rect.visible,
			tag + " no stale hit or inactive finish"
	)
	u.check(
			not _post.punch._rect.visible and _post.damage._mat.get_shader_parameter(&"hit") == 0.0,
			tag + " no cached punch or edge"
	)


func _strike_order() -> void:
	var live: Control = game.v2_hud.hit_marker()
	u.check(live.is_visible_in_tree() and _hud.hit_marker.self_modulate.a == 0.0, "field marker visible")
	var sample: RefCounted = load("res://game/core/hit_info.gd").new()
	sample.attacker = player
	live.dismiss()
	live._on_hit_landed(sample)
	u.check(not live.hit_visible(), "zero damage cannot confirm a strike")
	sample.killed = true
	live._on_hit_landed(sample)
	u.check(live.hit_visible() and live.marker_color() == live.kill_color,
			"confirmed kill keeps its marker even without numeric damage")
	live.dismiss()
	sample.killed = false
	sample.damage = 1.0
	sample.weapon_id = &"chainsword"
	live._on_hit_landed(sample)
	sample.damage = 0.0
	sample.is_weakpoint = true
	live._on_hit_landed(sample)
	u.check(live.marker_color() == live.hit_color, "blocked graze cannot upgrade a live hit")
	sample.damage = 1.0
	sample.is_weakpoint = false
	# Only exercise the marker subscriber. No synthetic contact enters combat.
	for outcomes: Array in [[2, 0, 1], [0, 2, 0], [1, 0, 2], [1, 0], [0, 1]]:
		live.dismiss()
		for outcome: int in outcomes:
			sample.killed = outcome == 2
			sample.is_weakpoint = outcome == 1
			live._on_hit_landed(sample)
		if 2 in outcomes:
			u.check(live.marker_color() == live.kill_color and live.marker_scale() == 1.4,
					"kill ring wins within one sweep " + str(outcomes))
		else:
			u.check(live.marker_color() == live.weak_color, "weak point survives a graze")
	sample.weapon_id = &"rail"
	sample.is_weakpoint = false
	live._on_hit_landed(sample)
	u.check(live.marker_color() == live.hit_color, "different source starts a new indication")
	sample.killed = true
	live._on_hit_landed(sample)
	await u.frames(2)
	sample.killed = false
	live._on_hit_landed(sample)
	u.check(live.marker_color() == live.hit_color, "separate strike may replace a kill")
	live.dismiss()


func _disruptions() -> void:
	for what: int in [
		Node.NOTIFICATION_APPLICATION_FOCUS_OUT,
		Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT,
		Node.NOTIFICATION_APPLICATION_PAUSED,
		0,
	]:
		_restore()
		_burst()
		_post.punch._big_punch(0.5)
		_post.execution.play()
		var sample: RefCounted = load("res://game/core/hit_info.gd").new()
		sample.attacker = player
		sample.damage = 1.0
		_hud.hit_marker._on_hit_landed(sample)
		game.v2_hud.hit_marker()._on_hit_landed(sample)
		player.take_damage(player.armor + player.health - 22.0, _source(), &"left")
		await u.frames(2)
		u.check(
				_hud.hit_marker.hit_visible()
				and game.v2_hud.hit_marker().hit_visible()
				and _post.execution._rect.visible,
				"transient hit and finish grade before cut"
		)
		u.check(
				_readout._low
				and _post.damage.low > 0.0
				and _post.damage.hit > 0.0
				and not _hud._arcs.is_empty(),
				"active contact before interruption"
		)
		if what == 0:
			game.pause()
			_assert_clear("pause")
			game.resume()
		else:
			game.get_node("HudLayer").propagate_notification(what)
			game.get_node("HudLayer").propagate_notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
		_assert_clear("resume %d" % what)
		u.check(
				_readout._low and _post.damage.low > 0 and _post.low_health_factor > 0,
				"preserve current low health"
		)
		await u.frames(2)
		_assert_clear("settled %d" % what)
	_restore()
	_burst()
	player.take_damage(player.armor + player.health, _source(), &"left")
	u.check(
			not player.alive and not _readout._low and _post.damage.low == 0.0,
			"death removes low reading"
	)
	_assert_clear("death")


func _re_entry() -> void:
	var previous: int = _post.get_instance_id()
	var chapter: int = u.data.chapter
	var safe: Vector4 = pad.safe_insets()
	game.start_induction(chapter)
	level = game.level
	_post = game._v2_post_fx
	film = level.get_node("Orders")
	for frame in 120:
		await process_frame
		if not film.preparing and film.elapsed > 0.22:
			break
	film.skip()
	await u.frames(5)
	u.check(
			player.alive and _post.get_instance_id() != previous and not paused,
			"same chapter re-entry"
	)
	u.check(not is_instance_valid(_target_actor), "the previous scan's actor left the scene")
	u.check(pad.safe_insets() == safe and _hud._field_safe == safe, "re-entry keeps grip side")
	u.data["re_entered_with_cutout"] = "left" if safe.x > safe.z else "right"
	_assert_clear("re-entry")
	mission = level.get_node("Mission")
	mission.set_physics_process(false)
	await _pause_finish()
	await _hold_turn()
	_restore()
	player.take_damage(player.armor + 4.0, _source(), &"left")
	u.check(
			not _hud._arcs.is_empty() and _readout._plate > 0.0,
			"contact still works after re-entry"
	)
	game.open_main_menu()
	await u.frames(3)
	u.check(
			game._v2_post_fx == null and not _readout.visible and _hud._arcs.is_empty(),
			"no stale feedback in menu"
	)


func _pause_finish() -> void:
	var events: Node = root.get_node("CombatEvents")
	events.execution_started.connect(func(_who: Node3D) -> void: _executions += 1)
	events.execution_finished.connect(func(_who: Node3D) -> void: _finishes += 1)
	events.weapon_fired.connect(func(_id: StringName, _at: Transform3D) -> void: _shots += 1)
	var start: Vector3 = player.global_position - player.global_basis.z * 1.9
	var foe: Node3D = mission._spawn_enemy(start, &"xeno", &"test", false)
	_face(foe.aim_point())
	foe.stagger_for(5.0)
	await u.frames(6)
	var rounds: int = player.weapons.rounds()
	u.check(player.weapons.fire_execution_target() == foe, "manual finisher offered")
	_press(&"melee")
	await u.frames(4)
	u.check(
			player.locked and player.execution_target == foe and _executions == 1,
			"one real finisher"
	)
	u.check(_post.execution._rect.visible, "live execution grade")
	var clock: float = _post.execution._t
	var left: float = player._execution_left
	var view: Transform3D = player.camera.global_transform
	game.pause()
	await u.frames(6)
	u.check(paused and player.locked and player.execution_target == foe, "paused during the action")
	u.check(
			_post.execution._rect.visible and _post.execution._t == clock,
			"keep active grade frozen"
	)
	u.check(
			player._execution_left == left and player.camera.global_transform.is_equal_approx(view),
			"pose and camera remain synchronized"
	)
	game.resume()
	await u.frames(90)
	u.check(_executions == 1 and _finishes == 1 and not player.locked, "resume settles once")
	u.check(_shots == 0 and player.weapons.rounds() == rounds, "no extra shot")
	u.check(
			player.camera.current and absf(player.head.position.z) < 0.001,
			"camera back with player"
	)
	_hud.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	_assert_clear("finished")


func _hold_turn() -> void:
	var aim: Control = _hud.get_node("Crosshair")
	var point: ColorRect = aim.get_node("Top")
	var initial: Color = point.color
	var stick: Vector2 = pad._resting_stick_center()
	var fire: Vector2 = _point(&"fire")
	var angle: float = player.rotation.y
	var stable: bool = true
	var duration: int = 2 * Engine.physics_ticks_per_second
	var last: Vector2 = fire
	_tap(8, stick, true)
	_tap(9, fire, true)
	for i: int in duration:
		var now: Vector2 = fire - Vector2.RIGHT * 170.0 * float(i + 1) / duration
		_drag(9, now, now - last)
		last = now
		if i == floori(duration / 3.0):
			_relay._pulse(player.eye_position() - player.global_basis.z * 3.5)
			player.take_damage(player.armor + 4.0, _source(), &"left")
			await _capture_break("held")
		elif i in [6, duration - 8] and DisplayServer.get_name() != "headless":
			var tag: String = "held_%03d" % i
			var capture: String = await u.screenshot(tag)
			_aim_and_rim(Image.load_from_file(capture), tag)
		await physics_frame
		(
				stable
		) = (
				stable
				and _point(&"fire") == fire
				and _hud.visible
				and point.visible
				and point.color == initial
		)
		(
				stable
		) = (
				stable
				and aim.global_position.distance_to(pad.size * 0.5) < 1.0
				and pad._contacts.size() == 2
		)
	_tap(9, last, false)
	_tap(8, stick, false)
	await u.frames(2)
	u.check(stable, "two-second turn keeps original aim and touch geometry")
	u.check(
			_shots >= 4 and absf(angle_difference(angle, player.rotation.y)) > 0.25,
			"held primary fires and turns"
	)
	u.check(pad._contacts.is_empty() and not intent.fire, "release leaves neither action held")
	u.data["held_shots"] = _shots
	u.data["held_yaw"] = absf(angle_difference(angle, player.rotation.y))


func _capture_break(tag: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var path: String = await u.screenshot(tag + "_fracture")
	var image: Image = Image.load_from_file(path)
	if image == null or image.is_empty() or _hud._arcs.is_empty():
		u.check(false, tag + " live fracture capture")
		return
	var view: Vector2 = _readout.size
	var arc: Dictionary = _hud._arcs[0]
	var heading: float = Bearing.bearing(player.camera.global_basis.z, arc.dir)
	var reach: float = _hud.field_bearing_radius(view, heading)
	# Sample the two narrow crack flanks independently. A colorful section
	# of the world anywhere else on the ring must not satisfy either test.
	var forward := Vector2.from_angle(heading)
	var drift: float = (1.0 - float(arc.left) / arc.duration) * 18.0 * _hud._motion_scale
	var tip: Vector2 = view * 0.5 + forward * (reach - drift)
	for sign_side: int in [-1, 1]:
		var cut: Vector2 = tip + forward * 10.0 + forward.orthogonal() * 24.0 * sign_side
		var flank: String = "_near" if sign_side < 0 else "_far"
		_sample(image, Rect2(cut, Vector2.ZERO).grow(12), true, tag + flank)
	_sample(image, Rect2(tip + forward * 12.0, Vector2.ZERO).grow(16), false, tag + "_tooth")
	_aim_and_rim(image, tag)
	for plate: bool in [true, false]:
		var track: Rect2 = _readout._vitals.vital_track(plate)
		var box: Rect2 = _readout._loss_area(track)
		box = box.grow_individual(-5, -1, -2, -1)
		_sample(image, box, plate, tag + ("_armor" if plate else "_health"))


## Check the rendered crosshair even when targeting changes its color.
## The fire button may switch its visible face with ammo or action state.
func _aim_and_rim(image: Image, tag: String) -> void:
	var scale: Vector2 = Vector2(image.get_size()) / _readout.size
	var aim: Control = _hud.get_node("Crosshair")
	var weakest: float = 1.0
	for limb: String in ["Top", "Bottom", "Left", "Right"]:
		var rect: Rect2 = aim.get_node(limb).get_global_rect()
		var first := Vector2i((rect.position * scale).floor())
		var end := Vector2i((rect.end * scale).ceil())
		var peak: float = 0.0
		for y: int in range(first.y, end.y):
			for x: int in range(first.x, end.x):
				var pixel: Color = image.get_pixel(x, y)
				peak = maxf(peak, maxf(pixel.r, maxf(pixel.g, pixel.b)))
		weakest = minf(weakest, peak)
	var face: Button = pad.button(&"fire")
	var center: Vector2 = _point(&"fire")
	var clear: int = 0
	for spoke: int in 16:
		var dir := Vector2.from_angle(spoke * TAU / 16.0)
		var low: float = 1.0
		var high: float = 0.0
		for j: int in 21:
			var at: Vector2 = center + dir * face.circle_radius() * (0.6 + 0.02 * j)
			var value: float = image.get_pixelv(Vector2i(at * scale)).get_luminance()
			low = minf(low, value)
			high = maxf(high, value)
		if high - low > 0.10:
			clear += 1
	u.check(weakest > 0.5, tag + " all four rendered reticle arms")
	u.check(clear >= 12, tag + " distinct fire button rim")
	u.data[tag + "_controls"] = { "weakest_arm": weakest, "rim_sectors": clear }


## Sample the rendered glyph interior and its dark backing without changing display settings.
## The 45% linear signal is a dim preview, not a measurement of the phone panel.
func _sample(image: Image, area: Rect2, cold: bool, tag: String) -> void:
	var scale: Vector2 = Vector2(image.get_size()) / _readout.size
	var box := Rect2i(area.position * scale, area.size * scale)
	box = box.intersection(Rect2i(Vector2i.ZERO, image.get_size()))
	var high: float = 0.0
	var low: float = 1.0
	var ink: int = 0
	for y: int in range(box.position.y, box.end.y):
		for x: int in range(box.position.x, box.end.x):
			var pixel: Color = image.get_pixel(x, y)
			var value: float = pixel.srgb_to_linear().get_luminance()
			low = minf(low, value)
			var color_matches: bool = (
					(pixel.g - pixel.r > 0.12 and pixel.b > 0.5) if cold
					else pixel.r - pixel.b > 0.13
			)
			if color_matches and value > 0.13:
				ink += 1
				high = maxf(high, value)
	var span: float = high - low
	u.data[tag] = { "ink": ink, "linear_span": span, "dim_span": span * 0.45 }
	u.check(ink >= 3 and span > 0.15, tag + " colored mark above dark stroke")
	u.check(span * 0.45 > 0.08, tag + " dim linear contrast")
