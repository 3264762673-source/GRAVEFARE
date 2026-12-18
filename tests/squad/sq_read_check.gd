extends SceneTree
## D36-READ check (rendered): new-player readability fixes from the PT-D36 blind test.
##   engine-cli check run --project <wt> --script <wt>/tests/squad/sq_read_check.gd --label D36-READ --timeout 600
## Prints SQ_READ_RESULT checks=N failures=M and writes $CHECK_OUT/result.json.
## Runs the real SquadRoot (start_squad with root / patch / daemon on standard). The spawn director
## is switched off and live enemies are removed so only the fixture's events move the HUD.
## Fixtures: health is written directly and SquadEvents.hero_damaged is emitted directly.
##   1. Damage direction: hits from the player's left, right and behind put a wedge at the matching
##      screen bearing (<= 30 deg); alpha < 0.1 after fade_seconds; a bot's damage shows nothing; repeated
##      hits from one side merge into one thicker wedge. Shots: read_dmg_left_pc, read_dmg_back_mobile.
##   2. Low health: at 35% the guide shows squad.guide.low_health from i18n, ahead of the overclock
##      prompt raised in the same frame; the supply marker points at the nearest unused station and
##      hides again at 70%; with every station used the guide uses squad.guide.low_health_core and
##      the marker stays hidden. Shot: read_low_health_pc.
##   3. Threat / difficulty: both HUDs show the 「威胁」 gauge caption (squad.hud.threat_label) and the
##      run difficulty (squad.difficulty.*) inside the viewport at 1280x720 and 844x390.
##      Shots: read_threat_pc_1280x720, read_threat_mobile_844x390.
##   4. Camera inside a Colossus: the camera_fade instance parameter rises on its toon meshes and
##      returns to 0 when the camera leaves. Shots: read_colossus_before (fade off), read_colossus_after.
##   5. Look hint: visible while the pointer is free (PC HUD), hidden when captured, back after
##      release, hidden on the mobile HUD; on headless display_allows() is false (asserted when headless).

const RESOLUTIONS: Array[Vector2i] = [Vector2i(1280, 720), Vector2i(844, 390)]

var _out: String = OS.get_environment("CHECK_OUT")
var _checks: int = 0
var _failures: Array[String] = []
var _data: Dictionary = {}
var _game_time: float = 0.0
var squad: Node
var player: Node3D
var events: Node


func _initialize() -> void:
	_run.call_deferred()


func _process(delta: float) -> bool:
	_game_time += delta
	return false


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(label)


func _frames(count: int) -> void:
	for i in count:
		await process_frame


func _wait(seconds: float) -> void:
	var until: float = _game_time + seconds
	while _game_time < until:
		await process_frame


func _run() -> void:
	root.size = Vector2i(1280, 720)
	events = root.get_node("/root/SquadEvents")
	squad = load("res://game/squad/SquadRoot.tscn").instantiate()
	root.add_child(squad)
	current_scene = squad
	await _frames(6)
	# Real click on 「开始清理」 (item 5 premise: is the pointer still free after it?).
	var select: Control = squad.get_node("MenuLayer/HeroSelect") as Control
	var start_button: Button = select.get_node("%StartButton") as Button
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await _click(start_button)
	await _frames(4)
	if squad.get_node("Heroes").get_child_count() == 0:
		_data["start_click_fallback"] = true
		start_button.pressed.emit()
	_data["mouse_mode_after_start_click"] = int(Input.mouse_mode)
	if DisplayServer.get_name() != "headless":
		_check(
				Input.mouse_mode != Input.MOUSE_MODE_CAPTURED,
				"premise: after clicking 开始清理 the pointer is still free (mode %d)"
				% int(Input.mouse_mode)
		)
	var started: bool = false
	for i in 3600:
		if (
				squad.call(&"followed_hero") != null
				and not root.get_tree().get_nodes_in_group(&"squad_supply").is_empty()
		):
			started = true
			break
		await process_frame
	_check(started, "SquadRoot starts a run with supply stations on the map")
	if started:
		player = squad.call(&"followed_hero") as Node3D
		await _frames(20)
		_quiet()
		squad.call(&"set_hud_mode", 2)
		await _frames(4)
		await _check_damage_direction()
		await _check_low_health()
		await _check_threat_difficulty()
		await _check_look_hint()
		await _check_colossus_fade()
		await _check_self_downed()
	_finish()


