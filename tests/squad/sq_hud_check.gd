extends SceneTree
## SQ-HUD check: the two squad HUDs carry the SQ-HUD look and data binding.
##
##   engine-cli check run --project <worktree> --script <worktree>/tests/squad/sq_hud_check.gd --label sq-hud --realtime [--resolution WxH] [-- --mode mobile|pc]
##
## Verifies: both HUD scenes load with their block slots; each root carries its squad Theme and the
## mobile/PC palettes differ; the binder fills labels, HP / shield / burst bars and portraits;
## `slot_text` still returns the composed per-slot text the M1 loop check reads; the HeroPortrait
## expression state machine follows hero state; and every HUD block and mobile action button stays
## inside the safe layout at 1280×720 / 2560×1080 / 1024×768 / 844×390 with no overlaps.
## Prints SQ_HUD_RESULT checks=N failures=M.

const HERO_STUB := preload("res://tests/squad/sq_hud_hero_stub.gd")
const PORTRAIT_SCENE := preload("res://game/squad/hud/HeroPortrait.tscn")
const MOBILE_SLOTS: Array[StringName] = [&"timer", &"difficulty", &"resources", &"objective",
	&"party", &"player_status", &"crosshair", &"joystick", &"actions"]
const PC_SLOTS: Array[StringName] = [&"objective", &"minimap", &"currency", &"party",
	&"player_status", &"skills", &"crosshair"]
const RESOLUTIONS: Array[Vector2i] = [Vector2i(1280, 720), Vector2i(2560, 1080), Vector2i(1024, 768), Vector2i(844, 390)]

var _out: String = OS.get_environment("CHECK_OUT")
var _checks: int = 0
var _failures: Array[String] = []
var _data: Dictionary = {}
var _args: PackedStringArray = OS.get_cmdline_user_args()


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
	var mode: String = _arg_value("--mode", "auto")
	if mode == "mobile":
		squad.call(&"set_hud_mode", 1)
	elif mode == "pc":
		squad.call(&"set_hud_mode", 2)
	var ids: Array[StringName] = [&"root", &"patch", &"daemon"]
	squad.call(&"start_squad", ids, &"standard")
	var started: bool = await _until(func() -> bool: return squad.call(&"followed_hero") != null, 60.0)
	_check(started, "SquadRoot starts a run")
	if not started:
		_finish()
		return
	await _frames(30)

	var mobile: Control = squad.get_node("HudLayer/SquadHudMobile")
	var pc: Control = squad.get_node("HudLayer/SquadHudPc")
	var binder: Node = squad.get_node("HudLayer/HudBinder")
	_check(mobile != null and mobile.has_method(&"slot"), "mobile HUD loads with slot()")
	_check(pc != null and pc.has_method(&"slot"), "PC HUD loads with slot()")
	_check_slots(mobile, MOBILE_SLOTS, "mobile")
	_check_slots(pc, PC_SLOTS, "pc")
	_check_themes(mobile, pc)
	_check_fields(mobile, "mobile")
	_check_fields(pc, "pc")
	_check_binding(binder, mobile, pc)
	await _check_portrait()
	await _check_layout(squad, mobile, "mobile")
	await _check_layout(squad, pc, "pc")
	_check_buttons(squad)
	if mode == "mobile":
		squad.call(&"set_hud_mode", 1)
	elif mode == "pc":
		squad.call(&"set_hud_mode", 2)
	await _frames(6)
	await _shot("hud_%s" % mode)
	_finish()


## Save the current frame as <out_dir>/<name>.png (rendered runs only).
func _shot(name: String) -> void:
	if DisplayServer.get_name() == "headless" or _out.is_empty():
		return
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png(_out.path_join(name + ".png"))


func _arg_value(key: String, fallback: String) -> String:
	for i in _args.size():
		if _args[i] == key and i + 1 < _args.size():
			return _args[i + 1]
	return fallback


func _until(pred: Callable, timeout: float) -> bool:
	var t: float = 0.0
	while t < timeout:
		if bool(pred.call()):
			return true
		await process_frame
		t += 1.0 / 60.0
	return false


func _check_slots(hud: Control, ids: Array[StringName], tag: String) -> void:
	if hud == null:
		_check(false, "%s HUD missing" % tag)
		return
	var got: Array = hud.call(&"slot_ids")
	for id in ids:
		_check(got.has(id), "%s HUD has slot %s" % [tag, id])


