extends SceneTree
## SQ-UIART check: HUD icon set, radial skill cooldown, threat gauge and the art widgets of both
## squad HUDs. Rendered run (no --headless):
##   engine-cli check run --project <worktree> --script <worktree>/tests/squad/sq_uiart_check.gd --label sq-uiart --realtime
##
## Verifies: every icon in ui/icons/squad/ exists as a 128 px RGBA PNG with transparent corners and
## an opaque glyph; atlas.json UV rects match SquadIcons.uv_rect; SkillIcon's cooldown ratio,
## seconds label (> 1 s only) and drawn pixels follow set_cooldown; burst charge ring; the
## ThreatGauge lights the right segment for tiers 0..3 and the binder feeds it the run tier; the
## binder puts the player hero's skill icons and resource chip values into both HUDs; and both HUDs
## stay inside the viewport without block overlaps or missing glyphs at 1280x720, 1920x1080 and
## 844x390 (screenshots hud_<mode>_<WxH>.png). Prints SQ_UIART_RESULT checks=N failures=M and
## writes result.json.

const SquadIcons = preload("res://game/squad/hud/art/squad_icons.gd")
const SkillIconScript = preload("res://game/squad/hud/art/skill_icon.gd")
const GaugeScript = preload("res://game/squad/hud/art/threat_gauge.gd")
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
	_check_icons()
	await _check_skill_icon()
	_check_gauge()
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
		await _check_binding(squad)
		await _check_layouts(squad)
	_finish()


# --- Icons -------------------------------------------------------------------------------------

func _check_icons() -> void:
	var bad: Array[String] = []
	for id in SquadIcons.ORDER:
		var path: String = "res://ui/icons/squad/%s.png" % id
		var img := Image.load_from_file(ProjectSettings.globalize_path(path))
		if img == null or img.is_empty():
			bad.append("%s missing" % id)
			continue
		img.convert(Image.FORMAT_RGBA8)
		if img.get_width() != SquadIcons.CELL or img.get_height() != SquadIcons.CELL:
			bad.append("%s size %dx%d" % [id, img.get_width(), img.get_height()])
		var corners: float = 0.0
		for p in [Vector2i(0, 0), Vector2i(127, 0), Vector2i(0, 127), Vector2i(127, 127)]:
			corners += img.get_pixelv(p).a
		var opaque: int = 0
		for y in range(0, 128, 4):
			for x in range(0, 128, 4):
				if img.get_pixel(x, y).a > 0.9:
					opaque += 1
		var cover: float = float(opaque) / 1024.0
		if corners > 0.01 or cover < 0.08 or cover > 0.85:
			bad.append("%s alpha corners %.2f cover %.2f" % [id, corners, cover])
	_check(bad.is_empty(), "32 icons are 128px RGBA with transparent background (%s)" % ", ".join(bad))
	_check(SquadIcons.ORDER.size() == 32, "icon catalog lists 32 icons")
	var json: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://ui/icons/squad/atlas.json"))
	var uv_ok: bool = json is Dictionary
	if uv_ok:
		var icons: Dictionary = (json as Dictionary)["icons"]
		for id in SquadIcons.ORDER:
			var rect: Array = icons.get(String(id), [])["rect"] if icons.has(String(id)) else []
			if rect.size() != 4 or Rect2(rect[0], rect[1], rect[2], rect[3]) != SquadIcons.uv_rect(id):
				uv_ok = false
	_check(uv_ok, "atlas.json UV rects match SquadIcons.uv_rect")
	var tex: Texture2D = SquadIcons.icon(&"sudo_kunai")
	_check(tex is AtlasTexture and tex.get_width() == 128, "icon() returns an atlas region texture")
	_check(SquadIcons.icon(&"patch_form") != null and SquadIcons.icon(&"nope") == null, "aliases resolve, unknown ids return null")


# --- Radial cooldown ---------------------------------------------------------------------------

func _check_skill_icon() -> void:
	var holder := Control.new()
	holder.position = Vector2(40, 40)
	root.add_child(holder)
	var icon: Control = Control.new()
	icon.set_script(SkillIconScript)
	icon.size = Vector2(96, 96)
	icon.set(&"icon", SquadIcons.icon(&"root_slash"))
	holder.add_child(icon)
	icon.call(&"set_cooldown", 0.0, 6.0)
	var ready_px: float = await _region_brightness(Rect2(40, 40, 96, 96))
	icon.call(&"set_cooldown", 4.5, 6.0)
	_check(is_equal_approx(float(icon.call(&"cooldown_ratio")), 0.75), "cooldown ratio follows remaining/duration")
	_check(String(icon.call(&"seconds_text")) == "5", "seconds shown while > 1 s (%s)" % icon.call(&"seconds_text"))
	var cool_px: float = await _region_brightness(Rect2(40, 40, 96, 96))
	icon.call(&"set_cooldown", 1.5, 6.0)
	var late_px: float = await _region_brightness(Rect2(40, 40, 96, 96))
	icon.call(&"set_cooldown", 0.8, 6.0)
	_check(String(icon.call(&"seconds_text")) == "", "seconds hidden at <= 1 s")
	_data["cooldown_brightness"] = [ready_px, cool_px, late_px]
	if DisplayServer.get_name() != "headless":
		_check(cool_px < late_px and late_px < ready_px, "radial wedge darkens the icon in proportion (%.3f < %.3f < %.3f)" % [cool_px, late_px, ready_px])
	icon.set(&"mode", 1)
	icon.call(&"set_charge", 0.4)
	_check(is_equal_approx(float(icon.call(&"charge")), 0.4), "burst ring takes the charge value")
	holder.queue_free()
	await _frames(1)