## PT-D36B: a downed player gets one urgent card explaining crawl / revive / next map.
func _check_self_downed() -> void:
	var guide: Node = squad.get_node_or_null("HudLayer/SquadGuide")
	if guide == null:
		_check(false, "SquadGuide present for the self-downed card")
		return
	_check(not bool(guide.call(&"has_fired", &"self_downed")), "self-downed card not fired before the player goes down")
	_full_health()
	# Fixture: real damage path (take_damage) puts the player down; no event is emitted by the check.
	player.call(&"take_damage", float(player.call(&"max_health")) * 10.0, player.global_position + Vector3(3, 0, 0), &"check")
	var seen: bool = false
	for i in 240:
		if guide.call(&"current_id") == &"self_downed":
			seen = true
			break
		await process_frame
	var want: String = i18n.text("squad.guide.self_downed", "你倒地了：可以爬行，等队友按 F 扶起；阵亡后在下一张图复活", {})
	_check(bool(player.call(&"is_downed")), "fixture: the player is downed")
	_check(seen, "self-downed card shows when the player goes down")
	_check(String(guide.call(&"current_text")) == want, "self-downed card text comes from i18n (%s)" % String(guide.call(&"current_text")))
	if seen:
		await _shot("read_self_downed_pc")
	player.call(&"revive_full", 1.0)
	await _frames(4)


## Stop the spawn director and remove live enemies so only fixture events reach the HUD.
func _quiet() -> void:
	var director: Node = squad.get_node_or_null("Run/SpawnDirector")
	if director != null:
		director.set(&"active", false)
	for node in root.get_tree().get_nodes_in_group(&"squad_enemy"):
		node.queue_free()


func _full_health() -> void:
	player.set(&"health", float(player.call(&"max_health")))


func _click(control: Control) -> void:
	var at: Vector2 = root.get_final_transform() * control.get_global_rect().get_center()
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = pressed
		e.position = at
		e.global_position = at
		Input.parse_input_event(e)
		await _frames(2)


# 1. Damage direction ----------------------------------------------------------------------------


