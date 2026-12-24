extends "res://game/player/touch_controls.gd"
## A field contact owns one action until release, including fire, melee and
## the Relay preview during camera drags. Classic modes use the original layer.

signal capsule_hold(active: bool, cancelled: bool)

@export var assist_cone_degrees: float = 6.0
@export var assist_degrees_per_second: float = 44.0
@export var vibration: bool = true
## Keep a one-pixel correction fine on the narrower safe area of a
## letterboxed phone. The full swipe still covers the same angle.
@export_range(0.0, 0.23, 0.01) var trim_gain_reduction: float = 0.21
const LOOK_FINE: float = 0.46
const LOOK_FULL: float = 0.92
const LOOK_REST: float = 0.12
const LOOK_CORNER_COS: float = 0.26 # About 75 degrees.
const SPRINT_RELEASE: float = 0.90
const GYRO_DEAD_ZONE := 0.012 # radians per second
const GYRO_MAX_SPEED := 6.0
var _gyro_focused := true


class LookStroke:
	var direction: Vector2 = Vector2.ZERO
	var travel: float = 0.0
	var idle: float = 0.0
	var pending: Vector2 = Vector2.ZERO


const Visor = preload("res://game/hud/visor/visor_ink.gd")
const Grip := preload("res://game/induction/touch/grip.gd")
const Overlay := preload("res://game/induction/touch/thumb_overlay.gd")
const SLOTS := Grip.SLOTS
const REFERENCE_WIDTH: float = 1280.0
const TRIGGERS := [&"fire", &"fire_left"]
const LOOK_ACTIONS: Array[StringName] = [&"fire", &"fire_left", &"melee", &"aim", &"throw"]
const PAN_THRESHOLD := 10.0
# A tap in the invisible margin of a utility key still works. A stroke
# starting there is a camera gesture, even after crossing another key.
var _utility_down: Dictionary[int, Vector2] = {}
var _rim_taps: Dictionary[int, StringName] = {}
const SWAP_NAMES: Dictionary[StringName, String] = {
	&"bolter": "Rifle",
	&"rail": "Sniper",
	&"chainsword": "Saw",
	&"heavy_minigun": "Heavy",
	&"glock17": "Pistol",
	&"revolver": "Revolver",
	&"mp133": "Pump",
	&"dbs": "Twin",
	&"axe": "Axe",
	&"ak74n": "Rivet",
	&"chaingun": "Rotary",
	&"plasma": "Plasma",
	&"rocket": "Rocket",
	&"grenade": "Bomb",
	&"chainsaw": "Saw",
}
const SWAP_ICONS: Dictionary[StringName, String] = {
	&"bolter": "rifle", &"rail": "rail", &"chainsword": "chainsaw", &"heavy_minigun": "chaingun",
	&"glock17": "pistol", &"revolver": "revolver", &"mp133": "shotgun", &"dbs": "dbs",
	&"axe": "axe", &"ak74n": "rivet", &"chaingun": "chaingun", &"plasma": "plasma",
	&"rocket": "rocket", &"grenade": "grenade", &"chainsaw": "chainsaw",
}
var _grip: Grip = Grip.new()
var _overlay: Overlay
var _contacts: Dictionary[int, Vector2] = {}
var _capsule_cancelled: bool = false
var _relay_origin: Vector2
var _classic_radius: float
var _settings: GameSettings
var _settings_modal: Control
var _layout_editor: Control
var _check_insets_at: int = 0
var _last_drag_frame: int = -1
# These are the field actions already consumed by DesktopInput. A mapped
# press switches owner. Never synthesize a second action from the event.
const DESKTOP_ACTIONS: Array[StringName] = [
	&"move_forward", &"move_back", &"move_left", &"move_right", &"sprint",
	&"dodge", &"fire", &"aim", &"reload", &"melee", &"interact", &"overclock",
	&"weapon_1", &"weapon_2", &"weapon_3", &"weapon_4", &"weapon_5", &"weapon_6",
	&"weapon_next", &"weapon_prev",
]

var _touch_seen: bool = false
var field_mode: bool = false
var _fingers: Dictionary[int, StringName] = {}
var _strokes: Dictionary[int, LookStroke] = {}
var _next_look_index: int = -1
var _scope_adjusted: bool = false
var _sprint_held: bool = false
## First down edge in the current physics tick. A normal release commits it
## (-1), even if the OS immediately reuses the same pointer index.
var _pending_edges: Dictionary[StringName, int] = {}
var _pulse_armed: bool = false
var _next_pulse: int = 0
var _pulse_priority: int = -1
var _pulse_length: int = 0
var _pulse_amplitude: float = 0.0
var _swing_contact: bool = false
var _capsule_ready: bool = false
var _capsule_cooldown: float = 0.0
var _execute: bool = false
var _blade: bool = false
var _preview: StringName = &""


