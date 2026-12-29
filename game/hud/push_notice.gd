extends PanelContainer
## Compact push card at the top right: a vector type icon and one short line. Every
## GameState.notice goes through it; each card stays readable before the next one replaces it,
## repeated feedback is coalesced, and the rest queue in order.

const Ink = preload("res://game/hud/visor/visor_ink.gd")
const UiKit = preload("res://ui/ui_kit.gd")

@export var stay_time: float = 1.8
@export var min_time: float = 1.6
@export var slide_time: float = 0.18
@export var slide_distance: float = 30.0
@export var min_width: float = 246.0
@export var card_height: float = 44.0
@export var margin_right: float = 19.0
@export var margin_top: float = 20.0
## Identical feedback inside this real-time window is ignored instead of filling the queue.
@export var repeat_guard_time: float = 6.0

var _queue: Array[Dictionary] = []
var _current_key: StringName = &""
var _current_text: String = ""
var _type: StringName = &"hint"
var _elapsed: float = 0.0
var _phase: int = 0  # 0 idle, 1 slide in, 2 hold, 3 slide out / fade
var _slide: float = 0.0
var _icon: HintIcon
var _icon_box: PanelContainer
var _label: Label
var _mobile: bool = false
var _field: bool
var _title: Control
var _field_header: Rect2
var _field_safe: Vector4
var _field_right: float
var _origin_top: float
var _last: Dictionary = {}
var _current: Dictionary = {}
var _last_push_ms: int = -100000


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_icon = get_node_or_null("Body/IconBox/TypeIcon") as HintIcon
	_icon_box = get_node_or_null("Body/IconBox") as PanelContainer
	_label = get_node_or_null("Body/Text") as Label
	if _label != null:
		_label.add_theme_color_override("font_color", HintIcon.INK)
	set_anchors_preset(Control.PRESET_TOP_RIGHT)
	anchor_left = 1.0
	anchor_right = 1.0
	anchor_top = 0.0
	anchor_bottom = 0.0
	custom_minimum_size = Vector2(min_width, card_height)
	_layout_card()
	GameText.language_changed.connect(_refresh_language)


func _refresh_language() -> void:
	for entry: Dictionary in _queue:
		_translate(entry)
	if not _last.is_empty():
		_translate(_last)
	if visible and not _current.is_empty():
		_translate(_current)
		_current_text = _current.text
		_label.text = _current_text
		_layout_card()
		_apply_slide()


func _translate(entry: Dictionary) -> void:
	entry.text = GameText.notice_text(entry.key, entry.source, entry.params)


func push(key: StringName, default_text: String, params: Dictionary = {}) -> void:
	var entry: Dictionary = {"key": key, "source": default_text, "params": params.duplicate()}
	_translate(entry)
	var text: String = entry.text
	var now := Time.get_ticks_msec()
	if not _last.is_empty() and key == _last.key and text == _last.text \
			and now - _last_push_ms < int(repeat_guard_time * 1000.0):
		return
	if visible and _current_key == key and _current_text == text:
		return
	for queued: Dictionary in _queue:
		if queued.key == key and queued.text == text:
			return
	_last = entry
	_last_push_ms = now
	if visible and _elapsed < min_time:
		# Keep the previous content on screen long enough to read; the rest waits in order.
		_queue.append(entry)
		return
	_show(entry)


func current_key() -> StringName:
	return _current_key if visible else &""


func current_notice() -> String:
	return _current_text if visible else ""


func queue_size() -> int:
	return _queue.size()


## The same HUD survives a scene handoff. Both buffered text and the
## real-time coalescing window belong to the departing chapter.
func clear_for_transfer() -> void:
	hide()
	_queue.clear()
	_phase = 0
	_elapsed = 0.0
	_slide = 0.0
	_last_push_ms = -100000
	_last = {}
	_current = {}
	_current_key = &""
	_current_text = ""
	if _label != null:
		_label.text = ""


func notice_type() -> StringName:
	return _type


