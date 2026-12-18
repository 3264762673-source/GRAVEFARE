extends "res://tests/v2/v2_light_probe.gd"
## Render-only art fixture. Uses the real field map, stage, valve and mover
## methods. Captures are fixed-camera comparisons in an isolated save.

const TAG: String = "FIELD_HALL_RESULT"
const EYES: Dictionary = {
	"lift": [Vector3(18.06, 1.63, 17.75), Vector3(18, 1.48, 14)],
	"step": [Vector3(18.54, 1.63, 16.54), Vector3(18.18, 0.88, 14.04)],
	"entry": [Vector3(20, 3.65, 48), Vector3(20, 3.65, 15)],
	"left": [Vector3(20, 3.65, 45.5), Vector3(0, 2.4, 39.5)],
	"right": [Vector3(21, 3.65, 46), Vector3(35, 5.7, 45.6)],
	"back": [Vector3(20, 3.65, 44.2), Vector3(20, 4.34, 49.8)],
	"edge": [Vector3(20, 3.65, 49.58), Vector3(25, 3.75, 49.58)],
	"inlet": [Vector3(8, 1.65, 28), Vector3(0.18, 2.42, 24)],
	"landing": [Vector3(32, 6.62, 22), Vector3(39.87, 6.6, 22)],
	"tunnel": [Vector3(-3.5, 1.65, 23.5), Vector3(-3.0, 1.65, 7)],
	"pump": [Vector3(-2.5, 1.65, 7.75), Vector3(4.5, 1.5, 5.5)],
	"loft": [Vector3(34, 6.65, 46), Vector3(34, 6.65, 13.5)],
	"turn": [Vector3(34.4, 6.62, 19.8), Vector3(32, 6.6, 14.6)],
	"high": [Vector3(27, 6.65, 13.5), Vector3(27, 6.45, 9.9)],
	"low": [Vector3(4.5, 1.65, 5), Vector3(4.5, 1.4, 1.6)],
	"deck": [Vector3(20.9, 2.65, 25.45), Vector3(27.8, 2.0, 22), 47.0],
	"ramp": [Vector3(27, 2.9, 22), Vector3(33, 6.5, 22)],
	"hero": [Vector3(14.75, 3.2, 35.8), Vector3(18, 6.25, 15.2), 46.0],
	"core": [Vector3(17.1, 3.7, 30.1), Vector3(18, 5.4, 15.2), 47.0],
	"gate": [Vector3(18.05, 1.61, 22.7), Vector3(18, 1.5, 17.3), 47.0],
}

var _room: Node3D
var _hall: Node3D
var _orders: Node3D
var _lens: Camera3D
var _mission: Node
var _cast: ShaderMaterial
var _director: Node
var _quality: StringName
var _records: Dictionary = {}


func _run() -> void:
	u = Util.new(self)
	if DisplayServer.get_name() == "headless":
		u.check(false, "A rendered Compatibility viewport is required")
		u.finish(TAG)
		return
	await u.enter_main(false)
	game = u.game_root()
	for tick: int in 1800:
		if not game.boot_loading():
			break
		await process_frame
	u.check(not game.boot_loading(), "GameRoot cleared its boot stage")
	if game.boot_loading():
		u.finish(TAG)
		return
	game.touch.force_visible = true
	_director = get_first_node_in_group(&"effects_director")
	_quality = _director.quality_level
	_director.set_quality(&"high")
	# Capture the first load before inspecting resources or running warm checks.
	await _enter("first")
	_check_geometry()
	await _compare_states()
	game.open_main_menu()
	await _draws(6)
	await _enter("repeat")
	await _detached_comparison()
	game.open_main_menu()
	await _draws(6)
	await _player_view()
	game.open_main_menu()
	await _draws(6)
	_director.set_quality(_quality)
	u.data["views"] = _records
	u.finish(TAG)