func _check_damage_direction() -> void:
	var ind: Node = squad.get_node_or_null("HudLayer/DamageIndicator")
	_check(ind != null, "DamageIndicator sits under HudLayer")
	if ind == null:
		return
	var c: Control = ind as Control
	_check(
			c.mouse_filter == Control.MOUSE_FILTER_IGNORE and c.focus_mode == Control.FOCUS_NONE,
			"indicator ignores the mouse and never takes focus"
	)
	var cam: Camera3D = root.get_viewport().get_camera_3d()
	_check(cam != null, "a 3D camera is current")
	if cam == null:
		return
	var cases: Array = [["left", -90.0], ["right", 90.0], ["back", 180.0]]
	for case in cases:
		_quiet()
		_full_health()
		ind.call(&"clear")
		var tag: String = case[0]
		var want: float = case[1]
		var mobile: bool = tag == "back"
		squad.call(&"set_hud_mode", 1 if mobile else 2)
		await _frames(3)
		events.hero_damaged.emit(player, 5.0, _source(cam, tag))
		await _frames(2)
		var list: Array = ind.call(&"entries") as Array
		_check(list.size() == 1, "%s hit: one wedge (%d)" % [tag, list.size()])
		if list.size() >= 1:
			var p: Vector2 = list[0]["point"]
			var center: Vector2 = c.get_global_rect().get_center()
			var v: Vector2 = p + c.get_global_rect().position - center
			var screen_deg: float = rad_to_deg(atan2(v.x, -v.y))
			var err: float = absf(
					rad_to_deg(angle_difference(deg_to_rad(screen_deg), deg_to_rad(want)))
			)
			_data["dmg_%s_deg" % tag] = snappedf(screen_deg, 0.1)
			_check(
					err <= 30.0,
					"%s hit: wedge at %.0f deg on screen (want %.0f, err %.0f)"
					% [tag, screen_deg, want, err]
			)
			_check(
					float(list[0]["alpha"]) > 0.5,
					"%s hit: wedge clearly visible right after the hit (%.2f)"
					% [tag, float(list[0]["alpha"])]
			)
			_check(
					c.is_visible_in_tree(),
					"%s hit: indicator visible with the %s HUD"
					% [tag, "mobile" if mobile else "pc"]
			)
		if tag == "left":
			await _shot("read_dmg_left_pc")
			await _shot_zoom("read_dmg_left_zoom", Rect2(0, 120, 480, 480), 2)
		elif tag == "back":
			await _shot("read_dmg_back_mobile")
		if list.size() >= 1 and DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			var img: Image = root.get_viewport().get_texture().get_image()
			var now: Array = ind.call(&"entries") as Array
			if not now.is_empty():
				var px: Vector2i = Vector2i(
						(now[0]["point"] as Vector2) + c.get_global_rect().position
				)
				var col: Color = img.get_pixelv(
						px.clamp(Vector2i.ZERO, img.get_size() - Vector2i.ONE)
				)
				_data["dmg_%s_pixel" % tag] = col.to_html(false)
				_check(
						col.r > 0.55 and col.r > col.g + 0.25 and col.r > col.b + 0.25,
						"%s hit: rendered wedge pixel is danger red (%s)"
						% [tag, col.to_html(false)]
				)
		var fade_s: float = float(ind.get(&"fade_seconds"))
		await _wait(fade_s + 0.02)
		var alpha: float = float(ind.call(&"max_alpha"))
		_check(alpha < 0.1, "%s hit: faded after %.1f s (alpha %.2f)" % [tag, fade_s, alpha])
	squad.call(&"set_hud_mode", 2)
	await _frames(2)
	# Merge: two hits from the same side make one thicker wedge.
	ind.call(&"clear")
	events.hero_damaged.emit(player, 5.0, _source(cam, "left"))
	await _frames(1)
	events.hero_damaged.emit(
			player,
			5.0,
			_source(cam, "left") + cam.global_transform.basis.z.normalized() * 0.8
	)
	await _frames(1)
	var merged: Array = ind.call(&"entries") as Array
	_check(
			merged.size() == 1 and int(merged[0]["stacks"]) == 2,
			"two hits from one side merge into one wedge with 2 stacks (%s)"
			% str(merged.map(func(e: Dictionary) -> int: return int(e["stacks"])))
	)
	# Bot damage shows nothing.
	ind.call(&"clear")
	await _frames(1)
	var bot: Node3D = null
	for node in root.get_tree().get_nodes_in_group(&"squad_hero"):
		if bool(node.get(&"is_bot")):
			bot = node as Node3D
			break
	_check(bot != null, "a bot teammate exists")
	if bot != null:
		events.hero_damaged.emit(bot, 5.0, bot.global_position + Vector3(4, 0, 0))
		await _frames(2)
		_check((ind.call(&"entries") as Array).is_empty(), "bot damage shows no wedge")
	_full_health()
	await _wait(float(ind.get(&"fade_seconds")) + 0.05)


## World position 5 m from the player on the camera's left / right / behind.
func _source(cam: Camera3D, tag: String) -> Vector3:
	var right: Vector3 = cam.global_transform.basis.x
	right.y = 0.0
	right = right.normalized()
	var back: Vector3 = cam.global_transform.basis.z
	back.y = 0.0
	back = back.normalized()
	var at: Vector3 = player.global_position + Vector3.UP
	match tag:
		"left":
			return at - right * 5.0
		"right":
			return at + right * 5.0
	return at + back * 5.0


# 2. Low-health prompt and supply marker ---------------------------------------------------------


