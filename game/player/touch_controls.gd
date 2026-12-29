extends Control
## Touch layer (design.md 镜头与操作, mobile-and-desktop.md): left half floating stick steers,
## right half drag looks (screen_relative), right-hand button cluster:
## fire (large), aim, reload, melee, kick, jump, weapon swap, overclock (top), pause (top-right
## corner, clear of the platform menu at the top-left). The interact button appears only while an
## interactable is in reach. Buttons stay clear of the bottom-centre portrait; in chapter 2 the
## cluster sits above the status bar. Easy fire: auto-fires while the crosshair is on an enemy.
## Writes the same PlayerIntent as the keyboard layer; takes input ownership on first touch and
## each finger is owned by exactly one zone (index-tracked, released on lift or cancel).

signal pause_requested()
signal safe_frame_changed()
var _last_frame_size := Vector2.ZERO
var _frame_check: Timer

@export var look_sensitivity: float = 0.006
@export_range(0.1, 1.0) var look_micro_gain: float = 0.72
@export var look_full_gain_pixels: float = 12.0
@export var stick_radius: float = 90.0
@export_range(0.0, 0.3) var stick_deadzone: float = 0.08
## Force visible on desktop (for layout checks).
@export var force_visible: bool = false
## Presentation gate owned by GameRoot. Layout refreshes must not undo a menu's hidden state.
@export var menu_hidden: bool = false
## Auto-fire while the crosshair rests on an enemy (settings: easy fire).
@export var easy_fire: bool = false
## Chapter 1: how far the cluster sits above the bottom edge. Clears the bottom-right weapon
## list, the readout strip and the badge (HUD v2).
@export var floating_lift: float = 140.0
## D43-MOBILE: a notch/cutout inset (left, top, right, bottom, in viewport units) for layout
## checks. Vector4.ZERO means "read DisplayServer.get_display_safe_area()"; a non-zero value
## overrides it so the 844x390 notched-phone layout can be verified on desktop.
@export var safe_insets_override: Vector4 = Vector4.ZERO:
	set(value):
		safe_insets_override = value
		if is_node_ready():
			_check_safe_frame.call_deferred()
## Show the left-thumb stick's resting ring before the first touch (touch affordance).
@export var resting_stick: bool = true

