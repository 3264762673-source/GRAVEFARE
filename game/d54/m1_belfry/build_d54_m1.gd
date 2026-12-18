extends SceneTree
## Generate D54-M1 "钟楼断讯" (res://game/d54/m1_belfry/D54Belfry.tscn), docs/execution/D54-M1.md.
##   engine-cli check run --project <game> --script <game>/game/d54/m1_belfry/build_d54_m1.gd --headless
## The hall body comes from D54-HALL's static build_hall() (called, not copied) with the M1 map
## (d54_belfry.txt: left maintenance gallery, lever balcony, left spawn niche, no left corridor).
## On top this script cuts the broken-bridge chasm across the nave (rows 7-8, z 21-27, 4 m deep,
## parapets on both rims), adds the sunken iron lift bridge (AnimatableBody3D + D54Mover, rises
## and levels into the parapet gap), its NavigationLink3D (enabled by the mission when the bridge
## lands), the bridge-gate lever on the gallery balcony (shared LeverSwitch), the belfry bell frame
## behind the relay, the bell-tower back door in the old evac alcove, spawn / checkpoint markers,
## the load stager and the Mission node (belfry_mission.gd). Rebuilt whole on each run: edit this
## script, not the .tscn. A --script entry compiles before autoloads exist: game scripts are
## loaded with load(), never named by class here.

