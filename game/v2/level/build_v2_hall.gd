extends SceneTree
## Generate the V2 marine hall (res://game/v2/level/V2Hall.tscn) from game/v2/level/v2_hall.txt.
##   engine-cli check run --project <game> --script <game>/game/v2/level/build_v2_hall.gd --headless
## Uses the classic LevelBuilder for walls/floor/ceiling/lights/navigation with the V2 monastery
## modules (game/v2/level/modules: wet flagstone, ribbed vault, blind Gothic arcade, chandeliers),
## dresses chosen wall faces with stained-glass windows and two relay racks behind the dais, then
## places the V2 gameplay nodes: relay, two siege gates, evac door, mission controller, spawn
## markers, pews, candles and window light. The whole scene is rebuilt on each run; edit this
## script (not the .tscn) for layout changes. Module meshes come from modules/build_v2_meshes.gd.
## A --script entry compiles before autoloads exist: game scripts that use autoloads are loaded at
## run time with load(), never referenced by class name here.
##
## D54-HALL (docs/execution/D54-HALL.md): the hall body is built by the static
## `build_hall(level, options)` so another build script (D54-M1 build_d54_m1.gd) can call it:
##   var hall: GDScript = load("res://game/v2/level/build_v2_hall.gd")
##   var report: Dictionary = hall.build_hall(level, {"relay": false, "reserve_rects": [...]})
## The level must already be inside the SceneTree (navigation bakes parse the live tree). The main
## hall cells (HALL_RECT) get the raised storey HALL_STOREY = 1.5 x 3.6 m: taller wall bays (5.4 m
## blind arcade / stained glass), vaults and hall chandeliers lifted, header bands over the low
## openings (side corridors, evac alcove, entrance vestibule, relay racks). LevelBuilder.STOREY
## (classic levels) is untouched; the side corridors, alcove and
## vestibule keep 3.6 m.