func set_mobile(enabled: bool, safe_top: float = 0.0, safe_right: float = 0.0) -> void:
	_mobile = enabled
	card_height = 54.0 if enabled else 44.0
	min_width = 280.0 if enabled else 246.0
	margin_top = 20.0 + (safe_top if enabled else 0.0)
	margin_right = 19.0 + (safe_right if enabled else 0.0)
	custom_minimum_size = Vector2(min_width, card_height)
	if _label != null:
		_label.add_theme_font_size_override("font_size", 22 if enabled else 19)
	if _icon != null:
		_icon.custom_minimum_size = Vector2(26, 26) if enabled else Vector2(22, 22)
	if _icon_box != null:
		_icon_box.custom_minimum_size = Vector2(36, 36) if enabled else Vector2(32, 32)
	_layout_card()


func set_field(enabled: bool) -> void:
	if _field == enabled:
		return
	_field = enabled
	_title = get_node_or_null(^"../../V2Hud/ObjectiveZone") if enabled else null
	if enabled:
		_label.add_theme_font_override(&"font", Ink.BODY)
		_label.add_theme_color_override(&"font_color", Ink.LIGHT)
		_label.add_theme_color_override(&"font_outline_color", Ink.SHADE)
		_label.add_theme_constant_override(&"outline_size", 5)
	else:
		_label.remove_theme_font_override(&"font")
		_label.remove_theme_color_override(&"font_outline_color")
		_label.remove_theme_constant_override(&"outline_size")
		_label.add_theme_color_override(&"font_color", HintIcon.INK)
		_label.autowrap_mode = TextServer.AUTOWRAP_OFF
		_label.add_theme_font_size_override(&"font_size", 22 if _mobile else 19)
		_label.custom_minimum_size.x = 0.0
		_label.size_flags_horizontal = Control.SIZE_FILL
	_layout_card()


func is_mobile() -> bool:
	return _mobile


static func type_for_key(key: StringName) -> StringName:
	var text := String(key)
	if text.begins_with("secret"):
		return &"secret"
	if text.begins_with("key."):
		return &"token"
	if text.begins_with("weapon."):
		return &"weapon"
	if text.begins_with("flow."):
		return &"overclock"
	if text == "door.denied" or text == "hint.locked":
		return &"locked"
	return &"hint"


static func icon_for_type(kind: StringName) -> String:
	match kind:
		&"secret":
			return "star"
		&"token":
			return "keycard"
		&"weapon":
			return "wpn_rifle"
		&"overclock":
			return "bolt"
		&"locked":
			return "lock"
		&"hint":
			return "info"
	return "dot"


static func color_for_type(kind: StringName) -> Color:
	match kind:
		&"secret":
			return HintIcon.SOFT_VIOLET
		&"token":
			return HintIcon.CYAN
		&"weapon":
			return HintIcon.SOFT_GOLD
		&"locked":
			return HintIcon.DANGER
		&"hint":
			return HintIcon.CYAN
	return HintIcon.CYAN_DIM


func _show(entry: Dictionary) -> void:
	_current = entry
	_current_key = entry.key
	_current_text = entry.text
	_type = type_for_key(_current_key)
	_elapsed = 0.0
	_phase = 1
	_slide = slide_distance
	visible = true
	if _label != null:
		_label.text = _current_text
	if _icon != null:
		_icon.set_kind(HintIcon.notice_kind(_current_key))
		_icon.set_tint(color_for_type(_type))
	if _icon_box != null:
		_icon_box.self_modulate = Color.WHITE
	_layout_card()
	_apply_slide()
	modulate = Color(1, 1, 1, 0)


func _process(delta: float) -> void:
	if not visible:
		return
	if _field and is_instance_valid(_title) and (
			_field_header != _header_bounds() or _field_safe != get_parent_control()._field_safe
	):
		_layout_card()
		_apply_slide()
	_elapsed += delta
	match _phase:
		1:
			var t := clampf(_elapsed / maxf(slide_time, 0.001), 0.0, 1.0)
			_slide = slide_distance * (1.0 - t)
			modulate = Color(1, 1, 1, t)
			_apply_slide()
			if t >= 1.0:
				_phase = 2
				_slide = 0.0
				_apply_slide()
		2:
			if _elapsed >= stay_time:
				_phase = 3
		3:
			var t2 := clampf((_elapsed - stay_time) / maxf(slide_time, 0.001), 0.0, 1.0)
			_slide = 0.0
			offset_top = _origin_top - 12.0 * t2
			modulate = Color(1, 1, 1, 1.0 - t2)
			if t2 >= 1.0:
				visible = false
				_phase = 0
				offset_top = _origin_top
				if not _queue.is_empty():
					_show(_queue.pop_front())