const UiKit = preload("res://ui/ui_kit.gd")
const CircleButton = preload("res://game/hud/circle_touch_button.gd")
const DefenceIcons = preload("res://game/v2/combat/defence_icons.gd")
## V2 defence buttons (docs/design_v2.md §16.1) take the kick and jump slots while
## player.defence_enabled: block (hold) replaces kick, dodge replaces jump.
const DEFENCE_SLOTS := {&"block": &"kick", &"dodge": &"jump"}
const DEFENCE_LABELS := {&"block": "Block", &"dodge": "Dodge"}
## Mobile tiers (plan.md D-18): fire > five core actions > overclock/swap > pause. Sizes are
## viewport units; the 1280x720 design canvas maps 96 u to ~52 pt on a 844x390 phone, above
## Android's 48 dp / iOS 44 pt minimum.
const MOBILE_FIRE_SIZE: float = 156.0
const MOBILE_SECONDARY_SIZE: float = 108.0
const MOBILE_SMALL_SIZE: float = 96.0
const MOBILE_PAUSE_SIZE: float = 80.0
## Neighbouring grid circles share this centre distance in both axes.
const MOBILE_CENTER_SPACING: float = 140.0
## Button layout: action -> [centre offset from the bottom-right corner, size, icon, label].
const LAYOUT := {
	&"fire": [Vector2(-105, -135), 130.0, "fire", "Fire"],
	&"aim": [Vector2(-258, -128), 84.0, "aim", "Aim"],
	&"melee": [Vector2(-268, -238), 84.0, "wpn_axe", "Melee"],
	&"kick": [Vector2(-160, -290), 80.0, "kick", "Kick"],
	&"reload": [Vector2(-64, -290), 80.0, "reload", "Reload"],
	&"jump": [Vector2(-64, -390), 80.0, "jump", "Jump"],
	&"swap": [Vector2(-160, -390), 80.0, "swap", "Swap"],
	&"overclock": [Vector2(-264, -354), 92.0, "bolt", "Berserk"],
	&"interact": [Vector2(-374, -204), 92.0, "hand", "Use"],
}
## Mobile landscape layout (844x390 and similar): a regular 3x3 thumb grid.
## Columns (from the right): fire/jump/swap, aim/reload/overclock, melee/kick/interact.
## Rows (from the bottom): fire/aim/melee, jump/reload/kick, swap/overclock/interact.
const MOBILE_LAYOUT := {
	&"fire": [Vector2(-100, -240), MOBILE_FIRE_SIZE, "fire", "Fire"],
	&"aim": [Vector2(-240, -240), MOBILE_SECONDARY_SIZE, "aim", "Aim"],
	&"melee": [Vector2(-380, -240), MOBILE_SECONDARY_SIZE, "wpn_axe", "Melee"],
	&"kick": [Vector2(-380, -380), MOBILE_SECONDARY_SIZE, "kick", "Kick"],
	&"reload": [Vector2(-240, -380), MOBILE_SECONDARY_SIZE, "reload", "Reload"],
	&"jump": [Vector2(-100, -380), MOBILE_SECONDARY_SIZE, "jump", "Jump"],
	&"swap": [Vector2(-100, -520), MOBILE_SMALL_SIZE, "swap", "Swap"],
	&"overclock": [Vector2(-240, -520), MOBILE_SMALL_SIZE, "bolt", "Berserk"],
	&"interact": [Vector2(-380, -520), MOBILE_SMALL_SIZE, "hand", "Use"],
}
## D43-MOBILE V2 dual-thumb cluster: two rows in the right thumb's reach, lifted above the V2
## HUD's bottom-right weapon list (its top edge is ~278 u above the bottom edge). Block/dodge
## replace jump/kick and there is no overclock in V2 (player.overclock_enabled is false), so the
## dead overclock button is hidden and the free slot keeps interact in reach. Row 1 (lower):
## fire, aim, melee, swap. Row 2 (upper): reload, block, dodge, interact. The left thumb keeps
## the floating direction stick; the right half drags to look.
const V2_TOUCH_LAYOUT := {
	&"fire": [Vector2(-150, -390), 152.0, "fire", "Fire"],
	&"aim": [Vector2(-305, -400), 104.0, "aim", "Aim"],
	&"melee": [Vector2(-450, -390), 104.0, "wpn_axe", "Melee"],
	&"swap": [Vector2(-580, -375), MOBILE_SMALL_SIZE, "swap", "Swap"],
	&"reload": [Vector2(-155, -550), MOBILE_SMALL_SIZE, "reload", "Reload"],
	&"block": [Vector2(-300, -550), MOBILE_SMALL_SIZE, "kick", "Block"],
	&"dodge": [Vector2(-440, -545), MOBILE_SMALL_SIZE, "jump", "Dodge"],
	&"interact": [Vector2(-575, -530), MOBILE_SMALL_SIZE, "hand", "Use"],
	&"overclock": [Vector2(-240, -660), 84.0, "bolt", "Berserk"],
	&"kick": [Vector2(-380, -380), MOBILE_SECONDARY_SIZE, "kick", "Kick"],
	&"jump": [Vector2(-100, -380), MOBILE_SECONDARY_SIZE, "jump", "Jump"],
}

