class_name D55M7Mission
extends Node
## D55-M7 "静默兵工库": power wing -> key wing -> central blast door -> exit.

signal completed(stats: Dictionary)
signal checkpoint_reached(id: StringName)

@export var seed_value: int = 5507
@export var max_alive_enemies: int = 22
@export_group("Encounters")
@export_range(1, 8, 1) var power_wave_count: int = 4
@export_range(1, 8, 1) var key_wave_count: int = 4
@export_range(1, 6, 1) var final_wave_count: int = 3

var stats: Dictionary = {}
var player: Node3D
var level: Node3D
var power_disabled: bool = false
var key_carried: bool = false
var central_door_open: bool = false
var secret_found: bool = false
var finished_run: bool = false
var checkpoint_id: StringName = &""
var _checkpoint: Dictionary = {}
var _elapsed: float = 0.0
var _power_wave_started: bool = false
var _power_wave_cleared: bool = false
var _key_wave_started: bool = false
var _key_wave_cleared: bool = false
var _final_wave_started: bool = false
var _final_wave_cleared: bool = false
var _power_pending_spawns: int = 0
var _key_pending_spawns: int = 0
var _final_pending_spawns: int = 0
var _spawn_generation: int = 0
var _spawn_index: int = 0

@onready var power_relay: D55M7Interactable = (
		get_node("../Interactables/PowerRelay") as D55M7Interactable
)
@onready var armory_key: D55M7Interactable = (
		get_node("../Interactables/ArmoryKey") as D55M7Interactable
)
@onready var central_panel: D55M7Interactable = (
		get_node("../Interactables/CentralPanel") as D55M7Interactable
)
@onready var secret_panel: D55M7Interactable = (
		get_node("../Interactables/SecretPanel") as D55M7Interactable
)
@onready var central_door: D55M7Gate = get_node("../Doors/CentralBlastDoor") as D55M7Gate
@onready var power_return_gate: D55M7Gate = get_node("../Doors/PowerReturnGate") as D55M7Gate
@onready var key_return_gate: D55M7Gate = get_node("../Doors/KeyReturnGate") as D55M7Gate
@onready var secret_gate: D55M7Gate = get_node("../Doors/SecretResupplyGate") as D55M7Gate
@onready var power_feeder: Node3D = get_node("../Landmarks/PowerFeeder") as Node3D
@onready var exit_node: Node3D = get_node("../Exit") as Node3D
@onready var check_power: Marker3D = get_node("../Checkpoints/AfterPower") as Marker3D
@onready var check_key: Marker3D = get_node("../Checkpoints/AfterKey") as Marker3D
@onready var encounters: Node3D = get_node("../Encounters") as Node3D
@onready var power_trigger: Area3D = get_node("../EncounterTriggers/PowerWing") as Area3D
@onready var key_trigger: Area3D = get_node("../EncounterTriggers/KeyWing") as Area3D
@onready var final_trigger: Area3D = get_node("../EncounterTriggers/FinalPocket") as Area3D


func _ready() -> void:
	add_to_group(&"v2_mission")
	add_to_group(&"d54_mission")
	power_relay.activated.connect(_on_interaction)
	armory_key.activated.connect(_on_interaction)
	central_panel.activated.connect(_on_interaction)
	secret_panel.activated.connect(_on_interaction)
	exit_node.connect(&"reached", _on_exit_reached)
	CombatEvents.enemy_killed.connect(_on_enemy_killed)
	power_trigger.body_entered.connect(_on_power_trigger_entered)
	key_trigger.body_entered.connect(_on_key_trigger_entered)
	final_trigger.body_entered.connect(_on_final_trigger_entered)


func start_mission(new_player: Node3D) -> void:
	player = new_player
	level = get_parent() as Node3D
	_elapsed = 0.0
	power_disabled = false
	key_carried = false
	central_door_open = false
	secret_found = false
	finished_run = false
	checkpoint_id = &""
	_checkpoint.clear()
	_power_wave_started = false
	_power_wave_cleared = false
	_key_wave_started = false
	_key_wave_cleared = false
	_final_wave_started = false
	_final_wave_cleared = false
	_power_pending_spawns = 0
	_key_pending_spawns = 0
	_final_pending_spawns = 0
	_spawn_generation += 1
	_spawn_index = 0
	stats = {
		"mission_id": &"d55_silent_arsenal",
		"time": 0.0,
		"kills": 0,
		"melee_kills": 0,
		"damage_taken": 0.0,
		"armor_gained": 0.0,
		"peak_alive": 0,
		"seed": seed_value,
		"secrets_found": 0,
		"secrets_total": 1,
	}
	var stager: Node = get_node_or_null("../LoadStager")
	if stager != null:
		stager.call(&"begin")
	power_relay.set_used(false)
	power_relay.set_enabled(true)
	armory_key.set_used(false)
	armory_key.set_enabled(true)
	central_panel.set_used(false)
	central_panel.set_enabled(false)
	secret_panel.set_used(false)
	secret_panel.set_enabled(true)
	central_door.set_opened(false, true)
	power_return_gate.set_opened(false, true)
	key_return_gate.set_opened(false, true)
	secret_gate.set_opened(false, true)
	exit_node.call(&"set_enabled", false)
	power_trigger.set_deferred(&"monitoring", true)
	key_trigger.set_deferred(&"monitoring", true)
	final_trigger.set_deferred(&"monitoring", true)
	power_feeder.visible = true
	_reset_encounters()