const SCENE := "res://game/d54/m1_belfry/D54Belfry.tscn"
const MAP := "res://game/d54/m1_belfry/d54_belfry.txt"
const HALL := "res://game/v2/level/build_v2_hall.gd"
const MISSION := "res://game/d54/m1_belfry/belfry_mission.gd"
const MOVER := "res://game/d54/common/mover.gd"
const LEVER := "res://game/d54/common/LeverSwitch.tscn"
const BELL_SCRIPT := "res://game/d54/m1_belfry/belfry_bell.gd"
const DOOR_SCRIPT := "res://game/d54/m1_belfry/belfry_door.gd"
const STAGER := "res://game/v2/bastion/load_stager.gd"
const BELL_MESH := "res://game/d54/m1_belfry/meshes/bell_mesh.tres"
const BELL_MAT := "res://game/d54/m1_belfry/materials/bell_bronze.tres"
const BELL_SOUND := "res://game/d54/m1_belfry/audio/bell_toll.wav"
const MAT_ASHLAR := "res://assets/v2_hall/materials/v2_ashlar_wall.tres"
const MAT_TRIM := "res://assets/v2_hall/materials/v2_stone_trim.tres"
const MAT_IRON := "res://assets/v2_hall/materials/v2_iron.tres"
const MAT_CRIMSON := "res://assets/v2_hall/materials/v2_iron_crimson.tres"
const MAT_WOOD := "res://assets/v2_hall/materials/v2_pew_wood.tres"
const MAT_ROCK := "res://assets/v2_foundry/materials/v2f_forge_rock.tres"
const MAT_CARPET := "res://assets/v2_hall/materials/v2_carpet.tres"
const HEALTH := "res://game/level/PickupHealth.tscn"
## Route supplies (design §5): a pack in the lever room after the gallery fight, one at the south
## bridgehead in view of the relay approach, one beside the dais for the relay defence.
const SUPPLIES: Array = [
	["HealthGallery", Vector3(3.5, 0, 13.5)],
	["HealthBridge", Vector3(26.0, 0, 29.0)],
	["HealthDais", Vector3(36.5, 0, 9.0)],
	["HealthDaisL", Vector3(23.5, 0, 9.0)],
	["HealthBank", Vector3(35.0, 0, 37.0)],
]
## Chasm across the nave (world XZ rect): cols 6-13, rows 7-8.
const CHASM := Rect2(18.0, 21.0, 24.0, 6.0)
const PIT_DEPTH := 4.0
## Bridge: 3 m wide on the carpet axis; sunk this far and tilted while broken.
const BRIDGE_X := 30.0
const BRIDGE_W := 3.0
const BRIDGE_SINK := 3.0
const BRIDGE_TILT := Vector3(8.0, 0.0, -6.0)
const PARAPET_H := 1.05
## Bell frame behind the relay (relay at z 10, back door at z 6.15).
const BELL_Z := 8.0
const BELL_PIVOT_Y := 4.75
## Back door at the old evac alcove mouth.
const DOOR_POS := Vector3(30.0, 0.0, 6.15)
## Markers [name, position]. Rim spitters stand on the north rim (shootable from the entrance);
## the gallery pack comes out of the lever room; relay waves enter from the left niche, the right
## corridor and over the bridge from the south; the post-bell wave appears on the south bank.
const SPAWNS: Dictionary = {
	"Rim": [Vector3(24.0, 0, 18.6), Vector3(30.0, 0, 16.8), Vector3(36.0, 0, 18.6)],
	"Gallery": [
		Vector3(5.0, 0, 14.0), Vector3(8.0, 0, 13.5), Vector3(11.0, 0, 14.0),
		Vector3(6.5, 0, 16.5), Vector3(9.5, 0, 16.5), Vector3(12.5, 0, 16.5),
		Vector3(8.0, 0, 19.5), Vector3(11.0, 0, 19.5),
	],
	"DefendLeft": [Vector3(16.5, 0, 7.0), Vector3(16.5, 0, 8.5)],
	"DefendRight": [Vector3(55.5, 0, 16.0), Vector3(54.0, 0, 17.0)],
	"DefendSouth": [Vector3(29.0, 0, 46.5), Vector3(31.0, 0, 47.5)],
	"Bank": [
		Vector3(24.0, 0, 38.5), Vector3(36.0, 0, 38.5), Vector3(13.5, 0, 40.5),
		Vector3(12.0, 0, 34.5), Vector3(26.0, 0, 42.5), Vector3(34.0, 0, 42.5),
	],
	"Vestibule": [Vector3(28.5, 0, 47.0), Vector3(31.5, 0, 48.0), Vector3(30.0, 0, 49.5)],
	"BankWest": [Vector3(13.5, 0, 40.5), Vector3(10.0, 0, 40.5), Vector3(8.0, 0, 37.5)],
	"BankHold": [Vector3(25.5, 0, 33.0), Vector3(34.5, 0, 33.0), Vector3(30.0, 0, 40.0)],
	"Bridgehead": [
		Vector3(24.0, 0, 17.5), Vector3(36.0, 0, 17.5), Vector3(27.0, 0, 15.8),
		Vector3(33.0, 0, 15.8), Vector3(21.5, 0, 15.0), Vector3(38.5, 0, 15.0),
	],
}
const CHECKPOINTS: Dictionary = {
	"CP_bridge": Vector3(30.0, 0, 30.0),
	"CP_relay": Vector3(30.0, 0, 15.0),
	"PitReturnSouth": Vector3(30.0, 0, 29.5),
	"PitReturnNorth": Vector3(30.0, 0, 19.0),
}
## Waypoints the objective chain points at.
const WAYPOINTS: Dictionary = {
	"GalleryMouth": Vector3(15.5, 1.5, 40.5),
	"BridgeSouth": Vector3(30.0, 1.0, 28.5),
	"BankCenter": Vector3(30.0, 1.0, 37.0),
}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var level: Node3D = (load("res://game/level/level.gd") as Script).new() as Node3D
	level.name = "D54Belfry"
	level.set(&"level_id", &"d54_belfry")
	level.set(&"chapter", 4)
	level.set(&"display_name", "Silent Belfry")
	level.set(&"par_time", 300.0)
	level.set(&"next_level_path", "")
	root.add_child(level)
	var hall: GDScript = load(HALL)
	var report: Dictionary = hall.build_hall(level, {
		"map": MAP,
		"gates": false,
		"evac": false,
		"markers": false,
		"heavy": false,
		"armor_core": false,
		"mission_script": "",
		"intro_shot": true,
		"reserve_rects": [CHASM],
	})
	if not bool(report.get("ok", false)):
		_finish(false, report)
		return
	_ensure_bell_mesh()
	_cut_chasm(level)
	_place_rims(level)
	_place_bell_frame(level)
	var nav := level.get_node("Generated/Navigation") as NavigationRegion3D
	nav.bake_navigation_mesh(false)
	report["nav_polygons_m1"] = nav.navigation_mesh.get_polygon_count()
	var belfry := _node(level, "Belfry", level)
	_place_pit(level, belfry)
	_place_bridge(level, belfry)
	_place_lever(level, belfry)
	_place_bell(level, belfry)
	_place_door(level, belfry)
	_place_markers(level)
	var supplies := _node(level, "Supplies", level)
	for s in SUPPLIES:
		var pack := (load(HEALTH) as PackedScene).instantiate() as Node3D
		pack.name = String(s[0])
		pack.position = s[1]
		supplies.add_child(pack)
		pack.owner = level
	_place_lights(level, belfry)
	_place_stager(level)
	var enemies := _node(level, "Enemies", level)
	enemies.add_to_group(&"d54_m1_enemies", true)
	var mission := Node.new()
	mission.name = "Mission"
	level.add_child(mission)
	mission.owner = level
	# Scripts go on after the node is in the tree so their _ready never runs inside the build.
	mission.set_script(load(MISSION))
	hall._fade_lights(level)
	# The tolled bell's warm light reads from the entrance (36 m): its own longer fade.
	var bell_light := level.get_node("Belfry/Bell/BellLight") as OmniLight3D
	bell_light.distance_fade_begin = 40.0
	bell_light.distance_fade_length = 6.0
	var cue_light := level.get_node("Belfry/M1Lights/CueLight") as OmniLight3D
	cue_light.distance_fade_begin = 30.0
	cue_light.distance_fade_length = 5.0
	var packed := PackedScene.new()
	var err := packed.pack(level)
	root.remove_child(level)
	level.free()
	if err != OK:
		_finish(false, {"reason": "pack failed %d" % err})
		return
	err = ResourceSaver.save(packed, SCENE)
	report["scene"] = SCENE
	_finish(err == OK and int(report.get("nav_polygons_m1", 0)) > 0, report)