var player: Node
var _stick_index: int = -1
var _stick_origin: Vector2 = Vector2.ZERO
var _stick_vec: Vector2 = Vector2.ZERO
var _look_index: int = -1
var _buttons: Dictionary = {}
var _pause_button: Button
var _stick_base: Control
var _bar_lift: float = 0.0
var _easy_firing: bool = false
var _stick_block: Rect2 = Rect2()
var _safe: Vector4 = Vector4.ZERO
var _shown_defence: bool = false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = UiKit.theme()
	var enabled := _touch_enabled()
	visible = enabled and not is_portrait()
	for action in LAYOUT:
		_add_button(action)
	for action in DEFENCE_SLOTS:
		_add_button(action)
	_pause_button = CircleButton.new()
	_pause_button.name = "PauseButton"
	_pause_button.focus_mode = Control.FOCUS_NONE
	_pause_button.call(&"setup", "pause", "", MOBILE_PAUSE_SIZE, 28.0, 0, false, false)
	_pause_button.pressed.connect(func() -> void: pause_requested.emit())
	add_child(_pause_button)
	_pause_button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_pause_button.offset_left = -100
	_pause_button.offset_right = -20
	_pause_button.offset_top = 70
	_pause_button.offset_bottom = 150
	_stick_base = Control.new()
	_stick_base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stick_base.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_stick_base.visible = resting_stick and _touch_enabled()
	_stick_base.draw.connect(_draw_stick)
	add_child(_stick_base)
	GameState.chapter_changed.connect(func(_c: int) -> void: refresh_layout())
	get_viewport().size_changed.connect(_check_safe_frame, CONNECT_DEFERRED)
	# Native cutouts may change without a resize, even while settings pauses the game.
	if OS.has_feature("mobile") or DisplayServer.is_touchscreen_available():
		_frame_check = Timer.new()
		_frame_check.process_mode = Node.PROCESS_MODE_ALWAYS
		_frame_check.ignore_time_scale = true
		_frame_check.wait_time = 0.20
		_frame_check.timeout.connect(_check_safe_frame)
		add_child(_frame_check)
		_frame_check.start()
	refresh_layout()
	refresh_layout.call_deferred()


func _add_button(action: StringName) -> void:
	var spec: Array = _spec(action, true)
	var button := CircleButton.new()
	button.name = String(action).capitalize() + "Button"
	button.focus_mode = Control.FOCUS_NONE
	button.call(&"setup", String(spec[2]), _button_label(action, spec),
		float(spec[1]), _icon_px(float(spec[1])), _font_px(float(spec[1])),
		action in [&"fire", &"fire_left"], action == &"overclock" or action == &"swap")
	button.button_down.connect(_on_button.bind(action, true))
	button.button_up.connect(_on_button.bind(action, false))
	add_child(button)
	_buttons[action] = button


## Layout table for the current mode: V2 missions use their own lifted dual-thumb cluster.
func _layout_table(mobile: bool) -> Dictionary:
	if _defence_mode():
		return V2_TOUCH_LAYOUT
	return MOBILE_LAYOUT if mobile else LAYOUT


## Layout spec of `action`; classic block/dodge borrow the kick/jump slot, V2 gives them their
## own slot. The defence buttons keep their own icon/label.
func _spec(action: StringName, mobile: bool) -> Array:
	var table := _layout_table(mobile)
	var source: StringName = action
	if not table.has(source):
		source = DEFENCE_SLOTS.get(action, action)
		table = MOBILE_LAYOUT if mobile else LAYOUT
	if not table.has(source):
		source = action
	var spec: Array = (table[source] as Array).duplicate()
	if DEFENCE_SLOTS.has(action):
		spec[2] = "kick" if action == &"block" else "jump"
		spec[3] = DEFENCE_LABELS[action]
	return spec


func _button_label(action: StringName, spec: Array) -> String:
	if DEFENCE_SLOTS.has(action):
		return GameText.text("v2.defence.touch_%s" % action, String(spec[3]), {})
	return GameText.text("touch.%s" % action, String(spec[3]), {})


func _defence_mode() -> bool:
	return player != null and bool(player.get(&"defence_enabled"))


## Show block/dodge (V2) or kick/jump (classic) for the player's current mode. V2 missions also
## disable overclock (player.overclock_enabled = false), so its dead button is hidden there.
func _apply_defence_visibility() -> void:
	var defence := _defence_mode()
	for action in DEFENCE_SLOTS:
		var own: Button = _buttons.get(action, null)
		var classic: Button = _buttons.get(DEFENCE_SLOTS[action], null)
		if own != null:
			own.visible = defence
		if classic != null:
			classic.visible = not defence
	var overclock: Button = _buttons.get(&"overclock", null)
	if overclock != null:
		overclock.visible = not defence


