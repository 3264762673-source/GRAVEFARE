extends Control
## Draw only on the existing vital tracks and on confirmed nearby actors.
const Ink = preload("res://game/hud/visor/visor_ink.gd")
const Thumb := preload("res://game/induction/touch/thumb_overlay.gd")
const Meter := preload("res://game/greyline/dials/meter.gd")
const GOLD := Color("ffd992")
const DEEP := Color("101523")
const COLD := Color("98f1ed")
const HURT := Color("ff997c")

@export_range(0.5, 4.0, 0.05) var scan_seconds: float = 1.65
var _plate: float
var _life: float
var _crack: float
var _ping: float
var _shield_loss: float
var _hp_loss: float
var _plate_at_hit: float
var _life_at_hit: float
var _low: bool
var _targets: Array[Node3D] = []
var _blocked: Array[Rect2] = []
var _guide: Control

@onready var game: Node = get_node("../..")
@onready var _vitals: Control = get_node("../V2Hud")
@onready var _wearer: Node = get_node("../../Player")
@onready var _relay: Node = get_node("../../RelayCast")
@onready var _hud: Control = get_node("../Hud")
@onready var _pad: Control = get_node("../TouchControls")


func _ready() -> void:
	CombatEvents.level_started.connect(_enter)
	CombatEvents.player_damaged.connect(_contact)
	_wearer.armor_changed.connect(_armor)
	_wearer.health_changed.connect(_health)
	_vitals.visibility_changed.connect(_visibility)
	_hud.field_interrupted.connect(_clear)
	_relay.scanned.connect(_locate)
	GameText.language_changed.connect(queue_redraw)
	set_process(false)


func _process(delta: float) -> void:
	var step: float = delta / maxf(Engine.time_scale, 0.001)
	_life = maxf(0.0, _life - step)
	_plate = maxf(0.0, _plate - step)
	_crack = maxf(0.0, _crack - step)
	_ping = maxf(0.0, _ping - step)
	if _ping == 0.0:
		_targets.clear()
	queue_redraw()
	if maxf(maxf(_life, _plate), _ping) <= 0.0:
		set_process(false)


func _enter(_level: StringName, _chapter: int) -> void:
	_clear()
	_guide = null
	if _wearer.field_mode and is_instance_valid(game.level):
		_guide = game.level.get_node_or_null(^"Orders/HudLayer/Guidance/Bar")
	_health(_wearer.health, _wearer.balance.max_health)
	_visibility()


func _clear() -> void:
	_life = 0.0
	_crack = 0.0
	_plate = 0.0
	_ping = 0.0
	_hp_loss = 0.0
	_shield_loss = 0.0
	_targets.clear()
	_blocked.clear()
	set_process(false)
	queue_redraw()


func _visibility() -> void:
	visible = _wearer.field_mode and _vitals.visible
	if not visible:
		_clear()


func _contact(_amount: float, _source: Vector3, _id: StringName) -> void:
	if not visible or not game.settings.impact_detail:
		return
	if _wearer.armor_loss > 0:
		_plate_at_hit = _wearer.armor
		_shield_loss = _wearer.armor_loss + (_shield_loss if _plate > 0.40 else 0.0)
		_plate = 0.56
		if _wearer.shell_broken:
			_crack = 0.35
	if _wearer.health_loss > 0:
		_life_at_hit = _wearer.health
		_hp_loss = _wearer.health_loss + (_hp_loss if _life > 0.40 else 0.0)
		_life = 0.56
	set_process(true)
	queue_redraw()


## A pickup can land before the subtraction has faded. Retire only the
## restored row, even when armour broke and health fell on the same hit.
func _armor(current: float, _capacity: float) -> void:
	if _plate > 0.0 and current > _plate_at_hit:
		_plate = 0.0
		_crack = 0.0
		_shield_loss = 0.0
		queue_redraw()


func _health(current: float, capacity: float) -> void:
	if _life > 0.0 and current > _life_at_hit:
		_life = 0.0
		_hp_loss = 0.0
		queue_redraw()
	var low_now: bool = current > 0.0 and current <= capacity * 0.30
	if low_now != _low:
		_low = low_now
		queue_redraw()


