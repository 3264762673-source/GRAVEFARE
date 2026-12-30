extends Control

const SoundBank := preload("res://scenes/courier_audio.gd")
const UIFonts := preload("res://client/ui_fonts.gd")
const DynamicBoldFont := preload("res://client/dynamic_bold_font.gd")
const NIGHT := Color("#153c46")
const CREAM := Color("#fff0cb")
const MINT := Color("#a4e3d1")
const GOLD := Color("#ffd17e")
const ACTIONS := ["left","right","jump","dash"]

@onready var course := $Course
var audio: Node
var progress: GameStorage.ClientStore
var board: GameLeaderboards.ClientBoard
var best_ms := 0
var save_issue := ""
var board_issue := ""
var rows: Array[SdkLeaderboardRecord] = []
var next_cursor := ""
var rank_offset := 0
var refreshing := false
var pending_times: Array[int] = []
var retry_time_ms := 0
var saving := false
var page_request := 0
var keys := {}
var fingers := {}
var touch_buttons: Dictionary = {}
var touch_mode := false
var hud := HBoxContainer.new()
var clock_label := Label.new()
var checkpoint_label := Label.new()
var wind_label := Label.new()
var cover := PanelContainer.new()
var results := PanelContainer.new()
var touch_strip := HBoxContainer.new()
var title := Label.new()
var rules := Label.new()
var controls := Label.new()
var cover_best := Label.new()
var launch := Button.new()
var open_board := Button.new()
var viewing_board := false
var finish_title := Label.new()
var time_label := Label.new()
var best_label := Label.new()
var board_label := Label.new()
var ranking := VBoxContainer.new()
var refresh := Button.new()
var next := Button.new()
var restart := Button.new()
var track := ProgressBar.new()
var prior_checkpoint := -1
var prior_wind := false

func _enter_tree() -> void:
	# The title screen and leaderboard can draw before the player starts a run.
	GameWave.set_play_state(GameWave.PlayState.WAITING)
	var project_theme := ThemeDB.get_project_theme()
	if project_theme != null:
		UIFonts.disable_theme_system_fallback(project_theme)

func _ready() -> void:
	# On cold launch, _enter_tree() can precede the Platform autoload's _ready().
	GameWave.set_play_state(GameWave.PlayState.WAITING)
	touch_mode = DisplayServer.is_touchscreen_available()
	_build_ui()
	if GameWave.prepare_preview(self, _reveal_preview):
		cover.hide()
		results.hide()
		$HUD.hide()
		touch_strip.hide()
		return
	_enable_services()
	_render()
	_reload()

func _reveal_preview() -> bool:
	_enable_services()
	_start()
	_reload.call_deferred()
	return course.phase == "running"

func _enable_services() -> void:
	var project_theme := ThemeDB.get_project_theme()
	if project_theme != null:
		var bold := project_theme.get_font("font", "Heading") as FontVariation
		if bold != null and bold.has_meta("remote_fonts"):
			var font_loader := DynamicBoldFont.new()
			add_child(font_loader)
			font_loader.start.call_deferred(bold)
	audio = SoundBank.new()
	add_child(audio)
	course.cue.connect(audio.play_cue)
	course.delivered.connect(_delivered)
	progress = GameStorage.for_client().get_store("cloudline_personal_best_ms")
	board = GameLeaderboards.for_client().get_board("cloudline_clear_time_ms")
	i18n.language_changed.connect(_render)

func _exit_tree() -> void:
	if audio == null: return
	if i18n.language_changed.is_connected(_render):
		i18n.language_changed.disconnect(_render)
	GameWave.set_play_state(GameWave.PlayState.PLAYING)

func _style(bg: Color, radius: int, edges: Vector2, border := Color.TRANSPARENT) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = bg
	box.set_corner_radius_all(radius)
	box.set_border_width_all(1)
	box.border_color = border
	box.content_margin_left = edges.x
	box.content_margin_right = edges.x
	box.content_margin_top = edges.y
	box.content_margin_bottom = edges.y
	return box

func _panel(panel: PanelContainer, rect: Rect2, padding: Vector2) -> VBoxContainer:
	add_child(panel)
	panel.position = rect.position
	panel.custom_minimum_size.x = rect.size.x
	panel.add_theme_stylebox_override("panel",_style(Color("#123844f5"),12,padding,Color("#548783")))
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation",8)
	panel.add_child(col)
	return col