## Re-anchor the cluster: in chapter 2 everything moves above the status bar.
func refresh_layout() -> void:
	var theme_res: Resource = GameState.chapter_theme
	var enabled := _touch_enabled()
	var portrait := is_portrait()
	visible = enabled and not portrait and not menu_hidden
	var mobile := _is_mobile_view()
	var insets := _compute_safe_insets()
	var extent := get_viewport_rect().size
	var changed := _safe != insets or extent != _last_frame_size
	_safe = insets
	_last_frame_size = extent
	if changed:
		safe_frame_changed.emit()
	_bar_lift = float(UiKit.token("c2_bar_height")) if theme_res != null and int(theme_res.get("hud_layout")) == 1 else floating_lift
	var accent: Color = theme_res.get("hud_accent_color") if theme_res != null else UiKit.token("accent")
	# The classic 16:9 desktop arc sits above the readout/weapon strip. V2 has its own HUD and
	# its dual-thumb cluster is already lifted by V2_TOUCH_LAYOUT; adding the classic lift there
	# would push the cluster into the pause button.
	var lift: float = _bar_lift if not mobile and not _defence_mode() else 0.0
	for action in _buttons:
		var spec: Array = _spec(action, mobile)
		var b: Button = _buttons[action]
		var center: Vector2 = spec[0]
		var size: float = spec[1]
		_apply_button_visual(action, spec, mobile, accent)
		b.anchor_left = 1.0
		b.anchor_right = 1.0
		b.anchor_top = 1.0
		b.anchor_bottom = 1.0
		b.offset_left = center.x - size * 0.5 - _safe.z
		b.offset_right = center.x + size * 0.5 - _safe.z
		b.offset_top = center.y - size * 0.5 - lift - _safe.w
		b.offset_bottom = center.y + size * 0.5 - lift - _safe.w
	_apply_defence_visibility()
	_layout_pause(mobile, accent)
	_stick_base.visible = visible and resting_stick
	_stick_base.queue_redraw()
	var hud := get_parent().get_node_or_null("Hud") if get_parent() != null else null
	if hud != null and hud.has_method(&"apply_touch_mode"):
		hud.call(&"apply_touch_mode", enabled, mobile, _safe)
		if hud.has_method(&"touch_stick_block_rect"):
			_stick_block = hud.call(&"touch_stick_block_rect") as Rect2


func _apply_button_visual(action: StringName, spec: Array, mobile: bool, accent: Color) -> void:
	var button: Button = _buttons.get(action, null)
	if button == null:
		return
	var size: float = spec[1]
	button.call(&"setup", String(spec[2]), _button_label(action, spec),
		size, _icon_px(size), _font_px(size), action in [&"fire", &"fire_left"],
		action == &"overclock" or action == &"swap")
	if DEFENCE_SLOTS.has(action):
		button.set(&"icon_texture", DefenceIcons.texture("shield" if action == &"block" else "dodge", int(round(_icon_px(size)))))
		button.queue_redraw()
	button.call(&"set_accent", accent)


func _icon_px(size: float) -> float:
	return roundf(size * 0.40)


func _font_px(size: float) -> int:
	return maxi(14, mini(30, roundi(size * 0.19)))


func _layout_pause(mobile: bool, accent: Color) -> void:
	if _pause_button == null:
		return
	_pause_button.call(&"set_accent", accent)
	_pause_button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	if mobile:
		_pause_button.call(&"setup", "pause", "", MOBILE_PAUSE_SIZE, 28.0, 0, false, false)
		_pause_button.custom_minimum_size = Vector2(MOBILE_PAUSE_SIZE, MOBILE_PAUSE_SIZE)
		_pause_button.offset_left = -12.0 - MOBILE_PAUSE_SIZE - _safe.z
		_pause_button.offset_right = -12.0 - _safe.z
		_pause_button.offset_top = 72.0 + _safe.y
		_pause_button.offset_bottom = 72.0 + MOBILE_PAUSE_SIZE + _safe.y
	else:
		_pause_button.call(&"setup", "pause", "", 80.0, 30.0, 0, false, false)
		_pause_button.custom_minimum_size = Vector2(80.0, 80.0)
		_pause_button.offset_left = -100.0 - _safe.z
		_pause_button.offset_right = -12.0 - _safe.z
		_pause_button.offset_top = 70.0 + _safe.y
		_pause_button.offset_bottom = 150.0 + _safe.y


