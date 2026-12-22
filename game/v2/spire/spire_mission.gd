extends Node
## M5 "异巢尖塔" mission controller (docs/design_v2.md §18.1 M5, §18.3; docs/execution/D40-M5.md).
## Same contract as M2 / M3: start_mission(player), objective_info(), completed(stats), stats
## (mission_id v2_spire), checkpoints (has_checkpoint / restore_checkpoint, checkpoint_reached).
## No failure condition.
## Steps (derived from real state, never a stored step index):
##   m5_plaza  the Mk.V teaching group at the tower foot (zeal hint when the armour tier is >= 5);
##   m5_ramp   three mixed encounters up the spiral ramp (segment n/3), checkpoints after
##             segments 1 and 2 (landings L3, L6);
##   m5_boss   the witch on the tower top (checkpoint at the arena entrance); progress = her total
##             health, text with the phase "第 n/3 阶段";
##   done      after the third (lethal) execution and her spore dissolve -> completed.

signal phase_changed(phase: StringName)
signal completed(stats: Dictionary)
signal checkpoint_reached(id: StringName)

const SCENES: Dictionary = {
	&"xeno": "res://game/v2/enemies/Xeno.tscn",
	&"spitter": "res://game/v2/enemies/XenoSpitter.tscn",
	&"bloater": "res://game/v2/enemies/XenoBloater.tscn",
	&"winged": "res://game/v2/enemies/XenoWinged.tscn",
	&"elite": "res://game/v2/enemies/XenoBrute.tscn",
	&"witch": "res://game/v2/enemies/XenoWitch.tscn",
}
const FALLBACK := "res://game/v2/enemies/Xeno.tscn"
const PREWARM_SCRIPT := "res://game/v2/foundry/monster_prewarm.gd"
const PREWARM_EXTRA: PackedStringArray = [
	"res://game/v2/enemies/XenoAcid.tscn", "res://game/v2/enemies/XenoAcidPuddle.tscn",
	"res://game/v2/enemies/XenoSpitterCorpse.tscn", "res://game/v2/enemies/XenoWingedCorpse.tscn",
	"res://game/v2/enemies/XenoBruteCorpse.tscn", "res://game/v2/enemies/XenoBruteWarning.tscn",
]
const RISE := 2.6
const TOP_Y := 23.4

@export var seed_value: int = 55
## D40-CHAIN: seconds after mission start before the offscreen monster prewarm (after the load
## stager has revealed the level).
@export var prewarm_delay: float = 1.0
@export var alive_cap: int = 24
@export var spawn_stagger: float = 0.35
@export var plaza_count: int = 6
## Adds per witch phase (kind -> count), design §18.3.
@export var summons: Array[Dictionary] = [
	{ &"xeno": 6 },
	{ &"xeno": 5, &"spitter": 2 },
	{ &"xeno": 4, &"winged": 2, &"elite": 1 },
]
@export var dissolve_wait: float = 2.4
@export_group("Armour")
@export var melee_kill_armor: float = 6.0

var phase: StringName = &"idle"
var stats: Dictionary = {}
var player: FpsPlayer
var level: Node3D
var plaza_state: StringName = &"none"
## Highest ramp segment triggered (0 = none).
var segment: int = 0
var boss_state: StringName = &"none"
var witch: Node3D
var checkpoint_id: StringName = &""
var _rng := RandomNumberGenerator.new()
var _clock: float = 0.0
var _queue: Array[Dictionary] = []
var _checkpoint: Dictionary = {}
var _saved: Dictionary = {}
var _done_left: float = -1.0
var _zeal_hint_shown: bool = false
var _melee_hint_shown: bool = false

@onready var encounters: Node3D = get_node("../Encounters") as Node3D
@onready var arena_center: Node3D = get_node("../Waypoints/ArenaCenter") as Node3D


func _ready() -> void:
	add_to_group(&"v2_mission")
	add_to_group(&"v2s_mission")
	CombatEvents.enemy_killed.connect(_on_enemy_killed)
	CombatEvents.player_damaged.connect(_on_player_damaged)
	CombatEvents.execution_finished.connect(_on_execution_finished)


