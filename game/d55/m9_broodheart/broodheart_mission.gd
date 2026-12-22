extends Node
## A physical figure eight feeds the chamber. Monotonic phase/checkpoint state owns
## the geometry; individual deaths belong exclusively to the existing combat rules.

signal completed(stats: Dictionary)
signal failed(stats: Dictionary)
signal checkpoint_reached(id: StringName)
signal phase_changed(id: StringName)

const STEPS: Array[StringName] = [
	&"outer", &"inner", &"rejoin", &"node1", &"node2", &"node3", &"guardian", &"evac", &"done"
]
const LABELS := [
	"Enter the west outer ring and repel the attackers", "Pass the northwest gate and clear the east inner ring", "Take the shortcut back to the entrance hall",
	"Hit the glowing node to the west", "Go around the closed gate and break the far node", "Take the east corridor and break the last node",
	"Defeat the Broodheart guardian", "Broodheart silent. Cross the north evac platform.", "Evacuation complete"
]
const ENEMIES := {
	"brute": "res://game/v2/enemies/XenoBrute.tscn",
	"spitter": "res://game/v2/enemies/XenoSpitter.tscn",
	"xeno": "res://game/v2/enemies/Xeno.tscn",
	"guardian": "res://game/v2/enemies/XenoBruteBoss.tscn"
}
const WAVES := {
	0: [["OuterHeavy", "brute"], ["OuterGun", "spitter"], ["OuterSideA", "xeno"], ["OuterSideB", "xeno"]],
	1: [["InnerGun", "spitter"], ["InnerSide", "xeno"], ["InnerRear", "xeno"]],
	6: [["Guardian", "guardian"]]
}

@export_range(0.8, 1.5) var cue_seconds: float = 0.9
var phase: StringName = &"idle"
var stats: Dictionary = {}
var checkpoint_id: StringName = &""
var player: FpsPlayer
var step: int = -1
var saved_step: int = -1
var saved_position: Transform3D
var defeated: Dictionary = {}
var started_wave: bool = false
var pending: Array = []
var cue_left: float = 0.0
var nodes_broken: int = 0
@onready var level: Node3D = get_parent()


func _ready() -> void:
	add_to_group(&"v2_mission")
	for i in 3:
		level.get_node("Organs/N%d" % (i + 1)).connect(&"broken", _break_node.bind(i))
	level.get_node("Triggers/Evac").body_entered.connect(_evacuate)
	CombatEvents.enemy_killed.connect(_killed)
	CombatEvents.player_damaged.connect(_damaged)


func start_mission(marine: FpsPlayer) -> void:
	player = marine
	stats = {"mission_id": &"d55_broodheart", "seed": 5509, "time": 0.0, "kills": 0,
		"melee_kills": 0, "damage_taken": 0.0, "armor_gained": 0.0, "peak_alive": 0, "nodes_broken": 0}
	level.get_node("LoadStager").begin()
	_enter(0)


func _enter(index: int) -> void:
	step = index
	phase = STEPS[index]
	started_wave = false
	pending.clear()
	nodes_broken = clampi(index - 3, 0, 3)
	stats["nodes_broken"] = nodes_broken
	for i in 3:
		level.get_node("Organs/N%d" % (i + 1)).configure(index == 3 + i, nodes_broken > i)
	_gate("Crossing", index >= 1)
	_gate("Shortcut", index >= 2)
	_gate("Nave", index >= 3)
	_gate("Choir", index >= 3)
	_gate("WestLane", index < 4)
	_gate("EastLane", index >= 5)
	_gate("Vault", index >= 6)
	_gate("Evac", index >= 7)
	level.get_node("Core/Pulse").visible = index < 7
	level.get_node("Core/Glow").visible = index < 7
	level.get_node("Cues/Outer").visible = false
	level.get_node("Cues/Inner").visible = false
	phase_changed.emit(phase)


func _gate(gate_name: String, opened: bool) -> void:
	var gate: StaticBody3D = level.get_node("Gates/" + gate_name)
	gate.visible = not opened
	gate.collision_layer = 0 if opened else 1


