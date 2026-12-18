extends Control
## Hanging ID badge portrait (design.md HUD v2, target_01_hud_v2.png): lanyard, metal clip,
## white card with a chapter band and the existing portrait + damage overlay. The card is the
## overclock entry; it sways with movement, scaled by the camera feedback setting.
## Presentation only: it reads no gameplay state except the sway target handed in by the HUD.

signal activated()

@export var strap_color: Color = Color("#2f7fbf")
@export var band_color: Color = Color("#074b64")
@export var metal_color: Color = Color("#c9cfd6")
@export var band_text: String = "ROOT ACCESS"
## Maximum sway in degrees at full movement and full camera feedback strength.
@export var sway_degrees: float = 3.0
@export var sway_stiffness: float = 70.0
@export var sway_damping: float = 13.0
## Idle breathing and hit kick are multiplied by the HUD motion strength (camera feedback).
@export var idle_sway_degrees: float = 0.28
@export var breathe_scale: float = 0.004
@export var bump_stiffness: float = 95.0
@export var bump_damping: float = 14.0

var _card: PanelContainer
var _band: ColorRect
var _band_label: Label
var _band_accent: ColorRect
var _band_top: ColorRect
var _sway_target: float = 0.0
var _sway: float = 0.0
var _sway_velocity: float = 0.0
var _motion_strength: float = 1.0
var _card_base_position: Vector2 = Vector2.ZERO
var _bump: Vector2 = Vector2.ZERO
var _bump_velocity: Vector2 = Vector2.ZERO
var _idle_time: float = 0.0
var _hit_tint: float = 0.0
var _bounce_cooldown: float = 0.0
var _airborne: bool = false
var _vertical_speed: float = 0.0
var _sprinting: bool = false
var _action_kind: StringName = &""
var _action_left: float = 0.0
var _action_duration: float = 0.4
var _action_offset: Vector2 = Vector2.ZERO
var _locomotion_offset: Vector2 = Vector2.ZERO
var _action_rotation: float = 0.0
var _action_scale: Vector2 = Vector2.ONE


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card = get_node_or_null("PortraitPanel") as PanelContainer
	if _card == null:
		_card = get_node_or_null("BarPortraitPanel") as PanelContainer
	if _card == null:
		_card = get_node_or_null("Card") as PanelContainer
	if _card != null:
		_band = _card.get_node_or_null("Body/Band") as ColorRect
		_band_accent = _card.get_node_or_null("Body/Band/BandAccent") as ColorRect
		_band_top = _card.get_node_or_null("Body/Band/BandTop") as ColorRect
		_band_label = _card.get_node_or_null("Body/Band/BadgeBandLabel") as Label
		if _band_label == null:
			_band_label = _card.get_node_or_null("Body/Band/BarBadgeBandLabel") as Label
		if _band_label == null:
			_band_label = _card.get_node_or_null("Body/Band/BandLabel") as Label
	if _card != null:
		_card.mouse_filter = Control.MOUSE_FILTER_STOP
		_card.focus_mode = Control.FOCUS_NONE
		_card.gui_input.connect(_on_card_input)
		_card_base_position = _card.position
	apply_palette(strap_color, band_color, band_text)


func _on_card_input(event: InputEvent) -> void:
	var tap := (event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed) \
		or (event is InputEventMouseButton and (event as InputEventMouseButton).pressed \
			and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT \
			and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED)
	if tap:
		activated.emit()


## Chapter palette (chapter 1 cyan-blue strap/teal band, chapter 2 red strap/amber band).
func apply_palette(new_strap: Color, new_band: Color, new_text: String) -> void:
	strap_color = new_strap
	band_color = new_band
	band_text = new_text
	if _band != null:
		_band.color = band_color
	if _band_accent != null:
		_band_accent.color = band_color.lightened(0.55)
	if _band_top != null:
		_band_top.color = Color(1, 1, 1, 0.22)
	if _band_label != null:
		_band_label.text = band_text
	queue_redraw()


## The HUD passes the desired sway angle in degrees (already scaled by camera strength).
func set_sway_target(degrees: float) -> void:
	_sway_target = clampf(degrees, -sway_degrees, sway_degrees)


func sway_angle_degrees() -> float:
	return rad_to_deg(_sway)