func _ready() -> void:
	_classic_radius = stick_radius
	_add_button(&"fire_left")
	var relay: Control = preload("res://game/induction/touch/RelayControls.tscn").instantiate()
	add_child(relay)
	_buttons[&"throw"] = relay.get_node("ThrowButton")
	_overlay = relay.get_node("ThumbOverlay")
	_overlay.layout = _grip
	_overlay.contacts = _contacts
	super()
	move_child(relay, -1)
	CombatEvents.hit_landed.connect(_pulse)
	CombatEvents.weapon_fired.connect(_weapon_pulse)
	CombatEvents.melee_swung.connect(_begin_contact)
	CombatEvents.reload_started.connect(_refresh_reload.unbind(2))
	CombatEvents.reload_finished.connect(_refresh_reload.unbind(1))
	GameText.language_changed.connect(_refresh_labels)


func set_capsule_ready(on: bool, cooldown_left: float = 0.0, recharge_seconds: float = 5.0) -> void:
	_capsule_ready = on
	_capsule_cooldown = clampf(cooldown_left / maxf(0.01, recharge_seconds), 0.0, 1.0)
	var relay: Button = button(&"throw")
	if relay != null:
		relay.disabled = not on
		relay.call(&"set_cooldown", _capsule_cooldown)
		if not on:
			_release_action(&"throw")


func bind_layout(settings: GameSettings, modal: Control) -> void:
	_settings = settings
	_settings_modal = modal
	if not _settings.changed.is_connected(_preference_changed):
		_settings.changed.connect(_preference_changed)


func _preference_changed(key: StringName) -> void:
	if key == &"vibration" and not _settings.vibration:
		_pulse_priority = -1
	if key == &"touch_layout" and field_mode:
		refresh_layout()


func open_layout() -> void:
	if _settings_modal == null or not _settings_modal.is_visible_in_tree():
		return
	if _layout_editor == null:
		_layout_editor = preload("res://game/induction/touch/TouchLayout.tscn").instantiate()
		_settings_modal.add_child(_layout_editor)
	_layout_editor.open(self, _settings)


func _touch_enabled() -> bool:
	return super() or (field_mode and (_touch_seen or OS.has_feature("web_android") or OS.has_feature("web_ios")))


func _is_mobile_view() -> bool:
	# A 16:9 touchscreen needs the same safe-area policy as an ultrawide one.
	return super() or (field_mode and _touch_enabled())


func set_field_mode(on: bool) -> void:
	if field_mode:
		_reset_controls()
	if on != field_mode:
		if on:
			player.weapons.weapon_changed.connect(_sync_weapon_controls)
			player.execution_changed.connect(_finish_changed)
		else:
			player.weapons.weapon_changed.disconnect(_sync_weapon_controls)
			player.execution_changed.disconnect(_finish_changed)
			_finish_changed(false)
	field_mode = on
	process_physics_priority = -12 if on else 0
	refresh_layout()


func _spec(action: StringName, mobile: bool) -> Array:
	var data: Array
	if action == &"throw":
		data = [Vector2.ZERO, 112.0, "wpn_grenade", "Scan"]
	else:
		data = super(&"fire" if action == &"fire_left" else action, mobile)
	if field_mode and _grip.centers.has(action):
		data[0] = _grip.centers[action] - _grip.safe.end
		data[1] = _grip.radii[action] * 2.0
	return data


func _draw_stick() -> void:
	if not field_mode:
		super._draw_stick()
		return
	var live: bool = _stick_index >= 0
	var center: Vector2 = _stick_origin if live else _resting_stick_center()
	Visor.stick(_stick_base, center, _stick_vec if live else Vector2.ZERO, stick_radius, live)


func _resting_stick_center() -> Vector2:
	return _grip.centers[Grip.STICK] if field_mode else super()


func _button_label(action: StringName, spec: Array) -> String:
	if action == &"fire_left":
		action = &"fire"
	if action == &"throw":
		return GameText.text("field.grip.throw", "Scan", {})
	if field_mode:
		if action == &"dodge":
			return GameText.text("field.dash", "Dash", {})
		if action == &"swap" and SWAP_NAMES.has(_preview):
			return GameText.text("touch.swap", "Swap", {})
		if action == &"melee" and _execute:
			return GameText.text("field.execute_button", "Execute", {})
		if action == &"fire" and _blade:
			return GameText.text("field.swing_button", "Slash", {})
	return super(action, spec)


func _refresh_labels() -> void:
	# A late language choice must leave active fingers and their ownership intact.
	for action: StringName in _buttons:
		var b: Button = button(action)
		b.set(&"label_text", _button_label(action, _spec(action, _is_mobile_view())))
		b.accessibility_name = b.label_text
		if field_mode and action == &"swap" and player != null:
			b.accessibility_name += " · " + V2Hud.field_caption(player.weapons.cycle_target())
		b.queue_redraw()