## Called by the game root once the player is placed (fresh level instance on every entry).
func start_mission(new_player: FpsPlayer) -> void:
	player = new_player
	level = get_parent() as Node3D
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--v2-seed="):
			seed_value = int(arg.trim_prefix("--v2-seed="))
	_rng.seed = seed_value
	_clock = 0.0
	stats = {
		"mission_id": &"v2_spire",
		"time": 0.0,
		"kills": 0,
		"melee_kills": 0,
		"damage_taken": 0.0,
		"armor_gained": 0.0,
		"peak_alive": 0,
		"seed": seed_value,
		"finishers": 0,
	}
	var stager := get_node_or_null("../LoadStager")
	if stager != null:
		stager.call(&"begin")
	# D40-CHAIN: first-use prewarm of every M5 monster (offscreen, after the load staging), held
	# for the level so the first mixed waves and the witch summons do not hitch.
	if get_node_or_null("../RuntimeMonsterPrewarm") == null:
		var paths := PackedStringArray(SCENES.values())
		paths.append_array(PREWARM_EXTRA)
		(load(PREWARM_SCRIPT) as Script).call(&"run_for", level, paths, prewarm_delay)
	_start_plaza()


func _set_phase(next: StringName) -> void:
	phase = next
	phase_changed.emit(next)


# ---------- Objective (read by ObjectiveState) ----------


func objective_info() -> Dictionary:
	var id := current_step()
	match id:
		&"m5_plaza":
			var info := _info(
					id,
					GameText.text(
							"v2.m5.obj.plaza",
							"Clear the xenos at the tower foot ({count} left)",
							{ "count": segment_alive(&"plaza") }
					),
					_waypoint("TowerFoot")
			)
			info["progress"] = 1.0 - float(segment_alive(&"plaza")) / maxf(float(plaza_count), 1.0)
			return info
		&"m5_ramp":
			var seg := maxi(segment, 1)
			var goal := _waypoint("L%d" % mini(seg * 3, 9))
			return _info(id, GameText.text("v2.m5.obj.ramp", "Climb the spiral ramp (segment {n}/3)", { "n": seg }), goal)
		&"m5_boss":
			var w_phase := int(witch.get(&"phase")) if _witch_alive() else 3
			var text := GameText.text("v2.m5.obj.boss", "Defeat the xeno witch (phase {n}/3)", { "n": w_phase })
			if _witch_alive() and bool(witch.call(&"is_executable")):
				text = GameText.text("v2.m5.obj.execute", "She's kneeling — press F to execute (phase {n}/3)", { "n": w_phase })
			var info := _info(id, text, witch if _witch_alive() else arena_center)
			info["progress"] = float(witch.call(&"total_health_ratio")) if _witch_alive() else 0.0
			return info
	return _info(&"done", GameText.text("v2.m5.obj.done", "The hive is destroyed — campaign complete", {}), null)


func _info(id: StringName, text: String, target: Node3D) -> Dictionary:
	return { "id": id, "text": text, "target": target, "progress": -1.0 }


func current_step() -> StringName:
	if boss_state == &"defeated":
		return &"done"
	if boss_state == &"fighting":
		return &"m5_boss"
	if plaza_state == &"fighting" and segment == 0:
		return &"m5_plaza"
	return &"m5_ramp"


func step_ids() -> Array[StringName]:
	return [&"m5_plaza", &"m5_ramp", &"m5_boss", &"done"]


# ---------- Flow ----------


func _physics_process(delta: float) -> void:
	if player == null or phase == &"idle" or phase == &"done":
		return
	if _done_left > 0.0:
		_done_left -= delta
		if _done_left <= 0.0:
			_complete()
		return
	if not player.alive:
		return
	_clock += delta
	stats["time"] = _clock
	stats["peak_alive"] = maxi(int(stats["peak_alive"]), alive_count())
	var y := player.global_position.y
	if plaza_state == &"fighting" and segment_alive(&"plaza") == 0 and _queued(&"plaza") == 0:
		plaza_state = &"cleared"
		GameState.notify(&"v2.m5.climb", "Tower foot clear — climb the spiral ramp to the spire", {})
	if segment < 1 and (plaza_state == &"cleared" or y > 0.4):
		_start_segment(1)
	if segment < 2 and y > 3.0 * RISE + 0.3:
		_save_checkpoint(&"m5_ramp1", "Checkpoints/CP1")
		_start_segment(2)
	if segment < 3 and y > 6.0 * RISE + 0.3:
		_save_checkpoint(&"m5_ramp2", "Checkpoints/CP2")
		_start_segment(3)
	if boss_state == &"none" and y >= TOP_Y - 0.3 and player.global_position.z < 12.0:
		_save_checkpoint(&"m5_boss", "Checkpoints/CP3")
		_start_boss()
	_run_queue()