# ---------- Chasm ----------

## Remove the nave floor tiles over the chasm, the row-8 pews standing in it, the candle pools,
## pier washes and candle clusters of the removed row-7 piers, and split the carpet at the rims.
static func _cut_chasm(level: Node3D) -> void:
	var floors := level.get_node("Generated/Navigation/Floors")
	for row in [7, 8]:
		for col in range(6, 14):
			var tile := floors.get_node_or_null("Floor_%d_%d" % [col, row])
			if tile != null:
				floors.remove_child(tile)
				tile.free()
	var props := level.get_node("Generated/Navigation/Props")
	for pew_name in ["Pew_0", "Pew_1"]:
		var pew := props.get_node_or_null(pew_name)
		if pew != null:
			props.remove_child(pew)
			pew.free()
	var lights := level.get_node_or_null("V2Lights")
	if lights != null:
		for light_name in ["Candle_0", "Candle_1", "PierWash_0", "PierWash_1"]:
			var light := lights.get_node_or_null(light_name)
			if light != null:
				lights.remove_child(light)
				light.free()
	var carpet := props.get_node_or_null("Carpet") as MeshInstance3D
	if carpet != null:
		# Original runner: 2.6 x 30 m centred at z 28.5 (13.5 .. 43.5). Keep 27 .. 43.5 here and add
		# the north piece 13.5 .. 21 (the bridge deck is iron, no runner).
		var south := BoxMesh.new()
		south.size = Vector3(2.6, 0.02, 16.5)
		carpet.mesh = south
		carpet.position = Vector3(30.0, 0.012, 35.25)
		var north := MeshInstance3D.new()
		north.name = "CarpetNorth"
		var box := BoxMesh.new()
		box.size = Vector3(2.6, 0.02, 7.5)
		north.mesh = box
		north.material_override = load(MAT_CARPET)
		north.position = Vector3(30.0, 0.012, 17.25)
		_add(props, north, level)
		north.add_to_group(&"scene_ground", true)