func _label(parent: Control, label: Label, pixels: int, color: Color) -> void:
	label.add_theme_font_size_override("font_size",pixels)
	label.add_theme_color_override("font_color",color)
	parent.add_child(label)

func _button(parent: Control, button: Button, action: Callable, primary := false) -> void:
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var fill := GOLD if primary else Color("#245665")
	button.add_theme_stylebox_override("normal",_style(fill,5,Vector2(12,6)))
	button.add_theme_stylebox_override("hover",_style(fill.lightened(0.12),5,Vector2(12,6)))
	button.add_theme_stylebox_override("pressed",_style(fill.darkened(0.12),5,Vector2(12,6)))
	button.add_theme_stylebox_override("disabled",_style(fill.darkened(0.28),5,Vector2(12,6)))
	for key: String in ["font_color","font_hover_color","font_pressed_color"]:
		button.add_theme_color_override(key,NIGHT if primary else CREAM)
	button.add_theme_font_size_override("font_size",15)
	parent.add_child(button)
	if action.is_valid(): button.pressed.connect(action)

func _build_ui() -> void:
	var intro := _panel(cover,Rect2(24,25,300,0),Vector2(16,12))
	title.theme_type_variation = &"Heading"
	_label(intro,title,30,CREAM)
	title.add_theme_constant_override("line_spacing",-4)
	_label(intro,rules,15,MINT)
	_label(intro,controls,13,CREAM)
	_label(intro,cover_best,13,GOLD)
	var menu := HBoxContainer.new()
	intro.add_child(menu)
	launch.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_button(menu,launch,_start,true)
	_button(menu,open_board,_show_board)

	var hud_panel := PanelContainer.new()
	add_child(hud_panel)
	hud_panel.name = "HUD"
	hud_panel.position = Vector2(16,14)
	hud_panel.size.x = 608
	hud_panel.add_theme_stylebox_override("panel",_style(Color("#173e48ed"),8,Vector2(13,4)))
	hud_panel.add_child(hud)
	hud.add_theme_constant_override("separation",13)
	_label(hud,clock_label,23,CREAM)
	clock_label.custom_minimum_size.x = 112
	track.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	track.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	track.custom_minimum_size = Vector2(90,5)
	track.show_percentage = false
	track.max_value = course.FINISH_X
	track.add_theme_stylebox_override("background",_style(Color("#49686b"),2,Vector2.ZERO))
	track.add_theme_stylebox_override("fill",_style(GOLD,2,Vector2.ZERO))
	hud.add_child(track)
	_label(hud,wind_label,13,MINT)
	_label(hud,checkpoint_label,14,GOLD)

	var col := _panel(results,Rect2(85,24,470,0),Vector2(18,12))
	col.add_theme_constant_override("separation",5)
	finish_title.theme_type_variation = &"Heading"
	_label(col,finish_title,19,MINT)
	var stats := HBoxContainer.new()
	col.add_child(stats)
	_label(stats,time_label,29,CREAM)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stats.add_child(spacer)
	_label(stats,best_label,13,GOLD)
	_label(col,board_label,16,MINT)
	ranking.add_theme_constant_override("separation",2)
	col.add_child(ranking)
	for i in 5:
		var row := HBoxContainer.new()
		ranking.add_child(row)
		var num := Label.new()
		num.custom_minimum_size.x = 35
		_label(row,num,14,GOLD)
		var player := Label.new()
		player.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		player.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		_label(row,player,15,CREAM)
		_label(row,Label.new(),15,MINT)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation",7)
	col.add_child(actions)
	_button(actions,restart,_start,true)
	_button(actions,refresh,_refresh_results)
	_button(actions,next,_reload.bind(true))
	add_child(touch_strip)
	touch_strip.position = Vector2(14,415)
	touch_strip.size = Vector2(612,51)
	touch_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for action: String in ACTIONS:
		if action == "jump":
			var gap := Control.new()
			gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			touch_strip.add_child(gap)
		var pad := Button.new()
		_button(touch_strip,pad,Callable(),action == "jump")
		pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pad.custom_minimum_size = Vector2(59,48)
		touch_buttons[action] = pad
		if action == "left" or action == "right":
			pad.draw.connect(_direction_arrow.bind(pad, -1 if action == "left" else 1))

func _direction_arrow(pad: Button, direction: int) -> void:
	var center := pad.size * 0.5
	pad.draw_colored_polygon(PackedVector2Array([
		center + Vector2(direction * 8, 0), center + Vector2(-direction * 5, -7),
		center + Vector2(-direction * 5, 7)
	]), CREAM)