func _sync_weapon_controls(equipped: WeaponData = null) -> void:
	if equipped != null:
		_release_action(&"throw")
		_release_action(&"aim")
		_scope_adjusted = false
	var scope: Button = button(&"aim")
	scope.visible = player.can_aim()
	if not scope.visible:
		_release_action(&"aim")
	var next: WeaponData = player.weapons.cycle_target()
	var id: StringName = next.id if next != null else &""
	if id != _preview:
		_preview = id
		var swap: Button = button(&"swap")
		swap.set(&"label_text", _button_label(&"swap", _spec(&"swap", true)))
		swap.accessibility_name = swap.label_text + " · " + V2Hud.field_caption(next)
		swap.call(&"set_field_face", true, "wpn_" + SWAP_ICONS[id] if SWAP_ICONS.has(id) else "")
	var current: WeaponData = player.weapons.current
	var blade: bool = current != null and current.kind == WeaponData.Kind.MELEE
	if _blade != blade:
		_blade = blade
		_refresh_primary()
	scope.call(&"set_field_status", &"focused" if scope.visible and player.intent.aim and not player.locked else &"")
	_reload_feedback(player.weapons, current)


## The pad samples input before the player updates. Refresh the changed
## faces on acceptance so they also match the very first draw.
func _refresh_reload() -> void:
	if field_mode and player != null:
		_reload_feedback(player.weapons, player.weapons.current)


func _finish_changed(active: bool) -> void:
	if active:
		# A finisher has its own confirmed hit and no melee_swung event.
		_swing_contact = false
		# Preserve finger positions, but start the next correction at fine gain.
		_strokes.clear()
		_show_execution(false)
	# Leave gesture ownership and the pause control alone. The relay and
	# interaction controls already follow their own availability checks.
	for action: StringName in [&"fire", &"fire_left", &"melee", &"aim", &"swap", &"dodge"]:
		button(action).call(&"set_dimmed", active)
	_refresh_reload()


## Do not consume a camera stroke when the magazine has nothing to load.
func _reload_feedback(weapons: WeaponSystem, current: WeaponData) -> void:
	var status: StringName = &""
	var progress: float = 0.0
	if player.locked:
		status = &"idle"
	elif weapons.reloading:
		status = &"loading"
		progress = 1.0 - weapons.reload_left / maxf(weapons._reload_total, 0.01)
	elif current == null or (_blade and current.calibration_time <= 0.0):
		status = &"idle"
	elif not _blade:
		var left: int = weapons.rounds()
		var full: int = current.magazine_size + int(current.chamber)
		if left >= full or weapons.reserve_for(current.caliber) == 0:
			status = &"idle"
		elif left * 4 <= current.magazine_size:
			status = &"low"
	button(&"reload").call(&"set_field_status", status, progress)


## Compatibility query for older presentation code. Fire never needs a lift.
func execution_needs_lift() -> bool:
	return false


## Input runs before the player. A hit or a step on that tick can change
## the offer. Reuse the HUD's result for the draw and leave fingers alone.
func present_execution_offer(available: bool) -> void:
	if available == _execute or not field_mode or not is_physics_processing():
		return
	_show_execution(available and visible and not _blocked())


func _show_execution(available: bool) -> void:
	if available == _execute:
		return
	_execute = available
	_refresh_primary()


func _refresh_primary() -> void:
	for trigger: StringName in TRIGGERS:
		var face := button(trigger)
		var data := _spec(trigger, true)
		var span: float = data[1]
		face.call(&"setup", "wpn_axe" if _blade else "fire", _button_label(trigger, data),
				span, _icon_px(span), _font_px(span), true)
		face.call(&"set_accent", Color("ffbd6d"))
	var melee: Button = button(&"melee")
	var spec := _spec(&"melee", true)
	var diameter: float = spec[1]
	melee.call(&"setup", "wpn_chainsaw" if _execute else "wpn_axe", _button_label(&"melee", spec),
			diameter, _icon_px(diameter), _font_px(diameter), false)
	melee.call(&"set_field_status", &"execute" if _execute else &"")


func hint_melee(active: bool) -> void:
	if field_mode and not _execute:
		button(&"melee").call(&"set_field_status", &"focused" if active else &"")


func _blocked() -> bool:
	var entry: Node = get_tree().current_scene
	return entry != null and entry.has_method(&"gameplay_input_blocked") and entry.call(&"gameplay_input_blocked")