func _is_mobile_view() -> bool:
	# Use the physical window first. Project stretch can keep the logical viewport at 1280x720
	# while a phone or embedded surface is actually 844x390, which would otherwise select the
	# desktop touch arc on a mobile landscape display.
	var rect: Vector2 = Vector2(get_window().size)
	if rect.x <= 0.0 or rect.y <= 0.0:
		rect = get_viewport_rect().size
	return rect.x / maxf(rect.y, 1.0) >= 1.9


func is_portrait() -> bool:
	# Only field input requires landscape. Menus can reflow in either orientation.
	var rect: Vector2i = get_window().size
	return rect.x < rect.y


## Touch capability. `is_touchscreen_available()` can be false on a Web build opened on a phone
## (the browser has not exposed the touch device yet), while `OS.has_feature("mobile")` is true;
## either way the touch layer must appear. force_visible is the desktop checks' override.
func _touch_enabled() -> bool:
	return force_visible or DisplayServer.is_touchscreen_available() or OS.has_feature("mobile")


func is_mobile_layout() -> bool:
	return _is_mobile_view()


func safe_insets() -> Vector4:
	return _safe


func stick_block_rect() -> Rect2:
	return _stick_block


func _compute_safe_insets() -> Vector4:
	if safe_insets_override != Vector4.ZERO:
		return safe_insets_override
	# The HTML host places its canvas inside the CSS safe rectangle.
	if OS.has_feature("web") or not (OS.has_feature("mobile") or DisplayServer.is_touchscreen_available()):
		return Vector4.ZERO
	var win := get_window()
	var area := DisplayServer.get_display_safe_area()
	return _logical_edges(Rect2(Vector2(win.position), Vector2(win.size)), Rect2(area), get_viewport_rect().size)


static func _logical_edges(window: Rect2, usable: Rect2, canvas: Vector2) -> Vector4:
	if not window.has_area() or not usable.has_area() or canvas.x <= 0 or canvas.y <= 0:
		return Vector4.ZERO
	var density := minf(window.size.x / canvas.x, window.size.y / canvas.y)
	var frame := Rect2(window.get_center() - canvas * density * 0.5, canvas * density)
	var clipped := frame.intersection(usable)
	# Some systems report the previous orientation for one surface change.
	if clipped.size.x < frame.size.x * 0.55 or clipped.size.y < frame.size.y * 0.55:
		return Vector4.ZERO
	var start := ((clipped.position - frame.position) / density - Vector2.ONE * 0.01).ceil()
	var end := ((frame.end - clipped.end) / density - Vector2.ONE * 0.01).ceil()
	return Vector4(start.x, start.y, end.x, end.y).max(Vector4.ZERO)


func _check_safe_frame() -> void:
	if is_inside_tree() and (_last_frame_size != get_viewport_rect().size or _safe != _compute_safe_insets()):
		refresh_layout()


func interface_scale() -> float:
	var settings: Node = get_node_or_null("../../GameSettings")
	return float(settings.ui_scale) if settings != null else 1.0


func button(action: StringName) -> Button:
	return _buttons.get(action, null)


func pause_button() -> Button:
	return _pause_button


func mobile_center_spacing() -> float:
	return MOBILE_CENTER_SPACING


func button_tier(action: StringName) -> int:
	if action == &"fire":
		return 3
	if action in [&"aim", &"reload", &"melee", &"kick", &"jump", &"block", &"dodge"]:
		return 2
	if action in [&"overclock", &"swap", &"interact"]:
		return 1
	return 0


func _take_control() -> void:
	if player != null and player.get("input_owner") != &"touch":
		player.call(&"set_input_owner", &"touch")


func _on_button(action: StringName, pressed: bool) -> void:
	if player == null:
		return
	_take_control()
	var intent: Object = player.get("intent")
	match action:
		&"fire":
			intent.set(&"fire", pressed)
			if pressed:
				intent.set(&"fire_pressed", true)
		&"aim":
			intent.set(&"aim", pressed)
		&"melee":
			if pressed:
				intent.set(&"melee", true)
		&"kick":
			if pressed:
				intent.set(&"kick", true)
		&"reload":
			if pressed:
				intent.set(&"reload", true)
		&"jump":
			if pressed:
				intent.set(&"jump", true)
		&"swap":
			if pressed:
				intent.set(&"weapon_cycle", 1)
		&"overclock":
			if pressed:
				intent.set(&"overclock", true)
		&"interact":
			if pressed:
				intent.set(&"interact", true)
		&"block":
			intent.set(&"block", pressed and _defence_mode())
		&"dodge":
			if pressed and _defence_mode():
				intent.set(&"dodge", true)


