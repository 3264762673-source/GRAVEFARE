extends SceneTree
## Offline builder for the SQ-VIS hero-squad scenes. Run with a rendered check (not --headless):
##   engine-cli check run --project <game> --script <game>/game/squad/maps/build_squad_maps.gd --label sq-vis-build -- textures
##   engine-cli check import --project <game>
##   engine-cli check run --project <game> --script <game>/game/squad/maps/build_squad_maps.gd --label sq-vis-build -- map01 [--full]
##   engine-cli check run --project <game> --script <game>/game/squad/maps/build_squad_maps.gd --label sq-vis-build -- arena
## map01 rewrites the generated chunk scenes (map01_neon/chunks/*.tscn and meshes), Background.tscn
## and both navigation meshes. Map01Neon.tscn itself is only rewritten with --full (or when missing);
## otherwise its Markers, Props and lighting are kept and only the navigation meshes are re-baked
## from the current Terrain and Props, so editor changes to markers and props survive.
## A --script entry compiles before autoloads exist: game scripts are reached with load()/preload().

const IB := preload("res://game/squad/maps/common/island_builder.gd")
const TOP := preload("res://game/squad/maps/common/toon_props.gd")
const SM := preload("res://game/squad/maps/common/stylized_materials.gd")
const TAGS := preload("res://game/squad/maps/common/surface_tags.gd")
const MAP01_DIR := "res://game/squad/maps/map01_neon"
const MAP02_DIR := "res://game/squad/maps/map02_dataport"
const M02 := preload("res://game/squad/maps/map02_dataport/build_dataport.gd")
const MAP03_DIR := "res://game/squad/maps/map03_garden"
const MAP04_DIR := "res://game/squad/maps/map04_junkyard"
const ARENA_DIR := "res://game/squad/maps/arena_core"
const TEX_DIR := "res://game/squad/maps/common/textures"
const LIB := "res://game/squad/maps/materials/library/"
const PROPS := {
	"pillar": "res://game/squad/maps/common/props/RuinPillar.tscn",
	"broken": "res://game/squad/maps/common/props/BrokenPillar.tscn",
	"cover": "res://game/squad/maps/common/props/CoverWall.tscn",
	"arch": "res://game/squad/maps/common/props/RuinArch.tscn",
}

var _out: String = OS.get_environment("CHECK_OUT")
var _report: Dictionary = {}
## SQ-MAT: per-directory material sets. Each map build asks for its palette twice (map + background);
## re-saving the .tres a second time takes over the path and orphans the first set, which the props
## then embed as sub-resources instead of referencing the .tres.
var _mat_cache: Dictionary = {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var what: String = args[0] if args.size() > 0 else "map01"
	var ok: bool = true
	if what == "textures":
		ok = _make_textures()
	elif what == "map01":
		ok = await _build_map01("--full" in args)
	elif what == "map02":
		ok = await _build_map02("--full" in args)
	elif what == "map03":
		ok = await _build_map03()
	elif what == "map04":
		ok = await _build_map04()
	elif what == "arena":
		ok = await _build_arena()
	else:
		_report["error"] = "unknown target " + what
		ok = false
	await _finish(ok)


## Lets the renderer draw a few frames. A generated sky allocates radiance textures that the
## Compatibility renderer only releases while drawing; quitting right after the map (and its
## WorldEnvironment) was freed left two of them behind ("Texture ... leaked" at exit).
func _settle_drawn() -> void:
	for i in 3:
		await RenderingServer.frame_post_draw


# ---------------------------------------------------------------- map 01 layout

static func map01_islands() -> Array[Dictionary]:
	var c := Vector2(0, 0)
	var islands: Array[Dictionary] = [
		{"id": "center", "center": c, "radius": 40.0, "height": 0.0, "wobble": 0.07, "seed": 11,
			"bumps": 0.6, "droop": 0.6, "depth": 34.0, "tip": 0.1,
			"hills": [[Vector2(-20, 12), 9.0, 1.6], [Vector2(22, 16), 8.0, 1.1], [Vector2(-12, -26), 7.0, 0.9]],
			"flat": [[Vector2(0, 26), 5.0], [Vector2(5, -20), 3.0]],
			"plazas": [[c, 11.0], [Vector2(-2, -22), 6.0], [Vector2(26, 0), 5.0]],
			"paths": [[Vector2(0, 26), c, 5.0], [c, Vector2(-2, -22), 5.0], [c, Vector2(26, 0), 4.0]]},
		{"id": "plateau", "center": Vector2(18, -18), "radius": 8.0, "height": 8.0, "wobble": 0.1,
			"seed": 5, "bumps": 0.15, "droop": 0.25, "depth": 11.0, "tip": 0.9, "plazas": [[Vector2(18, -18), 3.5]]},
		{"id": "north", "center": Vector2(-6, -80), "radius": 24.0, "height": 2.0, "wobble": 0.08, "seed": 21,
			"bumps": 0.5, "depth": 22.0, "tip": 0.14, "flat": [[Vector2(-6, -80), 14.0]],
			"plazas": [[Vector2(-6, -80), 6.0]]},
		{"id": "east", "center": Vector2(78, -8), "radius": 18.0, "height": 1.0, "wobble": 0.09, "seed": 31,
			"bumps": 0.5, "depth": 18.0, "tip": 0.14, "hills": [[Vector2(85, -13), 7.0, 1.4]]},
		{"id": "southeast", "center": Vector2(54, 64), "radius": 24.0, "height": -1.0, "wobble": 0.08,
			"seed": 41, "bumps": 0.5, "depth": 22.0, "tip": 0.14, "flat": [[Vector2(56, 66), 14.0]],
			"plazas": [[Vector2(56, 66), 6.0]]},
		{"id": "southwest", "center": Vector2(-58, 60), "radius": 24.0, "height": 1.5, "wobble": 0.08,
			"seed": 51, "bumps": 0.5, "depth": 22.0, "tip": 0.14, "flat": [[Vector2(-60, 62), 14.0]],
			"plazas": [[Vector2(-60, 62), 6.0]]},
		{"id": "west", "center": Vector2(-74, -30), "radius": 18.0, "height": 3.0, "wobble": 0.09, "seed": 61,
			"bumps": 0.5, "depth": 18.0, "tip": 0.14, "hills": [[Vector2(-81, -35), 6.0, 1.1]]},
	]
	return islands


## Bridge pairs (island ids). Every outer island has two routes.
const MAP01_BRIDGES := [
	["center", "north"], ["center", "east"], ["center", "southeast"], ["center", "southwest"],
	["center", "west"], ["east", "southeast"], ["southwest", "west"], ["north", "west"],
]
const BRIDGE_WIDTH := 7.0
const LANDING_INSET := 4.0


## [scene key, x, z, yaw degrees]
const MAP01_PROPS := [
	["arch", -1.5, -21.0, -4.4], ["arch", 30.0, -3.0, 84.0],
	["pillar", 11.0, 6.5, 0.0], ["pillar", -11.5, 6.0, 0.0], ["pillar", -9.0, -8.5, 0.0],
	["pillar", 9.5, -10.0, 0.0],
	["broken", -26.0, 3.0, 20.0], ["broken", 25.0, 6.0, -30.0], ["broken", -20.0, -16.0, 60.0],
	["broken", 8.0, 33.0, 15.0], ["broken", -28.0, 26.0, 0.0],
	["cover", -7.0, 15.0, 10.0], ["cover", 13.0, 17.0, -35.0], ["cover", -18.0, -2.0, 80.0],
	["cover", 18.0, -2.5, 95.0],
	# north node (centre -6, -80)
	["cover", -6.0, -69.0, 0.0], ["cover", 4.5, -84.0, 70.0], ["cover", -16.0, -84.0, -70.0],
	["broken", -6.0, -92.0, 0.0], ["pillar", 8.0, -94.0, 0.0], ["pillar", -20.0, -94.0, 0.0],
	["pillar", -21.0, -68.0, 0.0],
	# southeast node (56, 66)
	["cover", 56.0, 55.0, 0.0], ["cover", 66.5, 70.0, 70.0], ["cover", 45.5, 70.0, -70.0],
	["broken", 56.0, 78.0, 0.0], ["pillar", 70.0, 80.0, 0.0], ["pillar", 42.0, 80.0, 0.0],
	["arch", 69.0, 56.0, 50.0],
	# southwest node (-60, 62)
	["cover", -60.0, 51.0, 0.0], ["cover", -49.5, 66.0, 70.0], ["cover", -70.5, 66.0, -70.0],
	["broken", -60.0, 74.0, 0.0], ["pillar", -74.0, 76.0, 0.0], ["pillar", -46.0, 76.0, 0.0],
	# east / west
	["pillar", 86.0, 0.0, 0.0], ["broken", 70.0, -18.0, 30.0], ["cover", 80.0, 4.0, 20.0],
	["pillar", -84.0, -20.0, 0.0], ["broken", -66.0, -40.0, -20.0], ["cover", -78.0, -16.0, -15.0],
	# plateau rim
	["broken", 23.0, -23.0, 40.0],
]


## [name, x, z, yaw degrees, meta]
const MAP01_MARKERS := [
	["SquadStart_1", 0.0, 26.0, 0.0, {}],
	["SquadStart_2", -70.0, -27.0, -105.0, {}],
	["SquadStart_3", 74.0, -5.0, 100.0, {}],
	["TeleporterSite_1", -6.0, -80.0, 0.0, {}],
	["TeleporterSite_2", 56.0, 66.0, 0.0, {}],
	["TeleporterSite_3", -60.0, 62.0, 0.0, {}],
	["ChestSpot_01", 22.0, 8.0, 0.0, {"kind": "small"}],
	# SQ-MAT: moved off the 5 m start->centre paving path (x in [-2.5, 2.5]); was (-2, 15).
	["ChestSpot_02", 5.5, 19.0, 0.0, {"kind": "small"}],
	["ChestSpot_03", -25.0, 5.0, 0.0, {"kind": "small"}],
	["ChestSpot_04", -12.0, -18.0, 0.0, {"kind": "small"}],
	["ChestSpot_05", 11.0, -30.0, 0.0, {"kind": "small"}],
	["ChestSpot_06", 4.0, -92.0, 0.0, {"kind": "small"}],
	["ChestSpot_07", 86.0, -4.0, 0.0, {"kind": "small"}],
	["ChestSpot_08", 72.0, -16.0, 0.0, {"kind": "small"}],
	["ChestSpot_09", -82.0, -26.0, 0.0, {"kind": "small"}],
	["ChestSpot_10", -68.0, -38.0, 0.0, {"kind": "small"}],
	["ChestSpot_11", 44.0, 58.0, 0.0, {"kind": "small"}],
	["ChestSpot_12", -72.0, 54.0, 0.0, {"kind": "small"}],
	["ChestSpot_13", 20.0, -20.0, 0.0, {"kind": "large"}],
	["ChestSpot_14", 85.0, -14.0, 0.0, {"kind": "large"}],
	["ChestSpot_15", -48.0, 74.0, 0.0, {"kind": "large"}],
	["ShrineSpot_1", -22.0, -22.0, 45.0, {"kind": "chance"}],
	["ShrineSpot_2", 66.0, 52.0, -30.0, {"kind": "chance"}],
	["ShrineSpot_3", -82.0, -38.0, 60.0, {"kind": "combat"}],
	["ShrineSpot_4", 74.0, 2.0, -60.0, {"kind": "combat"}],
	["SupplySpot_1", -16.0, 4.0, 0.0, {}],
	["SupplySpot_2", 6.0, -90.0, 0.0, {}],
	["SupplySpot_3", 42.0, 72.0, 0.0, {}],
	["SpawnZone_1", -22.0, 18.0, 0.0, {"radius": 10.0}],
	["SpawnZone_2", 24.0, 22.0, 0.0, {"radius": 9.0}],
	["SpawnZone_3", -24.0, -10.0, 0.0, {"radius": 9.0}],
	["SpawnZone_4", -6.0, -72.0, 0.0, {"radius": 14.0}],
	["SpawnZone_5", 80.0, -8.0, 0.0, {"radius": 10.0}],
	["SpawnZone_6", 54.0, 64.0, 0.0, {"radius": 14.0}],
	["SpawnZone_7", -58.0, 60.0, 0.0, {"radius": 14.0}],
	["SpawnZone_8", -74.0, -30.0, 0.0, {"radius": 10.0}],
]
const MAP01_KILL_Y := -25.0


static func island_by_id(islands: Array[Dictionary], id: String) -> Dictionary:
	for spec in islands:
		if String(spec["id"]) == id:
			return spec
	return {}


## Height of the walkable top at XZ, picking the highest island whose outline contains it.
static func ground_height(islands: Array[Dictionary], p: Vector2) -> float:
	var best: float = -1000.0
	for spec in islands:
		if IB.contains(spec, p):
			best = maxf(best, IB.height_at(spec, p))
	return best


## Adds landing flat zones and paving paths to the island specs; returns bridge polylines.
static func plan_bridges(islands: Array[Dictionary]) -> Array[Dictionary]:
	var bridges: Array[Dictionary] = []
	for pair: Array in MAP01_BRIDGES:
		var a: Dictionary = island_by_id(islands, pair[0])
		var b: Dictionary = island_by_id(islands, pair[1])
		var ca: Vector2 = a["center"]
		var cb: Vector2 = b["center"]
		var la: Vector2 = IB.edge_point(a, cb, LANDING_INSET)
		var lb: Vector2 = IB.edge_point(b, ca, LANDING_INSET)
		var ea: Vector2 = IB.edge_point(a, cb, 0.0)
		var eb: Vector2 = IB.edge_point(b, ca, 0.0)
		for item: Array in [[a, la, ca], [b, lb, cb]]:
			var spec: Dictionary = item[0]
			var flat: Array = spec.get("flat", [])
			flat.append([item[1], 5.0])
			spec["flat"] = flat
			var paths: Array = spec.get("paths", [])
			paths.append([item[2], item[1], 6.0])
			spec["paths"] = paths
		bridges.append({"name": "Bridge_%s_%s" % [pair[0], pair[1]], "a": a, "b": b,
				"la": la, "lb": lb, "ea": ea, "eb": eb})
	return bridges


# ---------------------------------------------------------------- map 01 build

func _build_map01(full: bool) -> bool:
	var islands: Array[Dictionary] = map01_islands()
	var bridges: Array[Dictionary] = plan_bridges(islands)
	var ground_mat: Material = load(MAP01_DIR + "/materials/m01_ground.tres")
	var cliff_mat: Material = load(MAP01_DIR + "/materials/m01_cliff.tres")
	var path_mat: Material = load(MAP01_DIR + "/materials/m01_path.tres")
	var concrete_mat: Material = load(MAP01_DIR + "/materials/m01_concrete.tres")
	var neon_mat: Material = load(MAP01_DIR + "/materials/m01_neon_cyan.tres")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(MAP01_DIR + "/chunks/meshes"))
	var chunk_paths: Array[String] = []
	for spec in islands:
		chunk_paths.append(_save_island_chunk(spec, ground_mat, cliff_mat))
	chunk_paths.append(_save_bridge_chunk(bridges, path_mat, concrete_mat, neon_mat))
	var bg_path: String = _save_background(MAP01_DIR, islands)
	var map_path: String = MAP01_DIR + "/Map01Neon.tscn"
	var map: Node3D
	if full or not ResourceLoader.exists(map_path):
		map = _new_map01(islands, chunk_paths, bg_path)
	else:
		map = (ResourceLoader.load(map_path, "", ResourceLoader.CACHE_MODE_REPLACE) as PackedScene).instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE) as Node3D
	root.add_child(map)
	await _settle_drawn()
	var nav: Dictionary = _bake_navigation(map, MAP01_DIR, "map01")
	_report["map01_nav"] = nav
	root.remove_child(map)
	var ok: bool = _save_scene(map, map_path)
	map.free()
	_report["map01_chunks"] = chunk_paths
	return ok and bool(nav.get("ok", false))