func _process(delta: float) -> void:
	if player == null or finished_run:
		return
	_elapsed += delta
	stats["time"] = _elapsed
	var alive: int = alive_count()
	stats["peak_alive"] = maxi(int(stats.get("peak_alive", 0)), alive)
	_update_wave_completions()


func objective_info() -> Dictionary:
	if finished_run:
		return _info(&"done", GameText.text("d55.m7.obj.done", "Arsenal clear", {}), null)
	if not power_disabled:
		if _power_wave_started and not _power_wave_cleared:
			return _info(
					&"power",
					GameText.text(
							"d55.m7.obj.clear_power",
							"Clear the power room · {count} left",
							{ "count": _alive_in_wave(&"power") + _power_pending_spawns }
					),
					power_relay
			)
		return _info(&"power", GameText.text("d55.m7.obj.power", "Cut power to the relay in the left wing", {}), power_relay)
	if not key_carried:
		if _key_wave_started and not _key_wave_cleared:
			return _info(
					&"key",
					GameText.text(
							"d55.m7.obj.clear_key",
							"Clear the key room · {count} left",
							{ "count": _alive_in_wave(&"key") + _key_pending_spawns }
					),
					armory_key
			)
		return _info(&"key", GameText.text("d55.m7.obj.key", "Retrieve the arsenal key from the right wing", {}), armory_key)
	if not central_door_open:
		return _info(
				&"central_door",
				GameText.text("d55.m7.obj.central_door", "Return to the hub and open the central gate", {}),
				central_panel
		)
	if _final_wave_started and not _final_wave_cleared:
		return _info(
				&"exit",
				GameText.text(
						"d55.m7.obj.clear_final",
						"Clear the exit corridor · {count} left",
						{ "count": _alive_in_wave(&"final") + _final_pending_spawns }
				),
				exit_node
		)
	return _info(&"exit", GameText.text("d55.m7.obj.exit", "Follow the central corridor to the exit", {}), exit_node)


func _info(id: StringName, text: String, target: Node3D) -> Dictionary:
	return { "id": id, "text": text, "target": target, "progress": -1.0 }


func step_ids() -> Array[StringName]:
	return [&"power", &"key", &"central_door", &"exit", &"done"]


func has_checkpoint() -> bool:
	return not _checkpoint.is_empty()


func restore_checkpoint(new_player: Node3D) -> void:
	if _checkpoint.is_empty():
		return
	player = new_player
	var transform: Transform3D = _checkpoint.get("transform", Transform3D.IDENTITY)
	player.global_transform = Transform3D(
			Basis(Vector3.UP, transform.basis.get_euler().y),
			transform.origin
	)
	player.set(&"velocity", Vector3.ZERO)
	_clear_encounters()
	var saved_power: bool = bool(_checkpoint.get("power", false))
	var saved_key: bool = bool(_checkpoint.get("key", false))
	var saved_door: bool = bool(_checkpoint.get("door", false))
	power_disabled = saved_power
	key_carried = saved_key
	central_door_open = saved_door
	power_relay.set_used(saved_power)
	armory_key.set_used(saved_key)
	central_panel.set_used(saved_door)
	central_panel.set_enabled(saved_power and saved_key and not saved_door)
	power_feeder.visible = not saved_power
	power_return_gate.set_opened(saved_power, true)
	key_return_gate.set_opened(saved_key, true)
	central_door.set_opened(saved_door, true)
	secret_found = bool(_checkpoint.get("secret", false))
	secret_panel.set_used(secret_found)
	secret_gate.set_opened(secret_found, true)
	_power_wave_started = saved_power
	_power_wave_cleared = saved_power
	_key_wave_started = saved_key
	_key_wave_cleared = saved_key
	_final_wave_started = false
	_final_wave_cleared = false
	_power_pending_spawns = 0
	_key_pending_spawns = 0
	_final_pending_spawns = 0
	_spawn_generation += 1
	power_trigger.set_deferred(&"monitoring", not saved_power)
	key_trigger.set_deferred(&"monitoring", not saved_key)
	final_trigger.set_deferred(&"monitoring", true)
	finished_run = false
	_refresh_exit()


