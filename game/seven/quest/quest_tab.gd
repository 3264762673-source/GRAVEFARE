extends Button
## The objective still owns every word and progress bar. This is only its frame
## and hit area, above the two-thumb controls on the same canvas.

const Meter = preload("res://game/greyline/dials/meter.gd")
const GOLD := Color("ffd491")
const TEAL := Color("86e7f4")
const ENAMEL := Color("142b36")
const DIVIDER: float = 92.0
## The return servo and brass spring in FieldSound's release clip.
const BITE: float = 0.148
const REBOUND: float = 0.201

@export_range(0.2, 1.5, 0.05) var signal_seconds: float = 0.75
@export_range(0.6, 1.6, 0.05) var receipt_seconds: float = 1.0

var _game: Node
var _sound: Node
var _zone: Control
var _minimap: Control
var _finger: int = -1
var _origin: Vector2
var _cancelled: bool
var _numbers: RegEx = RegEx.create_from_string("[0-9]+")
var _instruction: String
var _sweep: float = 1.0
var _register: SceneTreeTimer
var _register_age: float:
	get:
		return receipt_seconds - _register.time_left if _register != null else -1.0


func _process(delta: float) -> void:
	_sweep = minf(1.0, _sweep + delta / signal_seconds)
	if _register != null and _register.time_left <= 0.0:
		_register = null
	if _sweep >= 1.0 and _register == null:
		set_process(false)
	queue_redraw()


func bind(hud: Control, zone: Control) -> void:
	theme = hud.theme
	texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_game = hud.get_node("../..")
	hud.get_node("../Hud").field_interrupted.connect(_clear_register)
	_zone = zone
	_zone.visibility_changed.connect(_align)
	_zone.item_rect_changed.connect(_align)
	hud.get_node("../../ObjectiveState").changed.connect(_on_objective_changed)
	GameText.language_changed.connect(_refresh)
	_refresh()
	hud.get_node("../../MenuLayer/PauseMenu").bind_quest(hud, self)


func _refresh() -> void:
	var title: Label = $Title
	title.text = GameText.text("quest.tab", "Map", {})
	var font: Font = title.get_theme_font("font")
	var px: int = 19
	while px > 17 and font.get_string_size(title.text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > DIVIDER - 20.0:
		px -= 1
	title.add_theme_font_size_override("font_size", px)
	accessibility_name = GameText.text("quest.title", "Mission map", {})


func set_field(on: bool) -> void:
	# This tab outlives the mission. Detach even on a direct chapter jump.
	if is_instance_valid(_sound):
		_sound.accent.disconnect(_on_accent)
	_sound = _game.level.get_node_or_null(^"FieldSound") if on else null
	_minimap = _game.level.get_node_or_null(^"Orders/HudLayer/Minimap") if on else null
	if _sound != null:
		_sound.accent.connect(_on_accent)
	_register = null
	disabled = not on
	_instruction = ""
	_sweep = 1.0
	_release()
	_align()


func _on_accent(cue: StringName, _pitch: float, _source: Vector3) -> void:
	# Only this cue confirms a completed finisher on the same target. Loud
	# overkills, prompts and the two staged blade contacts never close the die.
	if cue != &"release" or disabled or not is_visible_in_tree():
		return
	# Hit stop can change the time scale inside the release frame. A clock
	# independent of the simulation keeps the die in step with the sample.
	_register = get_tree().create_timer(receipt_seconds, false, false, true)
	set_process(true)
	queue_redraw()


func _clear_register() -> void:
	if _register != null:
		_register = null
		set_process(visible and _sweep < 1.0)
		queue_redraw()


func _quiet_register() -> bool:
	var settings: GameSettings = _game.settings
	return not settings.impact_detail or settings.camera_strength <= 0.0 or settings.flash_strength <= 0.0


func _on_objective_changed(_step: StringName, text: String) -> void:
	if disabled:
		return
	# A turn in the foundry can change the instruction within a step. Counts,
	# valve percentages and a new nearest target must not keep relighting it.
	var instruction: String = _numbers.sub(text, "", true)
	if instruction == _instruction:
		return
	_instruction = instruction
	if not instruction.is_empty() and _sweep >= 1.0:
		_sweep = 0.0
		set_process(visible)


func _align() -> void:
	visible = not disabled and _zone.is_visible_in_tree()
	set_process_input(visible)
	set_process(visible and (_sweep < 1.0 or _register != null))
	if not visible:
		_register = null
		# Stop a running cue on pause. Keep a new one received behind a cut
		# at its first frame for the return to the field.
		if _sweep > 0.0:
			_sweep = 1.0
		_release()
		return
	position = _zone.global_position
	size = _zone.size


func _release() -> void:
	_finger = -1
	_cancelled = false
	queue_redraw()


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT]:
		_release()


func _input(event: InputEvent) -> void:
	# Claim the map finger before the free-look layer sees the contact.
	if is_instance_valid(_minimap) and _minimap.capture(event, self):
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_M:
		if is_visible_in_tree() and not disabled and not event.is_command_or_control_pressed() and not event.alt_pressed:
			get_viewport().set_input_as_handled()
			pressed.emit()
		return
	if event is InputEventScreenDrag and event.index == _finger:
		if _origin.distance_to(event.position) > 28.0:
			_cancelled = true
			queue_redraw()
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenTouch:
		var hit: bool = get_global_rect().grow_individual(0, 6, 0, 12).has_point(event.position)
		if event.pressed and not event.canceled and hit:
			if _finger < 0:
				_finger = event.index
				_origin = event.position
				queue_redraw()
			get_viewport().set_input_as_handled()
		elif _finger == event.index:
			var valid: bool = not _cancelled and _origin.distance_to(event.position) <= 28.0
			_release()
			get_viewport().set_input_as_handled()
			if hit and valid and not event.canceled:
				pressed.emit()


