extends "res://tests/seven/day_switch.gd"
## Observe the real opening before replaying the six touch selections.
## This probe never changes a material or forces a frame buffer readback.

var _opening_draws: Array[Dictionary] = []
var _enamel: Material
var _panel_mesh: Mesh
var _original_layers: int
var _steel_frame: int = -1
var _released: bool
var _test_touch: bool
var _turn_at_seven: bool
var _landscape: Vector2i
var _held_draws: int
var _last_us: int
var _before_us: int


func _enter_phone() -> void:
	_test_touch = "interrupt" in OS.get_cmdline_user_args()
	_turn_at_seven = "rotate" in OS.get_cmdline_user_args()
	RenderingServer.frame_pre_draw.connect(_before_title)
	RenderingServer.frame_post_draw.connect(_after_title)
	await super()
	RenderingServer.frame_pre_draw.disconnect(_before_title)
	RenderingServer.frame_post_draw.disconnect(_after_title)
	var foundry: bool = u.data.chapter == 2
	u.check(_opening_draws.size() == (18 if foundry else 16), "existing title length")
	u.check(_steel_frame == (7 if foundry else -1), "only the mill requires steel")
	u.check(_released, "enamel restored before the next covered draw")
	u.check(_dial_reset(film.get_node("Camera/SurfaceProof/Dial")), "clean handoff to play")
	u.check(player.weapons.current.id == &"bolter", "no change before control")
	if _turn_at_seven:
		u.check(_held_draws == 4 and root.size == _landscape, "four draw hold and return")
		u.check(not film._rotation_hold and not film.get_node("HudLayer/Turn").visible, "resumed")
	u.data["portrait_draws"] = _held_draws
	u.data["title"] = _opening_draws
	u.data["scale"] = root.scaling_3d_scale
	u.data["interrupt"] = _test_touch


func _dial_reset(panel: MeshInstance3D) -> bool:
	return (
			not panel.visible
			and panel.material_override == _enamel
			and panel.layers == _original_layers
			and panel.mesh == _panel_mesh
	)


func _before_title() -> void:
	_before_us = Time.get_ticks_usec()
	if not is_instance_valid(film) or not film.preparing:
		return
	var step: int = film._lead_frame
	var panel: MeshInstance3D = film.get_node("Camera/SurfaceProof/Dial")
	if _turn_at_seven and film._rotation_hold:
		u.check(step == 7 and paused and film.elapsed == 0.0, "frozen title")
		u.check(film.get_node("HudLayer/Turn").is_visible_in_tree(), "turn prompt")
		u.check(_dial_reset(panel), "no exposed material during hold")
		u.check(not film.get_node("Dialogue").playing, "no early speech")
		return
	if step == 1:
		_enamel = panel.material_override
		_panel_mesh = panel.mesh
		_original_layers = panel.layers
		u.check(_enamel is ShaderMaterial and _panel_mesh != null, "enamel reference")
	if step == 8:
		_released = _dial_reset(panel)
	if not panel.is_visible_in_tree():
		u.check(step != 6, "enamel still drawn")
		return
	var camera: Camera3D = film.get_node("Camera")
	var shutter: ColorRect = film.get_node("HudLayer/Film/Shutter")
	u.check(
			paused
			and shutter.is_visible_in_tree()
			and shutter.color.a >= 0.999
			and film.elapsed == 0.0
			and not film.get_node("Dialogue").playing,
			"opaque cover before speech"
	)
	u.check(
			camera.current
			and camera.is_position_in_frustum(panel.global_position)
			and (camera.cull_mask & panel.layers) != 0
			and panel.mesh == _panel_mesh,
			"the opening camera sees the original quad"
	)
	if step == 6:
		u.check(panel.material_override == _enamel, "dial retains enamel")
		return
	u.check(_steel_frame < 0, "one additional draw on the same quad")
	_steel_frame = step
	var metal: StandardMaterial3D = panel.get_active_material(0) as StandardMaterial3D
	u.check(
			metal != null
			and metal.albedo_texture == null
			and metal.use_z_clip_scale
			and is_equal_approx(metal.z_clip_scale, player.view_model.z_clip_scale),
			"untextured finish uses the view scale"
	)
	if _test_touch:
		_press(&"swap")
		film.skip()
		u.check(paused and film.preparing and film.active, "touch cannot uncover the sample")


func _after_title() -> void:
	var now: int = Time.get_ticks_usec()
	var gap: int = now - _last_us
	_last_us = now
	if not is_instance_valid(film) or not film.preparing:
		return
	var step: int = film._lead_frame
	if _turn_at_seven and film._rotation_hold:
		_held_draws += 1
		if _held_draws == 4:
			root.set_deferred("size", _landscape)
		return
	if _turn_at_seven and step == 7:
		_landscape = root.size
		root.set_deferred("size", Vector2i(_landscape.y, _landscape.x))
	u.check(step == _opening_draws.size() + 1, "consecutive title draws")
	var row: Dictionary = { "frame": step }
	if not _pixels:
		row.gap = gap * 0.001
		row.draw = (now - _before_us) * 0.001
	_opening_draws.append(row)