func _check_themes(mobile: Control, pc: Control) -> void:
	_check(mobile.theme != null, "mobile HUD has a squad Theme")
	_check(pc.theme != null, "PC HUD has a squad Theme")
	if mobile.theme == null or pc.theme == null:
		return
	var mb: StyleBox = mobile.theme.get_stylebox("panel", "HudPanel")
	var pb: StyleBox = pc.theme.get_stylebox("panel", "HudPanel")
	_check(mb is StyleBoxFlat and pb is StyleBoxFlat, "HudPanel style exists on both")
	if mb is StyleBoxFlat and pb is StyleBoxFlat:
		var mc: Color = (mb as StyleBoxFlat).bg_color
		var pc_c: Color = (pb as StyleBoxFlat).bg_color
		_check(mc != pc_c, "mobile and PC panel palettes differ")
		var gold: StyleBox = mobile.theme.get_stylebox("normal", "Round")
		_check(gold is StyleBoxFlat and (gold as StyleBoxFlat).border_color.a > 0.3, "mobile action discs carry a ring border")
	var hpfill: StyleBox = mobile.theme.get_stylebox("fill", "HudHp")
	_check(hpfill is StyleBoxFlat and (hpfill as StyleBoxFlat).bg_color.g > (hpfill as StyleBoxFlat).bg_color.r, "HudHp fill stylebox is green")
	var hpbar: Node = mobile.call(&"field", &"hp_bar")
	if hpbar is ProgressBar:
		var eff: StyleBox = (hpbar as ProgressBar).get_theme_stylebox("fill")
		_check(eff is StyleBoxFlat and (eff as StyleBoxFlat).bg_color.g > (eff as StyleBoxFlat).bg_color.r, "HP bar resolves the green fill from the HUD theme")


func _check_fields(hud: Control, tag: String) -> void:
	for name in [&"player_portrait", &"hp_bar", &"shield_bar", &"timer", &"objective"]:
		_check(hud.call(&"field", name) != null, "%s HUD fields %s" % [tag, name])
	_check((hud.call(&"field", &"player_portrait") as Node) is HeroPortrait, "%s player portrait is a HeroPortrait" % tag)
	_check((hud.call(&"field", &"hp_bar") as Node) is ProgressBar, "%s HUD has an HP bar" % tag)
	for i in 3:
		_check(hud.call(&"field", StringName("party_portrait_%d" % i)) != null, "%s HUD party row %d" % [tag, i])


func _check_binding(binder: Node, mobile: Control, pc: Control) -> void:
	var res: String = String(binder.call(&"slot_text", 0, &"resources"))
	var status: String = String(binder.call(&"slot_text", 1, &"player_status"))
	_data["slot_resources"] = res
	_data["slot_pc_status"] = status
	_check(res.contains("Lv"), "mobile resources slot shows level/coins (%s)" % res.replace("\n", " / "))
	_check(status.contains("Lv"), "PC player status slot shows the wallet (%s)" % status.replace("\n", " / "))
	var timer: Label = mobile.call(&"field", &"timer") as Label
	_check(timer != null and timer.text.length() == 5 and timer.text[2] == ":", "mobile timer shows mm:ss (%s)" % (timer.text if timer != null else "?"))
	var hp: ProgressBar = mobile.call(&"field", &"hp_bar") as ProgressBar
	_check(hp != null and hp.value >= 0.0 and hp.value <= 100.0, "mobile HP bar value is a percentage")
	var burst: ProgressBar = pc.call(&"field", &"burst_bar") as ProgressBar
	_check(burst != null and burst.value >= 0.0 and burst.value <= 100.0, "PC burst bar value is a percentage")
	var portrait: HeroPortrait = pc.call(&"field", &"player_portrait") as HeroPortrait
	_check(portrait != null and portrait.hero != null, "PC player portrait is bound to the hero")