## Parapets on both rims (in the navigation region so the bake keeps agents off the edge), with a
## 3 m gap on the carpet axis where the bridge lands, and the iron railing of the lever balcony.
static func _place_rims(level: Node3D) -> void:
	var props := level.get_node("Generated/Navigation/Props")
	var rims := _node(props, "Rims", level)
	var gap_l := BRIDGE_X - BRIDGE_W * 0.5
	var gap_r := BRIDGE_X + BRIDGE_W * 0.5
	for side in [["North", CHASM.position.y - 0.2], ["South", CHASM.end.y + 0.2]]:
		var z: float = side[1]
		_static_box(rims, "Parapet%sL" % side[0], Vector3((CHASM.position.x + gap_l) * 0.5, PARAPET_H * 0.5, z),
				Vector3(gap_l - CHASM.position.x, PARAPET_H, 0.4), MAT_TRIM, level, &"scene_surface")
		_static_box(rims, "Parapet%sR" % side[0], Vector3((gap_r + CHASM.end.x) * 0.5, PARAPET_H * 0.5, z),
				Vector3(CHASM.end.x - gap_r, PARAPET_H, 0.4), MAT_TRIM, level, &"scene_surface")
		# Bridge abutment posts either side of the gap.
		for x in [gap_l - 0.3, gap_r + 0.3]:
			_static_box(rims, "Abutment%s_%d" % [side[0], int(x * 10.0)], Vector3(x, 0.8, z),
					Vector3(0.6, 1.6, 0.6), MAT_TRIM, level, &"")
	# Lever balcony (col 5 row 8, x 15-18, z 24-27) railing over the chasm end.
	_static_box(rims, "BalconyRail", Vector3(17.85, 0.55, 25.5), Vector3(0.18, 1.1, 3.0), MAT_IRON, level, &"")
	for z in [24.1, 25.5, 26.9]:
		_static_box(rims, "BalconyPost_%d" % int(z * 10.0), Vector3(17.85, 0.6, z), Vector3(0.22, 1.2, 0.22),
				MAT_CRIMSON, level, &"")


## Pit: floor 4 m down, walls on all four sides below the hall floor, rubble of the broken span.
## Outside the navigation region (agents never path into it).
static func _place_pit(level: Node3D, parent: Node3D) -> void:
	var pit := _node(parent, "Pit", level)
	var cx := CHASM.get_center().x
	var cz := CHASM.get_center().y
	_static_box(pit, "PitFloor", Vector3(cx, -PIT_DEPTH - 0.2, cz), Vector3(CHASM.size.x + 0.8, 0.4, CHASM.size.y + 0.8),
			MAT_ROCK, level, &"scene_ground")
	var h := PIT_DEPTH + 0.1
	_static_box(pit, "PitWallN", Vector3(cx, -h * 0.5, CHASM.position.y - 0.2), Vector3(CHASM.size.x + 0.8, h, 0.4),
			MAT_ASHLAR, level, &"scene_surface")
	_static_box(pit, "PitWallS", Vector3(cx, -h * 0.5, CHASM.end.y + 0.2), Vector3(CHASM.size.x + 0.8, h, 0.4),
			MAT_ASHLAR, level, &"scene_surface")
	_static_box(pit, "PitWallW", Vector3(CHASM.position.x - 0.2, -h * 0.5, cz), Vector3(0.4, h, CHASM.size.y),
			MAT_ASHLAR, level, &"scene_surface")
	_static_box(pit, "PitWallE", Vector3(CHASM.end.x + 0.2, -h * 0.5, cz), Vector3(0.4, h, CHASM.size.y),
			MAT_ASHLAR, level, &"scene_surface")
	# Rubble of the fallen stone span (static, low, on the pit floor).
	var rubble: Array = [
		[Vector3(26.0, -3.7, 23.0), Vector3(1.6, 0.6, 1.1), Vector3(0, 20, 8)],
		[Vector3(33.8, -3.65, 25.2), Vector3(1.3, 0.7, 1.4), Vector3(10, -35, 0)],
		[Vector3(21.5, -3.75, 25.8), Vector3(1.0, 0.5, 0.9), Vector3(0, 50, -6)],
		[Vector3(38.5, -3.7, 22.4), Vector3(1.4, 0.6, 1.0), Vector3(-8, 15, 0)],
	]
	for i in rubble.size():
		var r: Array = rubble[i]
		var box := _static_box(pit, "Rubble_%d" % i, r[0], r[1], MAT_TRIM, level, &"")
		box.rotation_degrees = r[2]


