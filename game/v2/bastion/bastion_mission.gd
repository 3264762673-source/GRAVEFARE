class_name BastionMission
extends Node
## M3 "Bastion Gun Line" (docs/design_v2.md §15.4): a linear wall-top push in five segments. Lives as
## the `Mission` child of V2Bastion.tscn and implements the mission contract in docs/plan.md (D-40
## 任务合约扩展): start_mission / objective_info / completed / failed / stats, plus checkpoints.
## The objective is derived from real state on every read (climbed, plaza waves, terminal upload,
## gun set piece, boss, hold clock), so HUD line, world marker and edge arrow follow one authority:
##   climb the wall -> push along the wall walk -> clear the battery plaza (two waves) -> start the
##   data terminal -> hold it for the 45 s upload (durability, destroyed = failed) -> gun fires,
##   the wall is breached -> kill the boss -> hold 60 s -> walk into the green evac ring.
## Checkpoints: (1) on the wall top, (2) before the plaza, (3) before the boss. Restoring one removes
## every enemy and resets that segment's encounters and the terminal (docs/design_v2.md §15.2).
## Elites / boss use XenoBrute(.Boss).tscn when present, else a scaled Xeno with more health.

signal phase_changed(phase: StringName)
signal completed(stats: Dictionary)
signal failed(stats: Dictionary)
signal checkpoint_reached(id: StringName)
signal set_piece_event(event: StringName)

const XENO_SCENE := preload("res://game/v2/enemies/Xeno.tscn")
const RAIDER_SCENE := preload("res://game/v2/bastion/BastionRaider.tscn")
const BLAST_SCENE := preload("res://game/v2/bastion/V2BFarBlast.tscn")
const BRUTE_PATH := "res://game/v2/enemies/XenoBrute.tscn"
const BOSS_PATH := "res://game/v2/enemies/XenoBruteBoss.tscn"
const BLOATER_PATH := "res://game/v2/enemies/XenoBloater.tscn"
const PREWARM_SCRIPT := "res://game/v2/foundry/monster_prewarm.gd"
const PREWARM_PATHS: PackedStringArray = [
	"res://game/v2/enemies/XenoBloater.tscn", "res://game/v2/enemies/XenoBrute.tscn",
	"res://game/v2/enemies/XenoBruteBoss.tscn", "res://game/v2/enemies/XenoBruteCorpse.tscn",
	"res://game/v2/enemies/XenoBruteWarning.tscn",
]
const INTRO_PATH := "res://game/v2/enemies/monster_intro.gd"
const Tuning := preload("res://game/v2/v2_tuning.gd")
## Plaza floor (x/z metres): entering it (past the corridor mouth) starts the plaza fight.
const PLAZA_RECT := Rect2(-6.0, 4.0, 30.0, 35.0)
## Height above which the marine stands on the wall top (the walk is at y 4.8).
const WALL_TOP_Y := 4.0

@export var seed_value: int = 43
## D40-CHAIN: seconds after mission start before the offscreen monster prewarm (after the load
## stager has revealed the level).
@export var prewarm_delay: float = 1.0
@export var alive_cap: int = 30
@export var spawn_stagger: float = 0.3
@export_group("Plaza")
@export var plaza_waves: PackedInt32Array = PackedInt32Array([16, 20])
## Wave 2 starts when this many (or fewer) of wave 1 are left.
@export var plaza_carry: int = 4
## The terminal step opens when wave 2 is fully in and this many (or fewer) plaza xenos are left.
@export var plaza_clear_left: int = 6
@export_group("Terminal")
@export var upload_seconds: float = 45.0
@export var terminal_spawn_interval: float = 1.9
@export_range(0.0, 1.0, 0.05) var raider_share: float = 0.6
@export var terminal_alive_cap: int = 16
@export_group("Set piece")
@export var set_piece_seconds: float = 3.0
@export var boss_health_fallback: float = 600.0
@export var boss_scale_fallback: float = 1.6
@export var elite_health_fallback: float = 150.0
@export var elite_scale_fallback: float = 1.25
@export var boss_escort: int = 6
@export_group("Hold")
@export var hold_seconds: float = 60.0
@export var hold_spawn_interval: float = 1.5
@export_group("Armour")
@export var melee_kill_armor: float = 6.0
@export_group("Bloater")
## D40-ROSTER (design §18.1): the first bloater runs at the marine alone down the wall walk, from
## `bloater_debut_ahead` metres ahead (room to shoot it or dodge), once the first climbers are
## dealt with and the marine is past `bloater_debut_z` (or past `bloater_debut_force_z` anyway);
## bloaters then join the plaza waves and the hold.
@export var bloater_enabled: bool = true
@export var bloater_debut_z: float = 92.0
@export var bloater_debut_force_z: float = 81.0
@export var bloater_debut_ahead: float = 22.0
@export var bloater_debut_min_z: float = 64.0
@export var bloater_debut_x: float = 3.3
## Bloaters added to each plaza wave (index = wave - 1).
@export var plaza_bloaters: PackedInt32Array = PackedInt32Array([1, 2])
## Every Nth hold spawn is a bloater (0 = none).
@export var hold_bloater_every: int = 7