func _show_board() -> void:
	if audio == null: return
	viewing_board = true
	_render()
	_reload()

func _start() -> void:
	if audio == null or course.phase == "running": return
	viewing_board = false
	fingers.clear()
	course.start()
	course.direction = int(_held("right")) - int(_held("left"))
	_render()
	GameWave.set_play_state(GameWave.PlayState.PLAYING)

func _input(event: InputEvent) -> void:
	if not is_node_ready() or audio == null: return
	if event is InputEventKey:
		if event.echo: return
		var key: Key = event.physical_keycode if event.physical_keycode else event.keycode
		if key in [KEY_ENTER,KEY_KP_ENTER] and event.pressed and course.phase != "running":
			_start()
			get_viewport().set_input_as_handled()
			return
		var action := _key_action(key)
		if action.is_empty(): return
		var was_held := _held(action)
		if event.pressed: keys[key] = action
		else: keys.erase(key)
		_changed(action,was_held)
		if course.phase == "running": get_viewport().set_input_as_handled()
	elif event is InputEventScreenTouch or event is InputEventScreenDrag:
		if not touch_mode:
			touch_mode = true
			_render()
		if course.phase != "running": return
		var which := ""
		if not event is InputEventScreenTouch or event.pressed:
			var point := get_global_transform_with_canvas().affine_inverse() * Vector2(event.position)
			for action: String in ACTIONS:
				if touch_buttons[action].get_global_rect().has_point(point):
					which = action
					break
		var old := str(fingers.get(event.index,""))
		if which == old: return
		fingers.erase(event.index)
		if not old.is_empty(): _changed(old,true)
		var held_before := _held(which)
		if not which.is_empty():
			fingers[event.index] = which
			_changed(which,held_before)
		get_viewport().set_input_as_handled()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and is_node_ready():
		keys.clear()
		fingers.clear()
		course.direction = 0
		course.jump(false)

func _key_action(key: Key) -> String:
	match key:
		KEY_A,KEY_LEFT: return "left"
		KEY_D,KEY_RIGHT: return "right"
		KEY_SPACE,KEY_Z,KEY_UP: return "jump"
		KEY_SHIFT,KEY_X: return "dash"
	return ""

func _held(action: String) -> bool:
	return action in keys.values() or action in fingers.values()

func _changed(action: String, before: bool) -> void:
	var held := _held(action)
	if held == before: return
	match action:
		"left","right": course.direction = int(_held("right")) - int(_held("left"))
		"jump": course.jump(held)
		"dash":
			if held: course.dash()
	if touch_mode and touch_buttons.has(action):
		touch_buttons[action].modulate = Color("#b0e4cc") if held else Color.WHITE

func get_run_state() -> Dictionary:
	return {"phase":course.phase,"x":course.foot.x,"y":course.foot.y,"elapsed_ms":course.run_ms,
		"checkpoint":course.checkpoint,"grounded":course.grounded,"can_dash":course.can_dash,"finish_x":course.FINISH_X}

func _process(_dt: float) -> void:
	$Skyline.set_view(course.camera_x, course.elapsed)
	if course.phase == "running":
		clock_label.text = _clock(course.run_ms)
		track.value = course.foot.x
		if course.checkpoint != prior_checkpoint or course.windy != prior_wind:
			_render_route()

func _clock(ms: int) -> String:
	return "%d:%02d.%03d" % [ms / 60000, (ms / 1000) % 60, ms % 1000]

func _t(key: String, fallback: String) -> String:
	return i18n.text("courier." + key, fallback)

func _render_route() -> void:
	prior_checkpoint = course.checkpoint
	prior_wind = course.windy
	checkpoint_label.text = "%s %d/3" % [_t("beacon","Beacons"), course.checkpoint]
	wind_label.text = _t("wind","Tailwind") if course.windy else ""

