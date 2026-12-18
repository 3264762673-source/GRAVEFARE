extends Button
## Circular mobile action button (plan.md D-18): circle visual + circular hit area, tiered size,
## chapter-colour line-art, pressed/cooldown/dimmed/disabled states. Draws everything itself so the
## native Button stylebox cannot leave square corners or square hit zones.

const FIELD_TYPE = preload("res://game/greyline/dials/Engraved.tres")
const Dial = preload("res://game/greyline/dials/phone_dial.gd")
const UiKit = preload("res://ui/ui_kit.gd")

const FIELD_COOL := Color("79edff")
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
var _preview: Texture2D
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
		_preview = Dial.offer(next_icon)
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
	var pressed: bool = _pressed_visual and not disabled
	var muted: bool = disabled or dimmed or _field_status == &"idle"
	var face: int = Dial.Face.STEEL
	var pause_face: bool = _field_icon_name == &"pause"
	var ink: Color = Color("ceeff8")
	var label: Color = Color("fff9eb")
	if primary or _field_icon_name == &"wpn_axe":
		face = Dial.Face.BRASS if primary else Dial.Face.COPPER
		ink = Color("ffda95")
	elif _preview or _field_icon_name == &"hand":
		face = Dial.Face.CERAMIC
		ink = Color("8dedfe")
	match _field_status:
		&"execute":
			face = Dial.Face.HOT
			ink = Color("fff2cd")
		&"loading", &"focused":
			face = Dial.Face.CYAN
			ink = FIELD_COOL
		&"low":
			face = Dial.Face.ALERT
			ink = Color("ffbe79")
	if muted:
		face = Dial.Face.MUTED
		ink = Color("8297a3") if disabled else Color("a5bac3")
		label = ink
	var offset: float = radius * 0.030 if pressed else 0.0
	var opacity: float = 0.77 if disabled else 0.95
	if _field_status == &"loading" or cooldown_ratio > 0.001:
		face = Dial.Face.MUTED
	Dial.stamp(self, face, center, radius * 2.0, Color(1, 1, 1, opacity))
	if not disabled:
		_draw_field_response(center, radius, ink)
	if pause_face:
		Dial.stamp(self, Dial.Glyph.PAUSE, center + Vector2(0, offset), radius * 0.84, Color.WHITE)
		return
	var stamp: Vector2 = center + Vector2(0, offset - radius * 0.295)
	var scale_factor: float = 0.93 if pressed else 1.0
	if _preview:
		_draw_field_offer(stamp, radius * scale_factor, ink, label)
	elif icon_texture:
		var glyph: int = Dial.Glyph.TRIGGER
		match _field_icon_name:
			&"wpn_axe":
				glyph = Dial.Glyph.SWING if primary else Dial.Glyph.STRIKE
			&"wpn_chainsaw":
				glyph = Dial.Glyph.FINISH
			&"jump":
				glyph = Dial.Glyph.DASH
			&"aim":
				glyph = Dial.Glyph.SCOPE
			&"hand":
				glyph = Dial.Glyph.USE
			&"reload":
				glyph = Dial.Glyph.RELOAD
			&"swap":
				glyph = Dial.Glyph.SWAP
		var extent: float = 0.74 if primary else 0.68
		Dial.stamp(self, glyph, stamp, extent * radius * scale_factor, ink)
	_draw_field_label(center, radius, offset, label)


# Physical viewport pixels, before the OS scales the window for its display.
func _target_pixels() -> Transform2D:
	return get_viewport_transform() * get_global_transform()


func _draw_field_offer(at: Vector2, radius: float, tint: Color, pen: Color) -> void:
	var center: Vector2 = at - Vector2(0.16 * radius, 0)
	var arrow: Vector2 = at + Vector2(0.54 * radius, 0)
	var aspect: float = _preview.get_size().aspect()
	var width: float = minf(radius * 1.14, radius * 0.66 * aspect)
	var extent: Vector2 = Vector2(width, width / aspect)
	# At phone size the two longest inlays taper below one pixel. Give
	# them more vertical room and a small gap before the painted chevron.
	# Keep that geometry when muted, with the original reduced contrast.
	if aspect > 3.4:
		var pixels: float = width * _target_pixels().x.length()
		var gain: float = 1.0 - smoothstep(34.0, 50.0, pixels)
		extent.y *= 1.0 + 0.35 * gain
		center.x -= radius * 0.04 * gain
		arrow.x += radius * 0.025 * gain
		if not disabled and not dimmed and _field_status != &"idle" and is_equal_approx(modulate.a, 1.0):
			pen = pen.lerp(Color(1.65, 1.53, 1.38, pen.a), gain)
	draw_texture_rect(_preview, Rect2(center - extent * 0.5, extent), false, pen)
	Dial.stamp(self, Dial.Glyph.DASH, arrow, radius * 0.33, tint)


func _draw_field_label(center: Vector2, radius: float, offset: float, tint: Color) -> void:
	var font: Font = FIELD_TYPE
	var px: int = 31 if primary else 24
	var chord: float = radius * 1.34
	var width: float = font.get_string_size(label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	while px > 14 and width > chord:
		px -= 1
		width = font.get_string_size(label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	# Position the start of each run on a physical pixel so a half-scale
	# letter is not filtered again when a notch shifts the control cluster.
	var wide: float = smoothstep(1.08, 1.38, width / radius)
	var baseline: float = radius * lerpf(0.53 if primary else 0.56, 0.46, wide)
	var start: Vector2 = center + Vector2(-width * 0.5, offset + baseline)
	var screen: Transform2D = _target_pixels()
	start = screen.affine_inverse() * (screen * start).round()
	draw_string(font, start, label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, tint)
	# On the smallest screens strengthen fine strokes without widening
	# the run into the bezel. A custom grip opacity always wins.
	if not disabled and not dimmed and _field_status != &"idle" and is_equal_approx(modulate.a, 1.0):
		var alpha: float = 0.60 * (1.0 - smoothstep(12.0, 18.0, px * screen.y.length()))
		if alpha > 0.0:
			draw_string(font, start, label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, Color(tint, alpha))


## Each tap exposes the artist's recessed switch. The pulse uses the same
## exposure when a touch starts and ends between two displayed frames.
func _draw_field_response(center: Vector2, radius: float, _tint: Color) -> void:
	if _field_status == &"loading" or cooldown_ratio > 0.001:
		var progress: float = _field_fill if _field_status == &"loading" else 1.0 - cooldown_ratio
		Dial.charge(self, center, radius, progress)
		return
	var strength: float = 1.0 if _pressed_visual else maxf(_field_pulse, 0.48 if _hovered else 0.0)
	if strength > 0.001:
		Dial.response(self, center, radius, primary or _field_icon_name == &"wpn_axe", strength)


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