## First appearance records (checks): kind -> {"time", "alive_same_kind", "distance"}.
var monster_debuts: Dictionary = {}
## Bloaters draw from their own stream so the original spawn sequence (positions, names) of every
## other enemy stays exactly as before the roster change.
var _bloater_rng := RandomNumberGenerator.new()

var phase: StringName = &"idle"
var stats: Dictionary = {}
var player: FpsPlayer
var level: Node3D
## Facts the objective is derived from.
var climbed: bool = false
## &"none" -> &"fighting" -> &"cleared".
var plaza_state: StringName = &"none"
var plaza_wave: int = 0
var upload: float = 0.0
var upload_done: bool = false
var terminal_failed: bool = false
## &"none" -> &"firing" -> &"done" (breach open).
var gun_state: StringName = &"none"
## &"none" -> &"fighting" -> &"dead".
var boss_state: StringName = &"none"
var boss: Node3D
## &"none" -> &"running" -> &"done"; &"won" after the evac ring.
var hold_state: StringName = &"none"
var hold_left: float = 0.0
var breach_open: bool = false
var checkpoint_id: StringName = &""

var _rng := RandomNumberGenerator.new()
var _clock: float = 0.0
var _queue: Array[Dictionary] = []
var _fired_waves: Dictionary = {}
var _spawn_timer: float = 0.0
var _spawn_index: int = 0
var _set_piece_t: float = -1.0
var _set_piece_done: Dictionary = {}
var _checkpoint: Dictionary = {}
var _melee_hint_shown: bool = false
var _terminal_elite_sent: bool = false
var _sky: ShaderMaterial

@onready var terminal: BastionTerminal = get_node("../Battery/Terminal") as BastionTerminal
@onready var gun: BastionGun = get_node("../Battery/Gun") as BastionGun
@onready var evac: BastionEvac = get_node("../Battery/Evac") as BastionEvac
@onready var encounters: Node3D = get_node("../Encounters") as Node3D
@onready var wall_top: Node3D = get_node("../Waypoints/WallTop") as Node3D
@onready var plaza_gate: Node3D = get_node("../Waypoints/PlazaGate") as Node3D
@onready var plaza_center: Node3D = get_node("../Waypoints/PlazaCenter") as Node3D
@onready var breach_wall: Node3D = get_node("../Battery/BreachWall") as Node3D
@onready var breach_rubble: Node3D = get_node("../Battery/BreachRubble") as Node3D
@onready var breach_point: Node3D = get_node("../Waypoints/BreachPoint") as Node3D
@onready var city_blasts: Node3D = get_node("../Backdrop/BlastPoints") as Node3D
@onready var screen_flash: ColorRect = get_node("../FlashLayer/Flash") as ColorRect


func _ready() -> void:
	add_to_group(&"v2b_mission")
	# Menus look the running mission up through this group (no IntroShot here: plain scrim).
	add_to_group(&"v2_mission")
	terminal.activated.connect(_on_terminal_activated)
	terminal.destroyed.connect(_on_terminal_destroyed)
	evac.reached.connect(_on_evac_reached)
	CombatEvents.enemy_killed.connect(_on_enemy_killed)
	CombatEvents.player_damaged.connect(_on_player_damaged)
	var env_node := get_parent().get_node_or_null("WorldEnvironment") as WorldEnvironment
	if env_node != null and env_node.environment.sky != null:
		_sky = env_node.environment.sky.sky_material as ShaderMaterial


