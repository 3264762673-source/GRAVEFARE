## Internal viewport-level input shield for SDK-owned notice dialogs.
## Mounts as an INTERNAL_MODE_BACK child on the notice Viewport so its _input()
## runs before game _input() handlers in reverse scene-tree order. Projects that
## set emulate_mouse_from_touch = false or consume InputEventScreenTouch in
## _input() therefore cannot swallow SDK notice taps or receive pointer
## pass-through behind full-screen modal notices.
extends Node

const SHIELD_NAME := &"GameWaveNoticeInputShield"

class Entry extends RefCounted:
	var owner_id: int
	var owner: WeakRef
	var layer: int
	var modal: bool
	var action: WeakRef
	var is_active: Callable
	var order: int

static var _shields: Dictionary = {}
static var _owner_viewports: Dictionary = {}
static var _next_order: int = 0
static var _mouse_mode_provider: Callable = Callable()

var _viewport_id: int = 0
var _entries: Dictionary = {}
var _touch_index: int = -1
var _touch_owner_id: int = 0
var _mouse_owner_id: int = 0
var _accept_owner_id: int = 0
var _suppress_emulated_mouse: bool = false
var _suppress_emulated_mouse_up: bool = false
var _suppress_emulated_touch: bool = false
var _suppress_emulated_touch_up: bool = false
var _mount_pending: bool = false


static func sync(viewport: Viewport, owner: Node, active: bool, layer: int,
		modal: bool, action: Button, is_active: Callable) -> void:
	if owner == null or not is_instance_valid(owner):
		return
	var owner_id := owner.get_instance_id()
	if not active or viewport == null or not is_instance_valid(viewport) \
			or action == null or not is_instance_valid(action) or not is_active.is_valid():
		_detach_owner(owner_id)
		return
	var viewport_id := viewport.get_instance_id()
	if _owner_viewports.has(owner_id) and int(_owner_viewports[owner_id]) != viewport_id:
		_detach_owner(owner_id)
	var shield := _ensure_shield(viewport, owner)
	if shield == null:
		return
	var entry: Entry = shield._entries.get(owner_id)
	var mode_changed := false
	if entry == null:
		entry = Entry.new()
		entry.owner_id = owner_id
		shield._entries[owner_id] = entry
	else:
		mode_changed = entry.layer != layer or entry.modal != modal or entry.action.get_ref() != action
	_next_order += 1
	entry.owner = weakref(owner)
	entry.layer = layer
	entry.modal = modal
	entry.action = weakref(action)
	entry.is_active = is_active
	entry.order = _next_order
	_owner_viewports[owner_id] = viewport_id
	if mode_changed or action.disabled:
		shield._clear_owner_press(owner_id)
	shield._refresh_active_state()


static func detach(owner: Variant) -> void:
	if owner == null or not is_instance_valid(owner) or not (owner is Node):
		return
	_detach_owner((owner as Node).get_instance_id())


static func _current_mouse_mode() -> int:
	return int(_mouse_mode_provider.call()) if _mouse_mode_provider.is_valid() else Input.mouse_mode


static func _detach_owner(owner_id: int) -> void:
	if not _owner_viewports.has(owner_id):
		return
	var viewport_id := int(_owner_viewports[owner_id])
	_owner_viewports.erase(owner_id)
	var ref: WeakRef = _shields.get(viewport_id)
	if ref == null:
		return
	var shield: Variant = ref.get_ref()
	if not is_instance_valid(shield):
		_shields.erase(viewport_id)
		return
	shield._entries.erase(owner_id)
	shield._refresh_active_state()


static func _ensure_shield(viewport: Viewport, owner: Node) -> Node:
	var viewport_id := viewport.get_instance_id()
	var existing_ref: WeakRef = _shields.get(viewport_id)
	var shield: Variant = existing_ref.get_ref() if existing_ref != null else null
	if not is_instance_valid(shield) or shield.is_queued_for_deletion():
		shield = new()
		shield.name = SHIELD_NAME
		shield.process_mode = Node.PROCESS_MODE_ALWAYS
		shield._viewport_id = viewport_id
		_shields[viewport_id] = weakref(shield)
	var defer_mount := _should_defer_mount(viewport, owner)
	if shield.get_parent() == null:
		if defer_mount:
			if not shield._mount_pending:
				shield._mount_pending = true
				_mount_deferred.call_deferred(weakref(viewport), weakref(shield))
		else:
			shield._mount_pending = false
			viewport.add_child(shield, false, Node.INTERNAL_MODE_BACK)
	elif shield.get_parent() == viewport and not defer_mount \
			and shield.get_index(true) != viewport.get_child_count(true) - 1:
		viewport.move_child(shield, -1)
	return shield