func alive_count() -> int:
	var count: int = 0
	for node in encounters.get_children():
		if node.has_method(&"is_alive") and bool(node.call(&"is_alive")):
			count += 1
	return count


func _on_interaction(action: StringName, actor: Node3D) -> void:
	if actor != player or finished_run:
		return
	match action:
		&"power_relay":
			if power_disabled or not _power_wave_cleared:
				return
			power_disabled = true
			power_relay.set_used(true)
			power_feeder.visible = false
			power_return_gate.set_opened(true)
			_save_checkpoint(&"power", check_power)
			_refresh_door_access()
		&"armory_key":
			if key_carried or not _key_wave_cleared:
				return
			key_carried = true
			armory_key.set_used(true)
			key_return_gate.set_opened(true)
			_save_checkpoint(&"key", check_key)
			_refresh_door_access()
		&"central_panel":
			if not (power_disabled and key_carried) or central_door_open:
				return
			central_door_open = true
			central_panel.set_used(true)
			central_door.set_opened(true)
			_refresh_exit()
		&"secret_resupply":
			if secret_found:
				return
			secret_found = true
			secret_panel.set_used(true)
			secret_gate.set_opened(true)
			stats["secrets_found"] = 1
		_:
			return


func _refresh_door_access() -> void:
	central_panel.set_enabled(
			power_disabled
			and _power_wave_cleared
			and key_carried
			and _key_wave_cleared
			and not central_door_open
	)


func _on_power_trigger_entered(body: Node3D) -> void:
	if body == player:
		_begin_wave(&"power")


func _on_key_trigger_entered(body: Node3D) -> void:
	if body == player:
		_begin_wave(&"key")


func _on_final_trigger_entered(body: Node3D) -> void:
	if body == player and central_door_open:
		_begin_wave(&"final")


func _begin_wave(id: StringName) -> void:
	match id:
		&"power":
			if _power_wave_started or _power_wave_cleared:
				return
			_power_wave_started = true
			power_relay.set_enabled(false)
			power_trigger.set_deferred(&"monitoring", false)
			GameState.notify(
					&"d55.m7.wave_power",
					GameText.text("d55.m7.wave.power", "Power room sealed! Xenos incoming!", {}),
					{}
			)
		&"key":
			if _key_wave_started or _key_wave_cleared:
				return
			_key_wave_started = true
			armory_key.set_enabled(false)
			key_trigger.set_deferred(&"monitoring", false)
			GameState.notify(
					&"d55.m7.wave_key",
					GameText.text("d55.m7.wave.key", "Ambush! Clear the room to reach the key.", {}),
					{}
			)
		&"final":
			if _final_wave_started or _final_wave_cleared:
				return
			_final_wave_started = true
			final_trigger.set_deferred(&"monitoring", false)
			GameState.notify(
					&"d55.m7.wave_final",
					GameText.text("d55.m7.wave.final", "Guards are blocking the exit!", {}),
					{}
			)
		_:
			return
	var points: Array[Vector3] = _spawn_points(id)
	var spawn_total: int = mini(_wave_count(id), points.size())
	match id:
		&"power":
			_power_pending_spawns = spawn_total
		&"key":
			_key_pending_spawns = spawn_total
		&"final":
			_final_pending_spawns = spawn_total
	var generation: int = _spawn_generation
	for i in spawn_total:
		if i > 0:
			await get_tree().process_frame
		if generation != _spawn_generation or player == null or finished_run:
			return
		_spawn_enemy(points[i], id)
		match id:
			&"power":
				_power_pending_spawns -= 1
			&"key":
				_key_pending_spawns -= 1
			&"final":
				_final_pending_spawns -= 1


func _spawn_points(id: StringName) -> Array[Vector3]:
	match id:
		&"power":
			return [
				Vector3(-19.0, 0.0, -5.0),
				Vector3(-23.0, 0.0, -5.0),
				Vector3(-19.0, 0.0, 4.0),
				Vector3(-23.0, 0.0, 4.0),
			]
		&"key":
			return [
				Vector3(19.0, 0.0, -5.0),
				Vector3(23.0, 0.0, -5.0),
				Vector3(19.0, 0.0, 4.0),
				Vector3(23.0, 0.0, 4.0),
			]
		&"final":
			return [
				Vector3(-1.8, 0.0, -13.0),
				Vector3(1.8, 0.0, -13.0),
				Vector3(0.0, 0.0, -16.0),
			]
	return []


