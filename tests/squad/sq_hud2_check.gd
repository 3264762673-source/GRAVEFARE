extends SceneTree
## SQ-HUD2 check: block-by-block HUD review fixes in both squad HUDs. Rendered run (no --headless):
##   engine-cli check run --project <worktree> --script <worktree>/tests/squad/sq_hud2_check.gd --label sq-hud2 --realtime
##
## Verifies the six reworked blocks: (1) mobile timer has no plate and the thin threat gauge sits
## directly under it; (2) mobile objective is a capsule with the progress ring at its right end;
## (3) both party blocks use round portraits with a metal ring, a short HP bar under / beside the
## portrait and a robot badge shown only for bot teammates; (4) every mobile action button and PC
## skill disc carries a layered metal ring frame; (5) PC objective card has the OBJECTIVE micro
## label, the dark purple fill and a thin progress line; (6) the PC minimap route points at the
## objective within 10 degrees of its camera-relative bearing. Both HUDs stay inside the viewport
## without block overlaps or missing glyphs at 1280x720, 1920x1080 and 844x390 (screenshots
## hud2_<mode>_<WxH>.png). Prints SQ_HUD2_RESULT checks=N failures=M and writes result.json.

const MetalRing = preload("res://game/squad/hud/art/metal_ring.gd")
const BotBadge = preload("res://game/squad/hud/art/bot_badge.gd")
const ROUTE_PATH := "res://game/squad/hud/art/minimap_route.gd"
const RingScript = preload("res://game/squad/hud/art/progress_ring.gd")
const PlateScript = preload("res://game/squad/hud/art/shape_plate.gd")
const RESOLUTIONS: Array[Vector2i] = [Vector2i(1280, 720), Vector2i(1920, 1080), Vector2i(844, 390)]

var _out: String = OS.get_environment("CHECK_OUT")
var _checks: int = 0
var _failures: Array[String] = []
var _data: Dictionary = {}


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(label)


func _frames(count: int) -> void:
	for i in count:
		await process_frame


func _run() -> void:
	var squad: Node = load("res://game/squad/SquadRoot.tscn").instantiate()
	root.add_child(squad)
	current_scene = squad
	await _frames(6)
	var ids: Array[StringName] = [&"root", &"patch", &"daemon"]
	squad.call(&"start_squad", ids, &"standard")
	var started: bool = false
	for i in 3600:
		if squad.call(&"followed_hero") != null:
			started = true
			break
		await process_frame
	_check(started, "SquadRoot starts a run")
	if started:
		await _frames(30)
		var mobile: Control = squad.get_node("HudLayer/SquadHudMobile")
		var pc: Control = squad.get_node("HudLayer/SquadHudPc")
		squad.call(&"set_hud_mode", 1)
		await _frames(4)
		_check_timer(mobile)
		_check_mobile_objective(mobile)
		_check_party(squad, mobile, "mobile")
		_check_actions(squad, mobile)
		squad.call(&"set_hud_mode", 2)
		await _frames(4)
		_check_party(squad, pc, "pc")
		_check_pc_skills(pc)
		_check_pc_objective(pc)
		await _check_route(squad, pc)
		await _check_layouts(squad)
	_finish()


func _f(hud: Control, name: String) -> Node:
	return hud.call(&"field", StringName(name)) as Node


# 1. Mobile timer + difficulty --------------------------------------------------------------------

