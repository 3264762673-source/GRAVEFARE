extends SceneTree
## D43-MOBILE: reproduce the creator's "the mobile build only has two operations" report, then
## verify a complete dual-thumb touch scheme. Rendered run so screenshots work:
##   engine-cli check run --project <game> --script <game>/tests/v2/d43_mobile_check.gd \
##     --resolution 844x390 --label D43-MOBILE
##   engine-cli check run --project <game> --script <game>/tests/v2/d43_mobile_check.gd \
##     --resolution 1280x720 --label D43-MOBILE
## Prints D43_MOBILE_RESULT checks=N failures=M.

const Util = preload("res://tests/doom/check_util.gd")

## Classic chapter right-hand actions (kick/jump/overclock included).
const CLASSIC_ACTIONS: Array[StringName] = [
	&"fire", &"aim", &"melee", &"kick", &"reload", &"jump", &"swap", &"overclock",
]
## V2 mission actions (docs/design_v2.md §16): block replaces kick, dodge replaces jump, and
## overclock does not exist (player.overclock_enabled = false).
const V2_ACTIONS: Array[StringName] = [
	&"fire", &"aim", &"melee", &"reload", &"block", &"dodge", &"swap", &"interact",
]
const MIN_TOUCH: float = 64.0
## Right-thumb reach budget in viewport units (1280x720 design canvas).
const RIGHT_REACH: float = 700.0

