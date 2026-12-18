extends SceneTree
## SQ-MAT acceptance (rendered, not --headless):
##   engine-cli check run --project <p> --script <p>/tests/squad/sq_mat_check.gd --label sq-mat --resolution 1280x720
## Checks: the five maps' ground materials use the stylised island_ground shader (with dust, seam,
## stroke layer) and sit in group scene_ground; cliffs / walls / props use stylized_surface (counts);
## the 8 PROP-SQ wrappers are inside their run scenes with toon materials + emission masks and no
## Glow light, placeholders hidden, colliders / triggers kept; opening a chest rotates the wrapper
## Lid; the teleporter glow tint follows its three states; the map01 ChestSpot_02 chest no longer
## blocks the SquadStart_1 -> TeleporterSite_1 route (navigation path non-empty, keeps > 1.2 m from
## the chest). Saves evidence screenshots and result.json into CHECK_OUT.
## Prints SQ_MAT_RESULT checks=N failures=M.

const MAPS: Array[String] = [
	"res://game/squad/maps/map01_neon/Map01Neon.tscn",
	"res://game/squad/maps/map02_dataport/Map02Dataport.tscn",
	"res://game/squad/maps/map03_garden/Map03Garden.tscn",
	"res://game/squad/maps/map04_junkyard/Map04Junkyard.tscn",
	"res://game/squad/maps/arena_core/ArenaCore.tscn",
]
const GROUND_SHADER := "res://game/squad/maps/common/island_ground.gdshader"
const SURFACE_SHADER := "res://game/squad/maps/common/stylized_surface.gdshader"
const TOON_SHADER := "res://effects/squad/toon/toon_body.gdshader"
## Props use the static toon shader (same lighting / albedo / emission contract, no per-instance
## feedback uniforms) since D-36: Web Compatibility caps the instance-uniform buffer at 1024 items.
const TOON_STATIC := "res://effects/squad/toon/toon_static.gdshader"
## [run scene, wrapper id, wrapper node path, hidden placeholder paths, collider/trigger path]
const PROPS: Array = [
	["res://game/squad/run/Chest.tscn", "CHEST", "Prop", ["Body", "Lid/LidMesh"], "Collider/Shape"],
	["res://game/squad/run/ChestLarge.tscn", "CHEST-LARGE", "PropLarge", ["Body", "Lid/LidMesh", "Prop"], "Collider/Shape"],
	["res://game/squad/run/DataCoin.tscn", "COIN", "Prop", ["Mesh"], ""],
	["res://game/squad/maps/common/JumpPad.tscn", "JUMPPAD", "Prop", ["Base", "Glow"], "Collision"],
	["res://game/squad/run/ShrineChance.tscn", "SHRINE-CHANCE", "Prop", ["Mesh"], "Collider/Shape"],
	["res://game/squad/run/ShrineCombat.tscn", "SHRINE-COMBAT", "Prop", ["Mesh"], "Collider/Shape"],
	["res://game/squad/run/SupplyStation.tscn", "SUPPLY", "Prop", ["Body", "Lid/Cross"], "Collider/Shape"],
	["res://game/squad/run/Teleporter.tscn", "TELEPORT", "Prop", ["Pad"], "Collider/Shape"],
]

var _out: String = OS.get_environment("CHECK_OUT")
var _checks: int = 0
var _failures: Array[String] = []
var _data: Dictionary = {}
var _shots: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(what)
		print("FAIL ", what)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(shot_name: String) -> void:
	if DisplayServer.get_name() == "headless" or _out.is_empty():
		return
	await RenderingServer.frame_post_draw
	var path: String = _out.path_join(shot_name + ".png")
	root.get_viewport().get_texture().get_image().save_png(path)
	_shots.append(path)


func _shader_path(m: Material) -> String:
	var sm: ShaderMaterial = m as ShaderMaterial
	if sm == null or sm.shader == null:
		return ""
	return sm.shader.resource_path


func _run() -> void:
	for path: String in MAPS:
		await _check_map(path)
	await _check_props()
	for mi: int in [0, 2, 3]:
		await _check_chest_route(mi)
	await _closeups()
	_data["checks"] = _checks
	_data["failures"] = _failures
	_data["shots"] = _shots
	if not _out.is_empty():
		var f: FileAccess = FileAccess.open(_out.path_join("result.json"), FileAccess.WRITE)
		f.store_string(JSON.stringify({"ok": _failures.is_empty(), "data": _data}, "  "))
	# Let queued frees finish so the run exits without leaked render instances.
	for n: Node in root.get_children():
		if n.is_queued_for_deletion() == false and n is Node3D:
			n.queue_free()
	await _frames(6)
	print("SQ_MAT_RESULT checks=%d failures=%d" % [_checks, _failures.size()])
	quit(0 if _failures.is_empty() else 1)