func _locate(_at: Vector3, targets: Array[Node3D]) -> void:
	if not visible or not _wearer.alive or not game.settings.impact_detail:
		return
	_targets = targets.slice(0, 8)
	_ping = scan_seconds
	set_process(true)
	queue_redraw()


func _draw() -> void:
	if not visible or not _vitals.visible:
		return
	var shield: Rect2 = _vitals.vital_track(true)
	var body: Rect2 = _vitals.vital_track(false)
	if not shield.has_area() or not body.has_area():
		return
	var scanning: bool = game.settings.impact_detail and _ping > 0.0 and not _targets.is_empty()
	if scanning:
		_reserve_markers()
	if game.settings.impact_detail:
		_loss(shield, _plate, _shield_loss, COLD)
		_loss(body, _life, _hp_loss, HURT)
	if _low and not _vitals.has_dial():
		var middle: Vector2 = body.position + Vector2(body.size.x * 0.30, body.size.y * 0.5)
		draw_line(middle - Vector2(0, 9), middle + Vector2(0, 9), DEEP, 5.0)
		draw_line(middle - Vector2(0, 8), middle + Vector2(0, 8), GOLD, 2.0)
		# The right of the track is reserved for the entire loss amount.
		# Use the icon column under the armour diamond even during a hit.
		var warning: Vector2 = body.position + Vector2(-20.0, body.size.y * 0.5)
		draw_line(warning + Vector2.UP * 11, warning + Vector2.DOWN * 2, HURT, 5.0)
		draw_circle(warning + Vector2.DOWN * 9, 3.3, HURT)
	if scanning:
		_markers()


func _loss(track: Rect2, time: float, lost: float, tint: Color) -> void:
	if time <= 0.0:
		return
	var opacity: float = smoothstep(0.0, 0.14, time)
	# Meter owns the moving fill and its single loss trail.
	if tint == COLD and _crack > 0.0 and _vitals.has_dial():
		_vitals._dial.fracture(self, _crack / 0.35)
	elif tint == COLD and _crack > 0.0:
		var kink: float = 5.5 * _crack / 0.35
		for i: int in range(1, Meter.PLATE_CELLS):
			var cut: Vector2 = track.position + Vector2.RIGHT * Meter.plate_joint(track.size.x, i)
			var edge := PackedVector2Array(
					[
						cut - Vector2(kink, kink),
						cut + Vector2(0, 4),
						cut + Vector2(-3, 8),
						cut + Vector2(kink, track.size.y + kink),
					]
			)
			draw_polyline(edge, Color(COLD, _crack / 0.35), 2.4, true)
	var caption: String = GameText.text("field.grip.loss", "−{n}", { "n": ceili(lost) })
	var flag: Rect2 = _loss_area(track)
	if not _targets.is_empty():
		_blocked.append(flag.grow(4.0))
	var rise := (1.0 - smoothstep(0.0, 0.4, time)) * 6.0
	Ink.change(self, caption, flag.get_center() - Vector2(0, rise), Color(tint, opacity))


func _guide_bounds() -> Rect2:
	if is_instance_valid(_guide) and _guide.is_visible_in_tree():
		return _guide.get_global_rect().grow(5.0)
	return Rect2()


func _loss_area(track: Rect2) -> Rect2:
	# Reserve the two deltas together. Even on a hit that breaks armour
	# and takes health, each change stays directly over its own digits.
	var pair: Rect2 = _vitals.vital_track(true).merge(_vitals.vital_track(false))
	var lift := 45.0 if _vitals._field_touch else 52.0
	var band := Rect2(pair.position.x, pair.get_center().y - lift, pair.size.x, 26.0)
	var guide: Rect2 = _guide_bounds()
	if _pad.visible and band.intersects(_hud._field_stick.grow(6.0)):
		band.position.y = _hud._field_stick.position.y - 6.0 - band.size.y
	# A moving thumb may cover either reading. Displace the pair only
	# while the finger occupies that part of the glass.
	for attempt: int in _pad._contacts.size() + 1:
		if band.intersects(guide):
			band.position.y = guide.position.y - band.size.y
		var prior := band.position
		for index: int in _pad._contacts:
			var finger: Vector2 = _pad._contacts[index]
			if band.grow(Thumb.OCCLUSION).has_point(finger):
				var above := finger.y - Thumb.OCCLUSION - band.size.y - 6.0
				if above >= _pad.safe_insets().y + 100.0:
					band.position.y = above
				else:
					band.position.x = finger.x + Thumb.OCCLUSION + 6.0
		if prior == band.position:
			break
	return Rect2(band.position + Vector2.RIGHT * (track.position.x - pair.position.x),
			Vector2(track.size.x, band.size.y))