## Iron lift bridge: AnimatableBody3D + D54Mover. Closed = sunk BRIDGE_SINK m and tilted (broken
## span lying in the pit); open = level with the rims in the parapet gap. A NavigationLink3D on the
## axis joins the two navigation islands; the mission enables it when the bridge lands.
static func _place_bridge(level: Node3D, parent: Node3D) -> void:
	var bridge := AnimatableBody3D.new()
	bridge.name = "Bridge"
	bridge.collision_layer = 1
	bridge.collision_mask = 0
	bridge.position = Vector3(BRIDGE_X, -BRIDGE_SINK, CHASM.get_center().y)
	bridge.rotation_degrees = BRIDGE_TILT
	bridge.set_script(load(MOVER))
	bridge.set(&"open_offset", Vector3(0.0, BRIDGE_SINK, 0.0))
	bridge.set(&"open_rotation_degrees", -BRIDGE_TILT)
	_add(parent, bridge, level)
	var length := CHASM.size.y
	_body_box(bridge, "Deck", Vector3(0, -0.22, 0), Vector3(BRIDGE_W, 0.44, length), MAT_IRON, level)
	for side in [-1.0, 1.0]:
		var x: float = side * (BRIDGE_W * 0.5 - 0.12)
		_body_box(bridge, "Curb%s" % ("L" if side < 0.0 else "R"), Vector3(x, 0.45, 0),
				Vector3(0.24, 0.9, length), MAT_CRIMSON, level)
	# Cross girders under the deck (visual).
	for i in 4:
		var z := -length * 0.5 + 0.75 + float(i) * (length - 1.5) / 3.0
		var girder := _mesh_box(bridge, "Girder_%d" % i, Vector3(0, -0.6, z), Vector3(BRIDGE_W + 0.2, 0.36, 0.3), MAT_CRIMSON, level)
		girder.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var link := NavigationLink3D.new()
	link.name = "BridgeLink"
	link.position = Vector3(BRIDGE_X, 0.0, CHASM.get_center().y)
	link.start_position = Vector3(0, 0, CHASM.size.y * 0.5 + 1.4)
	link.end_position = Vector3(0, 0, -CHASM.size.y * 0.5 - 1.4)
	link.bidirectional = true
	link.enabled = false
	_add(parent, link, level)
	# Chain barriers across the parapet gap on both rims while the bridge is down (nobody walks
	# into the pit by accident); the mission removes them when the bridge lands.
	for side in [["North", CHASM.position.y - 0.2], ["South", CHASM.end.y + 0.2]]:
		var chain := _static_box(parent, "GapChain%s" % side[0], Vector3(BRIDGE_X, 0.55, float(side[1])),
				Vector3(BRIDGE_W, 1.1, 0.12), MAT_CRIMSON, level, &"")
		chain.add_to_group(&"d54_gap_chain", true)


## Bridge-gate lever on the gallery balcony, facing the player who looks east over the railing at
## the bridge.
static func _place_lever(level: Node3D, parent: Node3D) -> void:
	var lever := (load(LEVER) as PackedScene).instantiate() as Node3D
	lever.name = "BridgeLever"
	lever.transform = Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(16.9, 0.0, 25.5))
	lever.set(&"prompt_key", "d54.m1.prompt.bridge_lever")
	lever.set(&"prompt_default", "拉下桥闸")
	lever.set(&"locked_prompt_key", "d54.m1.prompt.lever_locked")
	lever.set(&"locked_prompt_default", "Clear the gallery xenos first")
	parent.add_child(lever)
	lever.owner = level


## Bell frame posts and beam on the dais behind the relay (static, inside the navigation bake).
static func _place_bell_frame(level: Node3D) -> void:
	var props := level.get_node("Generated/Navigation/Props")
	var frame := _node(props, "BellFrame", level)
	for x in [26.9, 33.1]:
		_static_box(frame, "Post_%d" % int(x), Vector3(x, 2.65, BELL_Z), Vector3(0.42, 5.2, 0.42), MAT_WOOD, level, &"")
		_static_box(frame, "Foot_%d" % int(x), Vector3(x, 0.2, BELL_Z), Vector3(0.8, 0.4, 0.8), MAT_TRIM, level, &"")
		var brace := _mesh_box(frame, "Brace_%d" % int(x), Vector3(x + (0.7 if x < 30.0 else -0.7), 4.55, BELL_Z),
				Vector3(0.2, 1.4, 0.24), MAT_WOOD, level)
		brace.rotation_degrees = Vector3(0, 0, -40.0 if x < 30.0 else 40.0)
	_mesh_box(frame, "Beam", Vector3(30.0, 5.08, BELL_Z), Vector3(6.9, 0.42, 0.46), MAT_WOOD, level)
	_mesh_box(frame, "BeamStrap", Vector3(30.0, 5.08, BELL_Z), Vector3(1.6, 0.46, 0.5), MAT_IRON, level)