## 0 disables every positional/size effect; color flashes stay for readability.
func set_motion_strength(value: float) -> void:
	_motion_strength = clampf(value, 0.0, 1.0)


func motion_strength() -> float:
	return _motion_strength


## Short horizontal shove opposite a damage source plus a red card tint.
func play_hit(from_local_x: float) -> void:
	_hit_tint = 0.34
	if _motion_strength <= 0.0:
		return
	var direction := signf(from_local_x)
	if is_zero_approx(direction):
		direction = 1.0
	_bump_velocity.x -= direction * 34.0
	_bump_velocity.y += 8.0
	_sway_velocity += -direction * 0.35


## Kill / pickup hop. Cooldown keeps a kill streak from turning the badge into a pogo stick.
func play_bounce(strength: float = 5.0) -> void:
	if _bounce_cooldown > 0.0 or _motion_strength <= 0.0:
		return
	_bounce_cooldown = 0.16
	_bump_velocity.y = -strength * 9.0


func motion_offset() -> Vector2:
	return (_bump + _action_offset + _locomotion_offset) * _motion_strength


func action_kind() -> StringName:
	return _action_kind


func action_rotation_degrees() -> float:
	return rad_to_deg(_action_rotation) * _motion_strength


func action_scale() -> Vector2:
	return Vector2.ONE.lerp(_action_scale, _motion_strength)


## Continuous state from the real player body. No gameplay state is changed here.
func set_locomotion(airborne: bool, vertical_speed: float, sprinting: bool) -> void:
	_airborne = airborne
	_vertical_speed = vertical_speed
	_sprinting = sprinting


## A short named gesture layered over breathing and card sway.
func play_action(kind: StringName) -> void:
	_action_kind = kind
	_action_duration = 0.42
	match kind:
		&"land":
			_action_duration = 0.30
		&"empty":
			_action_duration = 0.52
		&"victory":
			_action_duration = 0.90
		&"fire":
			_action_duration = 0.16
	_action_left = _action_duration


func reset_action_motion() -> void:
	_airborne = false
	_vertical_speed = 0.0
	_sprinting = false
	_action_kind = &""
	_action_left = 0.0
	_action_offset = Vector2.ZERO
	_locomotion_offset = Vector2.ZERO
	_action_rotation = 0.0
	_action_scale = Vector2.ONE


func breath_scale() -> float:
	if _motion_strength <= 0.0:
		return 1.0
	return 1.0 + sin(_idle_time * 1.6) * breathe_scale * _motion_strength


func _process(delta: float) -> void:
	_idle_time += delta
	_bounce_cooldown = maxf(0.0, _bounce_cooldown - delta)
	_hit_tint = maxf(0.0, _hit_tint - delta)
	if _motion_strength <= 0.0:
		_sway = 0.0
		_sway_velocity = 0.0
		_bump = Vector2.ZERO
		_bump_velocity = Vector2.ZERO
		_action_offset = Vector2.ZERO
		_locomotion_offset = Vector2.ZERO
		_action_rotation = 0.0
		_action_scale = Vector2.ONE
		_action_left = 0.0
		_action_kind = &""
		rotation = 0.0
		scale = Vector2.ONE
		if _card != null:
			_card.position = _card_base_position
		_apply_tint()
		return
	var target := deg_to_rad(_sway_target)
	_sway_velocity += (target - _sway) * sway_stiffness * delta
	_sway_velocity *= maxf(0.0, 1.0 - sway_damping * delta)
	_sway += _sway_velocity * delta
	var idle_radians := deg_to_rad(idle_sway_degrees) * _motion_strength * sin(_idle_time * 0.7)
	_update_action_motion(delta)
	rotation = _sway + idle_radians + _action_rotation * _motion_strength
	_bump_velocity += (-_bump * bump_stiffness - _bump_velocity * bump_damping) * delta
	_bump += _bump_velocity * delta
	_bump.x = clampf(_bump.x, -4.0, 4.0)
	_bump.y = clampf(_bump.y, -7.0, 3.0)
	if _card != null:
		_card.position = _card_base_position + (_bump + _action_offset + _locomotion_offset) * _motion_strength
	var breath := breath_scale()
	scale = Vector2(breath, breath) * Vector2.ONE.lerp(_action_scale, _motion_strength)
	_apply_tint()