const SCENE := "res://game/v2/level/V2Hall.tscn"
const MAP := "res://game/v2/level/v2_hall.txt"
const THEME := "res://game/v2/level/v2_theme.tres"
const CELL := 3.0
const PEW := "res://game/v2/level/modules/V2Pew.tscn"
const WINDOW := "res://game/v2/level/modules/V2WallWindowTall.tscn"
const WALL_TALL := "res://game/v2/level/modules/V2WallBlindTall.tscn"
const WALL_UPPER := "res://game/v2/level/modules/V2WallUpper.tscn"
const VAULT := "res://game/v2/level/modules/V2Vault.tscn"
const RACK := "res://assets/models/ENV-C2-WALL-RACK/ENV-C2-WALL-RACK.tscn"
## D54-HALL: LevelBuilder storey (3.6 m) and the raised main-hall storey (1.5 x).
const BASE_STOREY := 3.6
const HALL_STOREY := 5.4
## Map cells of the main hall (cols 6-13, rows 2-14) that get HALL_STOREY.
const HALL_RECT := Rect2i(6, 2, 8, 13)
## build_hall() options (merge your overrides; unknown keys are ignored):
##   map / theme: map text and ChapterTheme paths; hall_rect: raised cells; storey: hall storey;
##   environment: add the WorldEnvironment; pews / candles / relay / gates / evac / markers /
##   arsenal / heavy / armor_core / arena_props / lighting: place that group;
##   mission_script: Mission node script ("" = no Mission node); intro_shot: add IntroShot;
##   reserve_rects: Array of world XZ Rect2 (x, z, w, d) kept free of pews, candles, pads,
##   barrels and cover (e.g. the M1 broken-bridge area).
const DEFAULT_OPTIONS: Dictionary = {
	"map": MAP,
	"theme": THEME,
	"hall_rect": HALL_RECT,
	"storey": HALL_STOREY,
	"environment": true,
	"pews": true,
	"candles": true,
	"relay": true,
	"gates": true,
	"evac": true,
	"markers": true,
	"arsenal": true,
	"heavy": true,
	"armor_core": true,
	"arena_props": true,
	"lighting": true,
	"mission_script": "res://game/v2/mission/v2_mission.gd",
	"intro_shot": true,
	"reserve_rects": [],
}
## D54-HALL height reference: one-sided wash on the nave face of each pier, high on the shaft, so
## the eye reads the pier height from the carpet (aisle side stays dark). [x, y, z]
const PIER_WASH: Array = [
	Vector3(24.7, 4.3, 22.5), Vector3(35.3, 4.3, 22.5),
	Vector3(24.7, 4.3, 28.5), Vector3(35.3, 4.3, 28.5),
	Vector3(24.7, 4.3, 34.5), Vector3(35.3, 4.3, 34.5),
]
## Pew x on the left aisle (mirrored on the right). Pews stand in the open rows 8/10/12, between
## the piers, so the 3 m pier lanes (outer wall x 18 to pier face x 21) stay clear.
const PEW_X := 18.55
const CANDLES := "res://game/v2/level/modules/V2CandleCluster.tscn"
const CANDELABRUM := "res://game/v2/level/modules/V2Candelabrum.tscn"
const DAIS_MAT := "res://assets/v2_hall/materials/v2_dais_stone.tres"
const CARPET_MAT := "res://assets/v2_hall/materials/v2_carpet.tres"
## Outer-wall rows that get stained glass (both long walls); rows 8/10/12 show through the arcade.
const WINDOW_ROWS: Array[int] = [3, 8, 10, 12]
## North-wall faces behind the relay that keep the relay-station rack panels.
const RACK_FACES: Array[String] = ["Wall_7_1_1_2", "Wall_12_1_1_2"]
## D-39 weapon pickup pads (docs/design_v2.md §14), "deeper is stronger": entrance (pistol, AK,
## pump shotgun, axe) -> nave beside the piers (revolver, double barrel, chainsaw, chaingun) ->
## beside the relay dais and at the side-corridor mouths (plasma, rail, rocket, grenade).
## Pads are walk-through triggers (no static collision) placed after the navigation bake, off the
## carpet, the pier faces and candles, the flank aisles (x 18-21 / 39-42 on rows 7-12) and outside
## the relay's 6 m hold circle.
const ARSENAL_PADS: Array = [
	["glock17", "res://game/level/WeaponPickupGlock.tscn", Vector3(25.5, 0, 40.5)],
	["axe", "res://game/level/WeaponPickupAxe.tscn", Vector3(34.5, 0, 40.5)],
	["ak74n", "res://game/level/WeaponPickupRifle.tscn", Vector3(22.5, 0, 38.0)],
	["mp133", "res://game/level/WeaponPickupShotgun.tscn", Vector3(37.5, 0, 38.0)],
	["revolver", "res://game/level/WeaponPickupRevolver.tscn", Vector3(25.8, 0, 31.5)],
	["dbs", "res://game/level/WeaponPickupDbs.tscn", Vector3(34.2, 0, 31.5)],
	["chainsaw", "res://game/level/WeaponPickupChainsaw.tscn", Vector3(25.8, 0, 25.5)],
	["chaingun", "res://game/level/WeaponPickupChaingun.tscn", Vector3(34.2, 0, 25.5)],
	["plasma", "res://game/level/WeaponPickupPlasma.tscn", Vector3(22.5, 0, 12.0)],
	["rail", "res://game/level/WeaponPickupRail.tscn", Vector3(37.5, 0, 12.0)],
	["rocket", "res://game/level/WeaponPickupRocket.tscn", Vector3(22.5, 0, 18.5)],
	["grenade", "res://game/level/WeaponPickupGrenade.tscn", Vector3(37.5, 0, 18.5)],
]
## D44-PERF3: gl_compatibility draws at most 32 positional lights per view and silently drops the
## rest, so every level-owned light fades out by distance (D40-LIGHT/D40-M4 pattern). Candle pools
## go first (10 m), the corridor wash and stained glass next, and the ChapterGlow chandelier key
## lights last (16 m) so the hall keeps its landmark read from across the nave.
const FADE_CANDLE: Array = [10.0, 3.0]
const FADE_CORRIDOR: Array = [12.0, 3.0]
const FADE_WINDOW: Array = [14.0, 3.0]
const FADE_LAMP: Array = [16.0, 4.0]
## Instanced sub-scene lights (evac door, siege gates, relay) are overridden as editable-instance
## overrides so the shared prop scenes keep their own defaults.
const FADE_PROP: Array = [12.0, 3.0]
## D43-HEAVY: GameStudio WPN-SQ-MINIGUN (already rigged/textured) becomes the V2 heavy minigun.
## The pickup pad hides in the left side aisle until the mission reaches the second gate wave or
## the elite debuts (D43-HEAVY.md); the gate script is embedded in V2Hall.tscn so this card owns
## no new runtime .gd file. The pad reuses the existing walk-through WeaponPickup scene.
const HEAVY_TRES := "res://game/v2/weapons/heavy_minigun.tres"
const HEAVY_MINIGUN := "res://assets/models/WPN-SQ-MINIGUN/WPN-SQ-MINIGUN.tscn"
const HEAVY_PICKUP := "res://game/level/WeaponPickupChaingun.tscn"
const HEAVY_POS := Vector3(19.6, 0.0, 22.5)
## D47-ARMOR: combat-milestone armour core cache in the left side corridor, just past GateLeft.
## Reuses the existing GameStudio PICK-WEAPON-PAD and PICK-TREASURE model (no new texture/model).
## The embedded runtime script reveals it on the second wave or the first elite death, then a
## walk-through grants Mk.II exactly once and records the stage as unlocked for this run.
const ARMOR_CORE_POS := Vector3(14.2, 0.0, 17.0)
const ARMOR_CORE_PAD := "res://assets/models/PICK-WEAPON-PAD/PICK-WEAPON-PAD.tscn"
const ARMOR_CORE_MODEL := "res://assets/models/PICK-TREASURE/PICK-TREASURE.tscn"
## D51-BARREL: the hall's explosive prop is now the GameStudio-catalog red industrial fuel drum
## (PROP-D51-BARREL, Poly Haven Barrel_01, 1K PBR) wrapped in Barrel.tscn. It inherits the existing
## power_box.gd rules unchanged: 30 hp, 4 m radius, 120 enemy / 35 player damage,
## CombatEvents.explosion -> EffectsDirector blast and AudioDirector cue, groups damageable/kickable.
const EXPLOSIVE := "res://assets/models/PROP-D51-BARREL/Barrel.tscn"
## D49-ARENA: existing C4 concrete/hazard low wall as cover (3.0 x 1.22 x 0.9 m, static layer
## 1 collision). It is added to Props before the second nav bake, so the bake routes around it.
const COVER := "res://assets/models/PROP-C4-BARRICADE/PROP-C4-BARRICADE.tscn"
## Three explosive props per side, at the siege-gate mouths, the two side aisles and before the
## dais. Spots stay >= 2.2 m from every pickup pad, > 4 m from the gates, > 6 m from
## Relay/Evac and off the flank markers. [name, position, yaw]
## D54-HALL: *_1 moved from mid-lane (x 20.2, lane 1.87 m) to the outer wall (lane 2.2 m) and
## stays off the pier faces, so sliding around a pier is never stopped by a drum; *_0 moved
## 0.3 m in / 0.9 m south so the corridor-to-aisle turn keeps >= 2.1 m.
const BARREL_SPOTS: Array = [
	["BarrelLeft_0", Vector3(20.5, 0, 19.8), -PI * 0.5],
	["BarrelLeft_1", Vector3(18.45, 0, 29.3), -PI * 0.5],
	["BarrelLeft_2", Vector3(25.0, 0, 14.3), 0.0],
	["BarrelRight_0", Vector3(39.5, 0, 19.8), PI * 0.5],
	["BarrelRight_1", Vector3(41.55, 0, 29.3), PI * 0.5],
	["BarrelRight_2", Vector3(35.0, 0, 14.3), 0.0],
]
## Staggered low walls: two on the nave flanks open a centre lane and two side lanes, one gives
## cover on the entrance approach. 1.22 m tall (below the camera) and 3 m long, clear of the
## side aisles so the flank route and the centre route stay walkable. The approach cover sits
## 3.4 m right of the centre line so the x=30 corridor stays clear for the elite charge fixture
## (v2_elite_check) and for the player's spawn-to-relay route.
const COVER_SPOTS: Array = [
	["CoverLeft", Vector3(23.2, 0, 29.4), 0.0],
	["CoverRight", Vector3(36.8, 0, 29.4), 0.0],
	["CoverApproach", Vector3(33.4, 0, 36.2), 0.0],
]
const ARMOR_CORE_SOURCE := """
extends Area3D
## D-47 combat-milestone armour core, embedded in V2Hall.tscn by build_v2_hall.gd.
## Opens on the first elite death, grants Mk.II once (3 m auto-absorb, 6 s fallback so the
## ability point is never missed), and records `mission.core_granted` for the victory path.
## No class names / autoload globals at parse time: a --script build has no autoloads.

@export var armor_tier: int = 2
@export var absorb_radius: float = 3.0
@export var fallback_seconds: float = 6.0
@export var poll_interval: float = 0.2

var revealed: bool = false
var collected: bool = false
var _poll_left: float = 0.0
var _fallback_left: float = -1.0
var _tier_table: Resource
var _player: Node


func _ready() -> void:
	add_to_group(&"d47_armor_core")
	visible = false
	monitoring = false
	body_entered.connect(_on_body_entered)
	set_physics_process(true)


func _physics_process(delta: float) -> void:
	if collected:
		return
	if not revealed:
		_poll_left -= delta
		if _poll_left > 0.0:
			return
		_poll_left = poll_interval
		if can_reveal():
			reveal()
		return
	if _player == null or not is_instance_valid(_player):
		_player = get_tree().get_first_node_in_group(&"player")
	if _player != null and _player.has_method(&"apply_armor_tier"):
		if _player.global_position.distance_to(global_position) <= absorb_radius:
			collect(_player)
			return
	_fallback_left -= delta
	if _fallback_left <= 0.0 and _player != null:
		collect(_player)


## True after the first heavy xeno dies (D-47 design §3); M1 records that milestone.
func can_reveal() -> bool:
	var mission: Node = get_tree().get_first_node_in_group(&"v2_mission")
	if mission == null:
		return false
	var death: Dictionary = mission.get("elite_first_death")
	return not death.is_empty()


func reveal() -> void:
	revealed = true
	_fallback_left = fallback_seconds
	visible = true
	set_deferred(&"monitoring", true)


func _on_body_entered(body: Node) -> void:
	collect(body)


## Apply Mk.II exactly once. Returns true on the collecting call (checks).
func collect(body: Node) -> bool:
	if collected or not revealed or body == null:
		return false
	if not body.has_method(&"apply_armor_tier"):
		return false
	if not bool(body.get("alive")):
		return false
	collected = true
	monitoring = false
	visible = false
	if _tier_table == null:
		_tier_table = load("res://game/v2/campaign/armor_tiers.tres")
	body.call(&"apply_armor_tier", armor_tier, _tier_table)
	_mark_unlocked()
	var mission: Node = get_tree().get_first_node_in_group(&"v2_mission")
	if mission != null:
		mission.set("core_granted", true)
	var bus: Node = get_node_or_null("/root/CombatEvents")
	if bus != null:
		bus.emit_signal(&"pickup_collected", StringName("armor_core"), 1)
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		gs.call(&"notify", &"v2.d47.mk2_core", "Mk.II armour core online", {})
	# D48-AUDIO: Mk.II confirmation. The bus event above already reaches V2FeelDirector in the
	# current scene; this direct call covers a freshly rebuilt scene and is deduped there.
	var feel: Node = get_tree().get_first_node_in_group(&"v2_feel")
	if feel != null and feel.has_method(&"play_armor_core"):
		feel.call(&"play_armor_core", global_position)
	return true


## Completion must not hand Mk.II again: record the stage as already unlocked in this run.
## In-memory only; the mission-complete path writes the save.
func _mark_unlocked() -> void:
	var tree := get_tree()
	if tree == null or tree.current_scene == null:
		return
	var root: Node = tree.current_scene.get_node_or_null("GameRoot")
	if root == null:
		return
	var settings: Object = root.get("settings") as Object
	if settings != null and settings.has_method(&"unlock_armor_tier"):
		settings.call(&"unlock_armor_tier", armor_tier, false)
"""
## Runtime side of the heavy drop: reveal after wave 2 / the elite, append the WeaponData to the
## player's catalog (WeaponPickup only hands out ids it can find), and apply the heavy movement
## penalty while the minigun is held. Embedded as a built-in script (no new runtime file).
## It reaches autoloads through /root because a --script entry has no autoload globals at parse.
const HEAVY_GATE_SOURCE := """
extends Node3D
## D43-HEAVY runtime gate, embedded in V2Hall.tscn by build_v2_hall.gd.

@export var weapon_tres_path: String = "res://game/v2/weapons/heavy_minigun.tres"
@export var reveal_wave_index: int = 2
@export var reveal_on_elite: bool = true
@export var move_speed_scale: float = 0.72
@export var poll_interval: float = 0.2

var revealed: bool = false
var pickup: Area3D
var _player: Node
var _weapons: Node
var _balance: Resource
var _base_walk: float = 0.0
var _base_sprint: float = 0.0
var _scaling: bool = false
var _poll_left: float = 0.0


func _ready() -> void:
	add_to_group(&"d43_heavy_gate")
	pickup = get_node_or_null("Pickup") as Area3D
	if pickup != null:
		pickup.visible = false
		pickup.monitoring = false
	_resolve_player()
	set_physics_process(true)


func _physics_process(delta: float) -> void:
	if _player == null or not is_instance_valid(_player):
		_resolve_player()
	if not revealed:
		_poll_left -= delta
		if _poll_left > 0.0:
			return
		_poll_left = poll_interval
		if can_reveal():
			reveal()
		return
	_update_move_scale()


## True once the mission is in the defence and either the second gate wave has spawned or the
## heavy xeno has debuted. M1 owns the wave clock; this only reads it.
func can_reveal() -> bool:
	var mission := get_tree().get_first_node_in_group(&"v2_mission")
	if mission == null:
		return false
	if String(mission.get("phase")) != "defend":
		return false
	var wave: int = int(mission.get("_wave_index"))
	if wave >= reveal_wave_index:
		return true
	if reveal_on_elite:
		var debut: Dictionary = mission.get("elite_debut")
		if not debut.is_empty():
			return true
	return false


## Reveal the pad and make the weapon knowable to WeaponSystem.give_weapon().
func reveal() -> void:
	if revealed:
		return
	revealed = true
	_register_catalog()
	if pickup != null and is_instance_valid(pickup):
		pickup.set(&"weapon_id", &"heavy_minigun")
		pickup.visible = true
		pickup.set_deferred(&"monitoring", true)
	var gs := get_node_or_null("/root/GameState")
	if gs != null:
		gs.call(&"notify", &"v2.heavy_ready", "Heavy gear delivered to the left gallery", {})


func _register_catalog() -> void:
	if _weapons == null or not is_instance_valid(_weapons):
		_resolve_player()
	if _weapons == null:
		return
	var data: Resource = load(weapon_tres_path)
	if data == null:
		push_warning("D43 heavy: cannot load %s" % weapon_tres_path)
		return
	var catalog: Array = _weapons.get("catalog")
	for entry in catalog:
		if entry != null and String(entry.get("id")) == "heavy_minigun":
			return
	catalog.append(data)


func _resolve_player() -> void:
	_player = get_tree().get_first_node_in_group(&"player") if is_inside_tree() else null
	if _player == null:
		return
	_weapons = _player.get("weapons")
	_balance = _player.get("balance")


## Heavy movement penalty: a level-side rule, applied to this player's own Balance copy and
## restored when another weapon is drawn or the level leaves. Aim slowdown already comes from
## WeaponData.aim_time / aim_look_multiplier, so no player code changes.
func _update_move_scale() -> void:
	if _weapons == null or not is_instance_valid(_weapons):
		_resolve_player()
		if _weapons == null:
			return
	var held: Resource = _weapons.get("current")
	var heavy: bool = held != null and String(held.get("id")) == "heavy_minigun"
	if heavy:
		_style_heavy_view()
	if heavy and not _scaling:
		_begin_scale()
	elif not heavy and _scaling:
		_end_scale()


## WPN-SQ-MINIGUN is a squad world prop (it has no Grip node), so its raw view-model transform sits
## in the camera. Fit the instantiated model in the hands without touching the read-only asset:
## scale it down, turn the barrels forward and push it clear of the camera. Presentation only; the
## weapon data and damage are unchanged.
func _style_heavy_view() -> void:
	var vm: Node = _player.get("view_model") if _player != null else null
	if vm == null:
		return
	var model: Node3D = vm.get("weapon_model") as Node3D
	if model == null or model.has_meta(&"d43_heavy_fit"):
		return
	model.set_meta(&"d43_heavy_fit", true)
	model.position = Vector3(0.28, -0.22, -0.8)
	model.rotation = Vector3(0.0, PI, 0.0)
	model.scale = Vector3.ONE * 0.3
	# The scene's Muzzle marker is already at the barrel end (local -Z); keep it.


func _begin_scale() -> void:
	var balance: Resource = _player.get("balance") as Resource if _player != null else null
	if balance == null:
		return
	_balance = balance.duplicate()
	_base_walk = float(_balance.get("walk_speed"))
	_base_sprint = float(_balance.get("sprint_speed"))
	_balance.set("walk_speed", _base_walk * move_speed_scale)
	_balance.set("sprint_speed", _base_sprint * move_speed_scale)
	_player.set("balance", _balance)
	_scaling = true


func _end_scale() -> void:
	if not _scaling:
		return
	_scaling = false
	if _balance == null:
		return
	_balance.set("walk_speed", _base_walk)
	_balance.set("sprint_speed", _base_sprint)


func _exit_tree() -> void:
	_end_scale()
"""


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var level: Node3D = (load("res://game/level/level.gd") as Script).new() as Node3D
	level.name = "V2Hall"
	level.set(&"level_id", &"v2_hall")
	level.set(&"chapter", 4)
	level.set(&"display_name", "Monastery Relay")
	level.set(&"par_time", 300.0)
	level.set(&"next_level_path", "")
	root.add_child(level)
	var report := build_hall(level, {})
	if not bool(report.get("ok", false)):
		root.remove_child(level)
		level.free()
		_finish(false, report)
		return
	var packed := PackedScene.new()
	var err := packed.pack(level)
	root.remove_child(level)
	level.free()
	if err != OK:
		_finish(false, {"reason": "pack failed %d" % err})
		return
	err = ResourceSaver.save(packed, SCENE)
	report["scene"] = SCENE
	_finish(err == OK and int(report.get("nav_polygons", 0)) > 0, report)