func _check_timer(hud: Control) -> void:
	var timer_slot: Control = hud.call(&"slot", &"timer")
	var diff_slot: Control = hud.call(&"slot", &"difficulty")
	var label: Label = _f(hud, "timer") as Label
	_check(timer_slot != null and diff_slot != null and label != null, "mobile timer and difficulty slots exist")
	if timer_slot == null or diff_slot == null or label == null:
		return
	var plated: bool = false
	for n in timer_slot.find_children("*", "", true, false):
		if n.get_script() == PlateScript:
			plated = true
	_check(not plated, "mobile timer has no hexagon plate behind it")
	var plate: PanelContainer = timer_slot.get_node_or_null("Plate") as PanelContainer
	var banner: StyleBox = plate.get_theme_stylebox(&"panel") if plate != null else null
	_check(banner is StyleBoxFlat and (banner as StyleBoxFlat).bg_color.v < 0.2 and (banner as StyleBoxFlat).corner_radius_top_left >= 10 and (banner as StyleBoxFlat).border_width_top == 0, "mobile timer sits on a soft dark rounded banner without a rim")
	# Round 3: the banner's bottom corners are square so it runs straight into the gauge below.
	_check(banner is StyleBoxFlat and (banner as StyleBoxFlat).corner_radius_bottom_left == 0, "timer banner is open at the bottom (joins the gauge)")
	_check(label.get_theme_font_size(&"font_size") >= 30, "mobile timer is a large number (%d)" % label.get_theme_font_size(&"font_size"))
	_check(label.get_theme_constant(&"outline_size") == 0, "mobile timer digits have no outline")
	var t: Rect2 = timer_slot.get_global_rect()
	var d: Rect2 = diff_slot.get_global_rect()
	_data["timer_rect"] = [t.position, t.size]
	_data["difficulty_rect"] = [d.position, d.size]
	_check(absf(d.position.y - t.end.y) <= 0.5 and absf(d.size.x - t.size.x) <= 1.0, "timer banner and gauge form one block (gap %.1f, widths %.0f/%.0f)" % [d.position.y - t.end.y, t.size.x, d.size.x])
	_check(d.size.y <= 42.0 and absf(d.get_center().x - t.get_center().x) < 2.0, "difficulty gauge is thin and centred under the timer (h %.0f)" % d.size.y)
	var gauge: Node = _f(hud, "threat_gauge")
	_check(gauge != null and int(gauge.get(&"style")) == 0 and float(gauge.get(&"bar_height")) <= 10.0 and float(gauge.get(&"strip_height")) > 0.0, "threat gauge is the thin BAR style with the purple strip")
	if gauge != null:
		_check(float(gauge.get(&"marker_size")) * 2.0 >= float(gauge.get(&"bar_height")), "skull marker is at least the bar height")
	if gauge != null:
		var mc: Color = gauge.get(&"marker_color")
		_check(gauge.get(&"skull") != null and mc.r > 0.8 and mc.g > 0.35 and mc.g < 0.7 and mc.b < 0.3, "gauge marks the current tier with an orange skull")


# 2. Mobile objective capsule ---------------------------------------------------------------------

func _check_mobile_objective(hud: Control) -> void:
	var slot: Control = hud.call(&"slot", &"objective")
	var ring: Control = _f(hud, "objective_ring") as Control
	var plate: Node = slot.get_node_or_null("Plate") if slot != null else null
	_check(plate != null and plate.get_script() == PlateScript and int(plate.get(&"shape")) == 2, "mobile objective uses the capsule plate")
	_check(ring != null and ring.get_script() == RingScript, "mobile objective has the progress ring")
	if slot != null and ring != null:
		var s: Rect2 = slot.get_global_rect()
		var r: Rect2 = ring.get_global_rect()
		_check(s.end.x - r.end.x <= 8.0 and r.position.x > s.get_center().x, "progress ring sits at the right end of the capsule")
		_check(String(ring.get(&"caption")).contains("/"), "progress ring shows the count (%s)" % ring.get(&"caption"))


# 3. Party ----------------------------------------------------------------------------------------