static func _should_defer_mount(viewport: Viewport, owner: Node) -> bool:
	if not viewport.is_node_ready():
		return true
	var node: Node = owner
	while node != null and node != viewport:
		if not node.is_node_ready():
			return true
		node = node.get_parent()
	return false


static func _mount_deferred(viewport_ref: WeakRef, shield_ref: WeakRef) -> void:
	var shield: Variant = shield_ref.get_ref()
	if not is_instance_valid(shield) or shield.is_queued_for_deletion():
		return
	shield._mount_pending = false
	var viewport: Variant = viewport_ref.get_ref()
	if not is_instance_valid(viewport) or not viewport.is_inside_tree() \
			or (shield._entries.is_empty() and not shield._has_pending_release_suppression()):
		if shield.get_parent() == null:
			shield._cleanup_registry()
			shield.free()
		return
	if shield.get_parent() == null:
		viewport.add_child(shield, false, Node.INTERNAL_MODE_BACK)
	elif shield.get_parent() == viewport \
			and shield.get_index(true) != viewport.get_child_count(true) - 1:
		viewport.move_child(shield, -1)
	shield._refresh_active_state()


func _ready() -> void:
	_refresh_active_state()


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT,
			NOTIFICATION_WM_WINDOW_FOCUS_OUT]:
		_clear_all_state()
		set_process_input(not _entries.is_empty())


func _exit_tree() -> void:
	_clear_all_state()
	_cleanup_registry()


func _cleanup_registry() -> void:
	for owner_id: int in _entries.keys():
		if _owner_viewports.get(owner_id, 0) == _viewport_id:
			_owner_viewports.erase(owner_id)
	_entries.clear()
	var ref: WeakRef = _shields.get(_viewport_id)
	if ref != null and ref.get_ref() == self:
		_shields.erase(_viewport_id)


func _has_pending_release_suppression() -> bool:
	return _suppress_emulated_mouse_up or _suppress_emulated_touch_up


func _promote_emulated_release_suppression() -> void:
	if _suppress_emulated_mouse:
		_suppress_emulated_mouse_up = true
		_suppress_emulated_mouse = false
	if _suppress_emulated_touch:
		_suppress_emulated_touch_up = true
		_suppress_emulated_touch = false


func _clear_press_state() -> void:
	_touch_index = -1
	_touch_owner_id = 0
	_mouse_owner_id = 0
	_accept_owner_id = 0


func _clear_all_state() -> void:
	_clear_press_state()
	_suppress_emulated_mouse = false
	_suppress_emulated_mouse_up = false
	_suppress_emulated_touch = false
	_suppress_emulated_touch_up = false


func _clear_owner_press(owner_id: int) -> void:
	if _touch_owner_id == owner_id:
		_touch_index = -1
		_touch_owner_id = 0
	if _mouse_owner_id == owner_id:
		_mouse_owner_id = 0
	if _accept_owner_id == owner_id:
		_accept_owner_id = 0


func _refresh_active_state() -> void:
	var top := _top_entry()
	if top == null:
		_promote_emulated_release_suppression()
		_clear_press_state()
	else:
		if _touch_owner_id != top.owner_id:
			_touch_index = -1
			_touch_owner_id = 0
		if _mouse_owner_id != top.owner_id:
			_mouse_owner_id = 0
		if _accept_owner_id != top.owner_id:
			_accept_owner_id = 0
	set_process_input(not _entries.is_empty() or _has_pending_release_suppression())