func refresh_layout() -> void:
	if field_mode and player != null:
		_reset_controls()
	_execute = false
	_blade = false
	_preview = &""
	if field_mode:
		_grip.configure(get_viewport_rect().size, _compute_safe_insets(),
				_settings.touch_layout if _settings != null else {})
		stick_radius = _grip.radii[Grip.STICK]
	else:
		stick_radius = _classic_radius
	super()
	pause_button().call(&"set_field_face", field_mode)
	# The travelling stick can start low. Keep its ring behind the field
	# instruments without moving the origin or clipping touch input.
	_stick_base.z_index = -1 if field_mode else 0
	_stick_base.texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS if field_mode else TEXTURE_FILTER_PARENT_NODE
	_stick_base.modulate.a = _grip.alphas[Grip.STICK] if field_mode else 1.0
	_overlay.visible = field_mode
	_overlay.queue_redraw()
	for action: StringName in SLOTS:
		var face: Button = button(action)
		face.call(&"set_field_face", field_mode)
		face.modulate.a = _grip.alphas[action] if field_mode else 1.0
		# Field contacts are handled by index. A mouse event emulated from
		# an already consumed tap must never generate another action.
		face.mouse_filter = MOUSE_FILTER_IGNORE if field_mode else MOUSE_FILTER_STOP
	button(&"fire_left").visible = field_mode
	button(&"throw").visible = field_mode
	button(&"throw").disabled = not _capsule_ready
	if field_mode:
		_shown_defence = _defence_mode()
		# The classic upper-left inventory is invisible in the field lesson.
		_stick_block = Rect2()
		var cluster: Rect2 = button(&"fire").get_global_rect()
		var center: Vector2 = get_viewport_rect().size * 0.5
		var clearance: float = INF
		for action: StringName in SLOTS:
			var b: Button = button(action)
			b.call(&"set_accent", Color("ffbd6d") if action in [&"fire", &"fire_left", &"melee"] else Color("c7e0eb"))
			var bounds: Rect2 = b.get_global_rect()
			if bounds.get_center().x > center.x:
				cluster = cluster.merge(bounds)
			clearance = minf(clearance, center.distance_to(bounds.get_center()) - b.circle_radius())
		button(&"swap").call(&"set_accent", Color("c1f4fc"))
		button(&"interact").hide()
		button(&"block").hide()
		_sync_weapon_controls()
		get_node("../V2Hud").set_field_insets(safe_insets(), _grip if _touch_enabled() else null)
		get_node("../Hud").set_field_marker_clearance(cluster, _resting_stick_center(), stick_radius, safe_insets(), clearance)
	else:
		button(&"aim").show()


func _reset_controls() -> void:
	_pending_edges.clear()
	_utility_down.clear()
	_rim_taps.clear()
	_contacts.clear()
	_overlay.update_preview(false, false)
	# The owner can still be touch after focus loss or a layout change.
	# Wait for a new in-bounds press before accepting any more feedback.
	_pulse_armed = false
	_pulse_priority = -1
	_strokes.clear()
	_next_look_index = -1
	_scope_adjusted = false
	_sprint_held = false
	for finger: int in _fingers.keys():
		_end_press(finger)
	_release_finger(_stick_index)
	_release_finger(_look_index)
	_easy_firing = false
	if player.input_owner == &"touch":
		player.intent.clear()
		player.weapons.clear_field_requests()


func _end_press(finger: int, cancelled: bool = true) -> void:
	if not _fingers.has(finger):
		return
	var action: StringName = _fingers[finger]
	_fingers.erase(finger)
	_utility_down.erase(finger)
	_strokes.erase(finger)
	_contacts.erase(finger)
	button(action).call(&"set_held_visual", false)
	if action == &"throw":
		var abort: bool = cancelled or _capsule_cancelled or not _capsule_ready
		_capsule_cancelled = false
		_overlay.update_preview(false, false)
		capsule_hold.emit(false, abort)
	elif player.input_owner == &"touch":
		if action == &"aim":
			if cancelled:
				player.intent.aim = false
			else:
				player.field_aim_edge(false)
			if not player.intent.aim:
				_scope_adjusted = false
		elif action not in TRIGGERS or not _firing():
			_on_button(&"fire" if action in TRIGGERS else action, false)
	if _grip.trace:
		_overlay.queue_redraw()


## The cancel target takes precedence over optional coaching while aiming a Relay.
func overlaps_relay_cancel(bounds: Rect2) -> bool:
	if not field_mode or not _overlay.active:
		return false
	var at := _grip.cancel_center
	return at.distance_to(at.clamp(bounds.position, bounds.end)) < _grip.cancel_radius + 8.0


func _relay_zone(point: Vector2) -> void:
	var inside: bool = point.distance_squared_to(_grip.cancel_center) <= _grip.cancel_radius ** 2
	if inside != _capsule_cancelled:
		_capsule_cancelled = inside
		_overlay.update_preview(true, inside)
		capsule_hold.emit(true, inside)


## Travel along the cancel gesture must not become a turn. On either
## boundary keep the new adjacent point as the next look origin. This also
## covers a complete enter/exit delivered as just two OS drag packets.
func _cancel_path(point: Vector2) -> bool:
	var target: Vector2 = _grip.cancel_center - _relay_origin
	var axis: Vector2 = target.normalized()
	var movement: Vector2 = point - _relay_origin
	var progress: float = movement.dot(axis)
	if progress <= 0.0 or progress > target.length() + _grip.cancel_radius:
		return false
	var width: float = minf(_grip.cancel_radius, progress * 0.52)
	return absf(movement.cross(axis)) <= width