func _check_party(squad: Node, hud: Control, tag: String) -> void:
	var binder: Node = squad.get_node("HudLayer/HudBinder")
	var heroes: Array = binder.get(&"heroes")
	for i in 3:
		var portrait: Control = _f(hud, "party_portrait_%d" % i) as Control
		var ring: Control = _f(hud, "party_ring_%d" % i) as Control
		var badge: Control = _f(hud, "party_badge_%d" % i) as Control
		var hp: Control = _f(hud, "party_hp_%d" % i) as Control
		var ok: bool = portrait != null and ring != null and ring.get_script() == MetalRing and badge != null and badge.get_script() == BotBadge and hp != null
		_check(ok, "%s party row %d: portrait + ring + badge + HP bar" % [tag, i])
		if not ok:
			continue
		var pr: Rect2 = portrait.get_global_rect()
		var hr: Rect2 = hp.get_global_rect()
		_check(absf(pr.size.x - pr.size.y) < 1.0, "%s party portrait %d is round (square box %s)" % [tag, i, pr.size])
		_check(hr.size.x <= pr.size.x * 2.6, "%s party HP bar %d is short (%.0f px)" % [tag, i, hr.size.x])
		# Round 2 (target re-check): HP bar to the right of the portrait, shield bar under it, thin
		# dark ring with a light inner rim instead of the heavy gold band.
		_check(hr.position.x >= pr.end.x - 1.0, "%s party HP bar %d sits to the right of the portrait" % [tag, i])
		var sh: Control = _f(hud, "party_shield_%d" % i) as Control
		_check(sh != null and sh.get_global_rect().position.y >= hr.end.y - 0.5, "%s party shield bar %d sits under the HP bar" % [tag, i])
		# Round 3: thin white outer ring; HP and shield bars equally tall; shield fill bright blue.
		var light: Color = ring.get(&"outer_light")
		_check(float(ring.get(&"band_width")) <= 3.0 and float(ring.get(&"groove_width")) <= 0.0 and light.v > 0.9 and light.s < 0.15, "%s party ring %d is a thin white ring" % [tag, i])
		if sh != null:
			_check(absf(sh.get_global_rect().size.y - hr.size.y) < 0.5, "%s party shield bar %d is as tall as the HP bar" % [tag, i])
			var sf: StyleBox = (sh as ProgressBar).get_theme_stylebox(&"fill")
			_check(sf is StyleBoxFlat and (sf as StyleBoxFlat).bg_color.b > 0.9 and (sf as StyleBoxFlat).bg_color.s > 0.7, "%s party shield fill %d is saturated bright blue" % [tag, i])
			_check(sh.get_node_or_null("Gloss") != null and hp.get_node_or_null("Gloss") != null, "%s party bars %d carry the gloss highlight" % [tag, i])
		var hero: Node = heroes[i] if i < heroes.size() else null
		var is_bot: bool = hero != null and bool(hero.get(&"is_bot"))
		var is_player: bool = hero != null and hero == binder.get(&"player")
		if tag == "mobile":
			var want_shape: int = 3 if is_bot else (2 if is_player else 4)
			_check(badge.visible == (want_shape != 4) and (want_shape == 4 or int(badge.get(&"shape")) == want_shape), "mobile party badge %d: bot gear / player shield (bot=%s player=%s shape=%d)" % [i, is_bot, is_player, int(badge.get(&"shape"))])
		else:
			_check(badge.visible == is_bot, "pc party badge %d visible only for bots (%s)" % [i, is_bot])
		var bot_label: Label = _f(hud, "party_bot_%d" % i) as Label
		_check(bot_label == null or not bot_label.is_visible_in_tree(), "%s party %d old [AI] text is hidden" % [tag, i])


# 4. Action / skill frames ------------------------------------------------------------------------

func _check_actions(squad: Node, hud: Control) -> void:
	var buttons: Node = squad.get_node_or_null("HudLayer/SquadHudMobile/TouchControls/ActionButtons")
	var framed: int = 0
	var total: int = 0
	if buttons != null:
		for b in buttons.get_children():
			if b is Button:
				total += 1
				var frame: Node = (b as Node).get_node_or_null("Frame")
				if frame != null and frame.get_script() == MetalRing and float(frame.get(&"groove_width")) > 0.0:
					framed += 1
	_check(total >= 7 and framed == total, "every mobile action button has a metal ring frame (%d/%d)" % [framed, total])
	# Round 3: brass band with a highlight, dark warm radial inner fill, cyan glow on the three skill
	# keys, and the burst charge percentage next to the burst key (reads the live burst value).
	var brass: int = 0
	var glow: int = 0
	if buttons != null:
		for b in buttons.get_children():
			var fr: Node = (b as Node).get_node_or_null("Frame")
			if fr == null:
				continue
			var ol: Color = fr.get(&"outer_light")
			var ic: Color = fr.get(&"inner_center")
			if ol.r > 0.9 and ol.b < 0.6 and bool(fr.get(&"fill_inner")) and ic.r > ic.b and (fr.get(&"specular") as Color).a > 0.0:
				brass += 1
			if (fr.get(&"glow") as Color).a > 0.0:
				glow += 1
	_check(brass == total, "action frames are brass with a warm dark radial fill (%d/%d)" % [brass, total])
	_check(glow == 3, "three skill keys carry the cyan glow (%d)" % glow)
	var pct: Label = _f(hud, "burst_text") as Label
	var burst_btn: Node = buttons.get_node_or_null("Btn_burst") if buttons != null else null
	_check(pct != null and burst_btn != null and pct.get_parent() == burst_btn and pct.is_visible_in_tree(), "burst key shows its charge percentage label")
	var player: Node = squad.get_node("HudLayer/HudBinder").get(&"player")
	if pct != null and player != null:
		_check(pct.text == "%d%%" % int(round(float(player.call(&"burst_value")))), "burst percentage reads the live burst value (%s)" % pct.text)