func _wave_count(id: StringName) -> int:
	match id:
		&"power":
			return power_wave_count
		&"key":
			return key_wave_count
		&"final":
			return final_wave_count
	return 0


func _spawn_enemy(at: Vector3, segment: StringName) -> void:
	var scene: PackedScene = load("res://game/v2/enemies/Xeno.tscn") as PackedScene
	if scene == null:
		push_error("D55-M7 could not load the existing Xeno scene")
		return
	var enemy: Node3D = scene.instantiate() as Node3D
	_spawn_index += 1
	enemy.name = "M7_%s_%02d" % [String(segment), _spawn_index]
	enemy.set_meta(&"segment", segment)
	enemy.set_meta(&"kind", &"xeno")
	encounters.add_child(enemy)
	enemy.global_position = at
	var light: Light3D = enemy.get_node_or_null("SilhouetteFill") as Light3D
	if light != null:
		light.distance_fade_enabled = true
		light.distance_fade_begin = 20.0
		light.distance_fade_length = 4.0
	var toward_player: Vector3 = player.global_position - at
	enemy.rotation.y = atan2(-toward_player.x, -toward_player.z)
	GameState.register_enemies(1)
	enemy.call(&"setup_swarm", player, false, Vector3.INF)


func _alive_in_wave(segment: StringName) -> int:
	var count: int = 0
	for node in encounters.get_children():
		if (
				node.get_meta(&"segment", &"") == segment
				and node.has_method(&"is_alive")
				and bool(node.call(&"is_alive"))
		):
			count += 1
	return count


func _update_wave_completions() -> void:
	if (
			_power_wave_started
			and not _power_wave_cleared
			and _power_pending_spawns == 0
			and _alive_in_wave(&"power") == 0
	):
		_power_wave_cleared = true
		power_relay.set_enabled(true)
		GameState.notify(
				&"d55.m7.power_clear",
				GameText.text("d55.m7.wave.power_clear", "Power room clear. Relay unlocked.", {}),
				{}
		)
	if (
			_key_wave_started
			and not _key_wave_cleared
			and _key_pending_spawns == 0
			and _alive_in_wave(&"key") == 0
	):
		_key_wave_cleared = true
		armory_key.set_enabled(true)
		GameState.notify(
				&"d55.m7.key_clear",
				GameText.text("d55.m7.wave.key_clear", "Room clear. Pick up the key.", {}),
				{}
		)
	if (
			_final_wave_started
			and not _final_wave_cleared
			and _final_pending_spawns == 0
			and _alive_in_wave(&"final") == 0
	):
		_final_wave_cleared = true
		GameState.notify(
				&"d55.m7.final_clear",
				GameText.text("d55.m7.wave.final_clear", "Corridor clear. Head for the exit.", {}),
				{}
		)
	_refresh_door_access()
	_refresh_exit()


func _save_checkpoint(id: StringName, marker: Marker3D) -> void:
	checkpoint_id = id
	_checkpoint = {
		"id": id,
		"transform": marker.global_transform,
		"power": power_disabled,
		"key": key_carried,
		"door": central_door_open,
		"secret": secret_found,
		"power_wave": _power_wave_cleared,
		"key_wave": _key_wave_cleared,
	}
	checkpoint_reached.emit(id)


func _refresh_exit() -> void:
	exit_node.call(
			&"set_enabled",
			central_door_open
			and _final_wave_started
			and _final_wave_cleared
			and alive_count() == 0
			and not finished_run
	)


func _on_exit_reached() -> void:
	if (
			not central_door_open
			or not _final_wave_started
			or not _final_wave_cleared
			or finished_run
			or alive_count() > 0
	):
		return
	finished_run = true
	stats["time"] = _elapsed
	stats["mission_id"] = &"d55_silent_arsenal"
	completed.emit(stats.duplicate(true))


func _on_enemy_killed(enemy: Node3D, info: HitInfo) -> void:
	if player == null or level == null or enemy == null or not level.is_ancestor_of(enemy):
		return
	stats["kills"] = int(stats.get("kills", 0)) + 1
	if info != null and info.is_melee and info.weapon_id != &"parry":
		stats["melee_kills"] = int(stats.get("melee_kills", 0)) + 1
		var gained: float = float(player.call(&"add_armor", float(player.get(&"melee_kill_armor"))))
		stats["armor_gained"] = float(stats.get("armor_gained", 0.0)) + gained
	_refresh_exit()


func _reset_encounters() -> void:
	_clear_encounters()
	for node in encounters.get_children():
		if node is Node3D:
			node.visible = false


func _clear_encounters() -> void:
	for node in encounters.get_children():
		if node.has_method(&"is_alive"):
			node.queue_free()