func _input(event: InputEvent) -> void:
	if player == null or not visible:
		return
	if is_portrait():
		return
	var half := get_viewport_rect().size.x * 0.5
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		var point := _ui_point(touch.position)
		if touch.pressed:
			if _over_button(point):
				return
			if point.x < half and _stick_index < 0:
				if _stick_block.has_area() and _stick_block.has_point(point):
					return
				_stick_index = touch.index
				_stick_origin = point
				_stick_base.visible = true
				_stick_base.queue_redraw()
				_take_control()
			elif point.x >= half and _look_index < 0:
				_look_index = touch.index
				_take_control()
		else:
			_release_finger(touch.index)
	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		if drag.index == _stick_index:
			_stick_vec = ((_ui_point(drag.position) - _stick_origin) / stick_radius).limit_length(1.0)
			_stick_base.queue_redraw()
		elif drag.index == _look_index:
			var intent: Object = player.get("intent")
			var pixels := drag.screen_relative
			var gain := lerpf(look_micro_gain, 1.0, clampf(pixels.length() / maxf(look_full_gain_pixels, 0.1), 0.0, 1.0))
			intent.set(&"look", Vector2(intent.get(&"look")) + pixels * look_sensitivity * gain)


func _ui_point(window_point: Vector2) -> Vector2:
	var xf := get_global_transform_with_canvas()
	return xf.affine_inverse() * window_point


func _notification(what: int) -> void:
	# Lifted fingers can be lost when the app goes to the background: release everything.
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_release_finger(_stick_index)
		_release_finger(_look_index)


func _release_finger(index: int) -> void:
	if index < 0:
		return
	if index == _stick_index:
		_stick_index = -1
		_stick_vec = Vector2.ZERO
		_stick_base.visible = resting_stick and visible
		_stick_base.queue_redraw()
	if index == _look_index:
		_look_index = -1


func _over_button(point: Vector2) -> bool:
	for b in _buttons.values():
		if (b as Control).visible and _circle_contains(b as Control, point):
			return true
	return _pause_button.visible and _circle_contains(_pause_button, point)


func _circle_contains(control: Control, point: Vector2) -> bool:
	if control == null or not control.visible:
		return false
	var radius: float = float(control.call(&"circle_radius")) if control.has_method(&"circle_radius") else minf(control.size.x, control.size.y) * 0.5
	return point.distance_to(control.get_global_rect().get_center()) <= radius


func _draw_stick() -> void:
	if _stick_index < 0:
		# Resting affordance: a faint ring in the left thumb's natural arc. It is only a
		# circle (no drawn icon) and vanishes under the live stick on the first touch.
		var rest := _resting_stick_center()
		_stick_base.draw_circle(rest, stick_radius * 0.62, Color(1, 1, 1, 0.045))
		_stick_base.draw_arc(rest, stick_radius * 0.62, 0, TAU, 48, Color(1, 1, 1, 0.18), 2.0, true)
		_stick_base.draw_circle(rest, 22.0, Color(1, 1, 1, 0.12))
		return
	_stick_base.draw_circle(_stick_origin, stick_radius, Color(1, 1, 1, 0.08))
	_stick_base.draw_arc(_stick_origin, stick_radius, 0, TAU, 48, Color(1, 1, 1, 0.35), 2.0, true)
	_stick_base.draw_circle(_stick_origin + _stick_vec * stick_radius, 34.0, Color(1, 1, 1, 0.45))


## Resting centre of the left stick: bottom-left, inside the safe area and clear of the HUD's
## bottom-centre portrait.
func _resting_stick_center() -> Vector2:
	var view := get_viewport_rect().size
	return Vector2(120.0 + _safe.x, view.y - 240.0 - _safe.w)


## Keep the thumb's physical displacement for drawing only.
func shaped_stick() -> Vector2:
	var magnitude := _stick_vec.length()
	if magnitude <= stick_deadzone or magnitude <= 0.0001:
		return Vector2.ZERO
	return _stick_vec / magnitude