func _check_map(path: String) -> void:
	var map: Node3D = (load(path) as PackedScene).instantiate() as Node3D
	root.add_child(map)
	await _frames(2)
	var label: String = path.get_file().get_basename()
	var grounds: int = 0
	var ground_ok: int = 0
	var surfaces: Dictionary = {}
	var scanned: Dictionary = {}
	for node: Node in map.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi.mesh == null:
			continue
		for s in mi.mesh.get_surface_count():
			var m: Material = mi.get_active_material(s)
			if m == null:
				continue
			var sp: String = _shader_path(m)
			if mi.is_in_group(&"scene_ground"):
				grounds += 1
				var sm: ShaderMaterial = m as ShaderMaterial
				if sp == GROUND_SHADER and sm.get_shader_parameter("stroke_texture") != null \
						and float(sm.get_shader_parameter("dust_amount")) >= 0.1 \
						and sm.get_shader_parameter("surface_texture") != null:
					ground_ok += 1
				elif sp == SURFACE_SHADER and sm.get_shader_parameter("surface_texture") != null:
					# Bridge decks / arena tiles: paving on the stylised surface shader.
					ground_ok += 1
			if m.resource_path.is_empty() or scanned.has(m.resource_path):
				continue
			scanned[m.resource_path] = true
			var key: String = "stylized" if sp == SURFACE_SHADER else ("ground" if sp == GROUND_SHADER else m.get_class())
			surfaces[key] = int(surfaces.get(key, 0)) + 1
	var std_textured: int = 0
	for p: String in scanned:
		var mat: Material = load(p) as Material
		if mat is StandardMaterial3D and (mat as StandardMaterial3D).albedo_texture != null:
			std_textured += 1
	_data[label] = {"ground_surfaces": grounds, "ground_stylized": ground_ok, "materials": surfaces}
	# Arena tiles use stylized_surface on a scene_ground mesh (arena_floor); everything else the
	# island ground shader.
	_check(grounds > 0 and ground_ok == grounds, "%s: all %d ground surfaces use a stylised ground/surface shader (%d)" % [label, grounds, ground_ok])
	_check(int(surfaces.get("stylized", 0)) >= 3, "%s: >= 3 stylised surface materials (%d)" % [label, int(surfaces.get("stylized", 0))])
	_check(std_textured == 0, "%s: no scanned StandardMaterial3D left (%d)" % [label, std_textured])
	map.queue_free()
	await _frames(1)


func _check_props() -> void:
	var summary: Dictionary = {}
	for row: Array in PROPS:
		var scene: Node3D = (load(String(row[0])) as PackedScene).instantiate() as Node3D
		root.add_child(scene)
		await _frames(1)
		var id: String = row[1]
		var wrapper: Node3D = scene.get_node_or_null(NodePath(String(row[2]))) as Node3D
		_check(wrapper != null and wrapper.scene_file_path.ends_with("PROP-SQ-%s.tscn" % id), "%s: wrapper PROP-SQ-%s instanced" % [row[0], id])
		if wrapper == null:
			scene.queue_free()
			continue
		_check(wrapper.is_visible_in_tree(), "%s: wrapper visible" % id)
		var meshes: Array[Node] = wrapper.find_children("*", "MeshInstance3D", true, false)
		var toon: int = 0
		var emit: int = 0
		for n: Node in meshes:
			var m: Material = (n as MeshInstance3D).material_override
			if _shader_path(m) == TOON_SHADER or _shader_path(m) == TOON_STATIC:
				toon += 1
				if (m as ShaderMaterial).get_shader_parameter("emission_texture") != null \
						and float((m as ShaderMaterial).get_shader_parameter("emission_energy")) > 0.0:
					emit += 1
		_check(meshes.size() > 0 and toon == meshes.size() and emit == meshes.size(), "%s: %d meshes toon + emission (%d/%d)" % [id, meshes.size(), toon, emit])
		_check(wrapper.find_children("*", "OmniLight3D", true, false).is_empty(), "%s: wrapper Glow light removed" % id)
		for hp: String in row[3]:
			var h: Node3D = scene.get_node_or_null(NodePath(hp)) as Node3D
			_check(h != null and not h.is_visible_in_tree(), "%s: placeholder %s hidden" % [id, hp])
		if not String(row[4]).is_empty():
			var c: CollisionShape3D = scene.get_node_or_null(NodePath(String(row[4]))) as CollisionShape3D
			_check(c != null and c.shape != null and not c.disabled, "%s: collider/trigger %s kept" % [id, row[4]])
		summary[id] = {"meshes": meshes.size(), "toon": toon}
		if id == "CHEST" or id == "CHEST-LARGE":
			await _check_lid(scene, id)
		if id == "TELEPORT":
			_check_teleporter(scene)
		scene.queue_free()
		await _frames(1)
	_data["props"] = summary