func _enter(key: String) -> void:
	var start: int = Time.get_ticks_usec()
	game.start_induction(2)
	var opened: int = Time.get_ticks_usec()
	await RenderingServer.frame_post_draw
	var first: int = Time.get_ticks_usec()
	(
			u.data[key + "_ms"]
	) = [snappedf((opened - start) * 0.001, 0.1), snappedf((first - opened) * 0.001, 0.1)]
	_room = game.level
	_orders = _room.get_node("Orders")
	_lens = _orders.get_node("Camera")
	_hall = _room.get_node("PressureHall")
	_mission = _room.get_node("Mission")
	_cast = _hall.get_node("Kiln").material_override
	for tick: int in 240:
		if _orders.active and not _orders.preparing and _hall._pending.is_empty() and not _hall._opening:
			break
		await process_frame
	await RenderingServer.frame_post_draw
	u.check(_orders.active and not _orders.preparing, key + " opening prepared")
	u.check(
			_hall._pending.is_empty() and not _hall._opening,
			key + " stagger completed"
	)
	u.check(_mission.core_state == &"hot", key + " initial core")
	u.check(is_zero_approx(_hall._heat), key + " local material reset")
	_orders.set_process(false)
	_orders.get_node("HudLayer").hide()
	for part: Node in _orders.get_children():
		if part is Node3D and part != _lens:
			part.hide()
	if _room.has_node("RailSet"):
		_room.get_node("RailSet").hide()
	# The opening camera may still be in the remote railway coach. Move it to
	# the entry before checking a prop gated by the service passage portals.
	_lens.current = true
	_lens.look_at_from_position(EYES["entry"][0], EYES["entry"][1], Vector3.UP)
	await _draws(3)
	u.check(_hall.get_node("Kiln").visible, key + " kiln visible at the entry")
	u.check(not _hall.get_node("Chamber").visible, key + " lift culled behind the closed hatch")


func _check_geometry() -> void:
	u.check(
			_hall.get_parent() == _room and _hall.transform.is_equal_approx(Transform3D.IDENTITY),
			"hall local datum"
	)
	u.check(
			_hall.find_children("*", "CollisionObject3D", true, false).is_empty(),
			"visual geometry adds no collisions"
	)
	u.check(
			_hall.find_children("*", "NavigationRegion3D", true, false).is_empty(),
			"baked navigation stays external"
	)
	u.check(
			_cast.resource_local_to_scene and _hall.cladding.resource_local_to_scene,
			"scene-local shader feedback"
	)
	var pieces: Array[Node] = _hall.find_children("*", "MeshInstance3D", true, false)
	var triangles: int = 0
	var unique: Dictionary = {}
	for part: MeshInstance3D in pieces:
		u.check(
				part.mesh is ArrayMesh
				and part.mesh.get_surface_count() == 1
				and part.material_override == _cast,
				"one shared casting surface at " + part.name
		)
		triangles += part.mesh.surface_get_array_index_len(0) / 3
		unique[part.mesh] = true
	u.data["cast"] = [pieces.size(), unique.size(), triangles]
	u.check(triangles > 0 and triangles < 150000, "shared hall geometry budget")
	for light: Light3D in _hall.find_children("*", "Light3D", true, false):
		u.check(
				light.distance_fade_enabled and not light.shadow_enabled,
				"bounded local fill " + light.name
		)
	var old: PackedScene = load("res://game/d54/m2_foundry/D54Foundry.tscn")
	var legacy: Node = old.instantiate()
	u.check(not legacy.has_node("PressureHall"), "existing foundry does not load the new casting")
	u.check(
			legacy.get_node("Machines/MaintDeck/Plate").material_override != _hall.cladding,
			"campaign material unchanged"
	)
	legacy.free()