func _update_action_motion(delta: float) -> void:
	_action_left = maxf(0.0, _action_left - delta)
	_locomotion_offset = Vector2.ZERO
	_action_scale = Vector2.ONE
	if _airborne:
		_locomotion_offset.y = clampf(-_vertical_speed * 0.32, -3.5, 4.0)
		_action_scale.y = 1.0 + clampf(_vertical_speed / 240.0, -0.018, 0.025)
	elif _sprinting:
		_locomotion_offset = Vector2(sin(_idle_time * 10.0) * 0.8, -absf(sin(_idle_time * 10.0)) * 1.3)
	_action_offset = Vector2.ZERO
	_action_rotation = 0.0
	if _action_left <= 0.0:
		_action_kind = &""
		return
	var progress := clampf(1.0 - _action_left / maxf(_action_duration, 0.01), 0.0, 1.0)
	var envelope := sin(progress * PI)
	match _action_kind:
		&"jump":
			_action_offset.y = -3.0 * envelope
			_action_scale *= Vector2(1.0 - 0.012 * envelope, 1.0 + 0.022 * envelope)
		&"land":
			_action_offset.y = 5.0 * envelope
			_action_scale *= Vector2(1.0 + 0.022 * envelope, 1.0 - 0.032 * envelope)
		&"interact":
			_action_offset.x = 3.5 * envelope
			_action_rotation = -0.035 * envelope
			_action_scale = Vector2.ONE * (1.0 + 0.018 * envelope)
		&"empty":
			_action_offset.x = sin(progress * TAU * 3.0) * 2.0 * (1.0 - progress)
			_action_rotation = sin(progress * TAU * 3.0) * 0.025 * (1.0 - progress)
		&"victory":
			_action_offset.y = -4.0 * envelope
			_action_rotation = sin(progress * TAU) * 0.035 * envelope
			_action_scale = Vector2.ONE * (1.0 + 0.025 * envelope)
		&"reload":
			_action_offset.y = 2.0 * envelope
			_action_rotation = 0.025 * envelope
		&"fire":
			_action_offset.y = 1.5 * envelope
			_action_rotation = 0.012 * envelope


func _apply_tint() -> void:
	if _card == null:
		return
	var tint := clampf(_hit_tint / 0.34, 0.0, 1.0)
	_card.self_modulate = Color(1.0, 1.0 - 0.55 * tint, 1.0 - 0.55 * tint, 1.0)


func _draw() -> void:
	# Layered lanyard strap and metal clip above the card (the card itself starts at y=62).
	var w := size.x
	var cx := w * 0.5
	var strap_dark := strap_color.darkened(0.38)
	var strap_light := strap_color.lightened(0.22)
	var strap := PackedVector2Array([
		Vector2(cx - 7.0, 0.0), Vector2(cx + 7.0, 0.0),
		Vector2(cx + 9.0, 49.0), Vector2(cx - 9.0, 49.0),
	])
	draw_colored_polygon(strap, strap_dark)
	draw_line(Vector2(cx - 3.0, 2.0), Vector2(cx - 5.0, 47.0), strap_color, 6.0, true)
	draw_line(Vector2(cx + 3.0, 2.0), Vector2(cx + 5.0, 47.0), strap_light, 2.0, true)
	# Fold shadow where the strap enters the clip.
	draw_rect(Rect2(cx - 10.0, 44.0, 20.0, 3.0), Color(0, 0, 0, 0.35))
	# Metal clip: dark outline, brushed body, top highlight and a rivet.
	draw_rect(Rect2(cx - 14.0, 47.0, 28.0, 14.0), Color(0.16, 0.18, 0.2, 1))
	draw_rect(Rect2(cx - 12.0, 48.0, 24.0, 11.0), metal_color)
	draw_rect(Rect2(cx - 12.0, 48.0, 24.0, 2.0), metal_color.lightened(0.35))
	draw_rect(Rect2(cx - 12.0, 57.0, 24.0, 2.0), metal_color.darkened(0.35))
	draw_circle(Vector2(cx, 55.0), 2.1, metal_color.darkened(0.45))
	draw_rect(Rect2(cx - 4.0, 60.0, 8.0, 3.0), metal_color.darkened(0.25))