func _relay_press(point: Vector2) -> void:
	_take_control()
	_relay_origin = point
	_capsule_cancelled = false
	_overlay.update_preview(true, false)
	capsule_hold.emit(true, false)


## A cancelled contact never becomes a tap. Preserve a previously completed
## tap of the same button in this tick, and the other thumb's controls.
func _cancel_press(finger: int) -> void:
	if not _fingers.has(finger):
		return
	var action: StringName = _fingers[finger]
	_end_press(finger)
	if _pending_edges.get(action, -1) != finger:
		return
	_pending_edges.erase(action)
	match action:
		&"fire", &"fire_left":
			if not _pending_edges.has(&"fire") and not _pending_edges.has(&"fire_left"):
				player.intent.fire_pressed = false
		&"melee": player.intent.melee = false
		&"dodge": player.intent.dodge = false
		&"reload": player.intent.reload = false
		&"swap": player.intent.weapon_cycle = 0
		&"interact": player.intent.interact = false


func _release_action(action: StringName) -> void:
	var finger: Variant = _fingers.find_key(action)
	if finger != null:
		_end_press(int(finger))


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_IN, NOTIFICATION_WM_WINDOW_FOCUS_IN, NOTIFICATION_APPLICATION_RESUMED]:
		_gyro_focused = true
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT,
			NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_PAUSED]:
		if what != NOTIFICATION_PAUSED:
			_gyro_focused = false
		if field_mode and player != null:
			_reset_controls()


## A handoff already cleared the old intent. Never let a late drag or lift
## take control from the new writer or clear its input.
func _drop_old_contacts() -> void:
	if player.input_owner == &"touch":
		return
	if _look_index >= 0 or _stick_index >= 0 or not _fingers.is_empty() or not _rim_taps.is_empty() or not _pending_edges.is_empty():
		_reset_controls()


## Integrate by stroke distance so batching cannot alter the turn. The trim
## term and its derivative both vanish at the end of the original ramp.
func _angular_travel(distance: float, ramp: float) -> float:
	var fine: float = minf(distance, ramp)
	var t: float = fine / ramp
	var base: float = LOOK_FULL * distance - (LOOK_FULL - LOOK_FINE) * fine * (1.0 - 0.5 * t)
	return base - trim_gain_reduction * fine * (1.0 - t) * (1.0 - t)


func _drag_look(finger: int, pixels: Vector2) -> void:
	# The caller has advanced this contact's position. Movement under the
	# locked camera must neither turn later nor accelerate the next drag.
	if player.locked:
		return
	# Express the stroke on the existing reference canvas. The input is
	# already a displacement, independent of frame rate and time scale.
	pixels *= REFERENCE_WIDTH / _grip.safe.size.x
	var length: float = pixels.length()
	if is_zero_approx(length):
		return
	var stroke: LookStroke = _strokes.get(finger)
	if stroke == null:
		stroke = LookStroke.new()
		_strokes[finger] = stroke
	var direction: Vector2 = pixels / length
	if stroke.idle >= LOOK_REST or direction.dot(stroke.direction) < LOOK_CORNER_COS:
		stroke.travel = 0.0
	var ramp: float = maxf(0.1, look_full_gain_pixels)
	var end: float = stroke.travel + length
	var amount: float = _angular_travel(end, ramp) - _angular_travel(stroke.travel, ramp)
	var turn: Vector2 = pixels * (look_sensitivity * amount / length)
	stroke.travel = minf(end, ramp)
	stroke.direction = direction
	stroke.idle = 0.0
	stroke.pending += turn
	player.intent.look += turn


func _press_field_button(action: StringName, finger: int, point: Vector2) -> void:
	# The close-up can end between physics ticks. Reject a locked edge on
	# arrival, even when the next physics sample will already be playable.
	if player.locked:
		# A melee drag can resume turning. Fire and scope require a new press.
		if action == &"melee":
			_take_control()
			_fingers[finger] = action
		return
	_fingers[finger] = action
	if action not in LOOK_ACTIONS:
		_utility_down[finger] = point
	button(action).call(&"set_held_visual", true)
	if action == &"aim":
		_take_control()
		_scope_adjusted = false
		player.field_aim_edge(true)
		return
	if action == &"throw":
		_relay_press(point)
		return
	if not _pending_edges.has(action):
		_pending_edges[action] = finger
	_on_button(&"fire" if action in TRIGGERS else action, true)


func _firing() -> bool:
	return _fingers.find_key(&"fire") != null or _fingers.find_key(&"fire_left") != null


func _over_button(point: Vector2) -> bool:
	if field_mode:
		return _field_target(point) not in [&"", Grip.STICK]
	return super(point)


func _field_target(point: Vector2) -> StringName:
	var candidates: Array[StringName] = [Grip.STICK]
	for action: StringName in SLOTS:
		if button(action).visible:
			candidates.append(action)
	return _grip.pick(point, candidates)


