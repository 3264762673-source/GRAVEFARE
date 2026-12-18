extends "res://tests/seven/day_cross.gd"
## Observe the actual opening, then the first damage edge on a live scan.
## Only the control run disables the covered material sample.

const WIDE := Vector2i(844, 390)
const TALL := Vector2i(390, 844)

var _off: bool
var _turn: bool
var _capture: bool
var _opening: Array[Dictionary] = []
var _shade: TextureRect
var _original: Material
var _edge: ColorRect
var _presents: int
var _held: int
var _seen_response: bool
var _evidence: Dictionary = {}


func _enter_phone() -> void:
	_off = "unprimed" in OS.get_cmdline_user_args()
	_turn = "turn" in OS.get_cmdline_user_args()
	_capture = "capture" in OS.get_cmdline_user_args()
	_cross_marker = "DAY_RIM_RESULT"
	await super()
	u.check(_opening.size() == (18 if u.data.chapter == 2 else 16), "complete first title")
	u.check(_presents == (0 if _off else 1), "covered once when requested")
	u.check(_held == (4 if _turn else 0) and root.size == WIDE, "expected rotation and return")
	u.check(not film._rotation_hold and not film.preparing and not film.active, "in play")
	u.check(_shade.material == _original, "normal film material")
	u.check(_edge.get_parent().visible and not _edge.visible, "idle damage screen restored")
	u.check(player.weapons.current.id == &"bolter", "no equipment change underneath")
	u.data["cover"] = _opening
	u.data["unprimed"] = _off
	u.data["turn"] = _held
	u.data["capture"] = _capture
	u.data["edge"] = _evidence


func _expect() -> void:
	if _turn and is_instance_valid(film) and film.preparing and root.size == TALL:
		u.check(not _waiting and film._lead_frame == 4, "portrait draw in sequence")
		_waiting = true
		return
	super()


func _start_drawing() -> void:
	if is_instance_valid(film) and film.preparing:
		_observe_cover()
	super()


func _observe_cover() -> void:
	var step: int = film._lead_frame
	if step == 1:
		_shade = film.get_node("HudLayer/Film/Shade")
		_original = _shade.material
		_edge = game.get_node("EffectsDirector/DamageScreen/Effect")
		u.check(
				film.prepare_damage_edge and _edge.material is ShaderMaterial,
				"edge prepared by default"
		)
		if _off:
			film.prepare_damage_edge = false
	u.check(not _edge.get_parent().visible and not _edge.visible, "live HUD stays suspended")
	if _turn and film._rotation_hold:
		u.check(step == 4 and paused and root.size == TALL, "hold after fourth draw")
		u.check(film.get_node("HudLayer/Turn").is_visible_in_tree(), "turn guidance")
		u.check(_shade.material == _original, "restored under portrait cover")
		return
	u.check(step == _opening.size() + 1 and root.size == WIDE, "consecutive title draws")
	if step != 4 or _off:
		u.check(_shade.material == _original, "no material override on other draws")
		return
	var shutter: ColorRect = film.get_node("HudLayer/Film/Shutter")
	u.check(
			paused
			and film.elapsed == 0.0
			and not film.get_node("Dialogue").playing
			and shutter.is_visible_in_tree()
			and shutter.color.a == 1.0
			and shutter.get_index() > _shade.get_index()
			and shutter.get_global_rect().encloses(_shade.get_global_rect()),
			"opaque cover before speech"
	)
	u.check(_shade.is_visible_in_tree() and _shade.material == _edge.material, "same edge shader")
	u.check(_edge.material.get_shader_parameter(&"hit") == 0.0, "no synthetic damage")
	_presents += 1
	if _turn:
		_press_with(3, &"swap")
		film.skip()
		u.check(film.active and film.preparing and paused, "input cannot uncover the title")


func _save_frame(label: String) -> void:
	var image: Image = root.get_texture().get_image()
	u.check(
			image.get_size() == WIDE and image.save_png(u.out_dir.path_join(label + ".png")) == OK,
			label
	)


func _present() -> void:
	var previous: int = _prev
	super()
	if not is_instance_valid(film):
		return
	if film.preparing:
		var step: int = film._lead_frame
		if _turn and film._rotation_hold:
			_held += 1
			if _held == 4:
				root.set_deferred("size", WIDE)
			return
		var row: Dictionary = { "step": step }
		if not _turn and not _capture:
			row["gap"] = snappedf((_prev - previous) * 0.001, 0.01)
			row["draw"] = snappedf((_prev - _before) * 0.001, 0.01)
		_opening.append(row)
		if _capture and step in [3, 4, 5]:
			_save_frame("title_%02d" % step)
		if step == 4 and _turn:
			root.set_deferred("size", TALL)
		return
	if not _sampled or _seen_response:
		return
	_seen_response = true
	var expected: bool = _side != "alone" and not _quiet
	var strength: float = _edge.material.get_shader_parameter(&"hit")
	u.check(_edge.is_visible_in_tree() == expected, "actual damage edge")
	u.check((strength > 0.0) == expected, "live red edge respects flash control")
	u.check(_shade.material == _original, "film disconnected during play")
	_evidence["hit"] = strength
	_evidence["visible"] = _edge.is_visible_in_tree()
	if _capture:
		_save_frame("impact")