## Build the V2 monastery hall body into `level` (a GameLevel already in the SceneTree, owner of
## every generated node). `options` overrides DEFAULT_OPTIONS (see there). Returns the report:
## ok, LevelBuilder counts, nav_polygons, nav_polygons_base, hall_storey, raised counts and
## arena counts. V2Hall.tscn is `_run()` = build_hall(level, {}) + pack.
static func build_hall(level: Node3D, options: Dictionary) -> Dictionary:
	var opt := DEFAULT_OPTIONS.duplicate()
	opt.merge(options, true)
	var theme: Resource = load(String(opt["theme"]))
	level.set(&"chapter_theme", theme)
	if bool(opt["environment"]):
		_add_environment(level, theme)
	var reserve: Array = opt["reserve_rects"]
	# Static set pieces first so the navigation bake sees their collision.
	var props := _node(level, "Props", level)
	if bool(opt["pews"]):
		_place_pews(props, level)
	_place_dais(props, level)
	if bool(opt["relay"]):
		# Relay console on the dais, front (+Z) toward the player; baked into navigation.
		_instance(props, "res://game/v2/level/Relay.tscn", "Relay", Vector3(30.0, 0.06, 10.0), 0.0, level)
	var builder: Object = load("res://game/level/level_builder.gd").new()
	if not builder.parse(FileAccess.get_file_as_string(String(opt["map"]))):
		return {"ok": false, "reason": "map empty"}
	# LevelBuilder.build() frees an old Generated child; props live outside it. It bakes the nav
	# mesh from static colliders on layer 1 under its own region, so pillars/pews are re-parented
	# into the region after the bake call below.
	builder.build(level, theme.get("modules"))
	_dress_walls(level)
	var raised := _raise_hall(level, builder, opt["hall_rect"], float(opt["storey"]))
	_move_props_into_nav(level)
	var nav_base := (level.get_node("Generated/Navigation") as NavigationRegion3D).navigation_mesh.get_polygon_count()
	if bool(opt["arena_props"]):
		_place_arena_props(level, reserve)
	_apply_lamps(level, theme)
	_place_gameplay(level, opt)
	if bool(opt["arsenal"]):
		_place_arsenal(level, reserve)
	if bool(opt["heavy"]):
		_place_heavy(level)
	if bool(opt["armor_core"]):
		_place_armor_core(level)
	if bool(opt["candles"]):
		_place_candles(level, reserve)
	if bool(opt["lighting"]):
		_place_lighting(level)
	_fade_lights(level)
	var nav := level.get_node("Generated/Navigation") as NavigationRegion3D
	var report: Dictionary = (builder.get("report") as Dictionary).duplicate()
	report["ok"] = true
	report["nav_polygons_base"] = int(report.get("nav_polygons", 0))
	report["nav_polygons_props"] = nav_base
	report["nav_polygons"] = nav.navigation_mesh.get_polygon_count()
	report["hall_storey"] = float(opt["storey"])
	report.merge(raised)
	report["arena_barrels"] = BARREL_SPOTS.size() if bool(opt["arena_props"]) else 0
	report["arena_cover"] = COVER_SPOTS.size() if bool(opt["arena_props"]) else 0
	return report