func _check_pc_skills(hud: Control) -> void:
	var framed: int = 0
	for name in ["skill_frame_0", "skill_frame_1", "skill_frame_2", "skill_frame_burst"]:
		var f: Node = _f(hud, name)
		if f != null and f.get_script() == MetalRing:
			framed += 1
	_check(framed == 4, "every PC skill disc has a metal ring frame (%d/4)" % framed)


# 5. PC objective card ----------------------------------------------------------------------------

func _check_pc_objective(hud: Control) -> void:
	var slot: Control = hud.call(&"slot", &"objective")
	var plate: Node = slot.get_node_or_null("Plate") if slot != null else null
	var tag: Label = _f(hud, "objective_tag") as Label
	var line: ProgressBar = _f(hud, "objective_progress") as ProgressBar
	_check(plate != null and int(plate.get(&"shape")) == 1, "PC objective is the cut card")
	if plate != null:
		var fill: Color = plate.get(&"fill")
		_check(fill.b > fill.r and fill.v < 0.3, "PC objective card fill is dark purple (%s)" % fill.to_html())
	_check(tag != null and tag.is_visible_in_tree() and tag.text == "OBJECTIVE", "PC objective has the OBJECTIVE micro label")
	_check(line != null and line.is_visible_in_tree() and line.get_global_rect().size.y <= 4.0 and line.get_global_rect().size.x > 150.0, "PC objective has a thin progress line")
	var main: Label = _f(hud, "objective_main") as Label
	if main != null and tag != null:
		_check(main.get_theme_font_size(&"font_size") > tag.get_theme_font_size(&"font_size"), "objective text is larger than the micro label")


# 6. Minimap route --------------------------------------------------------------------------------

func _check_route(squad: Node, hud: Control) -> void:
	var route: Control = _f(hud, "minimap_route") as Control
	_check(route != null and route.get_script() != null and route.get_script().resource_path == ROUTE_PATH, "PC minimap has the route widget")
	if route == null:
		return
	var obj: Node = get_first_node_in_group_safe(&"squad_objective")
	for i in 1800:
		if obj != null and bool(obj.call(&"has_target")):
			break
		await process_frame
	_data["objective_step"] = String(obj.get(&"step")) if obj != null else ""
	var cam: Camera3D = root.get_camera_3d()
	var samples: Array = []
	var worst: float = 0.0
	var worst_tick: float = 0.0
	for k in 4:
		await _frames(3)
		await RenderingServer.frame_post_draw
		if obj == null or cam == null or not bool(obj.call(&"has_target")):
			break
		if not bool(route.get(&"has_route")):
			continue
		var local: Vector3 = cam.global_transform.basis.inverse() * ((obj.call(&"target_position") as Vector3) - cam.global_position)
		var expected: float = atan2(local.x, -local.z)
		var d: Vector2 = (route.get(&"drawn_end") as Vector2) - route.size * 0.5
		var drawn: float = atan2(d.x, -d.y)
		var err: float = absf(rad_to_deg(wrapf(drawn - expected, -PI, PI)))
		worst = maxf(worst, err)
		var markers: Node = squad.get_node_or_null("HudLayer/SquadMarkers")
		var tick: float = 0.0
		if markers != null:
			# SquadMarkers draws its tick at Vector2.UP.rotated(-bearing()) (screen clockwise = right).
			tick = -float(markers.call(&"bearing"))
			worst_tick = maxf(worst_tick, absf(rad_to_deg(wrapf(tick - expected, -PI, PI))))
		samples.append([rad_to_deg(expected), rad_to_deg(drawn), rad_to_deg(tick)])
		# Turn the camera rig between samples so more than one bearing is covered.
		var hero: Node = squad.call(&"followed_hero")
		if hero != null and hero.get(&"view_yaw") != null:
			hero.set(&"view_yaw", float(hero.get(&"view_yaw")) + deg_to_rad(95.0))
		await _frames(4)
	_data["route_samples"] = samples
	_data["route_worst_deg"] = worst
	_data["compass_tick_worst_deg"] = worst_tick
	_check(worst_tick <= 10.0, "compass tick on the same disc agrees with the route (worst %.1f deg)" % worst_tick)
	_check(obj != null and bool(obj.call(&"has_target")), "objective has a target for the route")
	_check(samples.size() >= 1 and worst <= 10.0, "route direction matches the objective bearing (worst %.1f deg over %d samples)" % [worst, samples.size()])