## Called by the game root once the player is placed (fresh level instance on every entry).
func start_mission(new_player: FpsPlayer) -> void:
	player = new_player
	level = get_parent() as Node3D
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--v2-seed="):
			seed_value = int(arg.trim_prefix("--v2-seed="))
	_rng.seed = seed_value
	_bloater_rng.seed = seed_value + 101
	_clock = 0.0
	stats = {
		"mission_id": &"v2_bastion",
		"time": 0.0,
		"kills": 0,
		"melee_kills": 0,
		"damage_taken": 0.0,
		"armor_gained": 0.0,
		"peak_alive": 0,
		"seed": seed_value,
		"terminal_health": 1.0,
	}
	_set_sky_flash(0.0)
	_set_breach(false)
	# Spread the first draw of the battery and pickups over the first frames (load timing).
	var stager := get_node_or_null("../LoadStager")
	if stager != null:
		stager.call(&"begin")
	# D40-CHAIN: first-use prewarm of the bloater / elite / boss (offscreen, after the load
	# staging), held for the level so the wall-walk debut and the plaza waves do not hitch.
	if get_node_or_null("../RuntimeMonsterPrewarm") == null:
		(load(PREWARM_SCRIPT) as Script).call(&"run_for", level, PREWARM_PATHS, prewarm_delay)
	terminal.reset_terminal()
	gun.reset_gun()
	evac.set_state(&"hidden")
	_set_phase(&"climb")


func _set_phase(next: StringName) -> void:
	phase = next
	phase_changed.emit(next)


# ---------- Objective (read by ObjectiveState) ----------


func objective_info() -> Dictionary:
	var id := current_step()
	match id:
		&"m3_climb":
			return _info(id, GameText.text("v2.m3.obj.climb", "Climb the wall", {}), wall_top)
		&"m3_wall":
			return _info(id, GameText.text("v2.m3.obj.wall", "Push along the wall to the battery plaza", {}), plaza_gate)
		&"m3_plaza":
			var info := _info(
					id,
					GameText.text(
							"v2.m3.obj.plaza",
							"Clear the battery plaza (wave {wave}/{waves} · {count} left)",
							{
								"wave": maxi(plaza_wave, 1),
								"waves": plaza_waves.size(),
								"count": segment_alive(&"plaza"),
							}
					),
					plaza_center
			)
			info["progress"] = _plaza_progress()
			return info
		&"m3_terminal_start":
			return _info(id, GameText.text("v2.m3.obj.terminal_start", "Start the battery data terminal (E)", {}), terminal)
		&"m3_terminal":
			var info := _info(
					id,
					GameText.text(
							"v2.m3.obj.terminal",
							"Hold the terminal (upload {percent}%)",
							{ "percent": int(floor(upload * 100.0)) }
					),
					terminal
			)
			info["progress"] = upload
			info["secondary_progress"] = terminal.health_ratio()
			return info
		&"m3_gun":
			return _info(id, GameText.text("v2.m3.obj.gun", "The battery fires!", {}), gun)
		&"m3_boss":
			var target: Node3D = boss if _boss_alive() else breach_point
			return _info(id, GameText.text("v2.m3.obj.boss", "Defeat the boss that broke in", {}), target)
		&"m3_hold":
			var info := _info(
					id,
					GameText.text(
							"v2.m3.obj.hold",
							"Hold until evac ({time})",
							{ "time": clock_text(hold_left) }
					),
					evac
			)
			info["progress"] = clampf(1.0 - hold_left / maxf(hold_seconds, 0.01), 0.0, 1.0)
			return info
		&"m3_evac":
			return _info(id, GameText.text("v2.m3.obj.evac", "Enter the evac zone", {}), evac)
	return _info(&"done", GameText.text("v2.m3.obj.done", "Mission complete", {}), null)


func _info(id: StringName, text: String, target: Node3D) -> Dictionary:
	return { "id": id, "text": text, "target": target, "progress": -1.0 }


static func clock_text(seconds: float) -> String:
	var s := maxi(0, int(ceil(seconds)))
	return "%02d:%02d" % [s / 60, s % 60]


