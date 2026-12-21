class_name D55AshenCausewayMission
extends Node
## D55-M6 ordered tower-relay mission. The exit is completed only by entering its real trigger.

signal phase_changed(phase: StringName)
signal completed(stats: Dictionary)
signal failed(stats: Dictionary)
signal checkpoint_reached(id: StringName)

@export var seed_value: int = 5506

var phase: StringName = &"idle"
var stats: Dictionary = {}
var player: FpsPlayer
var level: Node3D
var checkpoint_id: StringName = &""
var tower_a_disabled: bool = false
var tower_b_disabled: bool = false
var finished_run: bool = false

var _clock: float = 0.0
var _checkpoint_position: Transform3D = Transform3D.IDENTITY
var _seen_encounters: Dictionary = {}
var _pending: Array[Marker3D] = []
@onready var _combat: Node3D = $"../Combat"
@onready var _actors: Node3D = $"../Combat/Actors"

@onready var _relay_a: D55CausewayRelay = get_node("../Interact/TowerARelay") as D55CausewayRelay
@onready var _relay_b: D55CausewayRelay = get_node("../Interact/TowerBRelay") as D55CausewayRelay
@onready var _gate_a: Node3D = get_node("../Gates/GateA") as Node3D
@onready var _gate_b: Node3D = get_node("../Gates/GateB") as Node3D
@onready var _exit_trigger: Area3D = get_node("../Exit/Trigger") as Area3D
@onready var _exit_marker: Node3D = get_node("../Generated/Anchors/ExitMarker") as Node3D


func _ready() -> void:
	add_to_group(&"v2_mission")
	add_to_group(&"d55_mission")
	_relay_a.activated.connect(_on_tower_a_activated)
	_relay_b.activated.connect(_on_tower_b_activated)
	_exit_trigger.body_entered.connect(_on_exit_body_entered)
	for zone: Area3D in [_combat.get_node("High"), _combat.get_node("Trench"), _combat.get_node("Yard")]:
		zone.body_entered.connect(_on_combat_entrance.bind(zone))
	CombatEvents.enemy_killed.connect(_on_enemy_killed)
	CombatEvents.player_damaged.connect(_on_player_damaged)


func start_mission(new_player: FpsPlayer) -> void:
	player = new_player
	level = get_parent() as Node3D
	_clock = 0.0
	seed_value = _read_seed(seed_value)
	stats = {
		"mission_id": &"d55_ashen_causeway",
		"time": 0.0,
		"kills": 0,
		"melee_kills": 0,
		"damage_taken": 0.0,
		"armor_gained": 0.0,
		"peak_alive": 0,
		"seed": seed_value,
		"towers_disabled": 0,
	}
	checkpoint_id = &""
	tower_a_disabled = false
	tower_b_disabled = false
	finished_run = false
	_seen_encounters.clear()
	_pending.clear()
	for actor in _actors.get_children():
		actor.queue_free()
	_relay_a.reset_relay()
	_relay_b.reset_relay()
	_set_gate_open(_gate_a, false)
	_set_gate_open(_gate_b, false)
	_combat.get_node("PickupReveal").call(&"begin")
	_set_phase(&"tower_a")


func _read_seed(fallback: int) -> int:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--d55-seed="):
			return int(arg.trim_prefix("--d55-seed="))
	return fallback


func _physics_process(delta: float) -> void:
	if phase == &"idle" or phase == &"done":
		return
	_clock += delta
	stats["time"] = _clock
	if not _pending.is_empty():
		_spawn_guard(_pending.pop_front())


func _on_combat_entrance(body: Node3D, zone: Area3D) -> void:
	if body != player or not player.alive or _seen_encounters.has(zone.name):
		return
	var expected: StringName = &"tower_b" if zone.name == &"Yard" else &"tower_a"
	if phase != expected:
		return
	_seen_encounters[zone.name] = true
	for node in zone.get_children():
		if node is Marker3D:
			_pending.append(node)


func _spawn_guard(mark: Marker3D) -> void:
	var ranged: bool = bool(mark.get_meta(&"ranged", false))
	var path := "res://game/v2/enemies/XenoSpitter.tscn" if ranged else "res://game/v2/enemies/Xeno.tscn"
	var guard := (load(path) as PackedScene).instantiate() as XenoEnemy
	guard.name = mark.name
	guard.position = _actors.to_local(mark.global_position)
	_actors.add_child(guard)
	guard.setup_swarm(player, false, Vector3.INF)
	GameState.register_enemies(1)
	var alive := 0
	for actor in _actors.get_children():
		if actor is XenoEnemy and actor.is_alive():
			alive += 1
	stats["peak_alive"] = maxi(int(stats["peak_alive"]), alive)