func _save_island_chunk(spec: Dictionary, ground_mat: Material, cliff_mat: Material,
		dir: String = MAP01_DIR) -> String:
	var id: String = spec["id"]
	var top: ArrayMesh = IB.top_mesh(spec, ground_mat)
	var cliff: ArrayMesh = IB.cliff_mesh(spec, cliff_mat)
	var mesh_dir: String = dir + "/chunks/meshes/"
	top = _save_res(top, mesh_dir + id + "_top.res") as ArrayMesh
	cliff = _save_res(cliff, mesh_dir + id + "_cliff.res") as ArrayMesh
	var shape := ConcavePolygonShape3D.new()
	var faces: PackedVector3Array = top.get_faces()
	faces.append_array(cliff.get_faces())
	shape.set_faces(faces)
	shape = _save_res(shape, mesh_dir + id + "_shape.res") as ConcavePolygonShape3D
	var chunk := Node3D.new()
	chunk.name = "Island_" + id.to_pascal_case()
	_mesh_node(chunk, "Ground", top, "scene_ground")
	_mesh_node(chunk, "Cliff", cliff, "scene_surface")
	var body := StaticBody3D.new()
	body.name = "Body"
	chunk.add_child(body)
	body.owner = chunk
	var col := CollisionShape3D.new()
	col.name = "Shape"
	col.shape = shape
	body.add_child(col)
	col.owner = chunk
	var path: String = dir + "/chunks/Island_%s.tscn" % id.to_pascal_case()
	_save_scene(chunk, path)
	chunk.free()
	return path


func _save_bridge_chunk(bridges: Array[Dictionary], path_mat: Material, concrete_mat: Material,
		neon_mat: Material, dir: String = MAP01_DIR) -> String:
	var chunk := Node3D.new()
	chunk.name = "Bridges"
	var mesh_dir: String = dir + "/chunks/meshes/"
	var mats := {"deck": path_mat, "body": concrete_mat, "trim": neon_mat}
	var widths: Array = []
	for bridge in bridges:
		var a: Dictionary = bridge["a"]
		var b: Dictionary = bridge["b"]
		var la: Vector2 = bridge["la"]
		var lb: Vector2 = bridge["lb"]
		var ea: Vector2 = bridge["ea"]
		var eb: Vector2 = bridge["eb"]
		var ha: float = IB.height_at(a, la)
		var hb: float = IB.height_at(b, lb)
		var points := PackedVector3Array([
			Vector3(la.x, ha - 0.25, la.y), Vector3(ea.x, ha + 0.04, ea.y),
			Vector3(eb.x, hb + 0.04, eb.y), Vector3(lb.x, hb - 0.25, lb.y),
		])
		var meshes: Dictionary = IB.bridge_meshes(points, BRIDGE_WIDTH, mats, 1, 2)
		var node := Node3D.new()
		node.name = String(bridge["name"]).to_pascal_case()
		chunk.add_child(node)
		node.owner = chunk
		var faces := PackedVector3Array()
		for part: String in ["deck", "body", "curb", "trim"]:
			var mesh: ArrayMesh = meshes[part] as ArrayMesh
			if mesh == null:
				continue
			mesh = _save_res(mesh, mesh_dir + "%s_%s.res" % [bridge["name"], part]) as ArrayMesh
			var group: String = {"deck": "scene_ground", "body": "scene_surface", "curb": "scene_surface"}.get(part, "")
			var inst: MeshInstance3D = _mesh_node(node, part.to_pascal_case(), mesh, group)
			inst.owner = chunk
			if part == "trim":
				inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			else:
				faces.append_array(mesh.get_faces())
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(faces)
		shape = _save_res(shape, mesh_dir + "%s_shape.res" % bridge["name"]) as ConcavePolygonShape3D
		var body := StaticBody3D.new()
		body.name = "Body"
		node.add_child(body)
		body.owner = chunk
		var col := CollisionShape3D.new()
		col.name = "Shape"
		col.shape = shape
		body.add_child(col)
		col.owner = chunk
		var span: float = Vector2(ea).distance_to(eb)
		var rise: float = absf(hb - ha)
		widths.append({"name": bridge["name"], "span_m": span, "rise_m": rise,
				"slope_deg": rad_to_deg(atan2(rise, span)), "clear_width_m": BRIDGE_WIDTH - 0.9,
				"a": [points[1].x, points[1].y, points[1].z], "b": [points[2].x, points[2].y, points[2].z]})
	_report["bridges"] = widths
	var path: String = dir + "/chunks/Bridges.tscn"
	_save_scene(chunk, path)
	chunk.free()
	return path