## Current step id, derived from real state (no stored step index).
func current_step() -> StringName:
	if hold_state == &"won":
		return &"done"
	if hold_state == &"done":
		return &"m3_evac"
	if hold_state == &"running":
		return &"m3_hold"
	if gun_state == &"done":
		return &"m3_boss"
	if gun_state == &"firing":
		return &"m3_gun"
	if terminal.started:
		return &"m3_terminal"
	if plaza_state == &"cleared":
		return &"m3_terminal_start"
	if plaza_state == &"fighting":
		return &"m3_plaza"
	if climbed:
		return &"m3_wall"
	return &"m3_climb"


## Ordered step ids (checks iterate them).
func step_ids() -> Array[StringName]:
	return [
		&"m3_climb",
		&"m3_wall",
		&"m3_plaza",
		&"m3_terminal_start",
		&"m3_terminal",
		&"m3_gun",
		&"m3_boss",
		&"m3_hold",
		&"m3_evac",
		&"done",
	]


func _plaza_progress() -> float:
	var total := 0
	for n in plaza_waves:
		total += n
	var killed := int(stats.get("plaza_kills", 0))
	return clampf(float(killed) / maxf(float(total - plaza_clear_left), 1.0), 0.0, 1.0)


# ---------- Flow ----------


func _physics_process(delta: float) -> void:
	if player == null or phase == &"idle" or phase == &"done" or phase == &"failed":
		return
	if not player.alive:
		return
	_clock += delta
	stats["time"] = _clock
	stats["peak_alive"] = maxi(int(stats["peak_alive"]), alive_count())
	var pos := player.global_position
	var flat := Vector2(pos.x, pos.z)
	if not climbed and pos.y >= WALL_TOP_Y + 0.4 and pos.z < 104.5:
		climbed = true
		_save_checkpoint(&"m3_wall_top", "Checkpoints/CP1")
		_set_phase(&"wall")
	if climbed and plaza_state == &"none":
		_check_corridor_waves(pos)
		if PLAZA_RECT.has_point(flat) and pos.y >= WALL_TOP_Y:
			_save_checkpoint(&"m3_plaza", "Checkpoints/CP2")
			_start_plaza()
	if plaza_state == &"fighting":
		_update_plaza()
	if terminal.started and not upload_done:
		_update_terminal(delta)
	if gun_state == &"firing":
		_update_set_piece(delta)
	if hold_state == &"running":
		_update_hold(delta)
	_run_queue()


# ---------- Segment 1: wall walk ----------


func _check_corridor_waves(pos: Vector3) -> void:
	var wall_quiet := _fired_waves.has("WaveA") and segment_alive(&"wall") == 0 and _queued(&"wall") == 0
	if bloater_enabled and not _fired_waves.has("BloaterDebut") \
			and ((pos.z <= bloater_debut_z and wall_quiet) or pos.z <= bloater_debut_force_z):
		_fired_waves["BloaterDebut"] = true
		var at := Vector3(bloater_debut_x, WALL_TOP_Y + 0.9, maxf(pos.z - bloater_debut_ahead, bloater_debut_min_z))
		var same := _alive_of(&"bloater")
		_spawn_enemy(at, &"bloater", &"wall")
		if not monster_debuts.has(&"bloater"):
			monster_debuts[&"bloater"] = {
				"time": _clock,
				"alive_same_kind": same,
				"distance": at.distance_to(pos),
			}
	for marker in level.call(&"members", &"v2b_wave"):
		var key := String(marker.name)
		if _fired_waves.has(key):
			continue
		if pos.z > float(marker.get_meta(&"trigger_z", 0.0)):
			continue
		_fired_waves[key] = true
		var count := int(marker.get_meta(&"count", 4))
		var spread := float(marker.get_meta(&"spread", 4.0))
		var base := (marker as Node3D).global_position
		for i in count:
			var offset := Vector3(0.0, 0.0, _rng.randf_range(-spread, spread))
			_queue_spawn(base + offset, &"xeno", &"wall", float(i) * spawn_stagger)
		if bool(marker.get_meta(&"elite", false)):
			_queue_spawn(base, &"elite", &"wall", float(count) * spawn_stagger)
		if key == "WaveA":
			GameState.notify(&"v2.m3.climbers", "They're climbing over the wall!", {})


# ---------- Segment 2: battery plaza ----------