## A touch laptop may return to the keyboard at any time. Ownership
## changes on a fresh press after the last lift, never on mouse emulation,
## hover, repeat, a held key, or a keystroke while a menu owns input.
func _desktop_press(event: InputEvent) -> void:
	if player.input_owner != &"touch" or not player.alive or player.locked or get_tree().paused:
		return
	if event.device == InputEvent.DEVICE_ID_EMULATION or not event.is_pressed() or event.is_echo():
		return
	if not _contacts.is_empty() or not _fingers.is_empty() or not _pending_edges.is_empty():
		return
	if _stick_index >= 0 or _look_index >= 0 or _next_look_index >= 0:
		return
	for action: StringName in DESKTOP_ACTIONS:
		if not event.is_action_pressed(action):
			continue
		_reset_controls()
		player.set_input_owner(&"desktop")
		if _touch_seen:
			_touch_seen = false
			refresh_layout()
		return


func _start_free_look(finger: int) -> void:
	if _look_index < 0:
		_take_control()
		_look_index = finger
	elif _next_look_index < 0 and finger != _look_index:
		_next_look_index = finger


func _start_button_contact(action: StringName, face: Button, finger: int, point: Vector2) -> void:
	if _fingers.find_key(action) != null or _rim_taps.find_key(action) != null:
		return
	if not player.locked:
		# A shot or checkpoint restore can change the magazine between the
		# last physics sample and this press. Read the new state immediately.
		if action == &"reload":
			_refresh_reload()
		if face.disabled or (action == &"reload" and face._field_status in [&"idle", &"loading"]):
			_start_free_look(finger)
			return
		if action in [&"reload", &"swap", &"interact"]:
			var radius: float = face.circle_radius() * (0.87 if action == &"interact" else 0.72)
			if point.distance_to(face.get_global_rect().get_center()) > radius:
				_start_free_look(finger)
				_utility_down[finger] = point
				_rim_taps[finger] = action
				return
	if not face.disabled:
		_press_field_button(action, finger, point)


func _finish_rim_tap(finger: int, point: Vector2, cancelled: bool) -> void:
	var action: StringName = _rim_taps[finger]
	var origin: Vector2 = _utility_down[finger]
	_rim_taps.erase(finger)
	_utility_down.erase(finger)
	if cancelled or player.locked or player.input_owner != &"touch" or point.distance_to(origin) > PAN_THRESHOLD:
		return
	var face := button(action)
	if face.disabled or not face.visible or _fingers.find_key(action) != null:
		return
	_pending_edges[action] = -1
	_on_button(action, true)
	_on_button(action, false)


func _input(event: InputEvent) -> void:
	if not field_mode:
		super(event)
		return
	if event is InputEventScreenTouch and event.pressed and not _touch_enabled():
		_touch_seen = true
		refresh_layout()
	if player == null or not visible or is_portrait():
		return
	if _blocked():
		if not _contacts.is_empty() or not _pending_edges.is_empty():
			_reset_controls()
		return
	if event is InputEventKey or event is InputEventMouseButton:
		_desktop_press(event)
		return
	if event is InputEventScreenTouch:
		_drop_old_contacts()
		if _compute_safe_insets() != _safe:
			refresh_layout()
		var point: Vector2 = _ui_point(event.position)
		if _grip.trace:
			_overlay.queue_redraw()
		if not event.pressed or event.canceled:
			if _rim_taps.has(event.index):
				_finish_rim_tap(event.index, point, event.canceled)
			_contacts.erase(event.index)
			if event.index == _next_look_index:
				_next_look_index = -1
			elif event.index == _look_index:
				# The incoming thumb starts at its current position. No replay
				# of motion made while the outgoing thumb still owned look.
				_look_index = _next_look_index
				_next_look_index = -1
			if event.index == _stick_index:
				_sprint_held = false
			var stroke: LookStroke = _strokes.get(event.index)
			if stroke != null:
				# Normal lifts keep the turn. Cancellation can only undo this
				# contact's travel that has yet to reach the player.
				if event.canceled:
					player.intent.look -= stroke.pending
				_strokes.erase(event.index)
		if event.canceled:
			_cancel_press(event.index)
			_release_finger(event.index)
			get_viewport().set_input_as_handled()
			return
		if event.pressed:
			if _contacts.has(event.index):
				get_viewport().set_input_as_handled()
				return
			# Leave system gestures at the cutout and home bar alone. Already
			# owned contacts can still drag and lift anywhere on the display.
			if point.x < _safe.x or point.x >= size.x - _safe.z or point.y < _safe.y or point.y >= size.y - _safe.w:
				return
			if _circle_contains(pause_button(), point):
				pause_requested.emit()
				get_viewport().set_input_as_handled()
				return
			_contacts[event.index] = point
			_pulse_armed = true
			var target := _field_target(point)
			if target != &"" and target != Grip.STICK:
				_start_button_contact(target, button(target), event.index, point)
				get_viewport().set_input_as_handled()
				return
			if point.x >= size.x * 0.5 and _look_index >= 0 and _next_look_index < 0 and event.index != _look_index:
				_next_look_index = event.index
				return
		elif _fingers.has(event.index):
			var released: StringName = _fingers[event.index]
			if _pending_edges.get(released, -1) == event.index:
				_pending_edges[released] = -1
			if released == &"throw":
				_relay_zone(point)
			_end_press(event.index, false)
			get_viewport().set_input_as_handled()
			return
	elif event is InputEventScreenDrag:
		_drop_old_contacts()
		if not _contacts.has(event.index):
			return
		# A 180-degree flip can preserve window size but mirror the cutout.
		# Discard the old stroke before subtracting the two touch positions.
		var frame: int = Engine.get_process_frames()
		if _last_drag_frame != frame or safe_insets_override != Vector4.ZERO:
			_last_drag_frame = frame
			if _safe != _compute_safe_insets():
				refresh_layout()
				get_viewport().set_input_as_handled()
				return
		var current: Vector2 = _ui_point(event.position)
		var previous: Vector2 = _contacts[event.index]
		var movement: Vector2 = current - previous
		_contacts[event.index] = current
		if _grip.trace:
			_overlay.queue_redraw()
		var action: StringName = _fingers.get(event.index, &"")
		if _utility_down.has(event.index):
			# Measure total travel so small packets equal a single fast swipe.
			movement = current - _utility_down[event.index]
			get_viewport().set_input_as_handled()
			if movement.length_squared() <= PAN_THRESHOLD * PAN_THRESHOLD:
				return
			_utility_down.erase(event.index)
			_rim_taps.erase(event.index)
		if action != &"" or event.index == _look_index:
			if action == &"throw":
				var held: bool = _capsule_cancelled
				_relay_zone(current)
				var was_approaching: bool = _cancel_path(previous)
				var approaching: bool = _cancel_path(current)
				# Aim can already be off to one side when the gesture starts.
				# Anchor the return at the last freely aimed point.
				if not _capsule_cancelled and not approaching:
					_relay_origin = current
				if held or _capsule_cancelled or was_approaching or approaching:
					get_viewport().set_input_as_handled()
					return
			_drag_look(event.index, movement)
			get_viewport().set_input_as_handled()
			return
	super(event)