static func _reserved(pos: Vector3, reserve: Array, margin: float = 0.0) -> bool:
	for r in reserve:
		var rect: Rect2 = r
		if rect.grow(margin).has_point(Vector2(pos.x, pos.z)):
			return true
	return false


# ---------- D54-HALL raised storey ----------

static func _in_rect(rect: Rect2i, col: int, row: int) -> bool:
	return rect.has_point(Vector2i(col, row))


## Lift the main hall (cells in `rect`) from BASE_STOREY to `storey`:
## - hall vault bays and hall chandeliers move up by the difference (same meshes, not scaled);
## - every wall face toward a hall cell becomes a tall bay (blind arcade, or tall stained glass
##   where _dress_walls put a window); faces it cannot swap (relay racks) get a header band;
## - openings from the hall into low cells (side corridors, evac alcove, vestibule) get a header
##   band on the hall side so the raised vault never shows a gap above the 3.6 m storey;
## Pier tops need no cap: the tall pier faces hide the space above them from the floor.
## Wall stone uses world-triplanar ashlar, so the taller bays keep the original course density.
static func _raise_hall(level: Node3D, builder: Object, rect: Rect2i, storey: float) -> Dictionary:
	var lift := storey - BASE_STOREY
	var counts := {"raised_vaults": 0, "raised_lamps": 0, "tall_walls": 0, "header_bands": 0}
	if lift <= 0.001:
		return counts
	var gen := level.get_node("Generated")
	for ceil in gen.get_node("Ceilings").get_children():
		var c: Vector2i = _cell_of(ceil as Node3D)
		if _in_rect(rect, c.x, c.y):
			(ceil as Node3D).position.y += lift
			counts.raised_vaults += 1
	for lamp in gen.get_node("Lights").get_children():
		var c: Vector2i = _cell_of(lamp as Node3D)
		if _in_rect(rect, c.x, c.y):
			(lamp as Node3D).position.y += lift
			counts.raised_lamps += 1
	var walls := gen.get_node("Navigation/Walls")
	var dirs: Array[Vector2i] = [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]
	for face in walls.get_children():
		var parts := String(face.name).split("_")
		if parts.size() != 5 or parts[0] != "Wall":
			continue
		var col := int(parts[1])
		var row := int(parts[2])
		var dir := Vector2i(int(parts[3]) - 1, int(parts[4]) - 1)
		var open := Vector2i(col, row) + dir
		if not _in_rect(rect, open.x, open.y):
			continue
		var node := face as Node3D
		var src := node.scene_file_path
		var tall := ""
		if src.ends_with("V2WallBlind.tscn"):
			tall = WALL_TALL
		elif src.ends_with("V2WallWindow.tscn") or src.ends_with("V2WallWindowTall.tscn"):
			tall = WINDOW
		if not tall.is_empty():
			if src != tall:
				_swap_face(walls, node, tall, level)
			counts.tall_walls += 1
		else:
			_header(walls, "%s_Upper" % String(face.name), node.transform, level)
			counts.header_bands += 1
	# Openings from hall cells into low open cells: header band on the shared edge, facing the hall.
	var bands := _node(gen, "HallBands", level)
	for row in range(rect.position.y, rect.end.y):
		for col in range(rect.position.x, rect.end.x):
			if bool(builder.call(&"is_solid", col, row)):
				continue
			for dir in dirs:
				var n := Vector2i(col, row) + dir
				if _in_rect(rect, n.x, n.y) or bool(builder.call(&"is_solid", n.x, n.y)):
					continue
				# Face front (-Z local) must look back into the hall cell: facing direction -dir.
				var edge := center(col, row) + Vector3(dir.x, 0, dir.y) * CELL * 0.5
				var yaw: float = load("res://game/level/level_builder.gd").yaw_facing(-dir)
				_header(bands, "Band_%d_%d_%d_%d" % [col, row, dir.x + 1, dir.y + 1], Transform3D(Basis(Vector3.UP, yaw), edge), level)
				counts.header_bands += 1
	return counts


