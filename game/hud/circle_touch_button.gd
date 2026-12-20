extends Button
## Circular mobile action button (plan.md D-18): circle visual + circular hit area, tiered size,
## chapter-colour line-art, pressed/cooldown/dimmed/disabled states. Draws everything itself so the
## native Button stylebox cannot leave square corners or square hit zones.

const TouchFace = preload("res://game/hud/visor/touch_face.gd")
const WeaponMark = preload("res://game/hud/visor/weapon_mark.gd")
const UiKit = preload("res://ui/ui_kit.gd")

const FIELD_PULSE_SECONDS := 0.16

var accent_color: Color = Color("#45e6fa")
var icon_texture: Texture2D
var label_text: String = ""
var icon_px: float = 40.0
var font_px: int = 18
var primary: bool = false
var emphasis: bool = false
var cooldown_ratio: float = 0.0
var dimmed: bool = false
var _pressed_visual: bool = false
var _disabled_cache: bool = false
var _hovered: bool = false
var _field_face: bool = false
var _field_icon_name: StringName = &""
var _preview: WeaponMark
var _field_status: StringName = &""
var _field_fill: float = 0.0
var _field_pulse: float = 0.0


func _ready() -> void:
	focus_mode = Control.FOCUS_NONE
	mouse_filter = Control.MOUSE_FILTER_STOP
	flat = true
	text = ""
	icon = null
	_disabled_cache = disabled
	var empty := StyleBoxEmpty.new()
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		add_theme_stylebox_override(state, empty)
	button_down.connect(_on_pressed_visual.bind(true))
	button_up.connect(_on_pressed_visual.bind(false))
	mouse_entered.connect(_on_hover.bind(true))
	mouse_exited.connect(_on_hover.bind(false))
	set_process(true)
	queue_redraw()


func setup(icon_name: String, new_label: String, size_px: float, new_icon_px: float,
		new_font_px: int, is_primary: bool = false, is_emphasis: bool = false) -> void:
	_field_icon_name = icon_name
	label_text = new_label
	accessibility_name = new_label
	icon_px = new_icon_px
	font_px = new_font_px
	primary = is_primary
	emphasis = is_emphasis
	icon_texture = UiKit.icon(icon_name, int(round(new_icon_px)), Color.WHITE)
	custom_minimum_size = Vector2(size_px, size_px)
	queue_redraw()


func set_accent(color: Color) -> void:
	accent_color = color
	queue_redraw()


## The field lesson shares the hit area and press logic with the campaign.
func set_field_face(enabled: bool, next_icon: String = "") -> void:
	_field_face = enabled
	texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS if enabled else TEXTURE_FILTER_PARENT_NODE
	_preview = null
	if enabled and not next_icon.is_empty():
		_preview = WeaponMark.new(next_icon)
	else:
		_field_status = &""
		_field_fill = 0.0
		_field_pulse = 0.0
	queue_redraw()


func set_field_status(status: StringName, progress: float = 0.0) -> void:
	var fill: float = clampf(progress, 0.0, 1.0)
	if not _field_face or (_field_status == status and is_equal_approx(_field_fill, fill)):
		return
	if _field_status != status and status in [&"execute", &"focused", &"low"]:
		_field_pulse = 1.0
	_field_status = status
	_field_fill = fill
	queue_redraw()


func set_cooldown(ratio: float) -> void:
	var next := clampf(ratio, 0.0, 1.0)
	if not is_equal_approx(next, cooldown_ratio):
		cooldown_ratio = next
		queue_redraw()


func set_dimmed(value: bool) -> void:
	if dimmed != value:
		dimmed = value
		queue_redraw()


func is_circle_button() -> bool:
	return true


func is_dimmed() -> bool:
	return dimmed


func circle_radius() -> float:
	return maxf(0.0, minf(size.x, size.y) * 0.5 - 2.0)


func visual_state() -> StringName:
	if disabled:
		return &"disabled"
	if _pressed_visual:
		return &"pressed"
	if cooldown_ratio > 0.001:
		return &"cooldown"
	if dimmed:
		return &"dimmed"
	return &"normal"


## Circular hit area: the square corners never take input.
func _has_point(point: Vector2) -> bool:
	return point.distance_to(size * 0.5) <= circle_radius() + 0.5