func _check_low_health() -> void:
	var guide: Node = squad.get_node_or_null("HudLayer/SquadGuide")
	var marker: Node = squad.get_node_or_null("HudLayer/SupplyMarker")
	_check(guide != null and marker != null, "SquadGuide and SupplyMarker sit under HudLayer")
	if guide == null or marker == null:
		return
	var want_text: String = i18n.text("squad.guide.low_health", "生命低：去补给站，或捡绿色修复芯", {})
	var core_text: String = i18n.text("squad.guide.low_health_core", "生命低：捡绿色修复芯回血", {})
	_check(
			want_text != "" and want_text != "squad.guide.low_health",
			"low-health key resolves in the catalog (%s)" % want_text
	)
	_check(
			not (guide.get(&"fired") as Dictionary).has(&"low_health"),
			"low-health prompt not fired at full health"
	)
	_check(not bool(marker.call(&"showing")), "supply marker hidden at full health")
	# Let any opening prompt run out so ordering is measured on a free card.
	for i in 600:
		if not bool(guide.call(&"card_shown")):
			break
		await process_frame
	(guide.get(&"fired") as Dictionary).erase(&"burst")
	player.set(&"burst", 0.0)
	var max_hp: float = float(player.call(&"max_health"))
	player.set(&"health", max_hp * 0.35)
	player.call(&"add_burst", 1000.0)
	var order: Array[String] = []
	for i in 900:
		player.set(&"health", minf(float(player.get(&"health")), max_hp * 0.35))
		var id: String = String(guide.call(&"current_id"))
		if id != "" and (order.is_empty() or order[order.size() - 1] != id):
			order.append(id)
			if id == "low_health":
				_data["low_health_text"] = String(guide.call(&"current_text"))
				_check(
						String(guide.call(&"current_text")) == want_text,
						"low-health text comes from i18n (%s)" % String(guide.call(&"current_text"))
				)
				await _frames(2)
				_check(bool(marker.call(&"showing")), "supply marker shows below 50% health")
				await _shot("read_low_health_pc")
		if order.has("burst"):
			break
		await process_frame
	_data["low_health_order"] = order
	var li: int = order.find("low_health")
	var bi: int = order.find("burst")
	_check(li >= 0, "low-health prompt shown at 35%% health (%s)" % str(order))
	_check(
			li >= 0 and (bi < 0 or li < bi),
			"low-health prompt comes before the overclock prompt (%s)" % str(order)
	)
	var target: Node3D = marker.call(&"target") as Node3D
	var nearest: Node3D = _nearest_supply()
	_check(target != null and target == nearest, "marker points at the nearest unused station")
	player.set(&"health", max_hp * 0.5)
	await _frames(3)
	_check(bool(marker.call(&"showing")), "marker stays at 50% (hysteresis up to 60%)")
	player.set(&"health", max_hp * 0.7)
	await _frames(3)
	_check(not bool(marker.call(&"showing")), "marker hides again at 70% health")
	# Every station used: core-only wording, no marker.
	for node in root.get_tree().get_nodes_in_group(&"squad_supply"):
		node.set(&"used", true)
	(guide.get(&"fired") as Dictionary).erase(&"low_health")
	for i in 600:
		if not bool(guide.call(&"card_shown")):
			break
		await process_frame
	player.set(&"health", max_hp * 0.3)
	await _frames(4)
	_check(
			String(guide.call(&"current_id")) == "low_health"
			and String(guide.call(&"current_text")) == core_text,
			"all stations used: core-only low-health text (%s)"
			% String(guide.call(&"current_text"))
	)
	_check(not bool(marker.call(&"showing")), "all stations used: no supply marker")
	for node in root.get_tree().get_nodes_in_group(&"squad_supply"):
		node.set(&"used", false)
	_full_health()
	await _frames(2)


func _nearest_supply() -> Node3D:
	var best: Node3D = null
	var best_d: float = INF
	for node in root.get_tree().get_nodes_in_group(&"squad_supply"):
		var s: Node3D = node as Node3D
		if s == null or bool(s.get(&"used")):
			continue
		var d: float = player.global_position.distance_squared_to(s.global_position)
		if d < best_d:
			best_d = d
			best = s
	return best


# 3. Threat caption and run difficulty -----------------------------------------------------------