func _start_plaza() -> void:
	plaza_state = &"fighting"
	plaza_wave = 0
	stats["plaza_kills"] = 0
	GameState.notify(&"v2.m3.plaza", "They're coming over both walls! Clear the plaza", {})
	_set_phase(&"plaza")
	_queue_plaza_wave()


func _queue_plaza_wave() -> void:
	plaza_wave += 1
	var points := _points(&"v2b_plaza_spawn")
	var count: int = plaza_waves[plaza_wave - 1]
	for i in count:
		var p := points[(i + plaza_wave * 3) % points.size()]
		_queue_spawn(p, &"xeno", &"plaza", spawn_stagger * float(i))
	_queue_spawn(points[plaza_wave % points.size()], &"elite", &"plaza", 1.0)
	var bloaters: int = plaza_bloaters[plaza_wave - 1] if bloater_enabled and plaza_wave - 1 < plaza_bloaters.size() else 0
	for i in bloaters:
		_queue_spawn(points[(plaza_wave * 5 + i * 2) % points.size()], &"bloater", &"plaza", 2.0 + 1.5 * float(i))
	if plaza_wave > 1:
		GameState.notify(&"v2.m3.wave", "Wave {wave}!", { "wave": plaza_wave })


func _update_plaza() -> void:
	if _queued(&"plaza") > 0:
		return
	var left := segment_alive(&"plaza")
	if plaza_wave < plaza_waves.size():
		if left <= plaza_carry:
			_queue_plaza_wave()
	elif left <= plaza_clear_left:
		plaza_state = &"cleared"
		terminal.armed = true
		GameState.notify(&"v2.m3.terminal_ready", "Plaza secured: start the data terminal", {})
		_set_phase(&"terminal_start")


# ---------- Segment 3: data terminal ----------


func _on_terminal_activated() -> void:
	if plaza_state != &"cleared" or upload_done:
		return
	upload = 0.0
	_spawn_timer = 0.5
	_terminal_elite_sent = false
	GameState.notify(&"v2.m3.upload", "Upload started: hold the terminal!", {})
	_set_phase(&"terminal")


func _update_terminal(delta: float) -> void:
	upload = minf(1.0, upload + delta / maxf(upload_seconds, 0.01))
	terminal.set_progress(upload)
	stats["terminal_health"] = terminal.health_ratio()
	_spawn_timer -= delta
	if _spawn_timer <= 0.0 and segment_alive(&"terminal") < terminal_alive_cap:
		_spawn_timer = terminal_spawn_interval
		var points := _points(&"v2b_plaza_spawn")
		var p := points[_spawn_index % points.size()]
		_spawn_index += 1
		var kind := &"raider" if _rng.randf() < raider_share else &"xeno"
		_queue_spawn(p, kind, &"terminal", 0.0)
		if not _terminal_elite_sent and upload >= 0.4:
			_terminal_elite_sent = true
			_queue_spawn(points[(_spawn_index + 2) % points.size()], &"elite", &"terminal", 0.4)
	if upload >= 1.0:
		upload_done = true
		stats["terminal_health"] = terminal.health_ratio()
		_start_set_piece()


func _on_terminal_destroyed() -> void:
	if upload_done or terminal_failed or phase == &"failed":
		return
	terminal_failed = true
	stats["terminal_health"] = 0.0
	stats["time"] = _clock
	stats["fail_reason"] = GameText.text("v2.m3.fail.terminal", "Terminal destroyed", {})
	_set_phase(&"failed")
	failed.emit(stats.duplicate())


# ---------- Segment 4: gun set piece ----------


func _start_set_piece() -> void:
	gun_state = &"firing"
	_set_piece_t = 0.0
	_set_piece_done = {}
	GameState.notify(&"v2.m3.gun", "Upload complete: the battery fires!", {})
	_set_phase(&"gun")
	gun.turn_to_fire()
	set_piece_event.emit(&"turn")