func _physics_process(_delta: float) -> void:
	if player == null:
		return
	if _defence_mode() != _shown_defence:
		_shown_defence = _defence_mode()
		# Re-anchor as well as swap visibility: V2 uses its own lifted dual-thumb table, and
		# entering/leaving a V2 mission does not necessarily resize the viewport.
		refresh_layout()
	_update_action_feedback()
	var interact_button: Button = _buttons[&"interact"]
	var target: Node = player.call(&"interact_target") if player.has_method(&"interact_target") else null
	var has_target := target != null and String(target.call(&"interact_prompt")) != ""
	# Classic chapters keep the Doom-style "appears near a door" button. V2 keeps the slot on
	# screen (dimmed) so the dual-thumb scheme always shows every action: the creator's report
	# counted a missing interact button as a missing operation.
	if _defence_mode():
		interact_button.visible = true
		interact_button.call(&"set_dimmed", not has_target)
	else:
		interact_button.visible = has_target
	if player.get("input_owner") != &"touch":
		return
	var intent: Object = player.get("intent")
	var shaped := shaped_stick()
	intent.set(&"move", Vector2(shaped.x, -shaped.y))
	intent.set(&"sprint", false)
	if easy_fire:
		var on_enemy := _crosshair_on_enemy()
		var fire_held := (_buttons[&"fire"] as Button).button_pressed
		if on_enemy and not _easy_firing:
			intent.set(&"fire_pressed", true)
		_easy_firing = on_enemy
		intent.set(&"fire", fire_held or on_enemy)


## Presentation-only button states: melee/kick radial cooldowns and the overclock readiness dim.
func _update_action_feedback() -> void:
	var weapons: Node = player.get("weapons")
	if weapons == null:
		return
	var melee_button: Button = _buttons.get(&"melee", null)
	var kick_button: Button = _buttons.get(&"kick", null)
	var melee_left: float = float(weapons.get(&"swing_left")) if bool(weapons.get(&"swinging")) else 0.0
	var melee_data: Object = weapons.call(&"weapon_in_slot", 1) if weapons.has_method(&"weapon_in_slot") else null
	var melee_time: float = float(melee_data.get(&"swing_time")) if melee_data != null and melee_data.get(&"swing_time") != null else 0.55
	if melee_button != null:
		melee_button.call(&"set_cooldown", melee_left / maxf(melee_time, 0.01))
	var kick_data: Object = weapons.get(&"kick_data")
	var kick_time: float = float(kick_data.get(&"swing_time")) if kick_data != null and kick_data.get(&"swing_time") != null else 0.8
	var kick_left: float = float(weapons.get(&"kick_cooldown_left"))
	if kick_button != null:
		kick_button.call(&"set_cooldown", kick_left / maxf(kick_time, 0.01))
	var dodge_button: Button = _buttons.get(&"dodge", null)
	if dodge_button != null and player.has_method(&"dodge_cooldown_fraction"):
		dodge_button.call(&"set_cooldown", float(player.call(&"dodge_cooldown_fraction")))
	var overclock_button: Button = _buttons.get(&"overclock", null)
	if overclock_button != null:
		var balance: Object = player.get(&"balance")
		var maximum: float = float(balance.get(&"overclock_max")) if balance != null else 100.0
		var active: bool = player.has_method(&"overclock_active") and bool(player.call(&"overclock_active"))
		var ready_now: bool = active or float(player.get(&"overclock")) >= maximum
		overclock_button.call(&"set_dimmed", not ready_now)


## What the player sees under the crosshair (the same ray a shot uses): an enemy hitbox?
func _crosshair_on_enemy() -> bool:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return false
	var from := cam.global_position
	var query := PhysicsRayQueryParameters3D.create(from, from - cam.global_basis.z * 40.0, 1 | 8)
	query.collide_with_areas = true
	if player is CollisionObject3D:
		query.exclude = [(player as CollisionObject3D).get_rid()]
	var hit := cam.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return false
	var node := hit.collider as Node
	while node != null:
		if node.is_in_group(&"enemy"):
			return bool(node.call(&"is_alive"))
		node = node.get_parent()
	return false