var u: Util
var game: Node
var touch: Control
var player: CharacterBody3D
var intent: Object
var resolution: Vector2i
var reports: Dictionary = {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	resolution = DisplayServer.window_get_size() if DisplayServer.get_name() != "headless" else Vector2i.ZERO
	if resolution.x <= 0 or resolution.y <= 0:
		resolution = Vector2i(1280, 720)
	root.size = resolution
	await u.enter_main(true, &"root")
	game = u.game_root()
	touch = game.get_node("HudLayer/TouchControls")
	player = game.get("player")
	intent = player.get("intent")
	touch.set(&"force_visible", true)
	touch.visible = true
	touch.call(&"refresh_layout")
	await u.frames(6)

	# --- Reproduction: classic chapter at this resolution -------------------------------
	var classic := _report("classic", CLASSIC_ACTIONS, &"interact")
	print("D43_REPRO_CLASSIC %s" % JSON.stringify(classic))
	print("D43_REPRO_DISPLAY touchscreen=%s window=%s viewport=%s portrait=%s mobile_layout=%s safe=%s"
			% [DisplayServer.is_touchscreen_available(), DisplayServer.window_get_size(),
			root.get_visible_rect().size, touch.call(&"is_portrait"),
			touch.call(&"is_mobile_layout"), touch.call(&"safe_insets")])
	await u.screenshot("d43_%dx%d_classic" % [resolution.x, resolution.y])
	u.check(_classic_ok(classic), "classic: fire/aim/melee/kick/reload/jump/swap/overclock visible+in-view")
	u.check(_interact_slot_ok(&"interact"), "classic: interact has an on-screen touch slot")
	u.check(not _any_overlap(classic), "classic: action buttons do not overlap each other or pause")
	u.check(_all_sized(classic), "classic: every action keeps a >= %.0f u touch target" % MIN_TOUCH)

	# --- V2 mission: full dual-thumb cluster --------------------------------------------
	game.get_node("MenuLayer/Menus").call(&"start_mission")
	await u.frames(40)
	var level: Node = game.get("level")
	var intro: Node = level.get_node_or_null("IntroShot") if level != null else null
	if intro != null and bool(intro.get(&"active")):
		intro.call(&"skip")
		await u.frames(40)
	player = game.get("player")
	intent = player.get("intent")
	# No manual refresh here: entering a V2 mission must re-anchor and re-show the touch layer
	# by itself (GameRoot's menu gate + TouchControls._physics_process defence toggle).
	touch.set(&"force_visible", true)
	await u.frames(8)
	var v2 := _report("v2", V2_ACTIONS, &"interact")
	print("D43_REPRO_V2 %s" % JSON.stringify(v2))
	print("D43_REPRO_V2_STATE defence=%s menu_hidden=%s visible=%s owner=%s"
			% [bool(player.get(&"defence_enabled")), bool(touch.get(&"menu_hidden")),
			bool(touch.visible), String(player.get(&"input_owner"))])

	u.check(bool(player.get(&"defence_enabled")), "V2 mission enables defence mode")
	u.check(_v2_ok(), "V2: fire/aim/melee/reload/block/dodge/swap shown and usable")
	u.check(_hidden(&"kick") and _hidden(&"jump"), "V2 hides kick and jump")
	u.check(_hidden(&"overclock"), "V2 hides the dead overclock button (overclock disabled)")
	u.check(_interact_slot_ok(&"interact"), "V2: interact has an on-screen touch slot")
	u.check(not _any_overlap(v2), "V2: no action overlaps another or pause")
	u.check(_all_sized(v2), "V2: every action keeps a >= %.0f u touch target" % MIN_TOUCH)
	u.check(_right_thumb_reachable(v2, root.get_visible_rect()), "V2: every action sits in right-thumb reach")
	u.check(_wiring(), "V2: block/dodge/interact buttons write the shared PlayerIntent")
	var clicked := await _click_all(v2)
	u.check(clicked, "V2: a real GUI click reaches every visible action button")
	var moved := await _left_thumb_move()
	u.check(moved, "left thumb: floating stick moves forward and full push sprints")
	var looked := await _right_thumb_look()
	u.check(looked, "right thumb: right-half drag turns the view")
	var safe_ok := await _safe_area_check()
	u.check(safe_ok, "844x390 notch insets keep every action inside the safe area")
	await u.screenshot("d43_%dx%d_v2" % [resolution.x, resolution.y])

	u.data["resolution"] = "%dx%d" % [resolution.x, resolution.y]
	u.data["repro"] = reports
	u.finish("D43_MOBILE_RESULT")


# ---------- reproduction ----------


## Visible/in-view/clickable counts plus every button's geometry.
func _report(mode: String, expected: Array[StringName], interactive: StringName) -> Dictionary:
	var view := root.get_visible_rect()
	var rows: Dictionary = {}
	var visible: Array[String] = []
	var clickable: Array[String] = []
	var rects: Array[Rect2] = []
	for action in CLASSIC_ACTIONS + [&"block", &"dodge", &"interact"]:
		var b: Button = touch.call(&"button", action)
		if b == null:
			rows[String(action)] = {"missing": true}
			continue
		var rect := b.get_global_rect()
		var shown := b.is_visible_in_tree() and rect.size.x > 0.0 and rect.size.y > 0.0
		var in_view := view.encloses(rect)
		var can_click := shown and in_view and not b.disabled
		rows[String(action)] = {
			"visible": shown, "in_view": in_view, "clickable": can_click,
			"rect": [rect.position.x, rect.position.y, rect.size.x, rect.size.y],
		}
		if shown:
			visible.append(String(action))
			rects.append(rect)
		if can_click:
			clickable.append(String(action))
	var pause: Button = touch.call(&"pause_button")
	var pause_ok := pause != null and pause.is_visible_in_tree() and view.encloses(pause.get_global_rect())
	var pause_rect := pause.get_global_rect() if pause != null else Rect2()
	var overlap := false
	for i in rects.size():
		for j in range(i + 1, rects.size()):
			if rects[i].intersects(rects[j]):
				overlap = true
		if pause_ok and rects[i].intersects(pause_rect.grow(-1.0)):
			overlap = true
	var missing: Array[String] = []
	for action in expected:
		if action != interactive and not clickable.has(String(action)):
			missing.append(String(action))
	var tiny: Array[String] = []
	for action in expected:
		var b: Button = touch.call(&"button", action)
		if b == null or not b.is_visible_in_tree():
			continue
		var r := b.get_global_rect()
		if r.size.x < MIN_TOUCH or r.size.y < MIN_TOUCH:
			tiny.append(String(action))
	reports[mode] = {
		"visible": visible, "clickable": clickable, "missing": missing, "tiny": tiny,
		"overlap": overlap, "pause_ok": pause_ok, "buttons": rows,
	}
	return reports[mode]


func _classic_ok(report: Dictionary) -> bool:
	return (report["missing"] as Array).is_empty() and not bool(report["overlap"]) and bool(report["pause_ok"])


func _all_sized(report: Dictionary) -> bool:
	return (report["tiny"] as Array).is_empty()


func _any_overlap(report: Dictionary) -> bool:
	return bool(report["overlap"]) or not bool(report["pause_ok"])


func _interact_slot_ok(action: StringName) -> bool:
	var b: Button = touch.call(&"button", action)
	if b == null:
		return false
	var was := b.visible
	b.visible = true
	var rect := b.get_global_rect()
	var ok := root.get_visible_rect().encloses(rect) and rect.size.x >= MIN_TOUCH and rect.size.y >= MIN_TOUCH
	b.visible = was
	return ok


func _hidden(action: StringName) -> bool:
	var b: Button = touch.call(&"button", action)
	return b != null and not b.is_visible_in_tree()


func _v2_ok() -> bool:
	for action in V2_ACTIONS:
		var b: Button = touch.call(&"button", action)
		if b == null or not b.is_visible_in_tree() or not root.get_visible_rect().encloses(b.get_global_rect()):
			return false
	return true


func _right_thumb_reachable(report: Dictionary, view: Rect2) -> bool:
	var pivot := Vector2(view.size.x - 80.0, view.size.y - 120.0)
	for action in V2_ACTIONS:
		var b: Button = touch.call(&"button", action)
		if b == null:
			return false
		var center := b.get_global_rect().get_center()
		if center.x <= view.size.x * 0.5:
			return false
		if center.distance_to(pivot) > RIGHT_REACH:
			return false
	return true


func _wiring() -> bool:
	var ok := true
	var block: Button = touch.call(&"button", &"block")
	var dodge: Button = touch.call(&"button", &"dodge")
	var interact: Button = touch.call(&"button", &"interact")
	block.button_down.emit()
	ok = ok and bool(intent.get(&"block"))
	block.button_up.emit()
	ok = ok and not bool(intent.get(&"block"))
	dodge.button_down.emit()
	ok = ok and bool(intent.get(&"dodge"))
	dodge.button_up.emit()
	interact.visible = true
	interact.button_down.emit()
	ok = ok and bool(intent.get(&"interact"))
	interact.button_up.emit()
	intent.call(&"clear_one_shots")
	return ok


## Real GUI clicks: connect button_down and send a mouse press at each visible button centre.
func _click_all(_report: Dictionary) -> bool:
	var hits: Dictionary = {}
	var connections: Array = []
	for action in V2_ACTIONS:
		var b: Button = touch.call(&"button", action)
		if b == null:
			return false
		var act := action
		var cb := func() -> void: hits[String(act)] = true
		b.button_down.connect(cb)
		connections.append([b, cb])
	var xf := root.get_final_transform()
	var ok := true
	for action in V2_ACTIONS:
		var b: Button = touch.call(&"button", action)
		var pos: Vector2 = xf * b.get_global_rect().get_center()
		_mouse(pos, true)
		await process_frame
		_mouse(pos, false)
		await process_frame
		if not hits.has(String(action)):
			ok = false
	for pair in connections:
		var b: Button = pair[0]
		if is_instance_valid(b) and b.button_down.is_connected(pair[1]):
			b.button_down.disconnect(pair[1])
	intent.call(&"clear_one_shots")
	return ok


func _left_thumb_move() -> bool:
	player.call(&"set_input_owner", &"desktop")
	var view := root.get_visible_rect()
	var xf := root.get_final_transform()
	var start := xf * Vector2(120.0, view.size.y - 240.0)
	var tap := InputEventScreenTouch.new()
	tap.index = 3
	tap.position = start
	tap.pressed = true
	Input.parse_input_event(tap)
	await physics_frame
	var drag := InputEventScreenDrag.new()
	drag.index = 3
	drag.position = start + xf.basis_xform(Vector2(0.0, -140.0))
	drag.screen_relative = xf.basis_xform(Vector2(0.0, -140.0))
	Input.parse_input_event(drag)
	await physics_frame
	await physics_frame
	var moved := float((intent.get(&"move") as Vector2).y) > 0.8
	var sprint := bool(intent.get(&"sprint"))
	var release := InputEventScreenTouch.new()
	release.index = 3
	release.position = drag.position
	release.pressed = false
	Input.parse_input_event(release)
	await physics_frame
	intent.set(&"move", Vector2.ZERO)
	intent.set(&"sprint", false)
	return moved and sprint


func _right_thumb_look() -> bool:
	var view := root.get_visible_rect()
	var xf := root.get_final_transform()
	# Free look zone: top-right, above the action cluster.
	var start := xf * Vector2(view.size.x * 0.75, 70.0)
	var tap := InputEventScreenTouch.new()
	tap.index = 4
	tap.position = start
	tap.pressed = true
	Input.parse_input_event(tap)
	await physics_frame
	var captured := int(touch.get(&"_look_index")) == 4
	var before := player.rotation.y
	var drag := InputEventScreenDrag.new()
	drag.index = 4
	drag.position = start + xf.basis_xform(Vector2(40.0, 0.0))
	drag.screen_relative = xf.basis_xform(Vector2(40.0, 0.0))
	Input.parse_input_event(drag)
	await physics_frame
	await physics_frame
	var turned := absf(player.rotation.y - before) > 0.001
	var release := InputEventScreenTouch.new()
	release.index = 4
	release.position = drag.position
	release.pressed = false
	Input.parse_input_event(release)
	await physics_frame
	intent.set(&"look", Vector2.ZERO)
	return captured and turned


func _safe_area_check() -> bool:
	var insets := Vector4(40.0, 20.0, 60.0, 24.0)
	touch.set(&"safe_insets_override", insets)
	touch.call(&"refresh_layout")
	await u.frames(2)
	var view := root.get_visible_rect()
	var safe := Rect2(insets.x, insets.y, view.size.x - insets.x - insets.z, view.size.y - insets.y - insets.w)
	var ok := true
	for action in V2_ACTIONS:
		var b: Button = touch.call(&"button", action)
		if b == null:
			ok = false
			continue
		if not safe.encloses(b.get_global_rect()):
			ok = false
	var pause: Button = touch.call(&"pause_button")
	if pause == null or not safe.encloses(pause.get_global_rect()):
		ok = false
	touch.set(&"safe_insets_override", Vector4.ZERO)
	touch.call(&"refresh_layout")
	await u.frames(2)
	return ok


func _mouse(pos: Vector2, pressed: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.position = pos
	e.global_position = pos
	e.pressed = pressed
	Input.parse_input_event(e)