func _update_set_piece(delta: float) -> void:
	_set_piece_t += delta
	var t := _set_piece_t
	if t >= 1.2 and _beat(&"fire"):
		gun.fire()
		CombatEvents.explosion.emit(gun.muzzle_position(), 6.0)
		_kick_camera(3.5, 5.0)
		_set_sky_flash(1.2)
		set_piece_event.emit(&"fire")
	if t >= 1.2 and t < 2.0:
		_set_sky_flash(maxf(0.0, 1.2 - (t - 1.2) * 2.0))
	if t >= 1.6 and _beat(&"city"):
		for point in city_blasts.get_children():
			var blast := BLAST_SCENE.instantiate() as Node3D
			level.add_child(blast)
			blast.global_position = (point as Node3D).global_position
		set_piece_event.emit(&"city")
	if t >= 2.0 and _beat(&"breach"):
		_set_sky_flash(0.0)
		_set_breach(true)
		CombatEvents.explosion.emit(breach_point.global_position + Vector3(0, 1.2, 0), 4.0)
		_kick_camera(2.5, -4.0)
		set_piece_event.emit(&"breach")
	if t >= 2.4 and _beat(&"boss"):
		_spawn_boss_squad()
		set_piece_event.emit(&"boss")
	if t >= set_piece_seconds:
		gun_state = &"done"
		_set_piece_t = -1.0
		_save_checkpoint(&"m3_boss", "Checkpoints/CP3")
		GameState.notify(&"v2.m3.boss", "The wall is breached! The boss leads them in", {})
		_set_phase(&"boss")


func _beat(id: StringName) -> bool:
	if _set_piece_done.has(id):
		return false
	_set_piece_done[id] = true
	return true


func _set_breach(open: bool) -> void:
	breach_open = open
	breach_wall.visible = not open
	for body in breach_wall.find_children("*", "CollisionObject3D", true, false):
		(body as CollisionObject3D).collision_layer = 0 if open else 1
	if breach_rubble != null:
		breach_rubble.visible = open


## Sky flash plus the full-screen white flash of the gun (alpha follows the same curve).
func _set_sky_flash(value: float) -> void:
	if _sky != null:
		_sky.set_shader_parameter(&"flash", value)
	screen_flash.visible = value > 0.01
	screen_flash.color.a = clampf(value * 0.6, 0.0, 0.85)


## Camera kick through the player camera's existing spring / roll interface (the feedback
## director's explosion shake only reaches 10 m; the gun fires 20+ m from the terminal).
func _kick_camera(pitch_degrees: float, roll_degrees: float) -> void:
	var cam := player.get(&"camera") as Camera3D if player != null else null
	if cam == null or not cam.has_method(&"add_spring_kick"):
		return
	cam.call(&"add_spring_kick", Vector2(pitch_degrees, pitch_degrees * 0.4), 70.0, 9.0)
	cam.call(&"add_roll_kick", roll_degrees)


func _spawn_boss_squad() -> void:
	boss_state = &"fighting"
	var boss_mark := _points(&"v2_brute_spawn")
	(
			boss
	) = _spawn_enemy(
			boss_mark[0] if not boss_mark.is_empty() else breach_point.global_position,
			&"boss",
			&"boss"
	)
	var points := _points(&"v2b_breach_spawn")
	for i in boss_escort:
		_queue_spawn(points[i % points.size()], &"xeno", &"boss", 0.15 * float(i))


func _boss_alive() -> bool:
	return boss != null and is_instance_valid(boss) and bool(boss.call(&"is_alive"))


# ---------- Segment 5: hold and evac ----------


func _start_hold() -> void:
	boss_state = &"dead"
	hold_state = &"running"
	hold_left = hold_seconds
	_spawn_timer = 1.0
	evac.set_state(&"standby")
	GameState.notify(&"v2.m3.hold", "Boss down! The evac ship is coming — hold for 60 seconds", {})
	_set_phase(&"hold")


func _update_hold(delta: float) -> void:
	hold_left = maxf(0.0, hold_left - delta)
	_spawn_timer -= delta
	if _spawn_timer <= 0.0:
		_spawn_timer = hold_spawn_interval
		var points := _points(&"v2b_plaza_spawn") + _points(&"v2b_breach_spawn")
		var p := points[_spawn_index % points.size()]
		_spawn_index += 1
		var kind := &"elite" if _spawn_index % 18 == 0 else &"xeno"
		if bloater_enabled and hold_bloater_every > 0 and kind == &"xeno" and _spawn_index % hold_bloater_every == 0:
			kind = &"bloater"
		_queue_spawn(p, kind, &"hold", 0.0)
	if hold_left <= 0.0:
		hold_state = &"done"
		_clear_queue(&"hold")
		evac.set_state(&"open")
		GameState.notify(&"v2.m3.evac", "The evac ship is here! Get to the evac zone", {})
		_set_phase(&"evac")