func _top_entry() -> Entry:
	var best: Entry = null
	var stale: Array[int] = []
	for owner_id: int in _entries.keys():
		var entry: Entry = _entries[owner_id]
		var owner: Variant = entry.owner.get_ref() if entry.owner != null else null
		var action: Variant = entry.action.get_ref() if entry.action != null else null
		if not is_instance_valid(owner) or not is_instance_valid(action) \
				or not (action is Button) or not entry.is_active.is_valid():
			stale.append(owner_id)
			continue
		if (owner as Node).is_queued_for_deletion() or (action as Node).is_queued_for_deletion():
			continue
		if not bool(entry.is_active.call()) or not (action as Button).is_visible_in_tree():
			continue
		if best == null or entry.layer > best.layer \
				or (entry.layer == best.layer and entry.modal and not best.modal) \
				or (entry.layer == best.layer and entry.modal == best.modal and entry.order > best.order):
			best = entry
	for owner_id: int in stale:
		_entries.erase(owner_id)
		if _owner_viewports.get(owner_id, 0) == _viewport_id:
			_owner_viewports.erase(owner_id)
	return best


static func _point_hits(control: Control, viewport_pos: Vector2) -> bool:
	if control == null or not is_instance_valid(control) or not control.is_visible_in_tree():
		return false
	var xform := control.get_global_transform_with_canvas()
	if absf(xform.determinant()) <= 0.00001:
		return false
	var local := xform.affine_inverse() * viewport_pos
	return Rect2(Vector2.ZERO, control.size).has_point(local)


func _activate(entry: Entry, action: Button) -> void:
	if not is_instance_valid(action) or action.disabled or not action.is_visible_in_tree():
		return
	if not entry.is_active.is_valid() or not bool(entry.is_active.call()):
		return
	action.pressed.emit()