func get_first_node_in_group_safe(group: StringName) -> Node:
	return root.get_tree().get_first_node_in_group(group)


# Layout at three resolutions ---------------------------------------------------------------------

func _check_layouts(squad: Node) -> void:
	for tag in ["mobile", "pc"]:
		squad.call(&"set_hud_mode", 1 if tag == "mobile" else 2)
		var hud: Control = squad.get_node("HudLayer/SquadHudMobile" if tag == "mobile" else "HudLayer/SquadHudPc")
		for res in RESOLUTIONS:
			root.size = res
			await _frames(4)
			var view: Rect2 = root.get_visible_rect()
			var issues: Array[String] = []
			var blocks: Array[Rect2] = []
			for zone in hud.get_children():
				if not zone is Control:
					continue
				for block in zone.get_children():
					if block.has_meta(&"hud_block"):
						var br: Rect2 = (block as Control).get_global_rect()
						blocks.append(br)
						if res == Vector2i(1280, 720):
							# Normalised block rects in the 1280x720 shot (source of regions.json shot_rect).
							var key: String = "%s_%s" % [tag, block.get_meta(&"hud_block")]
							var rects: Dictionary = _data.get("block_rects_1280", {})
							rects[key] = [snappedf(br.position.x / view.size.x, 0.001), snappedf(br.position.y / view.size.y, 0.001), snappedf(br.end.x / view.size.x, 0.001), snappedf(br.end.y / view.size.y, 0.001)]
							_data["block_rects_1280"] = rects
			for i in blocks.size():
				if not view.grow(0.5).encloses(blocks[i]):
					issues.append("block out %s" % blocks[i])
				for j in range(i + 1, blocks.size()):
					if blocks[i].intersects(blocks[j]):
						issues.append("blocks overlap %s %s" % [blocks[i], blocks[j]])
			_scan(hud, view, issues)
			_check(issues.is_empty(), "%s HUD at %s: inside, no overlap, no missing glyphs (%s)" % [tag, res, "; ".join(issues.slice(0, 4))])
			await _shot("hud2_%s_%dx%d" % [tag, res.x, res.y])
	root.size = Vector2i(1280, 720)
	await _frames(2)


func _scan(node: Node, view: Rect2, issues: Array[String]) -> void:
	for child in node.get_children():
		if not child is Control or not (child as Control).visible:
			continue
		var c: Control = child
		if c is Label:
			var label: Label = c
			var font: Font = label.get_theme_font(&"font")
			for ch in label.text:
				if ch.strip_edges() != "" and font != null and not font.has_char(ch.unicode_at(0)):
					issues.append("missing glyph '%s' in %s" % [ch, label.name])
					break
			if label.text != "" and not view.grow(0.5).encloses(label.get_global_rect()):
				issues.append("label out %s" % label.name)
		elif c.get_script() != null and String(c.get_script().resource_path).contains("/hud/art/"):
			if not view.grow(3.0).encloses(c.get_global_rect()):
				issues.append("art out %s" % c.name)
		_scan(c, view, issues)


func _shot(name: String) -> void:
	if DisplayServer.get_name() == "headless" or _out.is_empty():
		return
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png(_out.path_join(name + ".png"))


func _finish() -> void:
	if not _out.is_empty():
		var file := FileAccess.open(_out.path_join("result.json"), FileAccess.WRITE)
		file.store_string(JSON.stringify({"ok": _failures.is_empty(), "checks": _checks, "data": _data, "failures": _failures}, "  "))
		file.close()
	print("SQ_HUD2_RESULT checks=%d failures=%d" % [_checks, _failures.size()])
	for failure in _failures:
		print("  FAIL: %s" % failure)
	quit(0 if _failures.is_empty() else 1)