func _check_lid(scene: Node3D, id: String) -> void:
	# Same call chest.gd makes on a successful purchase (economy is not under test here).
	if id == "CHEST":
		var lid: Node3D = scene.get_node_or_null(^"Prop/Model/Lid") as Node3D
		_check(lid != null, "CHEST: wrapper Lid present")
		if lid == null:
			return
		var path: NodePath = ^"Prop/Model/Lid" if scene.has_node(^"Prop/Model/Lid") else ^"Lid"
		scene.call(&"_set_lid_open", path, true)
		_check(absf(lid.rotation_degrees.x + 70.0) < 0.5, "CHEST: open rotates wrapper Lid to -70 deg (%.1f)" % lid.rotation_degrees.x)
		var src: String = (load("res://game/squad/run/chest.gd") as GDScript).source_code
		_check(src.contains("Prop/Model/Lid"), "chest.gd drives the wrapper Lid")
	else:
		# The large wrapper is a single mesh (no hinged lid in the source asset); the open state is
		# carried by the placeholder pivot, recorded as a deviation.
		_check(scene.get_node_or_null(^"Lid") != null, "CHEST-LARGE: Lid pivot kept")


func _check_teleporter(scene: Node3D) -> void:
	var mi: MeshInstance3D = scene.get_node_or_null(^"Prop/Model/Mesh") as MeshInstance3D
	_check(mi != null, "TELEPORT: wrapper mesh present")
	if mi == null:
		return
	var colors: Array[Color] = []
	for st: int in [0, 1, 2]:
		scene.set(&"state", st)
		scene.call(&"_refresh_look")
		colors.append((mi.material_override as ShaderMaterial).get_shader_parameter("emission_color") as Color)
	var idle: Color = scene.get(&"idle_color")
	var ready: Color = scene.get(&"ready_color")
	_check(colors[0].is_equal_approx(idle) and colors[1].is_equal_approx(idle) and colors[2].is_equal_approx(ready),
			"TELEPORT: glow idle/charging/ready = %s/%s/%s" % [colors[0], colors[1], colors[2]])
	var shared: ShaderMaterial = load("res://assets/models/PROP-SQ-TELEPORT/PROP-SQ-TELEPORT_toon.tres") as ShaderMaterial
	_check((shared.get_shader_parameter("emission_color") as Color).is_equal_approx(Color(0.3, 0.9, 1.0)),
			"TELEPORT: shared toon material not modified by state tint")