func _on_pressed_visual(value: bool) -> void:
	# A down/up pair may arrive between two renders. Keep a brief rim response
	# without extending the actual press or a held control's lifetime.
	if value and _field_face and not disabled:
		_field_pulse = 1.0
	_pressed_visual = value
	queue_redraw()


func _on_hover(value: bool) -> void:
	_hovered = value
	queue_redraw()


func _process(delta: float) -> void:
	if disabled != _disabled_cache:
		_disabled_cache = disabled
		queue_redraw()
	if _field_face and _field_pulse > 0.0:
		var step: float = minf(0.05, delta / maxf(Engine.time_scale, 0.001))
		_field_pulse = move_toward(_field_pulse, 0.0, step / FIELD_PULSE_SECONDS)
		# The held rim is already at maximum brightness until release.
		if not _pressed_visual or disabled:
			queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		queue_redraw()


func _draw() -> void:
	if size.x < 4.0 or size.y < 4.0:
		return
	var center := size * 0.5
	var radius := circle_radius()
	if radius <= 2.0:
		return
	if _field_face:
		_draw_field(center, radius)
		return
	var pressed := _pressed_visual and not disabled
	var alpha := 0.34 if disabled else (0.58 if dimmed else 1.0)
	var fill := Color(0.035, 0.05, 0.075, 0.82 * alpha)
	if primary:
		fill = fill.lerp(Color(accent_color, 0.34), 0.28)
	if pressed:
		fill = fill.lerp(Color(accent_color, 0.55), 0.34)
	elif _hovered and not disabled:
		fill = fill.lerp(Color(accent_color, 0.24), 0.18)
	var outline := Color("#7a7f84") if disabled else Color(accent_color, alpha)
	var width := 3.0 if primary else (2.2 if emphasis else 1.9)
	draw_circle(center, radius, fill, true, -1.0, true)
	draw_arc(center, radius - width * 0.5, 0.0, TAU, 64, outline, width, true)
	if primary or emphasis or pressed:
		var inner := radius - (8.0 if primary else 6.0)
		draw_arc(center, inner, 0.0, TAU, 64, Color(accent_color, (0.36 if primary else 0.24) * alpha), 1.2, true)
	if pressed:
		draw_circle(center, radius * 0.90, Color(accent_color, 0.12), true, -1.0, true)
	_draw_content(center, alpha)
	if cooldown_ratio > 0.001 and not disabled:
		_draw_cooldown(center, radius)
	if disabled:
		draw_circle(center, radius, Color(0, 0, 0, 0.18), true, -1.0, true)


func _draw_field(center: Vector2, radius: float) -> void:
	TouchFace.paint(self, center, radius)


func _draw_content(center: Vector2, alpha: float) -> void:
	var icon_alpha := alpha
	if dimmed and not disabled:
		icon_alpha *= 0.62
	if icon_texture != null:
		var icon_center := center
		if not label_text.is_empty():
			icon_center.y -= size.y * 0.09
		var rect := Rect2(icon_center - Vector2(icon_px, icon_px) * 0.5, Vector2(icon_px, icon_px))
		draw_texture_rect(icon_texture, rect, false, Color(1, 1, 1, icon_alpha))
	if label_text.is_empty():
		return
	var font: Font = UiKit.font("serif")
	var baseline := center.y + size.y * 0.29
	var color := Color(0.96, 0.97, 0.97, alpha)
	if dimmed and not disabled:
		color = Color(0.78, 0.80, 0.82, alpha * 0.72)
	draw_string(font, Vector2(0.0, baseline), label_text, HORIZONTAL_ALIGNMENT_CENTER,
		size.x, font_px, color)


func _draw_cooldown(center: Vector2, radius: float) -> void:
	var start := -PI * 0.5
	var end := start + TAU * cooldown_ratio
	var segments := maxi(10, int(ceil(48.0 * cooldown_ratio)))
	var points := PackedVector2Array([center])
	for i in range(segments + 1):
		var angle := lerpf(start, end, float(i) / float(segments))
		points.append(center + Vector2(cos(angle), sin(angle)) * radius)
	draw_colored_polygon(points, Color(0.0, 0.0, 0.0, 0.62))
	draw_arc(center, radius - 1.0, start, end, segments, Color(accent_color, 0.72), 2.0, true)


## ScreenTouch may be owned by a gameplay finger even after it leaves the circle.
func set_held_visual(held: bool) -> void:
	_on_pressed_visual(held)