static func _cell_of(node: Node3D) -> Vector2i:
	return Vector2i(floori(node.position.x / CELL), floori(node.position.z / CELL))


static func _swap_face(walls: Node, old: Node3D, path: String, level: Node3D) -> Node3D:
	var xform := old.transform
	var index := old.get_index()
	var face_name := String(old.name)
	walls.remove_child(old)
	old.free()
	var node := (load(path) as PackedScene).instantiate() as Node3D
	node.name = face_name
	node.transform = xform
	walls.add_child(node)
	walls.move_child(node, index)
	node.owner = level
	return node


## Header band (V2WallUpper, 3 x 1.8 m) from BASE_STOREY up to the hall storey on a face edge.
static func _header(parent: Node, node_name: String, face: Transform3D, level: Node3D) -> void:
	var xform := face
	xform.origin.y = BASE_STOREY
	var band := (load(WALL_UPPER) as PackedScene).instantiate() as Node3D
	band.name = node_name
	band.transform = xform
	parent.add_child(band)
	band.owner = level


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


static func _instance(parent: Node, path: String, node_name: String, pos: Vector3, yaw: float, owner_node: Node) -> Node3D:
	var node := (load(path) as PackedScene).instantiate() as Node3D
	node.name = node_name
	node.transform = Transform3D(Basis(Vector3.UP, yaw), pos)
	parent.add_child(node)
	node.owner = owner_node
	return node