func _check_portrait() -> void:
	var stub: Node = HERO_STUB.new()
	root.add_child(stub)
	var portrait: HeroPortrait = PORTRAIT_SCENE.instantiate() as HeroPortrait
	root.add_child(portrait)
	await process_frame
	portrait.call(&"bind_hero", stub)
	var cases: Array = [
		[&"idle", func() -> void: stub.set(&"aiming", false)],
		[&"focus", func() -> void: stub.set(&"aiming", true)],
		[&"low", func() -> void: stub.set(&"health", 20.0)],
		[&"berserk", func() -> void: stub.set(&"overclocked", true)],
	]
	for case in cases:
		(case[1] as Callable).call()
		await process_frame
		await process_frame
		_check(portrait.get(&"_state") == case[0], "portrait expression %s" % case[0])
	stub.set(&"overclocked", false)
	stub.set(&"health", 100.0)
	stub.set(&"downed", true)
	await process_frame
	_check(portrait.get(&"_state") == &"pain", "portrait expression pain (downed)")
	stub.set(&"downed", false)
	stub.set(&"alive", false)
	await process_frame
	_check(portrait.get(&"_state") == &"dead", "portrait expression dead")
	# SQ-PORT delivery: 代蒙/帕琪 portraits load from their own directory.
	for id in ["root", "sudo", "daemon", "patch"]:
		_check(ResourceLoader.exists("res://assets/portraits/%s/idle.png" % id), "portrait idle exists for %s" % id)
	_check(ResourceLoader.exists("res://assets/portraits/daemon/select.png") and ResourceLoader.exists("res://assets/portraits/patch/select.png"), "SQ-PORT select busts exist")
	stub.set(&"hero_id", &"daemon")
	stub.set(&"alive", true)
	portrait.call(&"bind_hero", stub)
	await process_frame
	await process_frame
	var art: TextureRect = portrait.get(&"_art") as TextureRect
	_check(art != null and art.texture != null, "daemon portrait art loads from assets/portraits/daemon")
	portrait.queue_free()
	stub.queue_free()


func _check_layout(squad: Node, hud: Control, tag: String) -> bool:
	var ok: bool = true
	squad.call(&"set_hud_mode", 1 if tag == "mobile" else 2)
	for size in RESOLUTIONS:
		root.size = size
		await _frames(3)
		hud.visible = true
		await _frames(2)
		var view: Rect2 = root.get_visible_rect()
		var rects: Array[Rect2] = []
		for zone in hud.get_children():
			if not zone is Control:
				continue
			for block in zone.get_children():
				if block.has_meta(&"hud_block"):
					rects.append((block as Control).get_global_rect())
		for r in rects:
			if not view.encloses(r):
				ok = false
				_check(false, "%s block out of viewport at %s (%s)" % [tag, size, r])
		for i in rects.size():
			for j in range(i + 1, rects.size()):
				if rects[i].intersects(rects[j]):
					ok = false
					_check(false, "%s blocks overlap at %s" % [tag, size])
	root.size = Vector2i(1280, 720)
	await _frames(2)
	if ok:
		_check(true, "%s blocks stay inside the viewport without overlaps" % tag)
	return ok


func _check_buttons(squad: Node) -> void:
	var actions: Control = squad.get_node_or_null("HudLayer/SquadHudMobile/TouchControls/ActionButtons")
	_check(actions != null, "mobile action buttons container exists")
	if actions == null:
		return
	var rects: Array[Rect2] = []
	for child in actions.get_children():
		if child is Control:
			rects.append((child as Control).get_global_rect())
	_check(rects.size() >= 7, "mobile has seven action buttons (%d)" % rects.size())
	var overlaps: int = 0
	var min_side: float = 1e9
	for r in rects:
		min_side = minf(min_side, minf(r.size.x, r.size.y))
	# Round buttons: use the circle inscribed in each rect so diagonal neighbours read as separate.
	for i in rects.size():
		for j in range(i + 1, rects.size()):
			var ri: float = minf(rects[i].size.x, rects[i].size.y) * 0.5
			var rj: float = minf(rects[j].size.x, rects[j].size.y) * 0.5
			if (rects[i].get_center() - rects[j].get_center()).length() < ri + rj:
				overlaps += 1
	_check(overlaps == 0, "mobile action buttons do not overlap (%d overlaps)" % overlaps)
	_check(min_side >= 56.0, "mobile action buttons are touchable (min side %.0f)" % min_side)


func _finish() -> void:
	root.size = Vector2i(1280, 720)
	if not _out.is_empty():
		var file := FileAccess.open(_out.path_join("result.json"), FileAccess.WRITE)
		file.store_string(JSON.stringify({"ok": _failures.is_empty(), "data": _data, "failures": _failures}, "  "))
		file.close()
	print("SQ_HUD_RESULT checks=%d failures=%d" % [_checks, _failures.size()])
	for failure in _failures:
		print("  FAIL: %s" % failure)
	quit(0 if _failures.is_empty() else 1)