func _new_map01(islands: Array[Dictionary], chunk_paths: Array[String], bg_path: String) -> Node3D:
	var map := Node3D.new()
	map.name = "Map01Neon"
	map.set_script(load("res://game/squad/maps/squad_map.gd"))
	map.set(&"map_id", &"map01_neon")
	map.set(&"theme", &"neon")
	_add_environment(map, {
		"sky_top": Color("#9485c6"), "sky_horizon": Color("#c9a3a0"), "ground_bottom": Color("#4a3f5c"),
		"ambient": Color("#9ea6e6"), "ambient_energy": 0.32, "fog": Color("#a493b8"), "fog_density": 0.0035,
		"sun_color": Color("#ffe6c8"), "sun_energy": 0.95, "sun_dir": Vector3(-0.55, -0.78, 0.56),
		"shadow_distance": 70.0,
		# SQ-LOOK accent lights: [name, position, colour, energy, range]; no shadow, no specular.
		"accent_lights": [
			[&"Teleporter_1", Vector3(-6, 4.5, -80), Color("#4fe3ff"), 1.6, 8],
			[&"Teleporter_2", Vector3(56, 1.5, 66), Color("#4fe3ff"), 1.6, 8],
			[&"Teleporter_3", Vector3(-60, 4, 62), Color("#4fe3ff"), 1.6, 8],
			[&"Shrine_1", Vector3(-22, 2.5, -22), Color("#ff5ec8"), 1.2, 6],
			[&"Supply_1", Vector3(-16, 2.5, 4), Color("#4fe3ff"), 1.2, 6],
		],
	})
	var terrain := _child(map, Node3D.new(), "Terrain")
	terrain.add_to_group(&"squad_nav_source", true)
	for path in chunk_paths:
		var inst: Node = (ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE) as PackedScene).instantiate()
		terrain.add_child(inst)
		inst.owner = map
	var props := _child(map, Node3D.new(), "Props")
	props.add_to_group(&"squad_nav_source", true)
	var prop_scenes: Dictionary = {}
	var counts: Dictionary = {}
	for row: Array in MAP01_PROPS:
		var key: String = row[0]
		if not prop_scenes.has(key):
			prop_scenes[key] = load(PROPS[key])
		var inst: Node3D = (prop_scenes[key] as PackedScene).instantiate() as Node3D
		counts[key] = int(counts.get(key, 0)) + 1
		inst.name = "%s_%02d" % [key.to_pascal_case(), counts[key]]
		var p := Vector2(float(row[1]), float(row[2]))
		inst.position = Vector3(p.x, ground_height(islands, p) - 0.05, p.y)
		inst.rotation_degrees.y = float(row[3])
		props.add_child(inst)
		inst.owner = map
	var pad: Node3D = (load("res://game/squad/maps/common/JumpPad.tscn") as PackedScene).instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE) as Node3D
	pad.name = "JumpPad_Plateau"
	var pad_xz := Vector2(5.0, -20.0)
	var pad_y: float = ground_height(islands, pad_xz)
	pad.position = Vector3(pad_xz.x, pad_y, pad_xz.y)
	var plateau: Dictionary = island_by_id(islands, "plateau")
	var top_xz := Vector2(15.0, -18.0)
	var top_y: float = IB.height_at(plateau, top_xz)
	pad.set(&"target_offset", Vector3(top_xz.x - pad_xz.x, top_y - pad_y, top_xz.y - pad_xz.y))
	props.add_child(pad)
	pad.owner = map
	_report["jump_pad"] = {"pad": [pad_xz.x, pad_y, pad_xz.y], "target": [top_xz.x, top_y, top_xz.y],
			"rise_m": top_y - pad_y}
	var link := NavigationLink3D.new()
	link.name = "JumpPadLink"
	link.bidirectional = true
	link.start_position = Vector3(pad_xz.x, pad_y, pad_xz.y)
	link.end_position = Vector3(top_xz.x, top_y, top_xz.y)
	props.add_child(link)
	link.owner = map
	var nav := _child(map, NavigationRegion3D.new(), "NavigationRegion3D") as NavigationRegion3D
	nav.navigation_layers = 1
	var nav_boss := _child(map, NavigationRegion3D.new(), "NavigationRegionBoss") as NavigationRegion3D
	nav_boss.navigation_layers = 2
	var markers := _child(map, Node3D.new(), "Markers")
	for row: Array in MAP01_MARKERS:
		var marker := Marker3D.new()
		marker.name = row[0]
		var p := Vector2(float(row[1]), float(row[2]))
		marker.position = Vector3(p.x, ground_height(islands, p), p.y)
		marker.rotation_degrees.y = float(row[3])
		var meta: Dictionary = row[4]
		for key: String in meta:
			marker.set_meta(StringName(key), meta[key])
		markers.add_child(marker)
		marker.owner = map
	var kill := Marker3D.new()
	kill.name = "KillZ"
	kill.position = Vector3(0, MAP01_KILL_Y, 0)
	kill.set_meta(&"kill_y", MAP01_KILL_Y)
	markers.add_child(kill)
	kill.owner = map
	var bg: Node = (ResourceLoader.load(bg_path, "", ResourceLoader.CACHE_MODE_REPLACE) as PackedScene).instantiate()
	map.add_child(bg)
	bg.owner = map
	return map


# ---------------------------------------------------------------- map 02 build

## The data port borrows map 1's deck geometry (island_builder) with concrete quay materials and
## builds its props/background through build_dataport.gd. `--full` is not used as a flag: the scene
## is always rebuilt here (the module owns the whole layout), then navigation is baked.
func _build_map02(full: bool) -> bool:
	_report["map02_full"] = full
	var islands: Array[Dictionary] = M02.islands()
	var bridges: Array[Dictionary] = M02.plan_bridges(islands)
	var mats: Dictionary = _map02_materials()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(MAP02_DIR + "/chunks/meshes"))
	var chunk_paths: Array[String] = []
	for spec in islands:
		chunk_paths.append(_save_island_chunk(spec, mats["dock"] as Material, mats["wall"] as Material, MAP02_DIR))
	chunk_paths.append(_save_bridge_chunk(bridges, mats["boardwalk"] as Material, mats["wall"] as Material,
			mats["hazard"] as Material, MAP02_DIR))
	var bg_path: String = _save_map02_background(islands, mats)
	var map: Node3D = _new_map02(islands, chunk_paths, bg_path, mats)
	root.add_child(map)
	await _settle_drawn()
	var nav: Dictionary = _bake_navigation(map, MAP02_DIR, "map02")
	_report["map02_nav"] = nav
	root.remove_child(map)
	var ok: bool = _save_scene(map, MAP02_DIR + "/Map02Dataport.tscn")
	map.free()
	_report["map02_chunks"] = chunk_paths
	return ok and bool(nav.get("ok", false))


func _map02_materials() -> Dictionary:
	return {
		"dock": load(MAP02_DIR + "/materials/m02_dock.tres") as Material,
		"wall": load(MAP02_DIR + "/materials/m02_dock_wall.tres") as Material,
		"boardwalk": load(MAP02_DIR + "/materials/m02_boardwalk.tres") as Material,
		"steel": load(MAP02_DIR + "/materials/m02_steel.tres") as Material,
		"hazard": load(MAP02_DIR + "/materials/m02_hazard.tres") as Material,
		"container_orange": load(MAP02_DIR + "/materials/m02_container_orange.tres") as Material,
		"container_teal": load(MAP02_DIR + "/materials/m02_container_teal.tres") as Material,
		"container_blue": load(MAP02_DIR + "/materials/m02_container_blue.tres") as Material,
		"concrete": load(MAP02_DIR + "/materials/m02_dock_wall.tres") as Material,
		"sea": load(MAP02_DIR + "/materials/m02_sea.tres") as Material,
		"steam": load(MAP02_DIR + "/materials/m02_steam.tres") as Material,
	}


func _save_map02_background(islands: Array[Dictionary], mats: Dictionary) -> String:
	var bg: Node3D = M02.build_background(self, islands, mats)
	var path: String = MAP02_DIR + "/Background.tscn"
	_save_scene(bg, path)
	bg.free()
	return path


func _new_map02(islands: Array[Dictionary], chunk_paths: Array[String], bg_path: String, mats: Dictionary) -> Node3D:
	var map := Node3D.new()
	map.name = "Map02Dataport"
	map.set_script(load("res://game/squad/maps/squad_map.gd"))
	map.set(&"map_id", &"data_port")
	map.set(&"theme", &"dataport")
	map.set(&"display_key", "squad.map02")
	map.set(&"display_default", "Industrial Data Port")
	_add_environment(map, {
		"sky_top": Color("#5ec6d8"), "sky_horizon": Color("#f0c39a"), "ground_bottom": Color("#134a52"),
		"ambient": Color("#8ec6e0"), "ambient_energy": 0.32, "fog": Color("#cfe3de"), "fog_density": 0.0028,
		"sun_color": Color("#ffdcaa"), "sun_energy": 1.0, "sun_dir": Vector3(-0.45, -0.86, 0.72),
		"shadow_distance": 70.0,
		# SQ-LOOK accent lights: [name, position, colour, energy, range]; no shadow, no specular.
		"accent_lights": [
			[&"Teleporter_1", Vector3(-28, 3.5, -74), Color("#45f0e0"), 1.6, 8],
			[&"Teleporter_2", Vector3(58, 1.5, 58), Color("#45f0e0"), 1.6, 8],
			[&"Teleporter_3", Vector3(-72, 4.5, -22), Color("#45f0e0"), 1.6, 8],
			[&"Shrine_1", Vector3(-20, 2.5, -16), Color("#ffb35e"), 1.2, 6],
			[&"Supply_1", Vector3(-16, 2.5, 4), Color("#45f0e0"), 1.2, 6],
		],
	})
	var terrain := _child(map, Node3D.new(), "Terrain")
	terrain.add_to_group(&"squad_nav_source", true)
	for path in chunk_paths:
		var inst: Node = (ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE) as PackedScene).instantiate()
		terrain.add_child(inst)
		inst.owner = map
	M02.build_props(self, map, islands, mats)
	var nav := _child(map, NavigationRegion3D.new(), "NavigationRegion3D") as NavigationRegion3D
	nav.navigation_layers = 1
	var nav_boss := _child(map, NavigationRegion3D.new(), "NavigationRegionBoss") as NavigationRegion3D
	nav_boss.navigation_layers = 2
	var markers := _child(map, Node3D.new(), "Markers")
	for row: Array in M02.markers():
		var marker := Marker3D.new()
		marker.name = row[0]
		var p := Vector2(float(row[1]), float(row[2]))
		marker.position = Vector3(p.x, M02.ground_height(islands, p), p.y)
		marker.rotation_degrees.y = float(row[3])
		var meta: Dictionary = row[4]
		for key: String in meta:
			marker.set_meta(StringName(key), meta[key])
		markers.add_child(marker)
		marker.owner = map
	var kill := Marker3D.new()
	kill.name = "KillZ"
	kill.position = Vector3(0, M02.kill_y(), 0)
	kill.set_meta(&"kill_y", M02.kill_y())
	markers.add_child(kill)
	kill.owner = map
	var bg: Node = (ResourceLoader.load(bg_path, "", ResourceLoader.CACHE_MODE_REPLACE) as PackedScene).instantiate()
	map.add_child(bg)
	bg.owner = map
	return map


# ---------------------------------------------------------------- shared pieces

func _add_environment(map: Node3D, p: Dictionary) -> void:
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = p["sky_top"]
	sky_mat.sky_horizon_color = p["sky_horizon"]
	sky_mat.ground_horizon_color = p["sky_horizon"]
	sky_mat.ground_bottom_color = p["ground_bottom"]
	sky_mat.sky_curve = 0.12
	sky_mat.sun_angle_max = 12.0
	sky_mat.sun_curve = 0.08
	var sky := Sky.new()
	sky.sky_material = sky_mat
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = p["ambient"]
	env.ambient_light_energy = float(p["ambient_energy"])
	env.ambient_light_sky_contribution = 0.0
	# SQ-LOOK (D-35 board §2.2): Filmic keeps highlight headroom; glow only for emissive (> 1.0).
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.0
	env.tonemap_white = 4.0
	env.glow_enabled = true
	env.glow_intensity = 0.6
	env.glow_bloom = 0.0
	env.glow_hdr_threshold = 1.0
	env.fog_enabled = true
	env.fog_light_color = p["fog"]
	env.fog_density = float(p["fog_density"])
	env.fog_sky_affect = 0.0
	var we := WorldEnvironment.new()
	we.environment = env
	_child(map, we, "WorldEnvironment")
	var sun := DirectionalLight3D.new()
	var dir: Vector3 = (p["sun_dir"] as Vector3).normalized()
	sun.basis = Basis.looking_at(dir, Vector3.UP)
	sun.position = Vector3(0, 60, 0)
	sun.light_color = p["sun_color"]
	sun.light_energy = float(p["sun_energy"])
	sun.shadow_enabled = true
	sun.light_specular = 0.5
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = float(p["shadow_distance"])
	_child(map, sun, "Sun")
	# SQ-LOOK (Peter Tran: lead the eye with light): a few unshadowed, specular-free point lights at
	# key readable spots (teleporters, shrine, supply). At most six per map.
	if p.has("accent_lights"):
		var accents := _child(map, Node3D.new(), "AccentLights")
		for entry: Array in p["accent_lights"]:
			var omni := OmniLight3D.new()
			omni.position = entry[1]
			omni.light_color = entry[2]
			omni.light_energy = float(entry[3])
			omni.light_specular = 0.0
			omni.shadow_enabled = false
			omni.omni_range = float(entry[4])
			omni.omni_attenuation = 1.4
			_child(accents, omni, String(entry[0]))