## The bell: dark bronze lathe mesh hanging from a headstock under the frame beam. `Swing` is the
## pivot the bell script rocks; `BellLight` and `Toll` are lit / played on the toll.
static func _place_bell(level: Node3D, parent: Node3D) -> void:
	var bell := Node3D.new()
	bell.name = "Bell"
	bell.position = Vector3(30.0, BELL_PIVOT_Y, BELL_Z)
	_add(parent, bell, level)
	var swing := _node(bell, "Swing", level)
	_mesh_box(swing, "Headstock", Vector3(0, 0.0, 0), Vector3(1.5, 0.3, 0.42), MAT_WOOD, level)
	var body := MeshInstance3D.new()
	body.name = "BellBody"
	body.mesh = load(BELL_MESH)
	body.material_override = load(BELL_MAT)
	body.position = Vector3(0, -0.15, 0)
	_add(swing, body, level)
	var clapper_rod := _mesh_box(swing, "ClapperRod", Vector3(0, -0.95, 0), Vector3(0.06, 1.1, 0.06), MAT_IRON, level)
	clapper_rod.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var ball := MeshInstance3D.new()
	ball.name = "ClapperBall"
	var sphere := SphereMesh.new()
	sphere.radius = 0.14
	sphere.height = 0.28
	ball.mesh = sphere
	ball.material_override = load(MAT_IRON)
	ball.position = Vector3(0, -1.5, 0)
	_add(swing, ball, level)
	var light := OmniLight3D.new()
	light.name = "BellLight"
	light.light_color = Color(1.0, 0.7, 0.35)
	light.light_energy = 0.0
	light.omni_range = 8.0
	light.position = Vector3(0, -2.2, 1.2)
	light.visible = false
	_add(bell, light, level)
	var toll := AudioStreamPlayer3D.new()
	toll.name = "Toll"
	toll.stream = load(BELL_SOUND)
	toll.bus = &"SFX"
	toll.unit_size = 14.0
	toll.max_distance = 90.0
	toll.volume_db = 2.0
	toll.position = Vector3(0, -0.9, 0)
	_add(bell, toll, level)
	bell.set_script(load(BELL_SCRIPT))
	bell.set(&"bronze", load(BELL_MAT))


## Bell-tower back door in the old evac alcove mouth: stone jambs fill the 6 m alcove to a 3 m
## doorway; the iron leaf (AnimatableBody3D + D54Mover) rises 3.3 m; trigger in the alcove.
static func _place_door(level: Node3D, parent: Node3D) -> void:
	var door := Node3D.new()
	door.name = "BackDoor"
	door.position = DOOR_POS
	_add(parent, door, level)
	for side in [-1.0, 1.0]:
		var x: float = side * 2.25
		_static_box(door, "Jamb%s" % ("L" if side < 0.0 else "R"), Vector3(x, 1.8, -0.1), Vector3(1.5, 3.6, 0.5),
				MAT_ASHLAR, level, &"scene_surface")
		_static_box(door, "Pillar%s" % ("L" if side < 0.0 else "R"), Vector3(side * 1.6, 1.75, 0.12), Vector3(0.3, 3.5, 0.3),
				MAT_TRIM, level, &"")
	_mesh_box(door, "Lintel", Vector3(0, 3.5, 0.0), Vector3(3.6, 0.3, 0.6), MAT_TRIM, level)
	var leaf := AnimatableBody3D.new()
	leaf.name = "Leaf"
	leaf.collision_layer = 1
	leaf.collision_mask = 0
	leaf.set_script(load(MOVER))
	leaf.set(&"open_offset", Vector3(0.0, 3.25, 0.0))
	_add(door, leaf, level)
	_body_box(leaf, "Plate", Vector3(0, 1.62, 0), Vector3(3.0, 3.24, 0.22), MAT_IRON, level)
	for i in 3:
		_mesh_box(leaf, "Band_%d" % i, Vector3(0, 0.5 + float(i) * 1.1, 0.13), Vector3(3.0, 0.16, 0.05), MAT_CRIMSON, level)
	var strip := MeshInstance3D.new()
	strip.name = "Strip"
	var strip_box := BoxMesh.new()
	strip_box.size = Vector3(2.8, 0.08, 0.04)
	strip.mesh = strip_box
	var strip_mat := StandardMaterial3D.new()
	strip_mat.resource_local_to_scene = true
	strip_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	strip_mat.albedo_color = Color(1.0, 0.15, 0.08)
	strip_mat.emission_enabled = true
	strip_mat.emission = Color(1.0, 0.15, 0.08)
	strip_mat.emission_energy_multiplier = 2.0
	strip.material_override = strip_mat
	strip.position = Vector3(0, 3.3, 0.33)
	_add(door, strip, level)
	var lamp := OmniLight3D.new()
	lamp.name = "Lamp"
	lamp.light_color = Color(1.0, 0.15, 0.08)
	lamp.light_energy = 1.2
	lamp.omni_range = 4.0
	lamp.position = Vector3(0, 3.0, 0.9)
	_add(door, lamp, level)
	var trigger := Area3D.new()
	trigger.name = "Trigger"
	_add(door, trigger, level)
	var shape := CollisionShape3D.new()
	shape.name = "Shape"
	var box := BoxShape3D.new()
	box.size = Vector3(2.6, 2.0, 1.6)
	shape.shape = box
	shape.position = Vector3(0, 1.0, -1.4)
	_add(trigger, shape, level)
	door.set_script(load(DOOR_SCRIPT))