func _check_threat_difficulty() -> void:
	var caption: String = i18n.text("squad.hud.threat_label", "威胁↑", {})
	var diff: String = i18n.text("squad.difficulty.standard", "标准", {})
	_check(caption == "威胁↑", "threat caption key resolves (%s)" % caption)
	for tag in ["pc", "mobile"]:
		squad.call(&"set_hud_mode", 1 if tag == "mobile" else 2)
		var hud: Control = squad.get_node(
				"HudLayer/SquadHudMobile" if tag == "mobile" else "HudLayer/SquadHudPc"
		)
		for res in RESOLUTIONS:
			root.size = res
			await _frames(6)
			var view: Rect2 = root.get_visible_rect().grow(0.5)
			var gauge: Control = hud.call(&"field", &"threat_gauge") as Control
			var label: Label = hud.call(&"field", &"run_difficulty") as Label
			_check(
					gauge != null and String(gauge.get(&"caption")) == caption,
					"%s %s: gauge caption 「%s」" % [tag, res, caption]
			)
			_check(
					label != null and label.is_visible_in_tree() and label.text.contains(diff),
					"%s %s: run difficulty shown (%s)"
					% [tag, res, label.text if label != null else "-"]
			)
			if gauge != null:
				var cr: Rect2 = gauge.call(&"caption_rect") as Rect2
				_check(
						cr.size.x > 4.0
						and view.encloses(cr)
						and view.encloses(gauge.get_global_rect()),
						"%s %s: caption %s and gauge inside the viewport" % [tag, res, cr]
				)
				if tag == "mobile":
					var timer_slot: Control = hud.call(&"slot", &"timer") as Control
					_check(
							timer_slot == null or not timer_slot.get_global_rect().intersects(cr),
							"%s %s: caption does not cover the timer" % [tag, res]
					)
			if label != null:
				var lr: Rect2 = label.get_global_rect()
				var font: Font = label.get_theme_font(&"font")
				var fits: bool = (
						font == null
						or font.get_string_size(
								label.text,
								HORIZONTAL_ALIGNMENT_LEFT,
								-1,
								label.get_theme_font_size(&"font_size")
						).x
						<= lr.size.x + 1.0
				)
				_check(
						view.encloses(lr) and fits,
						"%s %s: difficulty label inside the viewport and not clipped (%s)"
						% [tag, res, lr]
				)
			if (
					(tag == "pc" and res == Vector2i(1280, 720))
					or (tag == "mobile" and res == Vector2i(844, 390))
			):
				await _shot("read_threat_%s_%dx%d" % [tag, res.x, res.y])
				var zoom_rect: Rect2 = (
						Rect2(0, 0, 360, 180) if tag == "pc"
						else Rect2(200, 0, 644, 130)
				)
				await _shot_zoom("read_threat_%s_zoom" % tag, zoom_rect, 3)
	root.size = Vector2i(1280, 720)
	squad.call(&"set_hud_mode", 2)
	await _frames(4)


# 4. Camera inside a large enemy -----------------------------------------------------------------


func _check_colossus_fade() -> void:
	var fade: Node = squad.get_node_or_null("Camera/EnemyFade")
	_check(fade != null, "ShoulderCamera carries the EnemyFade node")
	if fade == null:
		return
	var cam_rig: Node3D = squad.get_node("Camera") as Node3D
	var arm: SpringArm3D = cam_rig.get_node("Yaw/Pitch/SpringArm3D") as SpringArm3D
	_check(arm.collision_mask == 1, "spring arm still collides with layer 1 only")
	var cam: Camera3D = arm.get_node("Camera3D") as Camera3D
	_quiet()
	await _frames(2)
	var colossus: Node3D = (
			(load("res://game/squad/enemies/Colossus.tscn") as PackedScene).instantiate() as Node3D
	)
	var forward: Vector3 = -cam.global_transform.basis.z
	forward.y = 0.0
	forward = forward.normalized()
	# Put the Colossus so the camera sits inside its capsule (radius 2, centre 2.5 m up).
	var spot: Vector3 = cam.global_position + forward * 0.8
	spot.y = player.global_position.y
	squad.get_node("Enemies").add_child(colossus)
	colossus.global_position = spot
	colossus.set_physics_process(false)
	colossus.set_process(false)
	var mask_before: int = (colossus as CollisionObject3D).collision_layer
	var meshes: Array[MeshInstance3D] = SquadToonFx.toon_meshes(colossus)
	_check(not meshes.is_empty(), "Colossus has toon meshes (%d)" % meshes.size())
	fade.set(&"enabled", false)
	await _frames(8)
	await _shot("read_colossus_before")
	_check(
			float(fade.call(&"fade_of", colossus)) == 0.0,
			"fade disabled: Colossus opaque with the camera inside"
	)
	fade.set(&"enabled", true)
	await _wait(0.4)
	var value: float = float(fade.call(&"fade_of", colossus))
	var param: float = (
			float(meshes[0].get_instance_shader_parameter(&"camera_fade")) if not meshes.is_empty()
			else 0.0
	)
	_data["colossus_fade"] = snappedf(param, 0.01)
	_check(
			value > 0.5 and param > 0.5,
			"camera inside the Colossus: camera_fade %.2f on its meshes" % param
	)
	await _shot("read_colossus_after")
	_check(
			(colossus as CollisionObject3D).collision_layer == mask_before,
			"Colossus collision layer unchanged"
	)
	colossus.global_position = spot + forward * 12.0
	await _wait(0.5)
	(
			param
	) = (
			float(meshes[0].get_instance_shader_parameter(&"camera_fade")) if not meshes.is_empty()
			else 0.0
	)
	_check(param == 0.0, "camera clear of the Colossus: camera_fade back to 0 (%.2f)" % param)
	colossus.queue_free()
	await _frames(2)