func _on_evac_reached() -> void:
	if hold_state != &"done":
		return
	hold_state = &"won"
	_set_phase(&"done")
	stats["time"] = _clock
	completed.emit(stats.duplicate())


# ---------- Spawning ----------


func _points(group: StringName) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for node in level.call(&"members", group):
		out.append((node as Node3D).global_position)
	return out


func _queue_spawn(pos: Vector3, kind: StringName, segment: StringName, delay: float) -> void:
	_queue.append({ "at": _clock + delay, "pos": pos, "kind": kind, "segment": segment })


func _queued(segment: StringName) -> int:
	var n := 0
	for item in _queue:
		if item["segment"] == segment:
			n += 1
	return n


func _clear_queue(segment: StringName) -> void:
	_queue = _queue.filter(func(item: Dictionary) -> bool: return item["segment"] != segment)


func _run_queue() -> void:
	var i := 0
	while i < _queue.size():
		var item: Dictionary = _queue[i]
		if float(item["at"]) > _clock:
			i += 1
			continue
		if alive_count() >= alive_cap:
			item["at"] = _clock + 0.4
			i += 1
			continue
		_queue.remove_at(i)
		var r := _bloater_rng if item["kind"] == &"bloater" else _rng
		var pos: Vector3 = (
				item["pos"]
				+ Vector3(r.randf_range(-0.6, 0.6), 0.0, r.randf_range(-1.2, 1.2))
		)
		_spawn_enemy(pos, item["kind"], item["segment"])
	stats["peak_alive"] = maxi(int(stats["peak_alive"]), alive_count())


func _spawn_enemy(pos: Vector3, kind: StringName, segment: StringName) -> Node3D:
	var scene: PackedScene = XENO_SCENE
	var fallback_scale := 1.0
	var fallback_health := 0.0
	match kind:
		&"raider":
			scene = RAIDER_SCENE
		&"bloater":
			if ResourceLoader.exists(BLOATER_PATH):
				scene = load(BLOATER_PATH) as PackedScene
		&"elite":
			if ResourceLoader.exists(BRUTE_PATH):
				scene = load(BRUTE_PATH) as PackedScene
			else:
				fallback_scale = elite_scale_fallback
				fallback_health = elite_health_fallback
		&"boss":
			if ResourceLoader.exists(BOSS_PATH):
				scene = load(BOSS_PATH) as PackedScene
			else:
				if ResourceLoader.exists(BRUTE_PATH):
					scene = load(BRUTE_PATH) as PackedScene
				fallback_scale = boss_scale_fallback
				fallback_health = boss_health_fallback
	var enemy := scene.instantiate() as Node3D
	var name_rng := _bloater_rng if kind == &"bloater" else _rng
	enemy.name = "%s_%d" % [String(kind).capitalize(), name_rng.randi() % 100000]
	enemy.set_meta(&"segment", segment)
	enemy.set_meta(&"kind", kind)
	if kind == &"elite" or kind == &"boss":
		enemy.set_meta(&"elite", true)
	if kind == &"boss":
		enemy.set_meta(&"boss", true)
	encounters.add_child(enemy)
	enemy.global_position = pos
	if fallback_scale != 1.0:
		enemy.scale = Vector3.ONE * fallback_scale
	if fallback_health > 0.0:
		enemy.set(&"health", fallback_health)
	var to := player.global_position - pos
	enemy.rotation.y = atan2(-to.x, -to.z)
	GameState.register_enemies(1)
	if kind == &"raider":
		enemy.call(&"set_decoy", terminal)
	if enemy.has_method(&"setup_swarm"):
		enemy.call(&"setup_swarm", player, false, Vector3.INF)
	else:
		enemy.call(&"_notice", player)
	if kind == &"bloater" and scene.resource_path == BLOATER_PATH:
		_announce(&"bloater")
	elif kind == &"elite" and scene.resource_path == BRUTE_PATH:
		_announce(&"brute")
	return enemy


func _alive_of(kind: StringName) -> int:
	var count := 0
	for node in encounters.get_children():
		if node.get_meta(&"kind", &"") == kind and node.has_method(&"is_alive") and bool(node.call(&"is_alive")):
			count += 1
	return count