static func _place_markers(level: Node3D) -> void:
	var spawns := _node(level, "Spawns", level)
	for group_name in SPAWNS:
		var holder := _node(spawns, String(group_name), level)
		var points: Array = SPAWNS[group_name]
		for i in points.size():
			var m := Marker3D.new()
			m.name = "%s_%d" % [group_name, i]
			m.position = points[i]
			_add(holder, m, level)
	var cps := _node(level, "Checkpoints", level)
	for cp_name in CHECKPOINTS:
		var m := Marker3D.new()
		m.name = String(cp_name)
		m.position = CHECKPOINTS[cp_name]
		_add(cps, m, level)
	var way := _node(level, "Waypoints", level)
	for w_name in WAYPOINTS:
		var m := Marker3D.new()
		m.name = String(w_name)
		m.position = WAYPOINTS[w_name]
		_add(way, m, level)


## M1 lights: a dim ember glow in the pit (depth read from the rim) and a cold wash on the lever
## balcony. All fade by distance (32-light rule, AGENTS.md).
static func _place_lights(level: Node3D, parent: Node3D) -> void:
	var lights := _node(parent, "M1Lights", level)
	for x in [23.0, 37.0]:
		var glow := OmniLight3D.new()
		glow.name = "PitGlow_%d" % int(x)
		glow.light_color = Color(1.0, 0.38, 0.16)
		glow.light_energy = 1.4
		glow.omni_range = 7.0
		glow.position = Vector3(x, -3.0, CHASM.get_center().y)
		glow.distance_fade_enabled = true
		glow.distance_fade_begin = 16.0
		glow.distance_fade_length = 4.0
		_add(lights, glow, level)
	var balcony := OmniLight3D.new()
	balcony.name = "BalconyWash"
	balcony.light_color = Color(0.6, 0.72, 1.0)
	balcony.light_energy = 1.2
	balcony.omni_range = 5.0
	balcony.position = Vector3(16.0, 2.9, 25.5)
	balcony.distance_fade_enabled = true
	balcony.distance_fade_begin = 12.0
	balcony.distance_fade_length = 3.0
	_add(lights, balcony, level)
	# Wave direction cue: the mission moves it to the entry and flashes it 1.1 s before a wave.
	var cue := OmniLight3D.new()
	cue.name = "CueLight"
	cue.light_color = Color(1.0, 0.3, 0.15)
	cue.light_energy = 0.0
	cue.omni_range = 7.0
	cue.visible = false
	_add(lights, cue, level)


## Heavy set pieces revealed one per frame after entry (AGENTS.md cold-first-frame rule).
static func _place_stager(level: Node3D) -> void:
	var stager := Node.new()
	stager.name = "LoadStager"
	stager.set_script(load(STAGER))
	var stages: Array[NodePath] = [
		NodePath("Belfry/Bell"), NodePath("Belfry/Bridge"), NodePath("Belfry/BackDoor"),
		NodePath("Belfry/BridgeLever"), NodePath("Arsenal"), NodePath("Arena"),
	]
	stager.set(&"stages", stages)
	level.add_child(stager)
	stager.owner = level