func _render() -> void:
	cover.visible = course.phase == "ready" and not viewing_board
	results.visible = course.phase == "finished" or viewing_board
	$HUD.visible = course.phase == "running"
	touch_strip.visible = touch_mode and course.phase == "running"
	title.text = _t("title","Cloudline Courier")
	rules.text = _t("rules","Deliver the letter to the ridge station.")
	controls.text = _t("touch","Hold Jump to leap further.\nDash once in midair. Mint rails boost speed.") if touch_mode else _t("controls","A/D or arrow keys: move     Space: jump\nHold for height. Shift: dash. Mint rails boost speed.")
	cover_best.text = _t("best","Personal best") + "   " + _clock(best_ms)
	cover_best.visible = best_ms > 0
	launch.text = _t("start","Start delivery")
	open_board.text = _t("board","Leaderboard")
	restart.text = launch.text if viewing_board else _t("again","Run again")
	time_label.get_parent().visible = not viewing_board
	finish_title.text = _t("title","Cloudline Courier") if viewing_board else _t("delivered","Letter delivered")
	time_label.text = _clock(course.run_ms)
	best_label.text = _t("best","Personal best") + "\n" + (_clock(best_ms) if best_ms else "—")
	if not save_issue.is_empty(): best_label.text = _t("offline_save","Cloud save unavailable")
	board_label.text = _t("ranking","Fastest deliveries")
	if saving: board_label.text += "  ·  " + _t("saving","Saving…")
	elif refreshing: board_label.text += "  ·  " + _t("loading","Loading…")
	elif retry_time_ms > 0: board_label.text += "  ·  " + _t("not_synced","Run not synced")
	elif not board_issue.is_empty(): board_label.text += "  ·  " + _t("offline","Offline")
	elif rows.is_empty(): board_label.text += "  ·  " + _t("empty","No runs yet")
	for i: int in ranking.get_child_count():
		var row := ranking.get_child(i)
		row.visible = i < rows.size()
		if row.visible:
			row.get_child(0).text = "%02d" % (rank_offset+i+1)
			row.get_child(1).text = rows[i].display_name
			row.get_child(2).text = _clock(rows[i].value)
	next.text = _t("next","Next page")
	refresh.text = _t("retry_sync","Retry save") if retry_time_ms > 0 else _t("refresh","Refresh")
	refresh.disabled = refreshing or saving
	next.disabled = refresh.disabled
	next.visible = not next_cursor.is_empty()
	touch_buttons.jump.text = _t("jump","Jump")
	touch_buttons.dash.text = _t("dash","Dash")
	_render_route()

func _delivered() -> void:
	GameWave.set_play_state(GameWave.PlayState.WAITING)
	pending_times.append(course.run_ms)
	_render()
	if not saving: _save_runs()

func _save_runs() -> void:
	saving = true
	page_request += 1
	refreshing = false
	_render()
	while not pending_times.is_empty():
		var time: int = pending_times.pop_front()
		var saved := await progress.update(func(record: SdkStorageRecord) -> Variant:
			if record.found and (not (record.value is int or record.value is float) or int(record.value) <= time): return null
			return time)
		if saved.error != null and saved.error.code == "OUTCOME_UNKNOWN": saved = await progress.resolve_write()
		if not is_inside_tree(): return
		_observe_best(saved)
		var ranked := await board.update(func(record: SdkLeaderboardRecord) -> Variant:
			return null if record.found and record.value <= time else time)
		if ranked.error != null and ranked.error.code == "OUTCOME_UNKNOWN": ranked = await board.resolve_write()
		if not is_inside_tree(): return
		board_issue = "" if ranked.ok else ranked.error.code
		if not saved.ok or not ranked.ok:
			# Both endpoints keep minima: replaying only the fastest pending run is sufficient.
			retry_time_ms = time if retry_time_ms == 0 else mini(time, retry_time_ms)
		elif retry_time_ms > 0 and time <= retry_time_ms:
			retry_time_ms = 0
	saving = false
	_render()
	_reload()

func _observe_best(reply: SdkStorageResult) -> void:
	save_issue = "" if reply.ok else reply.error.code
	if reply.ok and reply.record.found:
		if reply.record.value is int or reply.record.value is float: best_ms = int(reply.record.value)
		else: save_issue = "INVALID_SAVE"
	elif reply.ok: best_ms = 0

func _refresh_results() -> void:
	if retry_time_ms > 0:
		if saving or refreshing: return
		pending_times.append(retry_time_ms)
		_save_runs()
	else:
		_reload()

func _reload(next_page := false) -> void:
	if refreshing or saving or (next_page and next_cursor.is_empty()): return
	var request := page_request
	refreshing = true
	_render()
	if not next_page:
		var current := await progress.get_entry()
		if not is_inside_tree() or request != page_request: return
		_observe_best(current)
	var result := await board.get_sorted(true, 5,next_cursor if next_page else "")
	if not is_inside_tree() or request != page_request: return
	board_issue = "" if result.ok else result.error.code
	if result.ok:
		rank_offset = rank_offset + rows.size() if next_page else 0
		rows = result.entries
		next_cursor = result.next_cursor
	refreshing = false
	_render()