func _check_chest_route(map_index: int) -> void:
	var map: Node3D = (load(MAPS[map_index]) as PackedScene).instantiate() as Node3D
	var label: String = MAPS[map_index].get_file().get_basename()
	root.add_child(map)
	var spot: Marker3D = map.get_node(^"Markers/ChestSpot_02") as Marker3D
	var chest: Node3D = (load("res://game/squad/run/Chest.tscn") as PackedScene).instantiate() as Node3D
	map.add_child(chest)
	chest.global_transform = spot.global_transform
	var region: NavigationRegion3D = map.call(&"navigation_region", false) as NavigationRegion3D
	var nav_map: RID = region.get_navigation_map()
	for i in 60:
		await physics_frame
		if NavigationServer3D.map_get_iteration_id(nav_map) > 0:
			break
	var start: Marker3D = (map.call(&"squad_starts") as Array)[0] as Marker3D
	var site: Marker3D = (map.call(&"teleporter_sites") as Array)[0] as Marker3D
	var path: PackedVector3Array = PackedVector3Array()
	for i in 120:
		path = NavigationServer3D.map_get_path(nav_map,
				NavigationServer3D.map_get_closest_point(nav_map, start.global_position),
				NavigationServer3D.map_get_closest_point(nav_map, site.global_position), true, 1)
		if path.size() >= 2:
			break
		await physics_frame
	var min_d: float = 1000.0
	var c2: Vector2 = Vector2(spot.global_position.x, spot.global_position.z)
	for k in range(1, path.size()):
		var a: Vector2 = Vector2(path[k - 1].x, path[k - 1].z)
		var b: Vector2 = Vector2(path[k].x, path[k].z)
		min_d = minf(min_d, Geometry2D.get_closest_point_to_segment(c2, a, b).distance_to(c2))
	# Paving path (start -> centre) stays clear: the spot is > 3 m off its 2.5 m half-width.
	_check(absf(spot.global_position.x) > 5.0, "%s: ChestSpot_02 off the start->centre paving path (x=%.1f)" % [label, spot.global_position.x])
	# >= 2 m from every theme prop (footprint distance on XZ).
	var prop_d: float = 1000.0
	var c2p: Vector2 = Vector2(spot.global_position.x, spot.global_position.z)
	for n: Node in map.get_node(^"Props").get_children():
		for mi: Node in n.find_children("*", "MeshInstance3D", true, false):
			var a: AABB = (mi as MeshInstance3D).global_transform * (mi as MeshInstance3D).get_aabb()
			var cl := Vector2(clampf(c2p.x, a.position.x, a.end.x), clampf(c2p.y, a.position.z, a.end.z))
			prop_d = minf(prop_d, cl.distance_to(c2p))
	_check(prop_d >= 2.0, "%s: ChestSpot_02 >= 2 m from theme props (%.2f m)" % [label, prop_d])
	_check(path.size() >= 2, "%s: SquadStart_1 -> TeleporterSite_1 path non-empty (%d points)" % [label, path.size()])
	_check(min_d > 1.2, "%s: route keeps clear of the ChestSpot_02 chest (min %.2f m)" % [label, min_d])
	var builder: String = FileAccess.get_file_as_string("res://game/squad/maps/build_squad_maps.gd")
	var expect: String = ['["ChestSpot_02", 5.5, 19.0', "", '[-6.0, 12.0])', '["ChestSpot_02", 5.5, 19.0'][map_index]
	_check(builder.contains(expect), "%s: build script carries the ChestSpot_02 coordinate" % label)
	_data["chest_route_" + label] = {"points": path.size(), "min_distance": min_d, "prop_distance": prop_d,
			"spot": spot.global_position}
	# Evidence: shoulder view from SquadStart_1 with the chest in frame.
	var cam := Camera3D.new()
	map.add_child(cam)
	cam.global_position = start.global_position + Vector3(-2.0, 3.0, 5.0)
	cam.look_at(spot.global_position + Vector3(0, 0.5, 0))
	cam.current = true
	await _frames(6)
	await _shot("chest_spot02_route_" + label)
	map.queue_free()
	await _frames(2)


## Close-ups: ground seam, cliff gradient (map01) and a prop line-up incl. open chest and the three
## teleporter states (prop toon glow).
func _closeups() -> void:
	var map: Node3D = (load(MAPS[0]) as PackedScene).instantiate() as Node3D
	root.add_child(map)
	var cam := Camera3D.new()
	map.add_child(cam)
	cam.current = true
	cam.global_position = Vector3(3.5, 2.2, 8.0)
	cam.look_at(Vector3(1.0, 0.0, 3.0))
	await _frames(8)
	await _shot("closeup_ground_seam")
	cam.global_position = Vector3(30.0, -4.0, 52.0)
	cam.look_at(Vector3(18.0, -8.0, 34.0))
	await _frames(4)
	await _shot("closeup_cliff_gradient")
	var x: float = -9.0
	var tps: Array[Node3D] = []
	for row: Array in PROPS:
		if row[1] == "TELEPORT":
			continue
		var p: Node3D = (load(String(row[0])) as PackedScene).instantiate() as Node3D
		map.add_child(p)
		p.global_position = Vector3(x, 0.0, 0.0)
		if row[1] == "COIN":
			p.set_physics_process(false)
			p.global_position = Vector3(x, 0.8, 0.0)
		if row[1] == "CHEST":
			var open: Node3D = (load(String(row[0])) as PackedScene).instantiate() as Node3D
			map.add_child(open)
			open.global_position = Vector3(x, 0.0, 2.2)
			open.call(&"_set_lid_open", ^"Prop/Model/Lid", true)
		x += 2.6
	cam.global_position = Vector3(0.0, 2.6, 8.5)
	cam.look_at(Vector3(0.0, 0.7, 0.0))
	await _frames(8)
	await _shot("props_lineup")
	for st: int in [0, 1, 2]:
		var tp: Node3D = (load("res://game/squad/run/Teleporter.tscn") as PackedScene).instantiate() as Node3D
		map.add_child(tp)
		tp.global_position = Vector3(-8.0 + st * 8.0, 0.0, -14.0)
		tp.set(&"state", st)
		tp.call(&"_refresh_look")
		tps.append(tp)
	cam.global_position = Vector3(0.0, 5.0, 2.0)
	cam.look_at(Vector3(0.0, 1.0, -14.0))
	await _frames(8)
	await _shot("teleporter_states")
	map.queue_free()
	await _frames(2)