func _input(event: InputEvent) -> void:
	var viewport := get_viewport()
	if viewport == null or event == null:
		return
	var top := _top_entry()
	if top == null:
		_promote_emulated_release_suppression()
		_clear_press_state()
		if _suppress_emulated_mouse_up:
			if event is InputEventMouse and event.device == InputEvent.DEVICE_ID_EMULATION:
				if event is InputEventMouseButton:
					if (event as InputEventMouseButton).pressed:
						_suppress_emulated_mouse_up = false
					else:
						viewport.set_input_as_handled()
						_suppress_emulated_mouse_up = false
				else:
					viewport.set_input_as_handled()
			elif (event is InputEventScreenTouch or event is InputEventMouseButton) \
					and event.device != InputEvent.DEVICE_ID_EMULATION and event.is_pressed():
				_suppress_emulated_mouse_up = false
		if _suppress_emulated_touch_up:
			if (event is InputEventScreenTouch or event is InputEventScreenDrag) \
					and event.device == InputEvent.DEVICE_ID_EMULATION:
				if event is InputEventScreenTouch:
					if (event as InputEventScreenTouch).pressed:
						_suppress_emulated_touch_up = false
					else:
						viewport.set_input_as_handled()
						_suppress_emulated_touch_up = false
				else:
					viewport.set_input_as_handled()
			elif (event is InputEventMouseButton or event is InputEventScreenTouch) \
					and event.device != InputEvent.DEVICE_ID_EMULATION and event.is_pressed():
				_suppress_emulated_touch_up = false
		if _entries.is_empty() and not _has_pending_release_suppression():
			set_process_input(false)
		return
	var action := top.action.get_ref() as Button
	if action == null or not is_instance_valid(action):
		return

	# Emulated touch/drag synthesized from mouse (emulate_touch_from_mouse=true).
	# Godot dispatches DEVICE_ID_EMULATION touch events synchronously BEFORE the
	# originating MouseButton/MouseMotion, so decide suppression directly on press.
	if (event is InputEventScreenTouch or event is InputEventScreenDrag) \
			and event.device == InputEvent.DEVICE_ID_EMULATION:
		if event is InputEventScreenTouch:
			var emu_touch := event as InputEventScreenTouch
			if emu_touch.pressed and not emu_touch.canceled:
				_suppress_emulated_touch_up = false
				var captured := _current_mouse_mode() == Input.MOUSE_MODE_CAPTURED
				if top.modal or (not captured and not action.disabled and _point_hits(action, emu_touch.position)):
					_suppress_emulated_touch = true
					viewport.set_input_as_handled()
				else:
					_suppress_emulated_touch = false
				return
			if top.modal or _suppress_emulated_touch or _suppress_emulated_touch_up:
				_suppress_emulated_touch = false
				_suppress_emulated_touch_up = false
				viewport.set_input_as_handled()
			return
		if top.modal or _suppress_emulated_touch or _suppress_emulated_touch_up:
			viewport.set_input_as_handled()
		return

	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed and not touch.canceled:
			_suppress_emulated_mouse_up = false
			if touch.index == _touch_index:
				_touch_index = -1
				_touch_owner_id = 0
			if not action.disabled and _point_hits(action, touch.position) \
					and (_touch_index == -1 or top.modal):
				_touch_index = touch.index
				_touch_owner_id = top.owner_id
				viewport.set_input_as_handled()
				return
			if top.modal:
				viewport.set_input_as_handled()
			return
		if touch.index == _touch_index:
			var pressed_owner := _touch_owner_id
			_touch_index = -1
			_touch_owner_id = 0
			viewport.set_input_as_handled()
			if not touch.canceled and pressed_owner == top.owner_id \
					and not action.disabled and _point_hits(action, touch.position):
				_activate(top, action)
			return
		if top.modal:
			viewport.set_input_as_handled()
		return

	if event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		if drag.index == _touch_index or top.modal:
			viewport.set_input_as_handled()
		return

	# Emulated mouse synthesized from touch (emulate_mouse_from_touch=true).
	# Godot dispatches DEVICE_ID_EMULATION mouse events synchronously BEFORE the
	# originating ScreenTouch/ScreenDrag, and only for the single touch owning
	# mouse emulation. Deciding suppression directly on emulated press works in
	# both Godot's emulated->real order and synthetic real->emulated sequences.
	if event is InputEventMouse and event.device == InputEvent.DEVICE_ID_EMULATION:
		if event is InputEventMouseButton:
			var emu_mb := event as InputEventMouseButton
			if emu_mb.button_index == MOUSE_BUTTON_LEFT and emu_mb.pressed and not emu_mb.canceled:
				_suppress_emulated_mouse_up = false
				if top.modal or (not action.disabled and _point_hits(action, emu_mb.position)):
					_suppress_emulated_mouse = true
					viewport.set_input_as_handled()
				else:
					_suppress_emulated_mouse = false
				return
			if emu_mb.button_index == MOUSE_BUTTON_LEFT and not emu_mb.pressed:
				if top.modal or _suppress_emulated_mouse or _suppress_emulated_mouse_up:
					_suppress_emulated_mouse = false
					_suppress_emulated_mouse_up = false
					viewport.set_input_as_handled()
				return
			if top.modal or _suppress_emulated_mouse or _suppress_emulated_mouse_up:
				viewport.set_input_as_handled()
			return
		if top.modal or _suppress_emulated_mouse or _suppress_emulated_mouse_up:
			viewport.set_input_as_handled()
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if _current_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
			_mouse_owner_id = 0
			if top.modal:
				viewport.set_input_as_handled()
			return
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed and not mb.canceled:
				_suppress_emulated_touch_up = false
				if not action.disabled and _point_hits(action, mb.position):
					_mouse_owner_id = top.owner_id
					viewport.set_input_as_handled()
					return
				_mouse_owner_id = 0
				if top.modal:
					viewport.set_input_as_handled()
				return
			var pressed_owner := _mouse_owner_id
			_mouse_owner_id = 0
			if pressed_owner != 0 or top.modal:
				viewport.set_input_as_handled()
			if pressed_owner == top.owner_id and not mb.canceled \
					and not action.disabled and _point_hits(action, mb.position):
				_activate(top, action)
			return
		if top.modal:
			viewport.set_input_as_handled()
		return

	if event is InputEventMouseMotion or event is InputEventGesture:
		if top.modal:
			viewport.set_input_as_handled()
		return

	if top.modal and (event is InputEventKey or event is InputEventJoypadButton) \
			and event.is_action("ui_accept", true):
		if event.is_pressed():
			if action.has_focus():
				if not event.is_echo():
					_accept_owner_id = top.owner_id if not action.disabled else 0
				viewport.set_input_as_handled()
		else:
			if _accept_owner_id != 0:
				var pressed_owner := _accept_owner_id
				_accept_owner_id = 0
				viewport.set_input_as_handled()
				if pressed_owner == top.owner_id and action.has_focus() and not action.disabled:
					_activate(top, action)
			elif action.has_focus():
				viewport.set_input_as_handled()
		return