func _announce(kind: StringName) -> void:
	if ResourceLoader.exists(INTRO_PATH):
		(load(INTRO_PATH) as Script).call(&"announce", self, kind)


func alive_count() -> int:
	var count := 0
	for node in encounters.get_children():
		if node.has_method(&"is_alive") and bool(node.call(&"is_alive")):
			count += 1
	return count


func segment_alive(segment: StringName) -> int:
	var count := 0
	for node in encounters.get_children():
		if (
				node.get_meta(&"segment", &"") == segment
				and node.has_method(&"is_alive")
				and bool(node.call(&"is_alive"))
		):
			count += 1
	return count


# ---------- Checkpoints ----------


func _save_checkpoint(id: StringName, path: String) -> void:
	var spot := level.get_node_or_null(path) as Node3D
	if spot == null:
		return
	checkpoint_id = id
	_checkpoint = { "id": id, "transform": spot.global_transform }
	checkpoint_reached.emit(id)
	GameState.notify(&"v2.m3.checkpoint", "Checkpoint saved", {})


func has_checkpoint() -> bool:
	return not _checkpoint.is_empty()


## Put the marine back at the last checkpoint: every enemy is removed, the segment that starts at
## the checkpoint is reset (its waves re-armed, the terminal back to full durability and no
## upload), and progress made before it stays (climbed, gun fired and breach open for checkpoint 3).
func restore_checkpoint(new_player: FpsPlayer) -> void:
	if _checkpoint.is_empty():
		return
	player = new_player
	var xform: Transform3D = _checkpoint["transform"]
	(
			player.global_transform
	) = Transform3D(Basis(Vector3.UP, xform.basis.get_euler().y), xform.origin)
	player.velocity = Vector3.ZERO
	for node in encounters.get_children():
		if node.has_method(&"is_alive"):
			node.queue_free()
	_queue.clear()
	boss = null
	terminal_failed = false
	hold_state = &"none"
	evac.set_state(&"hidden")
	var id: StringName = _checkpoint["id"]
	if id == &"m3_boss":
		boss_state = &"none"
		gun_state = &"done"
		_set_breach(true)
		_spawn_boss_squad()
		_set_phase(&"boss")
		return
	gun_state = &"none"
	boss_state = &"none"
	upload = 0.0
	upload_done = false
	plaza_state = &"none"
	plaza_wave = 0
	terminal.reset_terminal()
	gun.reset_gun()
	_set_breach(false)
	_set_sky_flash(0.0)
	if id == &"m3_wall_top":
		_fired_waves.clear()
		_set_phase(&"wall")
	else:
		# Checkpoint 2 sits just outside the plaza: walking in starts the waves again.
		for marker in level.call(&"members", &"v2b_wave"):
			_fired_waves[String(marker.name)] = true
		_set_phase(&"wall")


# ---------- Combat hooks ----------


func _on_enemy_killed(enemy: Node3D, info: HitInfo) -> void:
	if (
			player == null
			or phase == &"idle"
			or enemy == null
			or level == null
			or not level.is_ancestor_of(enemy)
	):
		return
	stats["kills"] = int(stats["kills"]) + 1
	if enemy.get_meta(&"segment", &"") == &"plaza":
		stats["plaza_kills"] = int(stats.get("plaza_kills", 0)) + 1
	# A parry kill already grants its own armour (D40-DEFENCE, v2.defence.parry_armor).
	if info != null and info.is_melee and info.weapon_id != &"parry":
		stats["melee_kills"] = int(stats["melee_kills"]) + 1
		# D40-ARMOR: the armour tier owns melee-kill armour (player.melee_kill_armor reads the tier
		# table over the v2.melee_armor tuning key), same as M1 / M2.
		var gained := player.add_armor(player.melee_kill_armor)
		stats["armor_gained"] = float(stats["armor_gained"]) + gained
	if enemy == boss and boss_state == &"fighting":
		_start_hold()


func _on_player_damaged(amount: float, _from: Vector3, _source: StringName) -> void:
	if phase == &"idle" or phase == &"done":
		return
	stats["damage_taken"] = float(stats["damage_taken"]) + amount
	if not _melee_hint_shown and alive_count() > 0:
		_melee_hint_shown = true
		GameState.notify(&"v2.melee", "F Rift-Toothed Chainblade: sweep away enemies in your face", {})