func _reserve_markers() -> void:
	_blocked.clear()
	_blocked.append(_guide_bounds())
	for key: StringName in [&"vitals", &"ammo", &"objective"]:
		_blocked.append(_vitals.region_rect(key))
	# The title, calls and action hint can appear during a live scan. Keep
	# the chevron on its actor's axis, including with touch controls hidden.
	for card: Control in [
		_vitals.get_node_or_null(^"FlightInstruments/Hull"),
		_vitals.get_node_or_null(^"KeeperBar"),
		_vitals.get_node_or_null(^"StreakLabel"),
		_hud.notice_card,
		_hud.prompt_label,
	]:
		if card != null and card.is_visible_in_tree():
			_blocked.append(card.get_global_rect().grow(5.0))
	if not _pad.visible:
		return
	_blocked.append(_hud._field_stick)
	_blocked.append(_pad.pause_button().get_global_rect())
	for action: StringName in _pad.SLOTS:
		_blocked.append(_pad.button(action).get_global_rect().grow(6.0))
	for index: int in _pad._contacts:
		_blocked.append(Rect2(_pad._contacts[index], Vector2.ZERO).grow(Thumb.OCCLUSION))
	if _pad._overlay.active:
		var cancel := Rect2(_pad._grip.cancel_center, Vector2.ZERO)
		_blocked.append(cancel.grow(_pad._grip.cancel_radius))


## Keep the marker above its actor. Never move it sideways onto another target.
func _marker_position(point: Vector2) -> Vector2:
	var inset: Vector4 = _hud._field_safe if _pad.visible else Vector4.ZERO
	var safe := Rect2(
			Vector2(inset.x, inset.y), size - Vector2(inset.x + inset.z, inset.y + inset.w)
	)
	if not safe.has_point(point):
		return Vector2.INF
	var mid: Vector2 = size * 0.5
	var radius_squared: float = pow(size.y * 0.09, 2)
	for rise: float in [0.0, 24.0, 48.0]:
		var p: Vector2 = point - Vector2.DOWN * rise
		var area := Rect2(p - Vector2(27, 16), Vector2(54, 22))
		if (
				not safe.encloses(area)
				or mid.distance_squared_to(mid.clamp(area.position, area.end)) < radius_squared
		):
			continue
		var clear: bool = true
		for bounds: Rect2 in _blocked:
			if bounds.intersects(area):
				clear = false
				break
		if clear:
			return p
	return Vector2.INF


func _markers() -> void:
	var cam: Camera3D = _wearer.camera
	var alpha: float = smoothstep(0.0, 0.37, _ping)
	var grow: float = 1.0 - smoothstep(0.0, 0.27, scan_seconds - _ping)
	for actor: Node3D in _targets:
		if not is_instance_valid(actor) or not actor.is_inside_tree() or not actor.is_hittable():
			continue
		var focus: Vector3 = actor.aim_point() + Vector3.UP * 0.82
		if cam.is_position_behind(focus):
			continue
		var p: Vector2 = _marker_position(cam.unproject_position(focus))
		if not p.is_finite():
			continue
		var spread: float = 13.0 + grow * 9.0
		var bridge := PackedVector2Array([p - Vector2(spread, 6), p, p + Vector2(spread, -6)])
		draw_polyline(bridge, Color(DEEP, alpha * 0.83), 8.0, true)
		draw_polyline(bridge, Color(GOLD, alpha), 3.0, true)
		draw_circle(p - Vector2(0, 10), 3.1, Color(COLD, alpha))