func _physics_process(delta: float) -> void:
	if step < 0 or step >= 8 or player.health <= 0.0:
		return
	stats["time"] = float(stats["time"]) + delta
	if step == 2 and _inside("Rejoin"):
		_advance(3, &"B", "Rejoin")
		return
	if not WAVES.has(step):
		return
	if not started_wave:
		if step == 0 and not _inside("Outer") or step == 1 and not _inside("Inner"):
			return
		started_wave = true
		cue_left = 0.0 if step == 6 else cue_seconds
		if step < 2:
			level.get_node("Cues/Outer" if step == 0 else "Cues/Inner").visible = true
		for spec: Array in WAVES[step]:
			if not defeated.has(spec[0]):
				pending.append(spec)
	if not pending.is_empty():
		cue_left -= delta
		if cue_left <= 0.0:
			_spawn(pending.pop_front())
			cue_left = 0.15
		return
	if _live().is_empty():
		match step:
			0: _advance(1, &"A", "Crossing")
			1: _enter(2)
			6: _advance(7, &"guardian", "Vault")


func _inside(area: String) -> bool:
	return level.get_node("Triggers/" + area).overlaps_body(player)


func _spawn(spec: Array) -> void:
	var enemy: Node3D = (load(ENEMIES[spec[1]]) as PackedScene).instantiate()
	enemy.name = spec[0]
	enemy.set_meta(&"m9_slot", spec[0])
	enemy.position = _marker(spec[0]).position
	level.get_node("Encounter").add_child(enemy)
	if enemy.has_method(&"setup_swarm"):
		enemy.call(&"setup_swarm", player, false, Vector3.INF)
	elif enemy.has_method(&"_notice"):
		enemy.call(&"_notice", player)
	GameState.register_enemies(1)
	stats["peak_alive"] = maxi(int(stats["peak_alive"]), _live().size())


func _live() -> Array[Node3D]:
	var result: Array[Node3D] = []
	for enemy in level.get_node("Encounter").get_children():
		if enemy.has_method(&"is_alive") and enemy.call(&"is_alive"):
			result.append(enemy)
	return result


func _killed(enemy: Node3D, info: HitInfo) -> void:
	if not level.get_node("Encounter").is_ancestor_of(enemy):
		return
	var slot: String = enemy.get_meta(&"m9_slot")
	if not defeated.has(slot):
		defeated[slot] = true
		stats["kills"] += 1
		if info.is_melee:
			stats["melee_kills"] += 1
			stats["armor_gained"] += player.add_armor(player.melee_kill_armor)


func _damaged(amount: float, _from: Vector3, _source: StringName) -> void:
	if step >= 0 and step < 8:
		stats["damage_taken"] += amount


func _break_node(index: int) -> void:
	if step == index + 3:
		_advance(step + 1, STEPS[step], ["West", "Apse", "East"][index])


func _advance(index: int, id: StringName, marker: String) -> void:
	saved_step = index
	checkpoint_id = id
	saved_position = _marker(marker).global_transform
	_enter(index)
	checkpoint_reached.emit(id)


func has_checkpoint() -> bool:
	return saved_step >= 0 and step != 8


func restore_checkpoint(marine: FpsPlayer) -> void:
	if not has_checkpoint():
		return
	player = marine
	for enemy in level.get_node("Encounter").get_children():
		level.get_node("Encounter").remove_child(enemy)
		enemy.queue_free()
	player.global_transform = saved_position
	player.velocity = Vector3.ZERO
	_enter(saved_step)


func _evacuate(body: Node3D) -> void:
	if body == player and step == 7 and player.health > 0.0:
		_enter(8)
		completed.emit(stats.duplicate(true))


func _marker(key: String) -> Node3D:
	return level.get_node("Markers/" + key)


func objective_info() -> Dictionary:
	if step < 0:
		return {}
	var target: Node3D
	match step:
		0, 1, 6:
			var alive := _live()
			target = alive[0] if not alive.is_empty() else _marker(["Outer", "Inner", "", "", "", "", "Guardian"][step])
		2: target = _marker("Rejoin")
		3, 4, 5: target = level.get_node("Organs/N%d" % (step - 2))
		7: target = _marker("Evac")
	return {"id": phase, "text": GameText.text("d55.m9.obj." + String(phase), LABELS[step]), "target": target, "progress": -1.0}