# ---------- Bell mesh ----------

## Lathe a church-bell profile (crown, waist, sound bow, lip, hollow inside) once into a mesh
## resource. Front faces clockwise (Godot), normals generated smooth.
static func _ensure_bell_mesh() -> void:
	if ResourceLoader.exists(BELL_MESH):
		return
	var profile: Array[Vector2] = [
		Vector2(0.0, 0.0), Vector2(0.28, 0.0), Vector2(0.4, -0.06), Vector2(0.47, -0.24),
		Vector2(0.5, -0.52), Vector2(0.55, -0.82), Vector2(0.66, -1.08), Vector2(0.82, -1.32),
		Vector2(0.95, -1.48), Vector2(0.99, -1.58), Vector2(0.9, -1.6), Vector2(0.8, -1.46),
		Vector2(0.63, -1.2), Vector2(0.51, -0.92), Vector2(0.45, -0.56), Vector2(0.41, -0.26),
		Vector2(0.3, -0.13), Vector2(0.0, -0.13),
	]
	var segments := 28
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in profile.size() - 1:
		for s in segments:
			var a0 := TAU * float(s) / float(segments)
			var a1 := TAU * float(s + 1) / float(segments)
			var p00 := _lathe(profile[i], a0)
			var p01 := _lathe(profile[i], a1)
			var p10 := _lathe(profile[i + 1], a0)
			var p11 := _lathe(profile[i + 1], a1)
			for p in [p00, p10, p01, p01, p10, p11]:
				st.set_uv(Vector2(0.0, 0.0))
				st.add_vertex(p)
	st.index()
	st.generate_normals()
	var mesh := st.commit()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(BELL_MESH.get_base_dir()))
	ResourceSaver.save(mesh, BELL_MESH)


static func _lathe(p: Vector2, a: float) -> Vector3:
	return Vector3(p.x * cos(a), p.y, p.x * sin(a))


# ---------- Helpers ----------

static func _node(parent: Node, node_name: String, owner_node: Node) -> Node3D:
	var n := Node3D.new()
	n.name = node_name
	parent.add_child(n)
	n.owner = owner_node
	return n


static func _add(parent: Node, node: Node, owner_node: Node) -> Node:
	parent.add_child(node)
	node.owner = owner_node
	return node


static func _mesh_box(parent: Node, node_name: String, pos: Vector3, size: Vector3, mat: String, owner_node: Node) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var box := BoxMesh.new()
	box.size = size
	mi.mesh = box
	mi.material_override = load(mat)
	mi.position = pos
	_add(parent, mi, owner_node)
	return mi


## Static layer-1 box with a mesh child; `group` tags the mesh for the surface gate.
static func _static_box(parent: Node, node_name: String, pos: Vector3, size: Vector3, mat: String, owner_node: Node, group: StringName) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = node_name
	body.collision_layer = 1
	body.collision_mask = 0
	body.position = pos
	_add(parent, body, owner_node)
	var shape := CollisionShape3D.new()
	shape.name = "Shape"
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	_add(body, shape, owner_node)
	var mi := _mesh_box(body, "Mesh", Vector3.ZERO, size, mat, owner_node)
	if group != &"":
		mi.add_to_group(group, true)
	return body


## Box mesh + collision shape directly under a moving body.
static func _body_box(body: Node, node_name: String, pos: Vector3, size: Vector3, mat: String, owner_node: Node) -> void:
	var mi := _mesh_box(body, node_name, pos, size, mat, owner_node)
	mi.name = node_name
	var shape := CollisionShape3D.new()
	shape.name = "%sShape" % node_name
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	shape.position = pos
	_add(body, shape, owner_node)


func _finish(ok: bool, data: Dictionary) -> void:
	var out := OS.get_environment("CHECK_OUT")
	if not out.is_empty():
		var f := FileAccess.open(out.path_join("result.json"), FileAccess.WRITE)
		if f != null:
			f.store_string(JSON.stringify({"ok": ok, "data": data}))
			f.close()
	print("D54_M1_BUILD_RESULT ok=%s nav=%s" % [str(ok), str(data.get("nav_polygons_m1", 0))])
	quit(0 if ok else 1)