func _on_enemy_killed(enemy: Node3D, info: HitInfo) -> void:
	if not finished_run and _actors.is_ancestor_of(enemy):
		stats["kills"] = int(stats["kills"]) + 1
		if info != null and info.is_melee and info.weapon_id != &"parry":
			stats["melee_kills"] = int(stats["melee_kills"]) + 1
			stats["armor_gained"] = float(stats["armor_gained"]) + player.add_armor(player.melee_kill_armor)


func _on_player_damaged(amount: float, _from: Vector3, _source: StringName) -> void:
	if phase != &"idle" and not finished_run:
		stats["damage_taken"] = float(stats["damage_taken"]) + amount


func objective_info() -> Dictionary:
	var target: Node3D
	var id: StringName
	var text: String
	match phase:
		&"tower_a":
			id = &"m6_tower_a"
			target = _relay_a
			text = GameText.text("d55.m6.obj.tower_a", "Shut down the first tower relay", {})
		&"tower_b":
			id = &"m6_tower_b"
			target = _relay_b
			text = GameText.text("d55.m6.obj.tower_b", "Cross the causeway and shut down the second relay", {})
		&"exit":
			id = &"m6_exit"
			target = _exit_marker
			text = GameText.text("d55.m6.obj.exit", "Go through the exit", {})
		_:
			return { "id": &"done", "text": GameText.text("d55.m6.obj.done", "Causeway clear", {}), "target": null, "progress": -1.0 }
	return { "id": id, "text": text, "target": target, "progress": -1.0 }


func has_checkpoint() -> bool:
	return checkpoint_id != &""


func restore_checkpoint(restored_player: FpsPlayer) -> void:
	player = restored_player
	if not has_checkpoint():
		return
	_pending.clear()
	for actor in _actors.get_children():
		actor.queue_free()
	if tower_b_disabled:
		_seen_encounters.clear()
	else:
		# The yard is ahead of checkpoint A and is intentionally replayed after recovery.
		_seen_encounters.erase(&"Yard")
	_relay_a.reset_relay() if not tower_a_disabled else _relay_a.mark_active()
	_relay_b.reset_relay() if not tower_b_disabled else _relay_b.mark_active()
	_set_gate_open(_gate_a, tower_a_disabled)
	_set_gate_open(_gate_b, tower_b_disabled)
	var carried_weapons: Array[StringName] = []
	for weapon: WeaponData in player.weapons.owned:
		carried_weapons.append(weapon.id)
	player.respawn(_checkpoint_position)
	for weapon_id in carried_weapons:
		if not player.weapons.has_weapon(weapon_id):
			player.weapons.give_weapon(weapon_id)
	if tower_b_disabled:
		_set_phase(&"exit")
	else:
		_set_phase(&"tower_b")


func current_step() -> StringName:
	return phase


func step_ids() -> Array[StringName]:
	return [&"tower_a", &"tower_b", &"exit", &"done"]


func _on_tower_a_activated() -> void:
	if phase != &"tower_a" or finished_run:
		return
	tower_a_disabled = true
	stats["towers_disabled"] = 1
	_set_gate_open(_gate_a, true)
	_save_checkpoint(&"tower_a", &"CheckpointA")
	_set_phase(&"tower_b")


func _on_tower_b_activated() -> void:
	if phase != &"tower_b" or finished_run:
		return
	tower_b_disabled = true
	stats["towers_disabled"] = 2
	_set_gate_open(_gate_b, true)
	_save_checkpoint(&"tower_b", &"CheckpointB")
	_set_phase(&"exit")


func _save_checkpoint(id: StringName, marker_name: String) -> void:
	checkpoint_id = id
	var marker := get_node("../Checkpoints/" + marker_name) as Node3D
	_checkpoint_position = marker.global_transform
	checkpoint_reached.emit(id)


func _set_gate_open(gate: Node3D, open: bool) -> void:
	var barrier := gate.get_node("Barrier") as StaticBody3D
	var collision := barrier.get_node("Collision") as CollisionShape3D
	barrier.visible = not open
	collision.set_deferred(&"disabled", open)


func _set_phase(next: StringName) -> void:
	phase = next
	phase_changed.emit(next)


func _on_exit_body_entered(body: Node3D) -> void:
	if body is FpsPlayer and phase == &"exit":
		_complete()


func _complete() -> void:
	if finished_run or not tower_a_disabled or not tower_b_disabled:
		return
	finished_run = true
	_set_phase(&"done")
	stats["time"] = _clock
	completed.emit(stats.duplicate(true))