func _compare_states() -> void:
	for key: String in [
		"entry",
		"left",
		"right",
		"back",
		"edge",
		"inlet",
		"landing",
		"hero",
		"core",
		"gate",
		"loft",
		"turn",
		"high",
		"tunnel",
		"pump",
		"low",
		"deck",
	]:
		await _capture(key)
		if key == "tunnel":
			u.check(
					not _hall.get_node("Kiln").visible and _hall.get_node("Tunnel").visible,
					"covered tunnel excludes distant room"
			)
		if key == "low":
			var rotor: Node3D = _hall.get_node("WestFan")
			var pose: Transform3D = rotor.transform
			await _draws(4)
			u.check(
					rotor.visible and not pose.is_equal_approx(rotor.transform),
					"pump impeller turns"
			)
	_director.set_quality(&"low")
	await _capture("entry", "economy")
	u.check(
			_cast.get_shader_parameter(&"economy")
			and _hall.cladding.get_shader_parameter(&"economy"),
			"low tier applied"
	)
	u.check(
			not _hall.get_node("Arcade").visible
			and _hall.get_node("Tracks").visible
			and _hall.get_node("Kiln").visible,
			"route and kiln survive low tier"
	)
	_director.set_quality(&"high")
	var low: Node3D = _mission.valves[&"low"]
	var high: Node3D = _mission.valves[&"high"]
	var angle: float = _hall.get_node("LowerDial").rotation.z
	low.set_state(0.46, true)
	await _draws(3)
	u.check(
			not is_equal_approx(angle, _hall.get_node("LowerDial").rotation.z),
			"needle follows partial valve travel"
	)
	u.check(
			_hall
			.get_node("LowerWheel")
			.transform
			.is_equal_approx(low.transform * low.get_node("Wheel").transform),
			"low wheel registered"
	)
	u.check(
			_hall._last_pair.is_equal_approx(Vector2(0.0, 0.46)),
			"gauges report independent valve travel"
	)
	low.mark_open()
	_mission._apply_valve_effect(&"low", true)
	_mission._advance_machines(_mission._film_time + _mission.deck_seconds * 0.53)
	await _capture("deck", "lifting")
	u.check(
			_hall._last_deck > 0.0 and _hall._last_deck < 1.0,
			"deck trim follows the moving incline"
	)
	_check_deck()
	_mission._advance_machines(_mission._film_time + _mission.deck_seconds)
	await _capture("deck", "raised")
	_check_deck()
	u.check(_mission.deck.is_open() and _hall._last_deck > 0.99, "lift reached the gallery")
	await _capture("ramp", "raised")
	u.check(_mission.core_state == &"hot" and _mission.steam_on, "one valve leaves steam live")
	high.mark_open()
	_mission._apply_valve_effect(&"high", true)
	_mission._start_core()
	_mission._advance_machines(_mission._film_time + _mission.core_cool_seconds * 0.50)
	await _capture("core", "quenching")
	u.check(
			not _mission.steam_on and not _mission.core_door.is_open(),
			"steam cleared before hatch"
	)
	u.check(absf(_hall._heat - 0.50) < 0.02, "halfway change matches the real clock")
	_mission._advance_machines(_mission._film_time + _mission.core_cool_seconds * 0.56)
	_mission._advance_machines(_mission._film_time + _mission.door_seconds + 0.04)
	await _draws(12)
	var exit: Node3D = _room.get_node("Machines/Exit")
	u.check(exit.is_open(), "entrance still accepts a living player")
	var trigger: CollisionShape3D = exit.get_node("Trigger/Shape")
	u.check(is_equal_approx((trigger.shape as CylinderShape3D).radius, 2.0), "two metre line")
	u.check(is_equal_approx(_cast.get_shader_parameter(&"gate"), 1.0), "lift follows hatch")
	u.check(_hall.get_node("Chamber").visible, "lift revealed on opening")
	u.check(not _room.get_node("Machines/CoreGlow/Pool").visible, "floor uncovered")
	for piece: String in ["Ring", "Disc", "Column"]:
		u.check(not exit.get_node(piece).visible, "retire " + piece)
	for k: String in ["gate", "core", "entry", "high", "low", "lift", "step"]:
		await _capture(k, "cold")
	u.check(
			_mission.core_state == &"open" and is_equal_approx(_hall._heat, 1.0),
			"core fully open and cold"
	)
	u.check(
			_hall.get_node("Latch").transform.is_equal_approx(_mission.core_door.transform),
			"bolt tracks moving hatch"
	)
	u.check(_hall._last_pair.is_equal_approx(Vector2.ONE), "both return lines accepting coolant")
	var warm: float = _records["core"]["red_minus_blue"]
	var cool: float = _records["core_cold"]["red_minus_blue"]
	u.check(warm > cool + 0.055, "furnace visibly changes from orange to cold")


func _check_deck() -> void:
	u.check(
			_hall.get_node("Platform").transform.is_equal_approx(_mission.deck.transform),
			"brass rail matches the actual deck"
	)
	u.check(
			is_equal_approx(_cast.get_shader_parameter(&"rise"), _mission.deck.progress()),
			"strip follows deck progress"
	)


func _detached_comparison() -> void:
	# Drop only this fixture on a second load. The unchanged stage, steam
	# effect, map, lens and quality tier form the control for the contact sheet.
	var before: int = _room.find_children("*", "CollisionObject3D", true, false).size()
	var originals: Dictionary = _hall._source_materials.duplicate()
	var panels: Array = _hall._retired.duplicate()
	_room.remove_child(_hall)
	var restored: bool = true
	for mesh: MeshInstance3D in originals:
		restored = restored and mesh.material_override == originals[mesh]
	for mesh: MeshInstance3D in panels:
		restored = restored and mesh.visible
	u.check(
			not originals.is_empty() and not panels.is_empty() and restored,
			"detaching restores legacy materials and visibility"
	)
	u.check(
			before == _room.find_children("*", "CollisionObject3D", true, false).size(),
			"identical collision count"
	)
	_hall.free()
	await _capture("entry", "control")
	await _capture("hero", "control")
	await _capture("high", "control")
	await _capture("low", "control")


