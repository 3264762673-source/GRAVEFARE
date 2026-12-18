extends "res://tests/seven/field_castings.gd"
## Compare the moving Foundry hatch in the player's camera. All lamps and
## shader settings come from the same live instance of PressureHall.

const BASE: String = "res://tmp/seven/day24/keystone/Before.res"
const EYES: Dictionary = {
	"hot": [Vector3(18.05, 0, 22.7), Vector3(18, 1.57, 17.52)],
	"west": [Vector3(16.37, 0, 19.47), Vector3(18, 1.57, 17.52)],
	"boss": [Vector3(18.12, 0, 19.12), Vector3(18, 1.57, 17.52)],
	"east": [Vector3(20.32, 0, 20.55), Vector3(18, 1.57, 17.52)],
	"shoe": [Vector3(16.56, 0, 20.17), Vector3(18, 0.36, 17.49)],
	"cold": [Vector3(18.05, 0, 22.7), Vector3(18, 1.57, 17.52)],
}
var _hall: Node3D
var _latch: MeshInstance3D
var _stock: Mesh
var _current: Mesh
var _codes: ShaderMaterial
var _matte: StandardMaterial3D


func _run() -> void:
	if not FileAccess.file_exists(BASE):
		push_error("Prepare the previous Foundry latch first.")
		quit(2)
		return
	if not OS.get_cmdline_user_args().has("images"):
		await process_frame
		var start: float = root.get_process_delta_time()
		var live: bool = false
		for i in 12:
			await process_frame
			if root.get_process_delta_time() != start:
				live = true
				break
		if not live:
			push_error("Use a live clock for the door comparison.")
			quit(2)
			return
	await _run_castings(EYES, "DAY_LATCH_RESULT", 2)


func _bind() -> void:
	_hall = level.get_node("PressureHall")
	_latch = _hall.get_node("Latch")
	_stock = load(BASE)
	_current = _latch.mesh
	var counts: Array[int] = []
	for part: Mesh in [_stock, _current]:
		u.check(part.get_surface_count() == 1, "single casting")
		counts.append(part.surface_get_array_index_len(0) / 3)
	u.data["faces"] = counts
	u.check(counts[0] == 1336 and counts[1] == 4712, "triangle budget")
	u.check(_stock.get_aabb().is_equal_approx(_current.get_aabb()), "same door bounds")
	u.check(_latch.material_override == _hall._cast, "shared hall material")
	u.check(_latch.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "shadow budget")
	u.check(not mission.core_door.is_open() and _hall._heat == 0.0, "closed on arrival")
	_matte = StandardMaterial3D.new()
	_matte.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_matte.albedo_color = Color.BLACK
	_codes = ShaderMaterial.new()
	_codes.shader = Shader.new()
	_codes.shader.code = """shader_type spatial;
render_mode unshaded;
void fragment(){
	ALBEDO = UV2.y < 0.5 ? vec3(1.,0.,0.) : vec3(0.,1.,0.);
	if (UV2.y > 5.) ALBEDO = vec3(step(8., UV2.y),0.,1.);
}"""


func _pair(label: String, position: Vector3, target: Vector3) -> void:
	await _teleport(position, target)
	if label == "cold":
		mission.valves[&"low"].mark_open()
		mission._apply_valve_effect(&"low", true)
		mission._advance_machines(mission._film_time + mission.deck_seconds + 0.01)
		mission.valves[&"high"].mark_open()
		mission._apply_valve_effect(&"high", true)
		mission._start_core()
		mission._advance_machines(mission._film_time + mission.core_cool_seconds + 0.001)
		mission.core_door.set_physics_process(false)
	await u.frames(12)
	paused = true
	var camera: Transform3D = _lens.global_transform
	var door: Transform3D = mission.core_door.transform
	var finish: Material = _latch.material_override
	u.check(_latch.transform.is_equal_approx(door), label + " mounted")
	u.check(_latch.is_visible_in_tree() and _lens.is_position_in_frustum(target), label + " framed")
	u.check(player.global_position.distance_to(position) < 0.13, label + " grounded")
	u.check(_hall._heat == (1.0 if label == "cold" else 0.0), label + " coolant")
	u.check(_hall._last_gate == 0.0, label + " door closed")
	u.check(root.size == Vector2i(844, 390), label + " size")
	u.check(game.graphics.tier == StringName(_arg("tier", "low")), label + " tier")
	var readings: Array[Dictionary] = []
	if _pictures:
		var speed: float = Engine.time_scale
		Engine.time_scale = 0.0
		for revised: bool in [false, true]:
			var key: String = label + ("_new" if revised else "_old")
			_latch.mesh = _current if revised else _stock
			_latch.material_override = finish
			await _picture(key)
			_latch.material_override = _matte
			await _picture(key + "_dark")
			_latch.material_override = _codes
			await _picture(key + "_areas")
		_latch.material_override = finish
		await _picture(label + "_repeat")
		Engine.time_scale = speed
	else:
		for revised: bool in [false, true, true, false]:
			_latch.mesh = _current if revised else _stock
			readings.append(await _batch(revised))
		for block: Dictionary in readings:
			var extra: int = u.data["faces"][1] - u.data["faces"][0]
			u.check(block.calls > 0 and block.calls == readings[0].calls, label + " draws")
			u.check(
					block.faces == readings[0].faces + (extra if block.active else 0),
					label + " triangles"
			)
			u.check(block.wall_ms.median > 0, label + " elapsed")
	_latch.mesh = _current
	u.check(camera.is_equal_approx(_lens.global_transform) and _lens.current, label + " same eye")
	u.check(_latch.transform.is_equal_approx(door), label + " fixed machine")
	u.check(_latch.material_override == _hall._cast, label + " restored")
	_budget[label] = { "eye": _xyz(camera.origin), "target": _xyz(target), "blocks": readings }
	paused = false


func _motion_check() -> void:
	u.check(mission.core_door.is_moving(), "door motor engaged")
	for i in 8:
		mission._advance_machines(mission._film_time + mission.door_seconds * 0.126)
		await u.frames(4)
		u.check(_latch.transform.is_equal_approx(mission.core_door.transform), "moving plate")
		if _pictures and i in [1, 3, 7]:
			await _picture("travel_" + str(i))
	u.check(mission.core_door.is_open() and _hall._last_gate > 0.99, "door open")
	u.check(level.get_node("Machines/Exit").is_open(), "exit live")