func _layout_card() -> void:
	_origin_top = margin_top
	if _field and is_instance_valid(_title):
		_layout_field()
		return
	var width := maxf(min_width, custom_minimum_size.x)
	if _label != null:
		var text_width := _label.get_combined_minimum_size().x
		width = maxf(width, text_width + 82.0)
	offset_right = -margin_right
	offset_left = -margin_right - width
	offset_top = margin_top
	offset_bottom = margin_top + card_height


# Keep the whole stack clear while its rows change during a notification.
func _header_bounds() -> Rect2:
	var occupied: Rect2 = _title.get_global_rect()
	var bars: Node = _title.get_parent()
	for path: NodePath in [^"KeeperBar", ^"StreakLabel"]:
		var plate: Control = bars.get_node_or_null(path)
		if plate != null and plate.is_visible_in_tree():
			occupied = occupied.merge(plate.get_global_rect())
	return occupied


func _layout_field() -> void:
	_field_header = _header_bounds()
	var bounds: Rect2 = _field_header
	var hud: Control = get_parent_control()
	_field_safe = hud._field_safe
	var side: float = hud.size.x - margin_right
	var font: Font = _label.get_theme_font(&"font")
	var points: int = 22 if _mobile else 19
	var advance: float = ceilf(font.get_string_size(_current_text, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x)
	var room: float = side - bounds.end.x - 14.0
	var width: float = maxf(160.0, advance + 82.0)
	if _mobile:
		# Give the left shoulder to short-lived rewards. The lower right is
		# reachable by the firing thumb and contains both reload and dash.
		var edge: float = _field_safe.x + 19.0
		var limit: float = hud.size.x * 0.5 - 72.0 - edge - slide_distance
		width = minf(width, maxf(180.0, limit))
		_origin_top = maxf(margin_top, _field_safe.y + 12.0)
		if edge + width + slide_distance > bounds.position.x - 12.0:
			_origin_top = maxf(_origin_top, bounds.end.y + 16.0)
		# With a keeper on screen the space below the objective often belongs
		# to the secondary trigger. Reserve its live rectangle and entry slide.
		var pad: Control = hud._field_pad
		if is_instance_valid(pad) and pad.is_visible_in_tree():
			var trigger: Button = pad.button(&"fire_left")
			if is_instance_valid(trigger) and trigger.is_visible_in_tree():
				var rim := trigger.get_global_rect().grow(8.0)
				var sweep := Rect2(edge, _origin_top, width + slide_distance, card_height)
				if sweep.intersects(rim):
					if rim.end.x + sweep.size.x < hud.size.x * 0.5 - 12.0:
						edge = rim.end.x
					elif rim.end.y + card_height < hud.size.y * 0.65:
						_origin_top = rim.end.y
					else:
						edge = maxf(edge, rim.end.x)
						width = minf(width, maxf(180.0, hud.size.x - _field_safe.z - edge - slide_distance - 14.0))
		side = edge + width
	elif width > room:
		_origin_top = maxf(margin_top, bounds.end.y + 14.0)
		width = minf(width, maxf(180.0, side - 66.0))
	_label.add_theme_font_size_override(&"font_size", points)
	_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if width < advance + 82.0 else TextServer.AUTOWRAP_OFF
	custom_minimum_size = Vector2(width, card_height)
	_field_right = hud.size.x - side
	offset_right = -_field_right
	offset_left = -_field_right - width
	offset_top = _origin_top
	offset_bottom = _origin_top + card_height


func _apply_slide() -> void:
	var width := offset_right - offset_left
	var right: float = _field_right if _field and is_instance_valid(_title) else margin_right
	offset_right = -right + _slide
	offset_left = offset_right - width