static func center(col: int, row: int) -> Vector3:
	return Vector3(col * CELL + CELL * 0.5, 0.0, row * CELL + CELL * 0.5)


# ---------- Static set pieces ----------

## Wooden pews against the outer walls of the side aisles (low cover; target B has pews on the
## right). Turned along Z so 2 m of each 3 m aisle stays a walkable flank lane.
## V2Pew keeps the original 0.7 x 0.9 x 2.2 m collision box; its backrest faces the wall.
static func _place_pews(parent: Node, owner_node: Node) -> void:
	var index := 0
	for row in [8, 10, 12]:
		for x in [PEW_X, 60.0 - PEW_X]:
			_instance(parent, PEW, "Pew_%d" % index, Vector3(x, 0, row * CELL + 1.5), 0.0 if x < 30.0 else PI, owner_node)
			index += 1


## Raised relay dais at the north end of the nave (visual only: 0.3 m, walkable without a step).
## Dais = worn altar flagstone (scene_surface), carpet = crimson runner (scene_ground).
static func _place_dais(parent: Node, owner_node: Node) -> void:
	var dais := MeshInstance3D.new()
	dais.name = "Dais"
	var box := BoxMesh.new()
	box.size = Vector3(10.0, 0.06, 6.0)
	dais.mesh = box
	dais.material_override = load(DAIS_MAT)
	dais.position = Vector3(30.0, 0.03, 10.5)
	_add(parent, dais, owner_node)
	dais.add_to_group(&"scene_surface", true)
	var carpet := MeshInstance3D.new()
	carpet.name = "Carpet"
	var carpet_box := BoxMesh.new()
	carpet_box.size = Vector3(2.6, 0.02, 30.0)
	carpet.mesh = carpet_box
	carpet.material_override = load(CARPET_MAT)
	carpet.position = Vector3(30.0, 0.012, 28.5)
	_add(parent, carpet, owner_node)
	carpet.add_to_group(&"scene_ground", true)


## Swap chosen generated wall faces for stained-glass windows and relay racks. Same 3 x 3.6 x 0.6
## collision box as the blind wall module, so the navigation bake is unchanged.
static func _dress_walls(level: Node3D) -> void:
	var walls := level.get_node("Generated/Navigation/Walls")
	var swaps := {}
	for row in WINDOW_ROWS:
		swaps["Wall_5_%d_2_1" % row] = WINDOW
		swaps["Wall_14_%d_0_1" % row] = WINDOW
	for face in RACK_FACES:
		swaps[face] = RACK
	for face_name in swaps:
		var old := walls.get_node_or_null(NodePath(face_name)) as Node3D
		if old == null:
			push_warning("V2 hall: wall face %s not found" % face_name)
			continue
		var xform := old.transform
		var index := old.get_index()
		walls.remove_child(old)
		old.free()
		var node := (load(swaps[face_name]) as PackedScene).instantiate() as Node3D
		node.name = face_name
		node.transform = xform
		walls.add_child(node)
		walls.move_child(node, index)
		node.owner = level


static func _move_props_into_nav(level: Node3D) -> void:
	# The builder baked navigation from colliders under Generated/Navigation only; rebake with the
	# props included so swarms path around pillars and pews.
	var region := level.get_node("Generated/Navigation") as NavigationRegion3D
	var props := level.get_node("Props")
	level.remove_child(props)
	region.add_child(props)
	_reown(props, level)
	region.bake_navigation_mesh(false)


static func _reown(node: Node, owner_node: Node) -> void:
	node.owner = owner_node
	# Instanced sub-scenes (relay) own their children; re-owning them would duplicate the nodes.
	if not node.scene_file_path.is_empty():
		return
	for child in node.get_children():
		_reown(child, owner_node)


# ---------- Gameplay nodes ----------

static func _place_gameplay(level: Node3D, opt: Dictionary) -> void:
	if bool(opt["gates"]):
		# Siege gates across the side corridors (row 5: z 15..18), facing the hall.
		_instance(level, "res://game/v2/level/SiegeGate.tscn", "GateLeft", Vector3(16.5, 0, 16.5), -PI * 0.5, level)
		_instance(level, "res://game/v2/level/SiegeGate.tscn", "GateRight", Vector3(43.5, 0, 16.5), PI * 0.5, level)
	if bool(opt["evac"]):
		# Evac door across the alcove mouth (row 1 -> row 2 edge at z = 6), facing south.
		_instance(level, "res://game/v2/level/EvacDoor.tscn", "Evac", Vector3(30.0, 0, 6.15), 0.0, level)
	var enemies := Node3D.new()
	enemies.name = "Enemies"
	_add(level, enemies, level)
	if bool(opt["markers"]):
		_marker(level, "OpeningPack", Vector3(30.0, 0, 21.0))
		# Flankers run down the side aisles past the pillars, then turn in on the relay from behind.
		_marker(level, "FlankLeft", Vector3(19.8, 0, 25.5))
		_marker(level, "FlankRight", Vector3(40.2, 0, 25.5))
	var script_path := String(opt["mission_script"])
	if not script_path.is_empty():
		var mission := Node.new()
		mission.name = "Mission"
		mission.set_script(load(script_path))
		_add(level, mission, level)
	if bool(opt["intro_shot"]):
		# Intro shot at the player spawn (cell 9,14 centre), facing north like the spawn.
		_instance(level, "res://game/v2/mission/IntroShot.tscn", "IntroShot", center(9, 14), 0.0, level)


static func _marker(level: Node3D, node_name: String, pos: Vector3) -> void:
	var m := Marker3D.new()
	m.name = node_name
	m.position = pos
	_add(level, m, level)