func _save_background(dir: String, islands: Array[Dictionary]) -> String:
	var bg := Node3D.new()
	bg.name = "Background"
	var rng := RandomNumberGenerator.new()
	rng.seed = 3401
	var tower_mat: Material = load(dir + "/materials/m01_tower.tres")
	var towers := _child(bg, Node3D.new(), "CityTowers")
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	for i in 34:
		var ang: float = TAU * float(i) / 34.0 + rng.randf_range(-0.06, 0.06)
		var dist: float = rng.randf_range(260.0, 360.0)
		var h: float = rng.randf_range(50.0, 150.0) * (1.3 if i % 5 == 0 else 1.0)
		var w: float = rng.randf_range(14.0, 30.0)
		var inst := MeshInstance3D.new()
		inst.name = "Tower_%02d" % (i + 1)
		inst.mesh = box
		inst.material_override = tower_mat
		inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		inst.position = Vector3(cos(ang) * dist, h * 0.5 - 70.0, sin(ang) * dist)
		inst.scale = Vector3(w, h + 70.0, w * rng.randf_range(0.7, 1.3))
		inst.rotation.y = rng.randf_range(0.0, PI)
		towers.add_child(inst)
		inst.owner = bg
	var cubes := _child(bg, Node3D.new(), "DataCubes")
	cubes.set_script(load("res://game/squad/maps/common/drift.gd"))
	var cube_mesh := BoxMesh.new()
	cube_mesh.size = Vector3.ONE
	var cube_mats: Array[Material] = [
		load(dir + "/materials/m01_neon_pink.tres"), load(dir + "/materials/m01_neon_cyan.tres"),
		load("res://game/squad/maps/map01_neon/materials/m01_neon_green.tres"),
	]
	for i in 42:
		var ang: float = rng.randf_range(0.0, TAU)
		var dist: float = rng.randf_range(60.0, 170.0)
		var p2 := Vector2(cos(ang), sin(ang)) * dist
		if ground_height(islands, p2) > -100.0:
			p2 *= 1.6
		var s: float = rng.randf_range(1.2, 5.0)
		var inst := MeshInstance3D.new()
		inst.name = "Cube_%02d" % (i + 1)
		inst.mesh = cube_mesh
		inst.material_override = cube_mats[i % cube_mats.size()]
		inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		inst.position = Vector3(p2.x, rng.randf_range(10.0, 55.0), p2.y)
		inst.scale = Vector3.ONE * s
		inst.rotation = Vector3(rng.randf_range(0, PI), rng.randf_range(0, PI), rng.randf_range(0, PI))
		cubes.add_child(inst)
		inst.owner = bg
	var falls := _child(bg, Node3D.new(), "DataFalls")
	var fall_mat: Material = load(dir + "/materials/m01_data_fall.tres")
	for i in 6:
		var ang: float = TAU * (float(i) + 0.3) / 6.0
		var dist: float = rng.randf_range(150.0, 190.0)
		var quad := QuadMesh.new()
		quad.size = Vector2(rng.randf_range(14.0, 24.0), 140.0)
		var inst := MeshInstance3D.new()
		inst.name = "Fall_%02d" % (i + 1)
		inst.mesh = quad
		inst.material_override = fall_mat
		inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		inst.position = Vector3(cos(ang) * dist, -10.0, sin(ang) * dist)
		inst.rotation.y = -ang + PI * 0.5
		falls.add_child(inst)
		inst.owner = bg
	var far := _child(bg, Node3D.new(), "FarIslands")
	var ground_mat: Material = load(dir + "/materials/m01_ground.tres")
	var cliff_mat: Material = load(dir + "/materials/m01_cliff.tres")
	for i in 7:
		var ang: float = TAU * (float(i) + 0.55) / 7.0
		var dist: float = rng.randf_range(150.0, 230.0)
		var spec := {"id": "far%d" % i, "center": Vector2(cos(ang), sin(ang)) * dist,
			"radius": rng.randf_range(9.0, 18.0), "height": rng.randf_range(-6.0, 22.0), "wobble": 0.12,
			"seed": 200 + i, "bumps": 0.8, "depth": rng.randf_range(14.0, 26.0), "tip": 0.12}
		var top_mesh: ArrayMesh = _save_res(IB.top_mesh(spec, ground_mat),
				dir + "/chunks/meshes/far%d_top.res" % i) as ArrayMesh
		var cliff_mesh: ArrayMesh = _save_res(IB.cliff_mesh(spec, cliff_mat),
				dir + "/chunks/meshes/far%d_cliff.res" % i) as ArrayMesh
		var holder := _child(far, Node3D.new(), "Far_%02d" % (i + 1))
		holder.owner = bg
		for part: Array in [["Top", top_mesh], ["Cliff", cliff_mesh]]:
			var inst: MeshInstance3D = _mesh_node(holder, part[0], part[1] as ArrayMesh, "scene_surface")
			inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			inst.owner = bg
	var path: String = dir + "/Background.tscn"
	_save_scene(bg, path)
	bg.free()
	return path


## Bakes the hero and boss navigation meshes from the map's static colliders and saves them.
func _bake_navigation(map: Node3D, dir: String, prefix: String) -> Dictionary:
	var result: Dictionary = {"ok": true}
	for spec: Array in [["NavigationRegion3D", "hero", 0.4, 1.8, 0.35], ["NavigationRegionBoss", "boss", 4.0, 5.0, 0.35]]:
		var region: NavigationRegion3D = map.get_node(String(spec[0])) as NavigationRegion3D
		var nm := NavigationMesh.new()
		nm.agent_radius = float(spec[2])
		nm.agent_height = float(spec[3])
		nm.agent_max_climb = float(spec[4])
		nm.agent_max_slope = 35.0
		nm.cell_size = 0.25
		nm.cell_height = 0.25
		nm.region_min_size = 4.0
		nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
		nm.geometry_collision_mask = 1
		nm.geometry_source_geometry_mode = NavigationMesh.SOURCE_GEOMETRY_GROUPS_WITH_CHILDREN
		nm.geometry_source_group_name = &"squad_nav_source"
		var source := NavigationMeshSourceGeometryData3D.new()
		var t0: int = Time.get_ticks_msec()
		NavigationServer3D.parse_source_geometry_data(nm, source, map)
		NavigationServer3D.bake_from_source_geometry_data(nm, source)
		var polys: int = nm.get_polygon_count()
		var path: String = dir + "/%s_nav_%s.res" % [prefix, spec[1]]
		region.navigation_mesh = _save_res(nm, path) as NavigationMesh
		result[spec[1]] = {"polygons": polys, "vertices": nm.get_vertices().size(),
				"bake_ms": Time.get_ticks_msec() - t0, "path": path}
		if polys == 0:
			result["ok"] = false
	return result


func _mesh_node(parent: Node, node_name: String, mesh: Mesh, group: String) -> MeshInstance3D:
	var inst := MeshInstance3D.new()
	inst.name = node_name
	inst.mesh = mesh
	if not group.is_empty():
		inst.add_to_group(StringName(group), true)
	parent.add_child(inst)
	inst.owner = parent if parent.owner == null else parent.owner
	return inst


func _child(parent: Node, node: Node, node_name: String) -> Node:
	node.name = node_name
	parent.add_child(node)
	node.owner = parent if parent.owner == null else parent.owner
	return node


func _save_res(res: Resource, path: String) -> Resource:
	var err: Error = ResourceSaver.save(res, path)
	if err != OK:
		push_error("cannot save %s: %s" % [path, error_string(err)])
		return res
	res.take_over_path(path)
	return res