func _physics_process(delta: float) -> void:
	if not field_mode:
		super(delta)
		return
	_pending_edges.clear()
	for id: int in _strokes:
		var stroke: LookStroke = _strokes[id]
		stroke.pending = Vector2.ZERO
		# A resting thumb should regain precision even during hit slowdowns.
		stroke.idle += delta / maxf(Engine.time_scale, 0.001)
	if not visible or player == null or _blocked():
		_show_execution(false)
		if player != null and player.input_owner == &"touch":
			_reset_controls()
		return
	# Also refresh the resting layout when there is no input.
	if Time.get_ticks_msec() >= _check_insets_at:
		_check_insets_at = Time.get_ticks_msec() + 200
		if _safe != _compute_safe_insets():
			refresh_layout()
	_drop_old_contacts()
	_sync_weapon_controls()
	_show_execution(player.alive and not player.locked and player.weapons.fire_execution_target() != null)
	super(delta)
	var use: Button = button(&"interact")
	var target: Node = player.interact_target()
	use.visible = not use.call(&"is_dimmed") and not (target is D54LeverSwitch and not target.enabled)
	if player.input_owner != &"touch":
		return
	if not player.alive:
		_reset_controls()
		return
	# Keep the normal 95% entry threshold. A few pixels of thumb wobble
	# should not repeatedly switch between sprint and walk near the rim.
	_sprint_held = player.intent.sprint or (_sprint_held and _stick_vec.length_squared() > SPRINT_RELEASE * SPRINT_RELEASE)
	player.intent.sprint = _sprint_held
	if player.locked:
		# No utility tap from before the lock can be committed on release.
		for finger: int in _rim_taps:
			_utility_down.erase(finger)
		_rim_taps.clear()
		_release_action(&"aim")
		_release_action(&"fire")
		_release_action(&"fire_left")
		_release_action(&"throw")
		player.intent.clear()
		return
	# Manual contact owns the hold even when aim assistance loses its target.
	if not easy_fire:
		_easy_firing = false
		player.intent.fire = _firing()
	elif _firing():
		player.intent.fire = true
	if OS.has_feature("mobile") and _settings != null and _settings.gyro_mode != &"off":
		var real_step: float = delta / maxf(Engine.time_scale, 0.001)
		player.intent.look += gyro_delta(Input.get_gyroscope(), real_step)
	# A manual adjustment wins even on the first pixel. Keep a scoped
	# correction in place after the turning thumb lifts, until the next hold.
	if not player.intent.look.is_zero_approx():
		_scope_adjusted = player.intent.aim
	elif player.intent.aim and _scope_adjusted:
		return
	elif player.intent.fire or player.intent.aim:
		_assist(delta)