## D-39: the twelve v0.1.1 weapons on pickup pads (ARSENAL_PADS). Outside the navigation region,
## so the bake above is unchanged; each pad's -Z faces the nave centre line (x 30).
static func _place_arsenal(level: Node3D, reserve: Array = []) -> void:
	var holder := _node(level, "Arsenal", level)
	for pad in ARSENAL_PADS:
		var pos: Vector3 = pad[2]
		if _reserved(pos, reserve, 0.6):
			continue
		var yaw := atan2(pos.x - 30.0, 0.0)
		_instance(holder, String(pad[1]), "Pickup_%s" % String(pad[0]), pos, yaw, level)


## D43-HEAVY: one hidden heavy-minigun pad in the left side aisle (mid hall, off the carpet and
## the D-39 pads). The embedded gate reveals it after the second wave / elite and appends the
## WeaponData to the player catalog; the pad is the existing walk-through WeaponPickup scene.
static func _place_heavy(level: Node3D) -> void:
	var holder := _node(level, "HeavyWeapon", level)
	holder.position = HEAVY_POS
	var gate := Node3D.new()
	gate.name = "HeavyGate"
	var gate_script := GDScript.new()
	gate_script.source_code = HEAVY_GATE_SOURCE
	var err := gate_script.reload()
	if err != OK:
		push_error("D43 heavy: embedded gate script failed to compile (%d)" % err)
	gate.set_script(gate_script)
	gate.set(&"weapon_tres_path", HEAVY_TRES)
	gate.set(&"reveal_wave_index", 2)
	gate.set(&"reveal_on_elite", false)
	gate.set(&"move_speed_scale", 0.72)
	_add(holder, gate, level)
	var pickup := (load(HEAVY_PICKUP) as PackedScene).instantiate() as Node3D
	pickup.name = "Pickup"
	pickup.set(&"weapon_id", &"heavy_minigun")
	pickup.set(&"weapon_scene", load(HEAVY_MINIGUN))
	pickup.set(&"display_scale", 1.1)
	pickup.visible = false
	pickup.set(&"monitoring", false)
	_add(gate, pickup, level)


## D47-ARMOR: walk-through armour core in the left side corridor, just past the left siege gate.
## Reuses the existing pad and treasure pickup scenes; the embedded gate reveals it after the
## second wave or the first elite death and applies Mk.II once on contact.
static func _place_armor_core(level: Node3D) -> void:
	var holder := _node(level, "ArmorCore", level)
	holder.position = ARMOR_CORE_POS
	var core := Area3D.new()
	core.name = "Cache"
	core.collision_layer = 16
	core.collision_mask = 2
	var core_script := GDScript.new()
	core_script.source_code = ARMOR_CORE_SOURCE
	var err := core_script.reload()
	if err != OK:
		push_error("D47 armor: embedded core script failed to compile (%d)" % err)
	core.set_script(core_script)
	core.set(&"armor_tier", 2)
	# Parent first: _add() assigns owners, which needs the parent already under the level.
	_add(holder, core, level)
	var shape := CollisionShape3D.new()
	shape.name = "Shape"
	var cylinder := CylinderShape3D.new()
	cylinder.height = 1.8
	cylinder.radius = 0.9
	shape.shape = cylinder
	shape.position = Vector3(0.0, 0.9, 0.0)
	_add(core, shape, level)
	var pad := (load(ARMOR_CORE_PAD) as PackedScene).instantiate() as Node3D
	pad.name = "Pad"
	_add(core, pad, level)
	var model := (load(ARMOR_CORE_MODEL) as PackedScene).instantiate() as Node3D
	model.name = "Core"
	model.position = Vector3(0.0, 0.75, 0.0)
	model.scale = Vector3.ONE * 1.3
	_add(core, model, level)


## D49-ARENA: arena props for M1. Cover goes into Props (inside the NavigationRegion3D) and the
## mesh is rebaked so swarms and the player route around it; the explosive props live under
## Arena/Barrels outside the navigation region, so a blast cannot leave a stale navmesh hole and
## destroying one never changes the baked navigation. Barrel.tscn inherits the existing
## power_box.gd script for the gun/kick trigger, enemy-only-plus-existing-player blast rule,
## FX and audio; only the visual model changed from the power cabinet to the red drum.
static func _place_arena_props(level: Node3D, reserve: Array = []) -> void:
	var nav := level.get_node("Generated/Navigation") as NavigationRegion3D
	var props := nav.get_node("Props") as Node3D
	for spot in COVER_SPOTS:
		if _reserved(spot[1], reserve, 1.6):
			continue
		_instance(props, COVER, String(spot[0]), spot[1], float(spot[2]), level)
	nav.bake_navigation_mesh(false)
	var arena := _node(level, "Arena", level)
	var barrels := _node(arena, "Barrels", level)
	for spot in BARREL_SPOTS:
		if _reserved(spot[1], reserve, 0.5):
			continue
		var barrel := _instance(barrels, EXPLOSIVE, String(spot[0]), spot[1], float(spot[2]), level)
		barrel.set_meta(&"d49_barrel", true)
	print("V2_HALL_ARENA barrels=%d cover=%d nav_polygons=%d" % [
		BARREL_SPOTS.size(), COVER_SPOTS.size(), nav.navigation_mesh.get_polygon_count()])


# ---------- Lighting ----------

## Floor candle clusters at the nave faces of the six piers, two candelabra flanking the relay.
## Decorative only (no collision, outside the navigation bake).
static func _place_candles(level: Node3D, reserve: Array = []) -> void:
	var decor := _node(level, "Decor", level)
	var index := 0
	for row in [7, 9, 11]:
		for x in [24.4, 35.6]:
			var spot := Vector3(x, 0, row * CELL + 1.5)
			if not _reserved(spot, reserve, 0.3):
				_instance(decor, CANDLES, "Candles_%d" % index, spot, float(index) * 1.3, level)
			index += 1
	_instance(decor, CANDELABRUM, "CandelabrumL", Vector3(26.3, 0.06, 9.3), 0.0, level)
	_instance(decor, CANDELABRUM, "CandelabrumR", Vector3(33.7, 0.06, 9.3), 0.0, level)