## SQ-LOOK: distant background pieces add nothing through their shadows (the sun shadow only
## covers the 60–80 m combat area), so none of them casts one.
func _no_background_shadows(bg: Node) -> void:
	for node: Node in bg.find_children("*", "GeometryInstance3D", true, false):
		(node as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _save_scene(node: Node, path: String) -> bool:
	# SQ-MAT: surface-gate tags (scene_surface / scene_surface_exempt + reason) for visible meshes.
	TAGS.tag_scene(node)
	var packed := PackedScene.new()
	var err: Error = packed.pack(node)
	if err == OK:
		err = ResourceSaver.save(packed, path)
	if err != OK:
		push_error("cannot save %s: %s" % [path, error_string(err)])
		_report["save_error_" + path] = error_string(err)
		return false
	return true


# ---------------------------------------------------------------- arena

func _build_arena() -> bool:
	var load_script: GDScript = load("res://game/squad/maps/arena_core/build_arena.gd") as GDScript
	var helper: Object = load_script.new()
	var arena: Node3D = helper.call(&"build", self) as Node3D
	root.add_child(arena)
	await _settle_drawn()
	var nav: Dictionary = _bake_navigation(arena, ARENA_DIR, "arena")
	_report["arena_nav"] = nav
	root.remove_child(arena)
	var ok: bool = _save_scene(arena, ARENA_DIR + "/ArenaCore.tscn")
	arena.free()
	return ok and bool(nav.get("ok", false))


## Public wrappers for the arena helper (it builds with the same pieces).
func add_environment(map: Node3D, p: Dictionary) -> void:
	_add_environment(map, p)


func child(parent: Node, node: Node, node_name: String) -> Node:
	return _child(parent, node, node_name)


func mesh_node(parent: Node, node_name: String, mesh: Mesh, group: String) -> MeshInstance3D:
	return _mesh_node(parent, node_name, mesh, group)


func save_res(res: Resource, path: String) -> Resource:
	return _save_res(res, path)


# ---------------------------------------------------------------- themed maps (SQ-MAP34)

const KILL_Y34 := -25.0


## Reuses the verified map01 island pattern (same centres, radii, bridge pairs) with the theme's
## id renames and height overrides, dropping embedded hills and appending new landmark islands.
static func themed_islands(renames: Dictionary, height_overrides: Dictionary,
		extra: Array[Dictionary], drop: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for spec in map01_islands():
		var id: String = String(spec["id"])
		if id in drop:
			continue
		spec["id"] = String(renames.get(id, id))
		if height_overrides.has(spec["id"]):
			spec["height"] = float(height_overrides[spec["id"]])
		out.append(spec)
	out.append_array(extra)
	return out


static func map03_islands() -> Array[Dictionary]:
	var extra: Array[Dictionary] = [{
		"id": "castle", "center": Vector2(-40, -58), "radius": 18.0, "height": 6.0, "wobble": 0.07,
		"seed": 71, "bumps": 0.12, "droop": 0.18, "depth": 13.0, "tip": 0.3,
		"flat": [[Vector2(-40, -58), 16.0]], "plazas": [[Vector2(-40, -58), 8.0]],
	}]
	return themed_islands({}, {}, extra, ["plateau"])


static func map04_islands() -> Array[Dictionary]:
	var extra: Array[Dictionary] = [{
		"id": "dune", "center": Vector2(98, -46), "radius": 20.0, "height": 6.0, "wobble": 0.09,
		"seed": 81, "bumps": 0.5, "droop": 0.3, "depth": 16.0, "tip": 0.25,
		"flat": [[Vector2(98, -46), 18.0]], "plazas": [[Vector2(98, -46), 9.0]],
	}]
	return themed_islands({}, {}, extra, ["plateau"])


## map01's bridge pairs plus the new landmark ramp (centre -> castle / dune).
static func themed_bridge_pairs(landmark: String) -> Array:
	var pairs: Array = []
	for p: Array in MAP01_BRIDGES:
		pairs.append([p[0], p[1]])
	pairs.append(["center", landmark])
	return pairs


## Same as plan_bridges but for any island set and with a per-bridge width.
static func plan_bridges_with(islands: Array[Dictionary], pairs: Array, width: float) -> Array[Dictionary]:
	var bridges: Array[Dictionary] = []
	for pair: Array in pairs:
		var a: Dictionary = island_by_id(islands, String(pair[0]))
		var b: Dictionary = island_by_id(islands, String(pair[1]))
		if a.is_empty() or b.is_empty():
			continue
		var ca: Vector2 = a["center"]
		var cb: Vector2 = b["center"]
		var la: Vector2 = IB.edge_point(a, cb, LANDING_INSET)
		var lb: Vector2 = IB.edge_point(b, ca, LANDING_INSET)
		var ea: Vector2 = IB.edge_point(a, cb, 0.0)
		var eb: Vector2 = IB.edge_point(b, ca, 0.0)
		for item: Array in [[a, la, ca], [b, lb, cb]]:
			var spec: Dictionary = item[0]
			var flat: Array = spec.get("flat", [])
			flat.append([item[1], 5.0])
			spec["flat"] = flat
			var paths: Array = spec.get("paths", [])
			paths.append([item[2], item[1], 6.0])
			spec["paths"] = paths
		var w: float = 9.0 if ("castle" == String(pair[1]) or "dune" == String(pair[1])) else width
		bridges.append({"name": "Bridge_%s_%s" % [pair[0], pair[1]], "a": a, "b": b,
				"la": la, "lb": lb, "ea": ea, "eb": eb, "width": w})
	return bridges


## `chest02` (optional [x, z]) overrides ChestSpot_02 where map01's off-path spot (5.5, 19) would
## sit inside a theme prop (SQ-MAT: garden hedge at 1.5 m -> (-6, 12), >= 5 m from every prop).
static func themed_marker_rows(start3: Array, chest02: Array = []) -> Array:
	var rows: Array = []
	for row: Array in MAP01_MARKERS:
		if String(row[0]) == "SquadStart_3":
			rows.append(start3)
		elif String(row[0]) == "ChestSpot_02" and chest02.size() == 2:
			rows.append([row[0], float(chest02[0]), float(chest02[1]), row[3], row[4]])
		else:
			rows.append([row[0], row[1], row[2], row[3], row[4]])
	return rows


# ---------------------------------------------------------------- material helpers

func _pbr(dir: String, name: String, albedo: String, normal: String, rough: String, color: Color,
		uv_scale: float, metallic: float = 0.0, normal_scale: float = 0.8) -> Material:
	var m := StandardMaterial3D.new()
	m.resource_name = name
	m.albedo_texture = load(albedo) as Texture2D
	m.albedo_color = color
	m.uv1_scale = Vector3(uv_scale, uv_scale, 1.0)
	m.metallic = metallic
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	if not rough.is_empty():
		m.roughness_texture = load(rough) as Texture2D
	if not normal.is_empty():
		m.normal_enabled = true
		m.normal_texture = load(normal) as Texture2D
		m.normal_scale = normal_scale
	# SQ-MAT: saved as the stylised toon ShaderMaterial (same path), see stylized_materials.gd.
	var mat_path: String = dir + "/materials/" + name + ".tres"
	return _save_res(SM.stylize(m, mat_path), mat_path) as Material


func _solid(dir: String, name: String, color: Color, emission: Color = Color(0, 0, 0, 0),
		energy: float = 0.0) -> Material:
	var m := StandardMaterial3D.new()
	m.resource_name = name
	m.albedo_color = color
	if emission.a > 0.0:
		m.emission_enabled = true
		m.emission = emission
		m.emission_energy_multiplier = maxf(energy, 1.0)
	var mat_path: String = dir + "/materials/" + name + ".tres"
	return _save_res(SM.stylize(m, mat_path), mat_path) as Material


func _ground_shader(dir: String, name: String, surf: String, surf_n: String, path: String,
		path_n: String, surf_tile: float, path_tile: float, surf_tint: Color, path_tint: Color,
		normal_strength: float = 0.6) -> Material:
	var m := ShaderMaterial.new()
	m.resource_name = name
	m.shader = load("res://game/squad/maps/common/island_ground.gdshader")
	m.set_shader_parameter("surface_texture", load(surf) as Texture2D)
	m.set_shader_parameter("surface_normal", load(surf_n) as Texture2D)
	m.set_shader_parameter("path_texture", load(path) as Texture2D)
	m.set_shader_parameter("path_normal", load(path_n) as Texture2D)
	m.set_shader_parameter("surface_tile", surf_tile)
	m.set_shader_parameter("path_tile", path_tile)
	m.set_shader_parameter("surface_tint", surf_tint)
	m.set_shader_parameter("path_tint", path_tint)
	m.set_shader_parameter("normal_strength", normal_strength)
	var mat_path: String = dir + "/materials/" + name + ".tres"
	return _save_res(SM.stylize_ground(m, mat_path), mat_path) as Material


# ---------------------------------------------------------------- shared map pieces

func _save_island_chunk_in(dir: String, spec: Dictionary, ground_mat: Material,
		cliff_mat: Material) -> String:
	var id: String = spec["id"]
	var mesh_dir: String = dir + "/chunks/meshes/"
	var top: ArrayMesh = _save_res(IB.top_mesh(spec, ground_mat), mesh_dir + id + "_top.res") as ArrayMesh
	var cliff: ArrayMesh = _save_res(IB.cliff_mesh(spec, cliff_mat), mesh_dir + id + "_cliff.res") as ArrayMesh
	var shape := ConcavePolygonShape3D.new()
	var faces: PackedVector3Array = top.get_faces()
	faces.append_array(cliff.get_faces())
	shape.set_faces(faces)
	shape = _save_res(shape, mesh_dir + id + "_shape.res") as ConcavePolygonShape3D
	var chunk := Node3D.new()
	chunk.name = "Island_" + id.to_pascal_case()
	_mesh_node(chunk, "Ground", top, "scene_ground")
	_mesh_node(chunk, "Cliff", cliff, "scene_surface")
	var body := StaticBody3D.new()
	body.name = "Body"
	body.collision_layer = 1
	body.collision_mask = 0
	chunk.add_child(body)
	body.owner = chunk
	var col := CollisionShape3D.new()
	col.name = "Shape"
	col.shape = shape
	body.add_child(col)
	col.owner = chunk
	var path: String = dir + "/chunks/Island_%s.tscn" % id.to_pascal_case()
	_save_scene(chunk, path)
	chunk.free()
	return path


func _save_bridge_chunk_in(dir: String, bridges: Array[Dictionary], mats: Dictionary,
		report_key: String) -> String:
	var chunk := Node3D.new()
	chunk.name = "Bridges"
	var mesh_dir: String = dir + "/chunks/meshes/"
	var widths: Array = []
	for bridge in bridges:
		var a: Dictionary = bridge["a"]
		var b: Dictionary = bridge["b"]
		var la: Vector2 = bridge["la"]
		var lb: Vector2 = bridge["lb"]
		var ea: Vector2 = bridge["ea"]
		var eb: Vector2 = bridge["eb"]
		var width: float = float(bridge["width"])
		var ha: float = IB.height_at(a, la)
		var hb: float = IB.height_at(b, lb)
		var points := PackedVector3Array([
			Vector3(la.x, ha - 0.25, la.y), Vector3(ea.x, ha + 0.04, ea.y),
			Vector3(eb.x, hb + 0.04, eb.y), Vector3(lb.x, hb - 0.25, lb.y),
		])
		var meshes: Dictionary = IB.bridge_meshes(points, width, mats, 1, 2)
		var node := Node3D.new()
		node.name = String(bridge["name"]).to_pascal_case()
		chunk.add_child(node)
		node.owner = chunk
		var faces := PackedVector3Array()
		for part: String in ["deck", "body", "curb", "trim"]:
			var mesh: ArrayMesh = meshes[part] as ArrayMesh
			if mesh == null:
				continue
			mesh = _save_res(mesh, mesh_dir + "%s_%s.res" % [bridge["name"], part]) as ArrayMesh
			var group: String = {"deck": "scene_ground", "body": "scene_surface", "curb": "scene_surface"}.get(part, "")
			var inst: MeshInstance3D = _mesh_node(node, part.to_pascal_case(), mesh, group)
			inst.owner = chunk
			if part == "trim":
				inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			else:
				faces.append_array(mesh.get_faces())
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(faces)
		shape = _save_res(shape, mesh_dir + "%s_shape.res" % bridge["name"]) as ConcavePolygonShape3D
		var body := StaticBody3D.new()
		body.name = "Body"
		node.add_child(body)
		body.owner = chunk
		var col := CollisionShape3D.new()
		col.name = "Shape"
		col.shape = shape
		body.add_child(col)
		col.owner = chunk
		var span: float = Vector2(ea).distance_to(eb)
		var rise: float = absf(hb - ha)
		widths.append({"name": bridge["name"], "span_m": span, "rise_m": rise, "width_m": width,
				"slope_deg": rad_to_deg(atan2(rise, span)), "clear_width_m": width - 0.9})
	_report[report_key] = widths
	var path: String = dir + "/chunks/Bridges.tscn"
	_save_scene(chunk, path)
	chunk.free()
	return path


func _instance_into(parent: Node, paths: Array[String], owner: Node) -> void:
	for path in paths:
		var inst: Node = (ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE) as PackedScene).instantiate()
		parent.add_child(inst)
		inst.owner = owner


func _add_markers(markers: Node, rows: Array, islands: Array[Dictionary], kill_y: float) -> void:
	for row: Array in rows:
		var marker := Marker3D.new()
		marker.name = String(row[0])
		var p := Vector2(float(row[1]), float(row[2]))
		marker.position = Vector3(p.x, ground_height(islands, p), p.y)
		marker.rotation_degrees.y = float(row[3])
		var meta: Dictionary = row[4]
		for key: String in meta:
			marker.set_meta(StringName(key), meta[key])
		markers.add_child(marker)
		marker.owner = markers.owner
	var kill := Marker3D.new()
	kill.name = "KillZ"
	kill.position = Vector3(0, kill_y, 0)
	kill.set_meta(&"kill_y", kill_y)
	markers.add_child(kill)
	kill.owner = markers.owner


## Far floating islands for the horizon (no collision, shadow off, scene_surface).
func _far_islands(parent: Node, dir: String, count: int, seed: int, top_mat: Material,
		cliff_mat: Material) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var far: Node = _child(parent, Node3D.new(), "FarIslands")
	for i in count:
		var ang: float = TAU * (float(i) + 0.55) / float(count)
		var dist: float = rng.randf_range(150.0, 230.0)
		var spec := {"id": "far%d" % i, "center": Vector2(cos(ang), sin(ang)) * dist,
			"radius": rng.randf_range(9.0, 18.0), "height": rng.randf_range(-4.0, 20.0), "wobble": 0.12,
			"seed": seed + i, "bumps": 0.8, "depth": rng.randf_range(14.0, 26.0), "tip": 0.12}
		var top_mesh: ArrayMesh = _save_res(IB.top_mesh(spec, top_mat),
				dir + "/chunks/meshes/far%d_top.res" % i) as ArrayMesh
		var cliff_mesh: ArrayMesh = _save_res(IB.cliff_mesh(spec, cliff_mat),
				dir + "/chunks/meshes/far%d_cliff.res" % i) as ArrayMesh
		var holder: Node = _child(far, Node3D.new(), "Far_%02d" % (i + 1))
		holder.owner = parent
		for part: Array in [["Top", top_mesh], ["Cliff", cliff_mesh]]:
			var inst: MeshInstance3D = _mesh_node(holder, part[0], part[1] as ArrayMesh, "scene_surface")
			inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			inst.owner = parent


func _finish_map(map: Node3D, dir: String, scene_name: String, prefix: String) -> bool:
	root.add_child(map)
	await _settle_drawn()
	var nav: Dictionary = _bake_navigation(map, dir, prefix)
	_report[prefix + "_nav"] = nav
	root.remove_child(map)
	var ok: bool = _save_scene(map, dir + "/" + scene_name)
	map.free()
	return ok and bool(nav.get("ok", false))


# ---------------------------------------------------------------- map 03: storybook garden

func _garden_materials(dir: String) -> Dictionary:
	if _mat_cache.has(dir):
		return _mat_cache[dir]
	var made: Dictionary = _garden_materials_build(dir)
	_mat_cache[dir] = made
	return made


func _garden_materials_build(dir: String) -> Dictionary:
	var grass: String = LIB + "ambientcg-grass-005/Grass005_1K_Color.png"
	var grass_n: String = LIB + "ambientcg-grass-005/Grass005_1K_NormalGL.png"
	var grass_r: String = LIB + "ambientcg-grass-005/Grass005_1K_Roughness.png"
	var pav: String = LIB + "ambientcg-pavingstones136/color.jpg"
	var pav_n: String = LIB + "ambientcg-pavingstones136/normal.jpg"
	var pav_r: String = LIB + "ambientcg-pavingstones136/roughness.jpg"
	var rock: String = LIB + "ambientcg-rock030/color.jpg"
	var plaster: String = LIB + "ambientcg-plaster001/color.jpg"
	var plaster_n: String = LIB + "ambientcg-plaster001/normal.jpg"
	var plaster_r: String = LIB + "ambientcg-plaster001/roughness.jpg"
	return {
		"ground": _ground_shader(dir, "g03_ground", grass, grass_n, pav, pav_n, 1.6667, 1.2,
				Color(0.6, 0.88, 0.62), Color(1.0, 0.78, 0.9)),
		"cliff": _pbr(dir, "g03_cliff", rock, LIB + "ambientcg-rock030/normal.jpg",
				LIB + "ambientcg-rock030/roughness.jpg", Color(0.88, 0.84, 0.92), 0.3),
		"path": _pbr(dir, "g03_path", pav, pav_n, pav_r, Color(0.98, 0.9, 0.95), 0.8333),
		"cream": _pbr(dir, "g03_cream", plaster, plaster_n, plaster_r, Color(1.0, 0.95, 0.83), 1.0),
		"paper": _pbr(dir, "g03_paper", plaster, plaster_n, plaster_r, Color(1.0, 0.99, 0.95), 1.4),
		"hedge": _pbr(dir, "g03_hedge", grass, grass_n, grass_r, Color(0.42, 0.76, 0.44), 1.1),
		"stem": _solid(dir, "g03_stem", Color(1.0, 0.97, 0.88)),
		"spot": _solid(dir, "g03_spot", Color(1.0, 0.98, 0.95)),
		"cap_pink": _solid(dir, "g03_cap_pink", Color(1.0, 0.6, 0.76)),
		"cap_purple": _solid(dir, "g03_cap_purple", Color(0.78, 0.64, 0.98)),
		"petal_pink": _solid(dir, "g03_petal_pink", Color(1.0, 0.58, 0.72)),
		"petal_purple": _solid(dir, "g03_petal_purple", Color(0.74, 0.6, 1.0)),
		"petal_yellow": _solid(dir, "g03_petal_yellow", Color(1.0, 0.9, 0.45)),
		"flower_core": _solid(dir, "g03_flower_core", Color(1.0, 0.86, 0.35)),
		"ink": _solid(dir, "g03_ink", Color(0.32, 0.3, 0.48)),
		"roof": _solid(dir, "g03_roof", Color(0.86, 0.6, 0.95)),
		"cover_a": _solid(dir, "g03_cover_a", Color(0.95, 0.45, 0.6)),
		"cover_b": _solid(dir, "g03_cover_b", Color(0.45, 0.7, 0.95)),
		"cover_c": _solid(dir, "g03_cover_c", Color(0.55, 0.85, 0.6)),
		"trim": _solid(dir, "g03_trim", Color(1.0, 0.72, 0.88), Color(1.0, 0.45, 0.78, 1.0), 1.5),
	}


static func _garden_env() -> Dictionary:
	return {
		"sky_top": Color("#8fd0ff"), "sky_horizon": Color("#eaf6ff"), "ground_bottom": Color("#cfe8bd"),
		"ambient": Color("#b4c8f0"), "ambient_energy": 0.34, "fog": Color("#dcecff"), "fog_density": 0.0016,
		"sun_color": Color("#fff2d4"), "sun_energy": 0.95, "sun_dir": Vector3(-0.5, -0.79, 0.62),
		"shadow_distance": 80.0,
		# SQ-LOOK accent lights: [name, position, colour, energy, range]; no shadow, no specular.
		"accent_lights": [
			[&"Teleporter_1", Vector3(-6, 4.5, -80), Color("#7fd8ff"), 1.6, 8],
			[&"Teleporter_2", Vector3(56, 1.5, 66), Color("#7fd8ff"), 1.6, 8],
			[&"Teleporter_3", Vector3(-60, 4, 62), Color("#7fd8ff"), 1.6, 8],
			[&"Shrine_1", Vector3(-22, 2.5, -22), Color("#ff8fc8"), 1.2, 6],
			[&"Supply_1", Vector3(-16, 2.5, 4), Color("#7fd8ff"), 1.2, 6],
		],
	}


func _garden_props(props: Node, islands: Array[Dictionary], mats: Dictionary) -> void:
	var ground := func(x: float, z: float) -> float: return ground_height(islands, Vector2(x, z))
	var rows: Array = [
		["mushroom", 18.0, 12.0, 2.4, "cap_pink", 0],
		["mushroom", -18.0, 14.0, 1.7, "cap_purple", 1],
		["mushroom", -6.0, -70.0, 2.6, "cap_pink", 2],
		["mushroom", 54.0, 60.0, 2.0, "cap_purple", 3],
		["mushroom", -62.0, 56.0, 1.9, "cap_pink", 4],
		["mushroom", -40.0, -50.0, 2.2, "cap_purple", 5],
		["hedge", -6.0, 18.0, 0.0, Vector3(7.0, 2.6, 1.4), 10],
		["hedge", 10.0, 20.0, -25.0, Vector3(6.0, 2.4, 1.4), 11],
		["hedge", -20.0, -14.0, 40.0, Vector3(6.0, 2.6, 1.4), 12],
		["hedge", 56.0, 56.0, 0.0, Vector3(8.0, 2.6, 1.6), 13],
		["hedge", -60.0, 50.0, 0.0, Vector3(8.0, 2.6, 1.6), 14],
		["hedge", -8.0, -88.0, 20.0, Vector3(7.0, 2.4, 1.4), 15],
		["book", 14.0, 4.0, 30.0, Vector3(2.2, 7.0, 6.0), "cover_a"],
		["book", -14.0, 6.0, -20.0, Vector3(2.0, 6.0, 5.4), "cover_b"],
		["book", -4.0, -22.0, 12.0, Vector3(2.4, 7.5, 6.5), "cover_c"],
		["book", 26.0, 22.0, -35.0, Vector3(2.0, 5.6, 5.0), "cover_a"],
		["book", -26.0, 26.0, 15.0, Vector3(2.2, 6.4, 5.6), "cover_b"],
		["book", 72.0, -14.0, 60.0, Vector3(2.0, 5.4, 5.0), "cover_c"],
		["book", -78.0, -22.0, -50.0, Vector3(2.2, 6.0, 5.4), "cover_a"],
		["book", 44.0, 62.0, 0.0, Vector3(2.4, 6.6, 5.8), "cover_b"],
		["book", -46.0, 66.0, 25.0, Vector3(2.0, 5.6, 5.0), "cover_c"],
		["castle", -46.0, -56.0, 0.0, 0.0, 7],
	]
	for row: Array in rows:
		var key: String = String(row[0])
		var x: float = float(row[1])
		var z: float = float(row[2])
		var yaw: float = float(row[3])
		var n: Node3D = null
		if key == "mushroom":
			n = TOP.mushroom(props, "Mushroom_%02d" % (int(row[5]) + 1), mats, float(row[3]), mats[String(row[4])], int(row[5]) + 1)
			n.rotation_degrees.y = 0.0
		elif key == "hedge":
			n = TOP.hedge_bubble(props, "Hedge_%02d" % (int(row[5]) - 9), mats, row[4] as Vector3, int(row[5]))
			n.rotation_degrees.y = float(row[3])
		elif key == "book":
			var size: Vector3 = row[4] as Vector3
			n = TOP.book_wall(props, "Book_%02d" % int(yaw), mats, size.z, size.y, size.x, mats[String(row[5])])
			n.rotation_degrees.y = yaw
		elif key == "castle":
			n = TOP.castle(props, "Castle", mats)
		if n != null:
			n.position = Vector3(x, ground.call(x, z), z)
	# scattered candy flowers on every island (decoration, no collision)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3403
	var petals: Array[String] = ["petal_pink", "petal_purple", "petal_yellow"]
	var fi: int = 0
	for spec in islands:
		var c: Vector2 = spec["center"]
		for i in 9:
			fi += 1
			var ang: float = rng.randf_range(0.0, TAU)
			var d: float = float(spec["radius"]) * rng.randf_range(0.25, 0.75)
			var p := c + Vector2(cos(ang), sin(ang)) * d
			var n: Node3D = TOP.flower(props, "Flower_%03d" % fi, mats, rng.randf_range(1.0, 1.8),
					mats[petals[fi % petals.size()]], fi)
			n.position = Vector3(p.x, ground_height(islands, p), p.y)


func _save_garden_background(dir: String, islands: Array[Dictionary]) -> String:
	var mats: Dictionary = _garden_materials(dir)
	var bg := Node3D.new()
	bg.name = "Background"
	var rng := RandomNumberGenerator.new()
	rng.seed = 3403
	var moon: Node = _child(bg, Node3D.new(), "CrtMoon")
	var disc := QuadMesh.new()
	disc.size = Vector2(70.0, 46.0)
	var moon_mat: Material = _solid(dir, "g03_moon", Color(0.95, 0.99, 1.0), Color(0.75, 0.9, 1.0, 1.0), 1.1)
	var screen: MeshInstance3D = _mesh_node(moon, "Screen", disc, "")
	screen.material_override = moon_mat
	screen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	screen.position = Vector3(140.0, 150.0, -150.0)
	screen.rotation_degrees = Vector3(0.0, 40.0, 0.0)
	var frame := BoxMesh.new()
	frame.size = Vector3(78.0, 54.0, 4.0)
	var frame_inst: MeshInstance3D = _mesh_node(moon, "Frame", frame, "")
	frame_inst.material_override = mats["ink"]
	frame_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	frame_inst.position = Vector3(140.0, 150.0, -152.0)
	frame_inst.rotation_degrees = Vector3(0.0, 40.0, 0.0)
	var letters: Node = _child(bg, Node3D.new(), "Letters")
	letters.set_script(load("res://game/squad/maps/common/drift.gd"))
	for i in 26:
		var ang: float = rng.randf_range(0.0, TAU)
		var dist: float = rng.randf_range(70.0, 170.0)
		var p := Vector2(cos(ang), sin(ang)) * dist
		if ground_height(islands, p) > -100.0:
			p *= 1.5
		var card: Node3D = TOP.paper_letter(letters, "Letter_%02d" % (i + 1), mats,
				rng.randf_range(2.0, 4.0), rng.randf_range(2.6, 5.0))
		card.position = Vector3(p.x, rng.randf_range(16.0, 70.0), p.y)
		card.rotation = Vector3(rng.randf_range(-0.5, 0.5), rng.randf_range(0.0, PI), rng.randf_range(-0.4, 0.4))
	var clouds: Node = _child(bg, Node3D.new(), "Clouds")
	for i in 10:
		var ang: float = TAU * float(i) / 10.0 + rng.randf_range(-0.2, 0.2)
		var dist: float = rng.randf_range(200.0, 320.0)
		var p := Vector2(cos(ang), sin(ang)) * dist
		var cl: Node3D = TOP.root(clouds, "Cloud_%02d" % (i + 1))
		cl.position = Vector3(p.x, rng.randf_range(60.0, 110.0), p.y)
		var white: Material = mats["spot"]
		for s in 3:
			TOP.sphere(cl, "Puff_%d" % (s + 1), rng.randf_range(9.0, 16.0), white,
					Vector3(float(s) * 14.0 - 14.0, 0.0, rng.randf_range(-6.0, 6.0)),
					Vector3(1.0, 0.6, 1.0))
	_far_islands(bg, dir, 7, 3405, mats["ground"], mats["cliff"])
	_no_background_shadows(bg)
	var path: String = dir + "/Background.tscn"
	_save_scene(bg, path)
	bg.free()
	return path


func _build_map03() -> bool:
	var dir: String = MAP03_DIR
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir + "/chunks/meshes"))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir + "/materials"))
	var islands: Array[Dictionary] = map03_islands()
	var bridges: Array[Dictionary] = plan_bridges_with(islands, themed_bridge_pairs("castle"), BRIDGE_WIDTH)
	var mats: Dictionary = _garden_materials(dir)
	var chunk_paths: Array[String] = []
	for spec in islands:
		chunk_paths.append(_save_island_chunk_in(dir, spec, mats["ground"], mats["cliff"]))
	chunk_paths.append(_save_bridge_chunk_in(dir, bridges,
			{"deck": mats["path"], "body": mats["cream"], "trim": mats["trim"]}, "map03_bridges"))
	var bg_path: String = _save_garden_background(dir, islands)
	var map := Node3D.new()
	map.name = "Map03Garden"
	map.set_script(load("res://game/squad/maps/squad_map.gd"))
	map.set(&"map_id", &"garden")
	map.set(&"theme", &"garden")
	map.set(&"display_key", "squad.map03")
	map.set(&"display_default", "Fairy Forum Garden")
	_add_environment(map, _garden_env())
	var terrain: Node = _child(map, Node3D.new(), "Terrain")
	terrain.add_to_group(&"squad_nav_source", true)
	_instance_into(terrain, chunk_paths, map)
	var props: Node = _child(map, Node3D.new(), "Props")
	props.add_to_group(&"squad_nav_source", true)
	_garden_props(props, islands, mats)
	(_child(map, NavigationRegion3D.new(), "NavigationRegion3D") as NavigationRegion3D).navigation_layers = 1
	(_child(map, NavigationRegion3D.new(), "NavigationRegionBoss") as NavigationRegion3D).navigation_layers = 2
	var markers: Node = _child(map, Node3D.new(), "Markers")
	_add_markers(markers, themed_marker_rows(["SquadStart_3", -70.0, -27.0, -105.0, {}], [-6.0, 12.0]), islands, KILL_Y34)
	var bg: Node = (ResourceLoader.load(bg_path, "", ResourceLoader.CACHE_MODE_REPLACE) as PackedScene).instantiate()
	map.add_child(bg)
	bg.owner = map
	_report["map03_islands"] = islands.size()
	return await _finish_map(map, dir, "Map03Garden.tscn", "map03")