func _capture(place: String, suffix: String = "") -> void:
	var args: Array = EYES[place]
	_lens.look_at_from_position(args[0], args[1], Vector3.UP)
	if args.size() > 2:
		_lens.rotate_object_local(Vector3.UP, 0.115)
	_lens.fov = float(args[2]) if args.size() > 2 else 63.0
	await _draws(3)
	await RenderingServer.frame_post_draw
	var label: String = place if suffix.is_empty() else place + "_" + suffix
	var img: Image = root.get_texture().get_image()
	u.check(img.save_png(u.out_dir.path_join(label + ".png")) == OK, "saved image " + label)
	var lights: Array = _lights_in_view(_lens)
	var grey: Array = _grey(img)
	var calls: int = root.get_render_info(
			Viewport.RENDER_INFO_TYPE_VISIBLE,
			Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME
	)
	var triangles: int = root.get_render_info(
			Viewport.RENDER_INFO_TYPE_VISIBLE,
			Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME
	)
	var tint: float = 0.0
	var samples: int = 0
	for row: int in range(int(img.get_height() * 0.19), int(img.get_height() * 0.66), 3):
		for column: int in range(int(img.get_width() * 0.4), int(img.get_width() * 0.68), 3):
			var pixel: Color = img.get_pixel(column, row)
			tint += pixel.r - pixel.b
			samples += 1
	tint /= maxi(1, samples)
	(
			_records[label]
	) = {
		"lights": lights,
		"grey": grey,
		"draw_calls": calls,
		"primitives": triangles,
		"red_minus_blue": tint,
	}
	u.check(int(lights[0]) < int(lights[2]), "below positional light cap " + label)
	if suffix != "control":
		u.check(grey[0] > 11.0 and grey[0] < 175.0, "readable exposure " + label)
	print(
			"FIELD_HALL ",
			label,
			" grey=",
			grey,
			" lamps=",
			lights,
			" calls=",
			calls,
			" primitives=",
			triangles,
			" tint=",
			snappedf(tint, 0.001)
	)


func _player_view() -> void:
	# Recheck the actual gameplay lens. The wider inspection camera alone
	# failed to reveal one route plate under the touch controls.
	game.start_induction(2)
	_room = game.level
	_orders = _room.get_node("Orders")
	_hall = _room.get_node("PressureHall")
	game.player.set_input_owner(&"script")
	for tick: int in 220:
		await process_frame
		if _orders.elapsed > 0.48 and not _orders.preparing:
			_orders.skip()
			break
	await _draws(19)
	_lens = root.get_camera_3d()
	u.check(not _orders.active and _lens == game.player.camera, "player lens restored after skip")
	var safe: Vector4 = game.touch.safe_insets_override
	for label: String in ["play", "insets"]:
		if label == "insets":
			game.touch.safe_insets_override = Vector4(68.0, 0.0, 68.0, 24.0)
			game.touch.refresh_layout()
			await _draws(5)
		await RenderingServer.frame_post_draw
		var directory: String = u.out_dir
		u.check(
				root.get_texture().get_image().save_png(directory.path_join(label + ".png")) == OK,
				"saved " + label
		)
		var counts: Array = _lights_in_view(_lens)
		u.check(counts[0] < counts[2], label + " playing light cap")
		u.data[label + "_lights"] = counts
		_check_plate_layout(label)
	game.touch.safe_insets_override = safe
	game.touch.refresh_layout()


func _check_plate_layout(label: String) -> void:
	var tracks: MeshInstance3D = _hall.get_node("Tracks")
	var arrays: Array = tracks.mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var tags: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
	var rects: Dictionary[int, Rect2] = {}
	for i: int in points.size():
		var code: int = roundi(tags[i].y)
		if code not in [13, 14] or points[i].x < 10.0:
			continue
		var screen: Vector2 = _lens.unproject_position(tracks.to_global(points[i]))
		if rects.has(code):
			rects[code] = rects[code].expand(screen)
		else:
			rects[code] = Rect2(screen, Vector2.ZERO)
	u.check(rects.size() == 2, label + " both indicator rings")
	var window: Rect2 = root.get_visible_rect()
	var targets: Array[Node] = game.touch.find_children("*", "Button", true, false)
	u.check(game.touch.button(&"fire").is_visible_in_tree(), label + " touch actions shown")
	for code: int in rects:
		var blocked: Array[String] = []
		for action: Button in targets:
			if action.is_visible_in_tree() and action.get_global_rect().intersects(rects[code]):
				blocked.append(action.name)
		u.check(window.encloses(rects[code]), "%s plate %d inside screen" % [label, code])
		u.check(blocked.is_empty(), "%s plate %d clear of buttons %s" % [label, code, str(blocked)])
		u.data[label + "_" + str(code)] = str(rects[code])



func _draws(count: int) -> void:
	# The pressure hall observes the machines in _process. A slow import
	# can cover many physics steps without drawing the new machine poses.
	for frame: int in count:
		await RenderingServer.frame_post_draw