# 5. Click-to-look hint --------------------------------------------------------------------------


func _check_look_hint() -> void:
	var hint: Node = squad.get_node_or_null("HudLayer/LookHint")
	_check(hint != null, "LookHint sits under HudLayer")
	if hint == null:
		return
	if DisplayServer.get_name() == "headless":
		_check(not bool(hint.call(&"showing")), "headless: no look hint")
		return
	var c: Control = hint as Control
	_check(c.mouse_filter == Control.MOUSE_FILTER_IGNORE, "look hint ignores the mouse")
	squad.call(&"set_hud_mode", 2)
	player.call(&"set_input_owner", &"desktop")
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await _frames(3)
	var want: String = i18n.text("squad.hud.click_to_look", "点击画面锁定鼠标以转动视角", {})
	_check(
			bool(hint.call(&"showing")) and String(hint.call(&"text")) == want,
			"pointer free: look hint shown (%s)" % String(hint.call(&"text"))
	)
	await _shot("read_look_hint_pc")
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	await _frames(3)
	var captured: bool = Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	_data["capture_took"] = captured
	if captured:
		_check(not bool(hint.call(&"showing")), "pointer captured: look hint hidden")
	var esc := InputEventAction.new()
	esc.action = &"pause"
	esc.pressed = true
	Input.parse_input_event(esc)
	await _frames(3)
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		await _frames(2)
	_check(bool(hint.call(&"showing")), "Esc / release: look hint shows again")
	squad.call(&"set_hud_mode", 1)
	await _frames(3)
	_check(not bool(hint.call(&"showing")), "mobile HUD: no look hint")
	squad.call(&"set_hud_mode", 2)
	player.call(&"set_input_owner", &"desktop")
	await _frames(2)


# Output ------------------------------------------------------------------------------------------


func _shot(name: String) -> void:
	if DisplayServer.get_name() == "headless" or _out.is_empty():
		return
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png(_out.path_join(name + ".png"))


## Enlarged crop of one HUD region (evidence for small text).
func _shot_zoom(name: String, region: Rect2, factor: int) -> void:
	if DisplayServer.get_name() == "headless" or _out.is_empty():
		return
	await RenderingServer.frame_post_draw
	var img: Image = root.get_viewport().get_texture().get_image()
	var r := Rect2i(region).intersection(Rect2i(Vector2i.ZERO, img.get_size()))
	var crop: Image = img.get_region(r)
	crop.resize(r.size.x * factor, r.size.y * factor, Image.INTERPOLATE_NEAREST)
	crop.save_png(_out.path_join(name + ".png"))


func _finish() -> void:
	if not _out.is_empty():
		var file := FileAccess.open(_out.path_join("result.json"), FileAccess.WRITE)
		file.store_string(
				JSON.stringify(
						{
							"ok": _failures.is_empty(),
							"checks": _checks,
							"data": _data,
							"failures": _failures,
						},
						"  "
				)
		)
		file.close()
	print("SQ_READ_RESULT checks=%d failures=%d" % [_checks, _failures.size()])
	for failure in _failures:
		print("  FAIL: %s" % failure)
	quit(0 if _failures.is_empty() else 1)