func _draw() -> void:
	# The two leaning vanes and clock hand repeat the station signals.
	var held: bool = (_finger >= 0 and not _cancelled) or button_pressed
	var divider: float = size.x - DIVIDER
	var glow: float = smoothstep(0.0, 0.1, _sweep) * (1.0 - smoothstep(0.2, 0.75, _sweep))
	var light: float = 1.0 if held else glow
	var mid: float = roundf(size.y * 0.5)
	var c := Vector2(32, mid)
	if _register != null and not held and _sweep >= 0.75:
		_draw_register(c)
	else:
		_draw_watch(c, light)
	if _sweep < 1.0:
		_draw_signal(divider)
	if held:
		draw_rect(Rect2(divider, 6, DIVIDER - 3, size.y - 12), Color(GOLD, 0.18))
	draw_line(
			Vector2(divider, mid - 13),
			Vector2(divider, mid + 13),
			Color(GOLD, 0.72),
			2.0
	)
	if is_instance_valid(_game) and not _game.hud.is_touch_mode():
		var key := Rect2(size.x - 19, mid - 11, 19, 22)
		draw_rect(key, Color("0c1e28ba"))
		draw_rect(key, TEAL, false, 1.3, true)
		draw_string($Title.get_theme_font("font"), key.position + Vector2(0, 17), "M",
				HORIZONTAL_ALIGNMENT_CENTER, key.size.x, 17, TEAL)
		return
	var point := Vector2(size.x - 9, mid + (3.0 if held else 0.0))
	draw_polyline(
			PackedVector2Array(
					[point + Vector2(-5, -4), point + Vector2(0, 2), point + Vector2(5, -4)]
			),
			TEAL,
			3.0,
			true
	)


func _draw_watch(c: Vector2, light: float) -> void:
	var tone: Color = Color("efdabe").lerp(Color.WHITE, light)
	Meter.emblem(self, 2, c, 41.0 + light * 3.0, tone)


func _draw_register(c: Vector2) -> void:
	# Same intact stub as the cab. The engraved 47 is the passenger manifest,
	# never a kill count. Only the end of the second chapter admits Seven.
	var quiet: bool = _quiet_register()
	if not quiet and _register_age < BITE:
		var grip: float = smoothstep(0.0, BITE, _register_age)
		_draw_watch(c, 0.0)
		for side: float in [-1.0, 1.0]:
			var jaw := Vector2(side * (17.0 - 7.0 * grip), 0.0)
			draw_line(c + jaw - Vector2(0, 9), c + jaw + Vector2(0, 9), GOLD, 4.0, true)
		return
	var recoil: float = 0.0
	var gleam: float = 0.0
	if not quiet:
		recoil = 3.0 * smoothstep(BITE, REBOUND, _register_age) * (1.0 - smoothstep(REBOUND, 0.3, _register_age))
		gleam = (1.0 - smoothstep(REBOUND, 0.38, _register_age)) * _game.settings.flash_strength
	var edge: Color = Color("c99b60") if quiet else GOLD.lerp(Color("fff7d8"), gleam)
	var cut := Color("081923")
	var at: Vector2 = c + Vector2(-4, roundf(-recoil * _game.settings.camera_strength))
	draw_set_transform(at)
	# Notched ticket, passenger silhouette on the unbroken short end.
	var shape := PackedVector2Array([
		Vector2(-23, -16), Vector2(23, -16), Vector2(23, -4), Vector2(20, 0),
		Vector2(23, 4), Vector2(23, 16), Vector2(-23, 16), Vector2(-23, 4),
		Vector2(-20, 0), Vector2(-23, -4),
	])
	draw_colored_polygon(shape, edge)
	draw_rect(Rect2(-21, -11, 11, 22), cut)
	draw_circle(Vector2(-15, -4), 3.1, edge, true, -1, true)
	draw_arc(Vector2(-15, 7), 2.7, PI, TAU, 10, edge, 3.7, true)
	# Bold die cuts stay legible at the phone's half-resolution canvas.
	draw_polyline(PackedVector2Array([Vector2(0, -10), Vector2(-6, 3), Vector2(6, 3)]), cut, 3.8, true)
	draw_line(Vector2(2, -5), Vector2(2, 10), cut, 3.8, true)
	draw_polyline(PackedVector2Array([Vector2(7, -8), Vector2(17, -8), Vector2(9, 10)]), cut, 4.0, true)
	draw_set_transform(Vector2.ZERO)


func _draw_signal(divider: float) -> void:
	# Carry the relay flash along the existing top seam, clear of the words.
	var head: float = lerpf(67.0, divider, smoothstep(0.0, 0.78, _sweep))
	var fade: float = 1.0 - smoothstep(0.55, 1.0, _sweep)
	draw_line(Vector2(67, 1), Vector2(head, 1), Color(GOLD, fade), 2.0)
	draw_line(Vector2(maxf(67, head - 42), 2), Vector2(head, 2), Color(TEAL, fade), 4.0)
