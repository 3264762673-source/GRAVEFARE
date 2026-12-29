extends "res://ui/ui_menu.gd"
## The illustrated plates double as a number pad. No soft keyboard covers
## the scene and no player has to grant clipboard access to move a save.
const Book = preload("res://game/greyline/through/route_log.gd")
const Line = preload("res://game/greyline/through/grey_line.gd")
const PlateSkin = preload("res://game/greyline/dials/press_skin.gd")
const Kit = preload("res://ui/ui_kit.gd")
const RouteSync = preload("res://game/greyline/through/route_sync.gd")
var _cloud: RouteSync = RouteSync.new()
var _syncing: bool
var _cloud_result: bool
var profile: GameSettings
var _digits: String = ""
var _result: Error = OK
var _merged: bool
var _safe: Vector4


func _ready() -> void:
	super._ready()
	mouse_filter = Control.MOUSE_FILTER_STOP
	for key: Button in %Pad.get_children():
		PlateSkin.fit(key, false, true)
		key.pressed.connect(_add.bind(key.text))
	for action: Button in [%Back, %Undo, %Sync, %Merge]:
		PlateSkin.fit(action, action == %Merge, true)
	for label: Node in find_children("*", "Label", true, false):
		label.add_theme_font_override(&"font", Kit.font("bold" if label.name != &"Hint" else "body"))
	default_focus = %Back
	%Back.pressed.connect(hide)
	%Undo.pressed.connect(_erase)
	%Sync.pressed.connect(_sync)
	%Merge.pressed.connect(_accept)
	GameText.language_changed.connect(_refresh)
	resized.connect(_fit)


func present(insets: Vector4) -> void:
	if profile == null:
		return
	_digits = ""
	_merged = false
	_cloud_result = false
	_result = OK
	_safe = insets
	show()
	_refresh()
	_fit.call_deferred()


func fit_safe_frame(insets: Vector4) -> void:
	_safe = insets
	_fit()


func _fit() -> void:
	if not visible:
		return
	var box: Control = $Case
	box.reset_size()
	var available: Vector2 = size - Vector2(_safe.x + _safe.z, _safe.y + _safe.w)
	var unit: float = clampf(minf((available.x - 24) / box.size.x, (available.y - 24) / box.size.y), 0.1, 1.4)
	box.scale = Vector2.ONE * unit
	box.position = Vector2(_safe.x, _safe.y) + (available - box.size * unit) * 0.5


func _input(event: InputEvent) -> void:
	super._input(event)
	if not is_visible_in_tree() or not is_top() or not event is InputEventKey:
		return
	var key: InputEventKey = event
	if not key.pressed or key.echo or key.ctrl_pressed or key.meta_pressed:
		return
	if key.keycode == KEY_BACKSPACE:
		_erase()
	elif key.unicode >= 48 and key.unicode <= 57:
		_add(String.chr(key.unicode))
	elif key.keycode in [KEY_ENTER, KEY_KP_ENTER] and not %Merge.disabled:
		_accept()
	else:
		return
	get_viewport().set_input_as_handled()


func _sync() -> void:
	if _syncing:
		return
	_syncing = true
	_refresh()
	_result = await _cloud.sync(profile)
	_syncing = false
	_cloud_result = true
	_merged = false
	if not is_inside_tree():
		return
	if _result == OK:
		get_parent().bind_route(profile)
		get_parent().show_checkpoint(profile.furnace_first != &"")
	_refresh()


func _add(digit: String) -> void:
	if _syncing:
		return
	_cloud_result = false
	if _digits.length() < 7:
		_digits += digit
		_result = OK
		_merged = false
		_refresh()


func _erase() -> void:
	if _syncing:
		return
	_cloud_result = false
	_digits = _digits.left(maxi(0, _digits.length() - 1))
	_result = OK
	_merged = false
	_refresh()


func _accept() -> void:
	if _syncing or _digits.length() != 7:
		return
	_cloud_result = false
	_result = profile.merge_route(_digits)
	_merged = _result == OK
	if _merged:
		_digits = ""
		get_parent().bind_route(profile)
		get_parent().show_checkpoint(profile.furnace_first != &"")
	_refresh()


