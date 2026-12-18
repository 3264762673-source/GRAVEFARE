extends SceneTree
## A deterministic effects fixture on the real foundry map. The presentation
## clock and mission phases are explicitly staged here, not a combat run.
## field_foundry_run.gd covers the actual valve interactions and travel.

const Util = preload("res://tests/doom/check_util.gd")
const FOUNDRY: String = "res://game/greyline/foundry/FieldFoundry.tscn"
const CAMPAIGN: String = "res://game/d54/m2_foundry/D54Foundry.tscn"
const TIERS: Array[StringName] = [&"low", &"medium", &"high"]
const ARMS: Array[String] = [
	"Grates",
	"Vents",
	"Eddies",
	"Purge",
	"Spray",
	"Cinders",
	"High",
	"Low",
]
const LEGACY: Array[String] = [
	"SteamWall/Plume_0",
	"SteamWall/Plume_1",
	"SteamWall/Plume_2",
	"SteamWall/Plume_3",
	"Valve_high/Steam",
	"Valve_low/Steam",
	"CorePlume",
]

var u: RefCounted
var level: Node3D
var mission: Node
var film: Node
var lens: Camera3D
var veil: Node3D
var rendered: bool
var _frames: Dictionary = {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/answer/steam/check")
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	rendered = DisplayServer.get_name() != "headless"
	level = load(FOUNDRY).instantiate()
	root.add_child(level)
	mission = level.get_node("Mission")
	film = level.get_node("Orders")
	lens = film.get_node("Camera")
	veil = level.get_node_or_null("SteamVeil")
	u.check(veil != null, "mounted on the standalone map")
	if veil == null:
		level.free()
		u.finish("FIELD_STEAM_RESULT")
		return
	lens.make_current()
	mission.set_physics_process(false)
	film.set_process(false)
	veil.set_process(false)
	for path: String in LEGACY:
		var old: CPUParticles3D = level.get_node("Machines/" + path)
		u.check(not old.visible and old.mesh != null, "hidden locally " + path)
	for part: String in ARMS:
		var mesh: MeshInstance3D = veil.get_node(part)
		u.check(mesh.mesh.get_surface_count() == 1, part + " batched")
		u.check(mesh.material_override.resource_local_to_scene, part + " material state isolated")
		u.check(
				mesh.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
				part + " no shadow pass"
		)
		u.check((mesh.mesh as ArrayMesh).custom_aabb.has_volume(), part + " explicit bounds")
	_audit()
	await _hot()
	await _close()
	await _cool()
	u.check(mission.player == null and mission.active_valve == &"", "no player or input required")
	u.check(
			not mission.steam_on and mission._core_t == 3.9,
			"rendering does not advance machine state"
	)
	root.remove_child(level)
	for path: String in LEGACY:
		u.check(level.get_node("Machines/" + path).visible, "original restored " + path)
	level.free()
	var old_map: Node = load(CAMPAIGN).instantiate()
	u.check(old_map.get_node_or_null("SteamVeil") == null, "no shared installation")
	for path: String in LEGACY:
		u.check(old_map.get_node("Machines/" + path).visible, "campaign unchanged " + path)
	old_map.free()
	await process_frame
	u.data["frames"] = _frames
	u.finish("FIELD_STEAM_RESULT")


func _audit() -> void:
	var grate: MeshInstance3D = veil.get_node("Grates")
	var danger: Rect2 = mission.STEAM_RECT
	var bounds: AABB = (grate.mesh as ArrayMesh).custom_aabb
	var drawn: AABB = grate.mesh.get_aabb()
	u.check(
			Vector2(drawn.position.x, drawn.position.z).distance_to(danger.position) < 0.06,
			"painted rail near edge"
	)
	u.check(
			Vector2(drawn.end.x, drawn.end.z).distance_to(danger.end) < 0.06,
			"painted rail far edge"
	)
	u.check(Vector2(bounds.position.x, bounds.position.z) == danger.position, "grating origin")
	u.check(Vector2(bounds.size.x, bounds.size.z) == danger.size, "grating covers hazard")
	u.check(
			veil.get_node("High").global_position == mission.valves[&"high"].global_position,
			"high seal position"
	)
	u.check(
			veil.get_node("Low").global_position == mission.valves[&"low"].global_position,
			"low seal position"
	)
	u.check(
			veil.get_node("High").material_override != veil.get_node("Low").material_override,
			"independent bursts"
	)
	var effect: ShaderMaterial = veil.get_node("Vents").material_override
	var noise: Texture2D = effect.get_shader_parameter(&"vortices")
	u.check(noise.get_width() == 256 and noise.get_height() == 256, "small baked density field")
	u.check(noise.get_image().has_mipmaps(), "filtered distant steam")
	for i in 8:
		var at: Node3D = level.get_node("Unbaked/VentGrate_%d" % i)
		u.check(is_equal_approx(at.global_position.x, 2.0 + 4.0 * i), "vent %d alignment" % i)


func _hot() -> void:
	lens.look_at_from_position(Vector3(22.5, 2.6, 30), Vector3(27, 2.7, 22))
	# Reproduce the original blocked camera at the same location.
	if rendered:
		veil.hide()
		_show_old(true)
		for i in 140:
			await process_frame
		await _capture("deck_before")
		_show_old(false)
		veil.show()
	veil._process(1.35)
	await _capture("deck_after")
	lens.look_at_from_position(Vector3(20, 3.8, 46), Vector3(17, 4.2, 14))
	veil._process(0.0)
	await _capture("platform")
	lens.look_at_from_position(Vector3(20.5, 3.3, 34), Vector3(14.6, 1.15, 25))
	for i in TIERS.size():
		var tier: StringName = TIERS[i]
		veil._quality(tier, 1.0)
		u.check(_visible() == 2 + i, "hot layer count " + tier)
		u.check(
				veil.get_node("Vents").visible and veil.get_node("Grates").visible,
				"hazard kept " + tier
		)
		await _capture("wall_" + tier)
	lens.look_at_from_position(Vector3(17, 1.7, 30.6), Vector3(16, 1.5, 24))
	veil._process(0.4)
	await _capture("near")
	lens.look_at_from_position(Vector3(14, 1.6, 27.5), Vector3(20, 1.6, 27.5))
	veil._process(0.08)
	await _capture("inside")
	lens.position = Vector3(200, -80, 200)
	veil._process(0.0)
	u.check(_visible() == 0, "culled during train inserts")
	film._frame_forge(&"deck", 0.48)
	paused = true
	var before: float = veil._elapsed
	veil._process(0.4)
	u.check(is_equal_approx(before, veil._elapsed), "gameplay pause")
	film.active = true
	film.index = 22
	film.elapsed = 0.62
	veil._process(1.5)
	u.check(is_equal_approx(before + 0.62, veil._elapsed), "uses cut time")
	var gain: float = veil.get_node("Vents").material_override.get_shader_parameter("gain")
	u.check(gain < 1.0 and gain > 0.0, "protect deck landmark")
	veil._process(1.5)
	u.check(is_equal_approx(before + 0.62, veil._elapsed), "holds with the cut on rotation")
	await _capture("working_deck")
	film.active = false
	film.index = -1
	paused = false
	veil._process(0.0)


func _close() -> void:
	lens.look_at_from_position(Vector3(27, 6.5, 14.4), Vector3(27, 7.4, 9.9))
	mission.valves[&"high"].mark_open()
	mission._set_steam(false)
	veil._process(0.17)
	u.check(
			veil.get_node("High").visible and not veil.get_node("Low").visible,
			"high seal releases"
	)
	u.check(not mission.steam_wall.get_node("Light").visible, "mission extinguishes spill")
	for i in 3:
		u.check(level.get_node("NavLinks/SteamLink_%d" % i).enabled, "pass open %d" % i)
	var signal_state: Vector2 = (
			veil
			.get_node("Grates")
			.material_override
			.get_shader_parameter("state")
	)
	u.check(signal_state.y == 0.0, "hazard rails change immediately")
	await _capture("seal")
	film._frame_forge(&"steam", 0.43)
	veil._process(0.27)
	u.check(veil.get_node("Vents").visible, "residual plume")
	await _capture("release")
	lens.look_at_from_position(Vector3(27, 6.5, 14.4), Vector3(27, 7.4, 9.9))
	veil._process(0.04)
	await _capture("seal_open")
	film._frame_forge(&"steam", 0.43)
	veil._process(1.08)
	u.check(
			not veil.get_node("Vents").visible and not veil.get_node("Eddies").visible,
			"no residual overdraw"
	)
	await _capture("pass")
	veil._process(0.55)
	u.check(not veil.get_node("High").visible, "wheel burst retired")
	mission.valves[&"low"].mark_open()
	veil._process(0.26)
	u.check(
			veil.get_node("Low").visible and not veil.get_node("High").visible,
			"low seal independent"
	)
	veil._process(2.0)


func _cool() -> void:
	lens.look_at_from_position(Vector3(15.6, 3.1, 31), Vector3(18, 5.4, 15))
	mission.core_state = &"cooling"
	mission._core_t = 0.22
	for tier: StringName in TIERS:
		veil._quality(tier, 1.0)
		u.check(veil.get_node("Purge").visible, "primary quench " + tier)
		u.check(veil.get_node("Spray").visible == (tier != &"low"), "droplet tier " + tier)
		u.check(veil.get_node("Cinders").visible == (tier != &"low"), "ember tier " + tier)
	for age: float in [0.1, 0.37, 0.94, 1.48, 2.12, 3.24, 3.9]:
		mission._core_t = age
		veil._process(0.0)
		u.check(veil.get_node("Purge").visible, "still venting %.2f" % age)
		u.check(veil.get_node("Cinders").visible == (age < 1.28), "embers go dark %.2f" % age)
		u.check(veil.get_node("Spray").visible == (age < 3.6), "spray settles %.2f" % age)
		await _capture("quench_%03d" % roundi(age * 100.0))
	mission.core_state = &"open"
	veil._process(0.1)
	u.check(_visible() == 1 and veil.get_node("Grates").visible, "only inactive grates remain")


func _show_old(value: bool) -> void:
	for path: String in LEGACY:
		level.get_node("Machines/" + path).visible = value


func _visible() -> int:
	var draws: int = 0
	for mesh: MeshInstance3D in veil.get_children():
		if mesh.is_visible_in_tree():
			draws += 1
	return draws


func _capture(label: String) -> void:
	if not rendered:
		return
	await process_frame
	await u.screenshot(label)
	_frames[label] = { "layers": _visible(), "clock": veil._elapsed, "quench": mission._core_t }