func _start_plaza() -> void:
	plaza_state = &"fighting"
	segment = 0
	_set_phase(&"plaza")
	var points := _points(&"v2s_plaza_spawn")
	for i in plaza_count:
		_queue_spawn(points[i % points.size()], &"xeno", &"plaza", 0.2 + spawn_stagger * float(i))
	if _armor_tier() >= 5 and not _zeal_hint_shown:
		_zeal_hint_shown = true
		GameState.notify(&"v2.m5.zeal", "Armour Tier V Zeal: executions and perfect parries build it, press X when full", {})
	else:
		GameState.notify(&"v2.m5.start", "The hive has swallowed the spire — clear the foot, climb and hunt the witch", {})


func _start_segment(n: int) -> void:
	segment = n
	_set_phase(StringName("ramp%d" % n))
	var i := 0
	for marker in level.call(&"members", &"v2s_ramp_spawn"):
		if int(marker.get_meta(&"segment", 0)) != n:
			continue
		_queue_spawn(
				(marker as Node3D).global_position,
				StringName(marker.get_meta(&"kind", &"xeno")),
				StringName("ramp%d" % n),
				spawn_stagger * float(i)
		)
		i += 1
	match n:
		2:
			GameState.notify(&"v2.m5.bloaters", "Bloaters rolling down the ramp — shoot them from afar or dodge!", {})
		3:
			GameState.notify(&"v2.m5.guard", "An armoured xeno guards the last platform", {})


func _start_boss() -> void:
	boss_state = &"fighting"
	_set_phase(&"boss")
	_reset_pillars()
	var spot := level.get_node("SpawnPoints/Witch") as Node3D
	witch = _spawn(spot.global_position, &"witch", &"boss")
	witch.set(&"arena_center", arena_center.global_position)
	witch.set(&"arena_radius", 13.0)
	witch.connect(&"summon_requested", _on_summon_requested)
	witch.connect(&"defeated", _on_witch_defeated)
	witch.call(&"start_attack", &"summon")
	GameState.notify(&"v2.m5.witch", "Xeno witch! Parry the blue spear with Q to reflect it, dodge out of the red ring", {})


func _on_summon_requested(witch_phase: int) -> void:
	var adds: Dictionary = summons[clampi(witch_phase - 1, 0, summons.size() - 1)]
	var points := _points(&"v2s_ring_spawn")
	var i := 0
	for kind: StringName in adds:
		for k in int(adds[kind]):
			var p := points[(i * 3 + witch_phase) % points.size()]
			if kind == &"winged":
				p += Vector3(0, 4.5, 0)
			_queue_spawn(p, kind, &"boss", 0.4 + spawn_stagger * float(i))
			i += 1
	stats["summoned_%d" % witch_phase] = i


func _on_witch_defeated() -> void:
	boss_state = &"defeated"
	_queue.clear()
	for node in encounters.get_children():
		if (
				node != witch
				and node.has_method(&"is_alive")
				and bool(node.call(&"is_alive"))
				and node.has_method(&"apply_disarm")
		):
			node.call(&"apply_disarm", dissolve_wait + 1.0)
	GameState.notify(&"v2.m5.defeated", "The witch dissolved into spores", {})
	_done_left = dissolve_wait


func _complete() -> void:
	_done_left = -1.0
	_set_phase(&"done")
	stats["time"] = _clock
	completed.emit(stats.duplicate())


func _reset_pillars() -> void:
	for p in level.call(&"members", &"witch_pillar"):
		p.call(&"reset_pillar")


# ---------- Spawning ----------


func _waypoint(node_name: String) -> Node3D:
	return level.get_node_or_null("Waypoints/" + node_name) as Node3D if level != null else null


func _points(group: StringName) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for node in level.call(&"members", group):
		out.append((node as Node3D).global_position)
	return out


func _queue_spawn(pos: Vector3, kind: StringName, seg: StringName, delay: float) -> void:
	_queue.append({ "at": _clock + delay, "pos": pos, "kind": kind, "segment": seg })