func _goal(chapter: int, mark: int) -> String:
	match chapter:
		1:
			return GameText.text("log.steady", "Take 60 damage or less.", {})
		2:
			if mark == 1:
				return GameText.text("log.low", "Now start with the lower valve.", {})
			if mark == 2:
				return GameText.text("log.high", "Now start with the upper valve.", {})
			return GameText.text("log.valves", "Win with both valve orders.", {})
		3:
			return GameText.text("log.escort", "Keep the mail cart operational.", {})
		4:
			if mark == 1:
				return GameText.text("log.express", "Now take the express lift.", {})
			if mark == 2:
				return GameText.text("log.brake", "Next time, pull the brake lever to seal the side door.", {})
			return GameText.text("log.lift", "Finish both lift routes.", {})
	return GameText.text("log.ride", "Take the west gallery and stay aboard after departure.", {})


func _refresh() -> void:
	if not visible or profile == null:
		return
	layout_direction = LAYOUT_DIRECTION_RTL if GameText.language() == "ar" else LAYOUT_DIRECTION_LTR
	var cleared: int = 0
	var honors: int = 0
	for chapter: int in range(1, 6):
		var mark: int = Book.stamp(profile.route_stamps, chapter)
		var row: Node = %Rows.get_child(chapter - 1)
		cleared += int(mark > 0)
		honors += int(mark == 3)
		row.get_node("Head/Stop").text = "%02d   %s" % [chapter, Line.chapter_name(chapter)]
		row.get_node("Goal").text = _goal(chapter, mark)
		var rank: Label = row.get_node("Head/Rank")
		rank.text = GameText.text("log.gold", "GOLD", {}) if mark == 3 else (
				GameText.text("log.clear", "CLEAR", {}) if mark else "—")
		rank.modulate = Color("ffd17d") if mark == 3 else Color("94dad0") if mark else Color("74898a")
	%Title.text = GameText.text("log.progress", "Cleared {wins}/5   ·   Gold {gold}/5", {"wins": cleared, "gold": honors})
	%CodeTitle.text = GameText.text("log.own", "YOUR TRANSFER CODE", {})
	var code: String = Book.encode(profile.route_stamps, profile.furnace_first)
	%Code.text = code.left(3) + "  " + code.right(4)
	%Entry.text = "  ".join(_digits.rpad(7, "_").split(""))
	%Merge.text = GameText.text("log.merge", "Merge", {})
	%Undo.text = GameText.text("log.erase", "Erase", {})
	%Back.text = GameText.text("log.back", "Back", {})
	%Sync.text = GameText.text("log.sync", "Sync", {})
	%Sync.disabled = _syncing or not _digits.is_empty()
	for key: Button in %Pad.get_children():
		key.disabled = _syncing
	%Merge.disabled = _syncing or _digits.length() != 7
	%Undo.disabled = _digits.is_empty()
	var hint: String = GameText.text("log.hint", "Sync your route with your account, or enter a code from another device. Access is checked separately.", {})
	if _syncing:
		hint = GameText.text("log.wait", "Syncing your route…", {})
	elif _cloud_result:
		match _result:
			OK: hint = GameText.text("log.synced", "Route synced. Use Sync on your other device with the same account.", {})
			ERR_BUSY: hint = GameText.text("log.pending", "Sync unconfirmed. Tap Sync again to check the save.", {})
			ERR_INVALID_DATA: hint = GameText.text("log.newer", "Incompatible route data. No account changes were made.", {})
			ERR_UNAVAILABLE: hint = GameText.text("log.offline", "Account sync unavailable. Enter a code from your other device instead.", {})
			_: hint = GameText.text("log.disk", "Could not save the synced route on this device.", {})
	elif _merged:
		hint = GameText.text("log.success", "Progress merged. Your local Foundry save takes priority.", {})
	elif _result == ERR_INVALID_DATA:
		hint = GameText.text("log.invalid", "Check all seven digits. Your progress is unchanged.", {})
	elif _result != OK:
		hint = GameText.text("log.failed", "Could not save on this device. Your progress is unchanged.", {})
	%Hint.text = hint
	%Hint.modulate = Color("ffae88") if _result != OK else Color("dcebe8")
	_fit.call_deferred()
