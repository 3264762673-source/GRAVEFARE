extends Control
## The printed glass stays still. Only the pitch graduations, heading,
## dash capacitor and controls bound to the user respond to live input.

const Ink = preload("res://game/hud/visor/visor_ink.gd")
const COLD := Color("9be7f7")
const KEY := Color("07101b")
const STEP := 13.0
@export var cinematic: bool = false
@onready var _hud: Control = $".."
@onready var _glass: Control = $Canopy
var _pitch := 0.0
var _bearing := 0
var _charge := 1.0
var _sight := 0.0
var _activity := -1.0
var _view := Vector2.ZERO
var _inset := Vector4.ZERO
var _compact := false


# The film camera owns the view. Never sample the hidden gameplay actor.
func film_frame(lens: Camera3D, frame: Rect2, at: float, safe := Vector4.ZERO) -> void:
	var k := minf(frame.size.y / 720.0, frame.size.x / 1180.0)
	var span := frame.size / k
	var insets := Vector4(safe.x, maxf(0, safe.y - frame.position.y), safe.z, maxf(0, safe.w - frame.position.y)) / k
	if span != size or position != frame.position or scale.x != k or insets != _inset:
		_inset = insets
		position = frame.position
		size = span
		scale = Vector2.ONE*k
		$Hull.film_place(span)
		$Hull.position.x += insets.x
		_glass.queue_redraw()
	_pitch = rad_to_deg(lens.global_rotation.x)
	_bearing = posmod(roundi(-rad_to_deg(lens.global_rotation.y)),360)
	_glass.material.set_shader_parameter(&"activity",0.0)
	$Hull.film_damage(at)
	queue_redraw()


func sample(player: FpsPlayer, touch: bool, safe: Vector4) -> void:
	var activity := 1.0
	var settings: Node = _hud._gauge_settings
	if settings != null:
		activity = minf(settings.flash_strength, settings.camera_strength) if settings.impact_detail else 0.0
	if not is_equal_approx(_activity, activity):
		_activity = activity
		_glass.material.set_shader_parameter(&"activity", _activity)
	var pitch := snappedf(rad_to_deg(player.pitch), 0.25)
	var bearing := posmod(roundi(-rad_to_deg(player.global_rotation.y)), 360)
	var charge := snappedf(1.0 - player.dodge_cooldown_fraction(), 0.02)
	var lens := snappedf(player.camera.aim_amount(), 0.04)
	if (_pitch == pitch and _bearing == bearing and _charge == charge and _sight == lens
			and _compact == touch and _view == size and safe == _inset):
		return
	_pitch = pitch
	_bearing = bearing
	_charge = charge
	_sight = lens
	_compact = touch
	_view = size
	_inset = safe
	_glass.modulate.a = (0.82 if touch else 1.0) * (1.0 - lens * 0.70)
	self_modulate.a = (0.84 if touch else 1.0) * (1.0 - lens * 0.86)
	queue_redraw()


func _draw() -> void:
	if size.x < 360 or size.y < 220 or not is_node_ready():
		return
	# Pitch tape follows the moving horizon. Leave the entire central field
	# free, as well as the editable strip of mobile fire and gesture targets.
	var mid := size.y * 0.50
	if not _compact or _inset.z >= 43.0:
		var x := size.x - maxf(35.0, _inset.z + 3.0)
		var dir := -1.0
		var unit := _pitch / 5.0
		for i in range(-7, 8):
			var angle := floori(unit) + i
			var offset := (unit - angle) * STEP
			var alpha := (1.0 - smoothstep(36.0, 86.0, absf(offset))) if absf(offset) < 86.0 else 0.0
			if alpha <= 0.0 or absf(offset) < 4.0:
				continue
			var reach := 18.0 if angle == 0 else (10.0 if angle % 3 == 0 else 5.0)
			var eye := Vector2(x + dir * offset * offset * 0.00065, mid + offset)
			draw_line(eye, eye + Vector2(dir * reach, 0), Color(KEY, 0.42 * alpha), 3.0, true)
			draw_line(eye, eye + Vector2(dir * reach, 0), Color(COLD, 0.62 * alpha), 1.55, true)
		var origin := Vector2(x - dir * 7.0, mid)
		var zero := PackedVector2Array([origin - Vector2(0, 4.5), origin + Vector2(8 * dir, 0), origin + Vector2(0, 4.5)])
		draw_colored_polygon(zero, Color(Ink.LIGHT, 0.88))
		draw_line(origin + Vector2(11 * dir, 0), origin + Vector2(31 * dir, 0), Color(COLD, 0.73), 2.0, true)
	if size.x > 980.0:
		_heading()
	if not cinematic:
		_boost()


func _heading() -> void:
	var at := Vector2(roundf(size.x * 0.5), _inset.y + 41.0)
	var cursor := at + Vector2(0, -16)
	draw_colored_polygon(PackedVector2Array([cursor, cursor + Vector2(-5, -6),
			cursor + Vector2(5, -6)]), Ink.AMBER)
	draw_line(at + Vector2(-23, 15), at + Vector2(23, 15), Color(Ink.ICE, 0.76), 1.5)
	# No invented status strings. The scale is the actual world heading.
	for i in range(-6, 7):
		var tick := floori(_bearing / 5.0) + i
		var x := (tick * 5.0 - _bearing) * 3.3
		if absf(x) <= 35.0 or absf(x) > 99.0:
			continue
		var base := at + Vector2(x, x * x * 0.00046)
		var direction := Vector2(0, -9 if tick % 3 == 0 else -4)
		draw_line(base, base + direction, Color(COLD, 0.70), 1.8, true)
	for direction in [-1.0, 1.0]:
		draw_line(at + Vector2(direction * 35.0, 4), at + Vector2(direction * 99.0, 9), Color(COLD, 0.51), 1.4, true)
	Ink.caption(self, Ink.FIGURES, "%03d°" % _bearing, at, 22, Ink.LIGHT, 4)


func _boost() -> void:
	var edge: Vector2 = _hud._vitals_box.position + _hud._vitals_box.size
	var start := Vector2(edge.x + 10.0, size.y - _inset.w - 24.0)
	# The phone dodge control already contains this indicator.
	if _compact or _hud.player == null or not _hud.player.alive:
		return
	var color := COLD if _charge > 0.99 else Ink.LIGHT
	for j in 2:
		var tip := start + Vector2(j * 7, 0)
		draw_polyline(PackedVector2Array([tip - Vector2(5, 6), tip, tip + Vector2(-5, 6)]), Color(color, 0.88), 2.5, true)
	var p := start + Vector2(17, 0)
	var v := Vector2(87, 3.0)
	draw_line(p, p + v, Color(KEY, 0.62), 7.0, true)
	draw_line(p, p + v * _charge, Color(color, 0.76), 3.2, true)