static func _place_lighting(level: Node3D) -> void:
	var lights := _node(level, "V2Lights", level)
	# Cold moonlight through the (implied) clerestory: one shadowed directional light.
	var moon := DirectionalLight3D.new()
	moon.name = "Moon"
	moon.light_color = Color(0.55, 0.68, 1.0)
	moon.light_energy = 0.35
	moon.shadow_enabled = true
	moon.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	moon.directional_shadow_max_distance = 40.0
	moon.rotation_degrees = Vector3(-55.0, -35.0, 0.0)
	_add(lights, moon, level)
	# Warm candle pools at the pier bases (one per floor cluster) and red emergency light at the gates.
	var index := 0
	for row in [7, 9, 11]:
		for x in [24.6, 35.4]:
			var omni := OmniLight3D.new()
			omni.name = "Candle_%d" % index
			omni.light_color = Color(1.0, 0.55, 0.22)
			omni.light_energy = 1.6
			omni.omni_range = 5.5
			omni.omni_attenuation = 1.4
			omni.position = Vector3(x, 0.9, row * CELL + 1.5)
			_add(lights, omni, level)
			index += 1
	for x in [12.0, 48.0]:
		var red := OmniLight3D.new()
		red.name = "CorridorRed_%d" % int(x)
		red.light_color = Color(1.0, 0.25, 0.15)
		red.light_energy = 1.4
		red.omni_range = 8.0
		red.position = Vector3(x, 2.6, 16.5)
		_add(lights, red, level)
	# Cold moonlight through the stained glass on the long walls (rows 3 and 10 of WINDOW_ROWS).
	# D54-HALL: the tall windows open from 1.2 to 4.4 m, so the wash sits at the glass centre.
	for z in [10.5, 31.5]:
		for x in [19.0, 41.0]:
			var blue := OmniLight3D.new()
			blue.name = "Window_%d_%d" % [int(x), int(z)]
			blue.light_color = Color(0.32, 0.5, 1.0)
			blue.light_energy = 1.5
			blue.omni_range = 8.0
			blue.position = Vector3(x, 3.4, z)
			_add(lights, blue, level)
	# D54-HALL height reference: cold clerestory wash high on the nave face of each pier, so the
	# shafts read lit on one side (aisle side dark) from the carpet up to the raised vault.
	for i in PIER_WASH.size():
		var wash := OmniLight3D.new()
		wash.name = "PierWash_%d" % i
		wash.light_color = Color(0.62, 0.72, 1.0)
		wash.light_energy = 1.3
		wash.omni_range = 4.6
		wash.omni_attenuation = 1.2
		wash.position = PIER_WASH[i]
		_add(lights, wash, level)


## D44-PERF3 light budget: every positional light owned by the level (including lights inside
## instanced props: chandeliers, evac door, gates, relay, pickups) fades out with distance, so the
## compatibility renderer's 32-light list only holds nearby lights (D40-LIGHT/D40-M4 pattern).
## Lights inside instanced scenes become editable-instance overrides; the shared prop scenes keep
## their own defaults. Directional moonlight is untouched.
static func _fade_lights(level: Node3D) -> void:
	var faded := 0
	for node in level.find_children("*", "Light3D", true, false):
		var light := node as Light3D
		if light is DirectionalLight3D:
			continue
		var chain := light.owner
		while chain != null and chain != level:
			level.set_editable_instance(chain, true)
			chain = chain.owner
		if chain != level:
			continue
		var light_name := String(light.name)
		var fade: Array = FADE_CANDLE
		if light_name.begins_with("ChapterGlow"):
			fade = FADE_LAMP  # chandelier key lights read across the nave
		elif light_name.begins_with("PierWash_"):
			fade = FADE_LAMP  # pier height reference reads from the entrance
		elif light_name.begins_with("Window_"):
			fade = FADE_WINDOW
		elif light_name.begins_with("CorridorRed_"):
			fade = FADE_CORRIDOR
		elif not (light_name.begins_with("Candle_") or light_name == "Glow"):
			fade = FADE_PROP  # instanced prop glow / pickup glow
		light.distance_fade_enabled = true
		light.distance_fade_begin = float(fade[0])
		light.distance_fade_length = float(fade[1])
		faded += 1
	print("V2_HALL_FADED_LIGHTS %d" % faded)


static func _add_environment(level: Node3D, theme: Resource) -> void:
	var world_env := WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = theme.get("background_color")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = theme.get("ambient_color")
	env.ambient_light_energy = float(theme.get("ambient_energy"))
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	env.glow_intensity = float(theme.get("glow_intensity"))
	env.glow_bloom = 0.05
	env.glow_hdr_threshold = float(theme.get("glow_hdr_threshold"))
	env.fog_enabled = true
	env.fog_light_color = Color(0.18, 0.2, 0.28)
	env.fog_density = 0.012
	world_env.environment = env
	level.add_child(world_env)
	world_env.owner = level


## Same lamp handling as build_level_cli.gd: owned chapter glow lights, module glow hidden.
static func _apply_lamps(level: Node, theme: Resource) -> void:
	var lights := level.get_node_or_null("Generated/Lights")
	if lights == null:
		return
	for lamp in lights.get_children():
		var glow := lamp.get_node_or_null("Glow") as OmniLight3D
		var light := OmniLight3D.new()
		light.name = "ChapterGlow"
		light.position = glow.position if glow != null else Vector3(0, -0.45, 0)
		light.light_color = theme.get("lamp_color")
		light.light_energy = float(theme.get("lamp_energy"))
		light.omni_range = float(theme.get("lamp_range"))
		light.omni_attenuation = 1.0
		lamp.add_child(light)
		light.owner = level
		if glow != null:
			level.set_editable_instance(lamp, true)
			glow.visible = false


func _finish(ok: bool, data: Dictionary) -> void:
	var out := OS.get_environment("CHECK_OUT")
	if not out.is_empty():
		var file := FileAccess.open(out.path_join("result.json"), FileAccess.WRITE)
		file.store_string(JSON.stringify({"ok": ok, "data": data}))
		file.close()
	print("V2_HALL_BUILD_RESULT ok=%s data=%s" % [ok, JSON.stringify(data)])
	quit()