func _queued(seg: StringName) -> int:
	var n := 0
	for item in _queue:
		if item["segment"] == seg:
			n += 1
	return n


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
		var jitter := Vector3(_rng.randf_range(-0.5, 0.5), 0.0, _rng.randf_range(-0.5, 0.5))
		_spawn(item["pos"] + jitter, item["kind"], item["segment"])


func _spawn(pos: Vector3, kind: StringName, seg: StringName) -> Node3D:
	var path: String = SCENES.get(kind, FALLBACK)
	if not ResourceLoader.exists(path):
		path = FALLBACK
	var enemy := (load(path) as PackedScene).instantiate() as Node3D
	enemy.name = "%s_%d" % [String(kind).capitalize(), _rng.randi() % 100000]
	enemy.set_meta(&"segment", seg)
	enemy.set_meta(&"kind", kind)
	encounters.add_child(enemy)
	enemy.global_position = pos
	var to := player.global_position - pos
	enemy.rotation.y = atan2(-to.x, -to.z)
	GameState.register_enemies(1)
	if kind != &"witch":
		if enemy.has_method(&"setup_swarm"):
			enemy.call(&"setup_swarm", player, false, Vector3.INF)
		else:
			enemy.call(&"_notice", player)
	return enemy


func alive_count() -> int:
	var count := 0
	for node in encounters.get_children():
		if node != witch and node.has_method(&"is_alive") and bool(node.call(&"is_alive")):
			count += 1
	return count


func segment_alive(seg: StringName) -> int:
	var count := 0
	for node in encounters.get_children():
		if (
				node.get_meta(&"segment", &"") == seg
				and node.has_method(&"is_alive")
				and bool(node.call(&"is_alive"))
		):
			count += 1
	return count


func _witch_alive() -> bool:
	return witch != null and is_instance_valid(witch) and bool(witch.call(&"is_alive"))


func _armor_tier() -> int:
	var root := player.get_parent() if player != null else null
	if root != null and root.has_method(&"current_armor_tier"):
		return int(root.call(&"current_armor_tier"))
	return (
			int(player.get(&"armor_tier")) if player != null and player.get(&"armor_tier") != null
			else 1
	)


# ---------- Checkpoints ----------


func _save_checkpoint(id: StringName, path: String) -> void:
	var spot := level.get_node_or_null(path) as Node3D
	if spot == null or checkpoint_id == id:
		return
	checkpoint_id = id
	_checkpoint = { "id": id, "transform": spot.global_transform }
	checkpoint_reached.emit(id)
	GameState.notify(&"v2.m5.checkpoint", "Checkpoint saved", {})


func has_checkpoint() -> bool:
	return not _checkpoint.is_empty()


## Back to the last checkpoint: every enemy is removed; the segment after the checkpoint is armed
## again (walking on re-triggers it); at the boss checkpoint the fight restarts from phase 1 with
## the pillars whole.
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
	witch = null
	_done_left = -1.0
	plaza_state = &"cleared"
	match StringName(_checkpoint["id"]):
		&"m5_ramp1":
			segment = 1
			boss_state = &"none"
			_set_phase(&"ramp1")
		&"m5_ramp2":
			segment = 2
			boss_state = &"none"
			_set_phase(&"ramp2")
		&"m5_boss":
			segment = 3
			boss_state = &"none"
			_reset_pillars()
			_start_boss()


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
	# A parry kill already grants its own armour (D40-DEFENCE); the armour tier owns melee armour.
	if info != null and info.is_melee and info.weapon_id != &"parry":
		stats["melee_kills"] = int(stats["melee_kills"]) + 1
		var gained := player.add_armor(player.melee_kill_armor)
		stats["armor_gained"] = float(stats["armor_gained"]) + gained


func _on_execution_finished(enemy: Node3D) -> void:
	if level != null and enemy != null and level.is_ancestor_of(enemy) and phase != &"idle":
		stats["finishers"] = int(stats["finishers"]) + 1


func _on_player_damaged(amount: float, _from: Vector3, _source: StringName) -> void:
	if phase == &"idle" or phase == &"done":
		return
	stats["damage_taken"] = float(stats["damage_taken"]) + amount
	if not _melee_hint_shown and alive_count() > 0:
		_melee_hint_shown = true
		GameState.notify(&"v2.melee", "F Rift-Toothed Chainblade: sweep away enemies in your face", {})