# ---------------------------------------------------------------- map 04: wasteland junkyard

func _junkyard_materials(dir: String) -> Dictionary:
	if _mat_cache.has(dir):
		return _mat_cache[dir]
	var made: Dictionary = _junkyard_materials_build(dir)
	_mat_cache[dir] = made
	return made


func _junkyard_materials_build(dir: String) -> Dictionary:
	var dune: String = LIB + "ambientcg-ground093a/dune-color.jpg"
	var dune_n: String = LIB + "ambientcg-ground093a/dune-normal.jpg"
	var dune_r: String = LIB + "ambientcg-ground093a/dune-rough.jpg"
	var gravel: String = LIB + "ambientcg-gravel043/color.jpg"
	var gravel_n: String = LIB + "ambientcg-gravel043/normal.jpg"
	var gravel_r: String = LIB + "ambientcg-gravel043/roughness.jpg"
	var rock: String = LIB + "ambientcg-rock030/color.jpg"
	var rock_n: String = LIB + "ambientcg-rock030/normal.jpg"
	var rock_r: String = LIB + "ambientcg-rock030/roughness.jpg"
	var asphalt: String = LIB + "ambientcg-asphalt001/color.jpg"
	var asphalt_n: String = LIB + "ambientcg-asphalt001/normal.jpg"
	var asphalt_r: String = LIB + "ambientcg-asphalt001/roughness.jpg"
	var conc: String = LIB + "ambientcg-concrete048/color.jpg"
	var conc_n: String = LIB + "ambientcg-concrete048/normal.jpg"
	var conc_r: String = LIB + "ambientcg-concrete048/roughness.jpg"
	var steel: String = LIB + "ambientcg-corrugatedsteel005/color.jpg"
	var steel_n: String = LIB + "ambientcg-corrugatedsteel005/normal.jpg"
	var steel_r: String = LIB + "ambientcg-corrugatedsteel005/roughness.jpg"
	return {
		"ground": _ground_shader(dir, "j04_ground", dune, dune_n, gravel, gravel_n, 1.75, 1.6,
				Color(1.05, 0.86, 0.6), Color(0.9, 0.7, 0.5)),
		"cliff": _pbr(dir, "j04_cliff", rock, rock_n, rock_r, Color(0.95, 0.72, 0.5), 0.3),
		"asphalt": _pbr(dir, "j04_asphalt", asphalt, asphalt_n, asphalt_r, Color(0.78, 0.66, 0.6), 0.6),
		"concrete": _pbr(dir, "j04_concrete", conc, conc_n, conc_r, Color(0.86, 0.72, 0.58), 0.4),
		"metal": _pbr(dir, "j04_metal", steel, steel_n, steel_r, Color(0.95, 0.78, 0.62), 1.0, 0.6),
		"rust": _pbr(dir, "j04_rust", steel, steel_n, steel_r, Color(0.86, 0.5, 0.3), 0.8, 0.45),
		"rust_dark": _pbr(dir, "j04_rust_dark", steel, steel_n, steel_r, Color(0.55, 0.32, 0.22), 1.2, 0.4),
		"plastic": _solid(dir, "j04_plastic", Color(0.28, 0.27, 0.3)),
		"key": _solid(dir, "j04_key", Color(0.72, 0.72, 0.68)),
		"case": _solid(dir, "j04_case", Color(0.2, 0.19, 0.22)),
		"screen": _solid(dir, "j04_screen", Color(0.5, 1.0, 0.75), Color(0.35, 1.0, 0.6, 1.0), 1.4),
		"tire": _solid(dir, "j04_tire", Color(0.12, 0.12, 0.13)),
		"steel": _solid(dir, "j04_steel", Color(0.55, 0.54, 0.56)),
		"toxic": _solid(dir, "j04_toxic", Color(0.62, 1.0, 0.28), Color(0.5, 1.0, 0.2, 1.0), 1.8),
		"bone": _pbr(dir, "j04_bone", conc, conc_n, conc_r, Color(0.92, 0.88, 0.8), 0.3),
	}