func _region_brightness(r: Rect2) -> float:
	await _frames(2)
	await RenderingServer.frame_post_draw
	var img: Image = root.get_viewport().get_texture().get_image()
	var sum: float = 0.0
	var n: int = 0
	for y in range(int(r.position.y), int(r.end.y), 3):
		for x in range(int(r.position.x), int(r.end.x), 3):
			sum += img.get_pixel(x, y).get_luminance()
			n += 1
	return sum / maxf(n, 1)


# --- Threat gauge ------------------------------------------------------------------------------

func _check_gauge() -> void:
	var gauge: Control = Control.new()
	gauge.set_script(GaugeScript)
	var names := PackedStringArray(["普通", "困难", "噩梦", "失控"])
	var lit: Array[int] = []
	for tier in 4:
		gauge.call(&"set_tier", tier, names)
		lit.append(int(gauge.call(&"lit_segment")))
	_check(lit == [0, 1, 2, 2], "gauge lights segment per tier (%s)" % [lit])
	_check(String(gauge.call(&"segment_label", 2)) == "失控", "tier 3 renames the last segment")
	gauge.call(&"set_tier", 1, names)
	_check(String(gauge.call(&"segment_label", 2)) == "噩梦", "tiers below 3 keep the three labels")
	gauge.free()


# --- Binding in the real HUDs ------------------------------------------------------------------

func _check_binding(squad: Node) -> void:
	var run_state: Node = squad.get(&"run_state") as Node
	var hero: Node = squad.call(&"followed_hero")
	for tag in ["mobile", "pc"]:
		var hud: Control = squad.get_node("HudLayer/SquadHudMobile" if tag == "mobile" else "HudLayer/SquadHudPc")
		var gauge: Node = hud.call(&"field", &"threat_gauge")
		_check(gauge != null, "%s HUD has the threat gauge" % tag)
		if gauge != null and run_state != null:
			_check(int(gauge.get(&"tier")) == int(run_state.call(&"threat_tier")), "%s gauge shows the run threat tier" % tag)
		var coins: Label = hud.call(&"field", &"res_coins") as Label
		_check(coins != null and run_state != null and coins.text == str(int(run_state.get(&"coins"))), "%s coin chip shows run coins" % tag)
		var level: Label = hud.call(&"field", &"res_level") as Label
		_check(level != null and level.text.contains("Lv"), "%s level chip shows Lv" % tag)
	# Skill icons sit inside the mobile touch controls (collected by the mobile HUD) and the PC discs.
	var mobile: Control = squad.get_node("HudLayer/SquadHudMobile")
	var pc: Control = squad.get_node("HudLayer/SquadHudPc")
	for slot in [&"secondary", &"mobility", &"utility", &"burst"]:
		for hud in [mobile, pc]:
			var node: Node = hud.call(&"field", StringName("skill_icon_%s" % slot))
			var want: Texture2D = SquadIcons.skill_icon(hero, slot)
			_check(node != null and want != null and node.get(&"icon") == want, "%s skill icon %s bound to the hero" % [hud.name, slot])
	var touch_primary: Node = mobile.call(&"field", &"skill_icon_primary")
	_check(touch_primary != null and touch_primary.get(&"icon") != null, "mobile attack button has an icon")
	var buttons: Node = squad.get_node_or_null("HudLayer/SquadHudMobile/TouchControls/ActionButtons")
	var glyphs: int = 0
	if buttons != null:
		for b in buttons.get_children():
			if b is Button and (b as Button).text != "":
				glyphs += 1
	_check(buttons != null and glyphs == 0, "mobile action buttons use icons instead of glyph text")
	# Cooldown sweep in the live HUD: force a cooldown through the hero API used by the binder.
	var pc_icon: Node = pc.call(&"field", &"skill_icon_mobility")
	if hero != null and pc_icon != null:
		pc_icon.call(&"set_cooldown", 3.0, 6.0)
		_check(is_equal_approx(float(pc_icon.call(&"cooldown_ratio")), 0.5), "PC skill icon accepts a cooldown")


# --- Layout at three resolutions ---------------------------------------------------------------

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
						blocks.append((block as Control).get_global_rect())
			for i in blocks.size():
				if not view.grow(0.5).encloses(blocks[i]):
					issues.append("block out %s" % blocks[i])
				for j in range(i + 1, blocks.size()):
					if blocks[i].intersects(blocks[j]):
						issues.append("blocks overlap")
			_scan(hud, view, issues)
			_check(issues.is_empty(), "%s HUD at %s: inside, no overlap, no missing glyphs (%s)" % [tag, res, "; ".join(issues.slice(0, 4))])
			await _shot("hud_%s_%dx%d" % [tag, res.x, res.y])
	root.size = Vector2i(1280, 720)
	await _frames(2)


## Visible art widgets and labels must stay on screen; label text must exist in the font.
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
			if not view.grow(0.5).encloses(c.get_global_rect()):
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
	print("SQ_UIART_RESULT checks=%d failures=%d" % [_checks, _failures.size()])
	for failure in _failures:
		print("  FAIL: %s" % failure)
	quit(0 if _failures.is_empty() else 1)
