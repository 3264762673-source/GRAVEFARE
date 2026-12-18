extends Control

## Game-owned presentation and gesture state; the SDK owns finger assignment.
signal changed(region: Control)
signal cancellation_requested

enum Kind { MOVEMENT, LOOK, JUMP, RUN, ACTION }

@export var kind: Kind = Kind.MOVEMENT
@export var action: StringName
@export var icon: Texture2D
@export var normal_style: StyleBox
@export var pressed_style: StyleBox

var controls: PlayerControls
var finger := -1
var value := Vector2.ZERO
var _previous_position := Vector2.ZERO

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS
	focus_mode = Control.FOCUS_NONE
	tree_exiting.connect(func() -> void:
		if finger != -1: cancellation_requested.emit())
	visibility_changed.connect(func() -> void:
		if not is_visible_in_tree() and finger != -1: cancellation_requested.emit())

func _gui_input(event: InputEvent) -> void:
	if not is_instance_valid(controls): return
	if event is InputEventScreenTouch:
		if event.pressed:
			if finger != -1 or not controls.claim_touch(self, event): return
			finger = event.index
			_previous_position = event.position
			if kind == Kind.MOVEMENT: _move(event.position)
			else: changed.emit(self)
		elif event.index == finger and controls.owns_touch(self, finger):
			controls.claim_touch(self, event)
			reset_local()
			changed.emit(self)
		else: return
		queue_redraw()
		accept_event()
	elif event is InputEventScreenDrag and controls.owns_touch(self, event.index):
		if kind == Kind.MOVEMENT: _move(event.position)
		elif kind == Kind.LOOK:
			var delta := get_global_transform().basis_xform(event.position - _previous_position)
			controls.add_virtual_look(delta * controls.config.mouse_sensitivity)
		_previous_position = event.position
		accept_event()

func _move(point: Vector2) -> void:
	value = ((point - size * 0.5) / (minf(size.x, size.y) * 0.36)).limit_length()
	queue_redraw()
	changed.emit(self)

func reset_local() -> void:
	# Cancellation callbacks must only clear local state, never synthesize RELEASED.
	finger = -1
	value = Vector2.ZERO
	queue_redraw()

func _draw() -> void:
	if kind == Kind.LOOK: return
	var style := pressed_style if finger != -1 else normal_style
	if style != null: draw_style_box(style, Rect2(Vector2.ZERO, size))
	if kind == Kind.MOVEMENT:
		var radius := minf(size.x, size.y) * 0.36
		draw_arc(size * 0.5, radius, 0.0, TAU, 48, Color(0.4, 0.86, 0.94, 0.3), 1.0, true)
		draw_circle(size * 0.5 + value * radius * 0.8, radius * 0.3, Color("8debf5"))
	elif icon != null:
		draw_texture_rect(icon, Rect2(size * 0.25, size * 0.5), false)