static func _junkyard_env() -> Dictionary:
	return {
		"sky_top": Color("#5a3a6e"), "sky_horizon": Color("#e8924a"), "ground_bottom": Color("#3a2a24"),
		"ambient": Color("#9a8cc8"), "ambient_energy": 0.35, "fog": Color("#b5703f"), "fog_density": 0.0035,
		"sun_color": Color("#ffb876"), "sun_energy": 1.0, "sun_dir": Vector3(-0.72, -0.34, 0.24),
		"shadow_distance": 80.0,
		# SQ-LOOK accent lights: [name, position, colour, energy, range]; no shadow, no specular.
		"accent_lights": [
			[&"Teleporter_1", Vector3(-6, 4.5, -80), Color("#46d8ff"), 1.6, 8],
			[&"Teleporter_2", Vector3(56, 1.5, 66), Color("#46d8ff"), 1.6, 8],
			[&"Teleporter_3", Vector3(-60, 4, 62), Color("#46d8ff"), 1.6, 8],
			[&"Shrine_1", Vector3(-22, 2.5, -22), Color("#ff9a3c"), 1.2, 6],
			[&"Supply_1", Vector3(-16, 2.5, 4), Color("#46d8ff"), 1.2, 6],
		],
	}


func _junkyard_props(props: Node, islands: Array[Dictionary], mats: Dictionary) -> void:
	var rows: Array = [
		["keyboard", 16.0, -8.0, 0.0, 6.0, 1],
		["keyboard", -20.0, 12.0, 0.0, 5.0, 2],
		["keyboard", -6.0, -72.0, 0.0, 7.0, 3],
		["keyboard", 56.0, 58.0, 0.0, 6.0, 4],
		["keyboard", -60.0, 54.0, 0.0, 6.0, 5],
		["keyboard", 96.0, -46.0, 0.0, 6.0, 6],
		["monitor", 8.0, -18.0, -20.0, 1.1, 11],
		["monitor", -14.0, -4.0, 40.0, 0.9, 12],
		["monitor", 6.0, -86.0, 30.0, 1.0, 13],
		["monitor", 72.0, -2.0, 60.0, 0.95, 14],
		["monitor", -68.0, 64.0, -30.0, 1.0, 15],
		["monitor", 102.0, -44.0, 0.0, 1.0, 16],
		["container", -26.0, -18.0, 20.0, 12.0, 21],
		["container", 24.0, 26.0, -70.0, 12.0, 22],
		["container", -6.0, -66.0, 0.0, 14.0, 23],
		["container", 62.0, 70.0, 30.0, 12.0, 24],
		["container", -70.0, 58.0, -45.0, 12.0, 25],
		["container", -78.0, -26.0, 10.0, 12.0, 26],
		["tire", 10.0, 22.0, 0.0, 4.0, 31],
		["tire", -18.0, 18.0, 0.0, 3.0, 32],
		["tire", 48.0, 60.0, 0.0, 4.0, 33],
		["tire", -52.0, 66.0, 0.0, 3.0, 34],
		["sheet", 20.0, 6.0, 25.0, 0.0, 41],
		["sheet", -24.0, 26.0, -40.0, 0.0, 42],
		["sheet", -6.0, -92.0, 15.0, 0.0, 43],
		["sheet", 82.0, -14.0, 60.0, 0.0, 44],
		["barrel", 30.0, -14.0, 0.0, 0.0, 51],
		["barrel", -30.0, 4.0, 0.0, 0.0, 52],
		["barrel", 14.0, 30.0, 0.0, 0.0, 53],
		["barrel", -6.0, -78.0, 0.0, 0.0, 54],
		["barrel", 68.0, 62.0, 0.0, 0.0, 55],
		["barrel", -64.0, 50.0, 0.0, 0.0, 56],
		["barrel", -80.0, -32.0, 0.0, 0.0, 57],
		["barrel", 100.0, -52.0, 0.0, 0.0, 58],
	]
	var count: Dictionary = {}
	for row: Array in rows:
		var key: String = String(row[0])
		var x: float = float(row[1])
		var z: float = float(row[2])
		var yaw: float = float(row[3])
		var param: float = float(row[4])
		var seed: int = int(row[5])
		count[key] = int(count.get(key, 0)) + 1
		var tag: String = "%s_%02d" % [key.to_pascal_case(), int(count[key])]
		var n: Node3D = null
		if key == "keyboard":
			n = TOP.keyboard_hill(props, tag, mats, param, param * 0.42, seed)
		elif key == "monitor":
			n = TOP.monitor(props, tag, mats, param, mats["screen"])
		elif key == "container":
			n = TOP.container(props, tag, mats, param, 0.9, seed)
		elif key == "tire":
			n = TOP.tire_stack(props, tag, mats, int(param), seed)
		elif key == "sheet":
			n = TOP.sheet_barrier(props, tag, mats, seed)
		elif key == "barrel":
			n = TOP.toxic_barrel(props, tag, mats, seed)
		if n != null:
			n.position = Vector3(x, ground_height(islands, Vector2(x, z)), z)
			n.rotation_degrees.y = yaw
	# loose scrap debris (decoration, no collision)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3404
	var mats_list: Array[String] = ["rust", "rust_dark", "metal", "concrete"]
	var di: int = 0
	for spec in islands:
		var c: Vector2 = spec["center"]
		for i in 10:
			di += 1
			var ang: float = rng.randf_range(0.0, TAU)
			var d: float = float(spec["radius"]) * rng.randf_range(0.25, 0.8)
			var p := c + Vector2(cos(ang), sin(ang)) * d
			var size: float = rng.randf_range(0.6, 2.2)
			var inst: MeshInstance3D = TOP.box(props, "Scrap_%03d" % di,
					Vector3(size, size * rng.randf_range(0.3, 0.8), size), mats[mats_list[di % mats_list.size()]],
					Vector3(p.x, ground_height(islands, p) + size * 0.25, p.y),
					Vector3(rng.randf_range(-20.0, 20.0), rng.randf_range(0.0, 180.0), rng.randf_range(-20.0, 20.0)))
			inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _save_junkyard_background(dir: String, islands: Array[Dictionary]) -> String:
	var mats: Dictionary = _junkyard_materials(dir)
	var bg := Node3D.new()
	bg.name = "Background"
	var rng := RandomNumberGenerator.new()
	rng.seed = 3404
	var bones: Node = _child(bg, Node3D.new(), "RobotBones")
	var rb: Node3D = TOP.robot_bones(bones, "Skeleton", mats, 6.0, 3)
	rb.position = Vector3(70.0, 2.0, -235.0)
	rb.rotation_degrees.y = 25.0
	var towers: Node = _child(bg, Node3D.new(), "RadioTowers")
	for i in 5:
		var ang: float = TAU * float(i) / 5.0 + 0.4
		var dist: float = rng.randf_range(220.0, 340.0)
		var p := Vector2(cos(ang), sin(ang)) * dist
		var t: Node3D = TOP.radio_tower(towers, "Tower_%02d" % (i + 1), mats, rng.randf_range(70.0, 120.0), i)
		t.position = Vector3(p.x, -10.0, p.y)
		t.rotation_degrees.y = rng.randf_range(0.0, 90.0)
	var spires: Node = _child(bg, Node3D.new(), "ScrapSpires")
	for i in 14:
		var ang: float = rng.randf_range(0.0, TAU)
		var dist: float = rng.randf_range(120.0, 220.0)
		var p := Vector2(cos(ang), sin(ang)) * dist
		var h: float = rng.randf_range(20.0, 60.0)
		var spire: MeshInstance3D = TOP.box(spires, "Spire_%02d" % (i + 1),
				Vector3(rng.randf_range(2.0, 5.0), h, rng.randf_range(2.0, 5.0)), mats["rust"],
				Vector3(p.x, h * 0.5 - 6.0, p.y), Vector3(rng.randf_range(-8.0, 8.0), 0.0, rng.randf_range(-8.0, 8.0)))
		spire.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_far_islands(bg, dir, 7, 3406, mats["cliff"], mats["cliff"])
	_no_background_shadows(bg)
	var path: String = dir + "/Background.tscn"
	_save_scene(bg, path)
	bg.free()
	return path