## Native angular velocity is already expressed in display axes. Ignore
## roll and use the same look path as a swipe, including per-gun ADS gain.
func gyro_delta(rate: Vector3, delta: float) -> Vector2:
	if not field_mode or _settings == null or _settings.gyro_mode == &"off" or not _gyro_focused:
		return Vector2.ZERO
	if player == null or player.input_owner != &"touch" or player.locked or not player.alive:
		return Vector2.ZERO
	if not is_visible_in_tree() or is_portrait() or get_tree().paused or _blocked() or not player.camera.current:
		return Vector2.ZERO
	if _settings.gyro_mode == &"ads" and not player.intent.aim:
		return Vector2.ZERO
	if not rate.is_finite() or not is_finite(delta) or delta <= 0.0:
		return Vector2.ZERO
	var turn := Vector2(-rate.y, rate.x if _settings.gyro_invert_y else -rate.x)
	var gain := smoothstep(GYRO_DEAD_ZONE, GYRO_DEAD_ZONE * 3.0, turn.length())
	return (turn * (_settings.gyro_sensitivity * gain)).limit_length(GYRO_MAX_SPEED) * minf(delta, 0.05)


func _crosshair_on_enemy() -> bool:
	if field_mode and (not _pulse_armed or not player.alive or player.locked):
		return false
	return super()


## Slow, bounded assistance. Leave the aim alone on a hit, when blocked
## by architecture, or when a non-ranged item is held.
func _assist(delta: float) -> void:
	var fps: FpsPlayer = player as FpsPlayer
	var gun: WeaponData = fps.weapons.current
	if gun == null or gun.kind != WeaponData.Kind.FIREARM:
		return
	if fps.weapons.aim_query().get("enemy") != null:
		return
	var eye: Vector3 = fps.eye_position()
	var best: float = deg_to_rad(assist_cone_degrees)
	var correction: Vector2 = Vector2.ZERO
	for enemy: Node in get_tree().get_nodes_in_group(&"enemy"):
		if not enemy.has_method(&"is_hittable") or not enemy.call(&"is_hittable"):
			continue
		var at: Vector3 = enemy.call(&"aim_point")
		var local: Vector3 = fps.camera.global_basis.inverse() * (at - eye)
		if local.z > -1.0 or local.length() > 34.0:
			continue
		var offset := Vector2(atan2(local.x, -local.z), atan2(-local.y, -local.z))
		if offset.length() >= best:
			continue
		var ray := PhysicsRayQueryParameters3D.create(eye, at, 1, [fps.get_rid()])
		if fps.get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
			best = offset.length()
			correction = offset
	fps.intent.look += correction.limit_length(deg_to_rad(assist_degrees_per_second) * delta)


func _begin_contact(_weapon_id: StringName) -> void:
	_swing_contact = false


func _pulse(info: HitInfo) -> void:
	if not info.is_melee or info.attacker != player or _swing_contact or info.damage <= 0.0:
		return
	_swing_contact = true
	pulse_feedback(32, 0.61, 4)


func _weapon_pulse(id: StringName, _muzzle: Transform3D) -> void:
	if not field_mode or player == null:
		return
	var gun: WeaponData = player.weapons.current
	if gun == null or gun.id != id or gun.kind != WeaponData.Kind.FIREARM:
		return
	# CombatEvents precedes the increment of the burst counter.
	if gun.automatic and player.weapons.burst_shots > 0:
		return
	if gun.blast_damage > 0.0 or gun.id == &"rail":
		pulse_feedback(38, 0.76, 5)
	else:
		pulse_feedback(13, 0.35, 2)


func _pulse_enabled() -> bool:
	return (
			field_mode and _pulse_armed and vibration and (_settings == null or _settings.vibration)
			and is_visible_in_tree() and player != null and player.input_owner == &"touch"
			and not get_tree().paused and not _blocked()
	)


## Settle all requests from a single frame together, before the first draw.
## Never schedule a delayed pulse after a suppressed request.
func pulse_feedback(duration_ms: int, amplitude: float, priority: int) -> void:
	if not _pulse_enabled() or Time.get_ticks_msec() < _next_pulse:
		return
	if duration_ms <= 0 or not is_finite(amplitude) or amplitude <= 0.0 or priority < 0:
		return
	if priority < _pulse_priority or (priority == _pulse_priority and amplitude <= _pulse_amplitude):
		return
	if _pulse_priority < 0:
		# Deferred calls drain between physics ticks. An idle timer with no
		# delay also includes later ticks and this frame's process callbacks.
		get_tree().create_timer(0.0).timeout.connect(_flush_pulse)
	_pulse_priority = priority
	_pulse_length = mini(80, duration_ms)
	_pulse_amplitude = minf(1.0, amplitude)


func _flush_pulse() -> void:
	if _pulse_priority < 0:
		return
	_pulse_priority = -1
	if not _pulse_enabled():
		return
	_next_pulse = Time.get_ticks_msec() + 100
	if OS.has_feature("mobile"):
		Input.vibrate_handheld(_pulse_length, _pulse_amplitude)