func _build_map04() -> bool:
	var dir: String = MAP04_DIR
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir + "/chunks/meshes"))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir + "/materials"))
	var islands: Array[Dictionary] = map04_islands()
	var bridges: Array[Dictionary] = plan_bridges_with(islands, themed_bridge_pairs("dune"), BRIDGE_WIDTH)
	var mats: Dictionary = _junkyard_materials(dir)
	var chunk_paths: Array[String] = []
	for spec in islands:
		chunk_paths.append(_save_island_chunk_in(dir, spec, mats["ground"], mats["cliff"]))
	chunk_paths.append(_save_bridge_chunk_in(dir, bridges,
			{"deck": mats["asphalt"], "body": mats["concrete"], "trim": mats["toxic"]}, "map04_bridges"))
	var bg_path: String = _save_junkyard_background(dir, islands)
	var map := Node3D.new()
	map.name = "Map04Junkyard"
	map.set_script(load("res://game/squad/maps/squad_map.gd"))
	map.set(&"map_id", &"junkyard")
	map.set(&"theme", &"junkyard")
	map.set(&"display_key", "squad.map04")
	map.set(&"display_default", "Wasteland Junkyard")
	_add_environment(map, _junkyard_env())
	var terrain: Node = _child(map, Node3D.new(), "Terrain")
	terrain.add_to_group(&"squad_nav_source", true)
	_instance_into(terrain, chunk_paths, map)
	var props: Node = _child(map, Node3D.new(), "Props")
	props.add_to_group(&"squad_nav_source", true)
	_junkyard_props(props, islands, mats)
	(_child(map, NavigationRegion3D.new(), "NavigationRegion3D") as NavigationRegion3D).navigation_layers = 1
	(_child(map, NavigationRegion3D.new(), "NavigationRegionBoss") as NavigationRegion3D).navigation_layers = 2
	var markers: Node = _child(map, Node3D.new(), "Markers")
	_add_markers(markers, themed_marker_rows(["SquadStart_3", 74.0, -5.0, 100.0, {}]), islands, KILL_Y34)
	var bg: Node = (ResourceLoader.load(bg_path, "", ResourceLoader.CACHE_MODE_REPLACE) as PackedScene).instantiate()
	map.add_child(bg)
	bg.owner = map
	_report["map04_islands"] = islands.size()
	return await _finish_map(map, dir, "Map04Junkyard.tscn", "map04")


# ---------------------------------------------------------------- textures

func _make_textures() -> bool:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEX_DIR))
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	# Tower facade: dark panels with lit window rows (some neon), tiles every 16 m on the towers.
	var facade := Image.create(256, 256, false, Image.FORMAT_RGB8)
	facade.fill(Color("#2a2433"))
	for gy in 32:
		for gx in 16:
			var lit: float = rng.randf()
			var c := Color("#3a3346")
			if lit > 0.82:
				c = Color("#ff9ae6") if rng.randf() < 0.3 else Color("#9ff6ff")
			elif lit > 0.6:
				c = Color("#6d5f80")
			facade.fill_rect(Rect2i(gx * 16 + 3, gy * 8 + 2, 10, 4), c)
	facade.fill_rect(Rect2i(0, 0, 256, 2), Color("#55ddff"))
	facade.save_png(ProjectSettings.globalize_path(TEX_DIR + "/tower_facade.png"))
	# Data rain: vertical columns of short bright dashes with alpha (scrolled by data_fall.gdshader).
	var rain := Image.create(128, 256, false, Image.FORMAT_RGBA8)
	rain.fill(Color(0, 0, 0, 0))
	for col in 16:
		var x: int = col * 8 + 2
		var y: int = rng.randi_range(0, 255)
		var run: int = rng.randi_range(40, 160)
		for k in run:
			if k % 6 < 4:
				var a: float = 1.0 - float(k) / float(run)
				var yy: int = (y + k) % 256
				for dx in 4:
					rain.set_pixel(x + dx, yy, Color(0.7 + 0.3 * a, 1.0, 1.0, a))
	rain.save_png(ProjectSettings.globalize_path(TEX_DIR + "/data_rain.png"))
	# Port hazard band: 45-degree yellow/black warning stripes with grime, tiles every ~2 m.
	var warn := Image.create(128, 128, false, Image.FORMAT_RGB8)
	warn.fill(Color("#2b2b2e"))
	for y in 128:
		for x in 128:
			var band: int = int(floor(float(x + y) / 18.0))
			var c := Color("#e6c01c") if band % 2 == 0 else Color("#2b2b2e")
			if rng.randf() < 0.06:
				c = c.darkened(0.25)
			warn.set_pixel(x, y, c)
	warn.save_png(ProjectSettings.globalize_path(TEX_DIR + "/m02_warning.png"))
	# SQ-MAT painted base (reference-generated, deterministic) for stylised solid-colour props.
	SM.make_painted_base()
	_report["textures"] = [TEX_DIR + "/tower_facade.png", TEX_DIR + "/data_rain.png",
			TEX_DIR + "/m02_warning.png", SM.PAINTED_BASE]
	return true


func _finish(ok: bool) -> void:
	await _settle_drawn()
	print("SQ_VIS_BUILD ok=%s %s" % [ok, JSON.stringify(_report)])
	if not _out.is_empty():
		var file := FileAccess.open(_out.path_join("result.json"), FileAccess.WRITE)
		file.store_string(JSON.stringify({"ok": ok, "data": _report}))
		file.close()
	quit(0 if ok else 1)
