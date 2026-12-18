extends Node
## D-40 test fixture: a minimal V2 mission that implements the full mission contract
## (docs/plan.md D-40 "任务合约扩展") so tests/v2/v2_campaign_check.gd can chain campaign missions
## without the real M2 / M3 scenes. The check drives it directly: win(), fail(), reach_checkpoint().

signal completed(stats: Dictionary)
signal failed(stats: Dictionary)
signal checkpoint_reached(id: StringName)

@export var mission_id: StringName = &"fixture"

var stats: Dictionary = {}
var player: FpsPlayer
var start_count: int = 0
var restore_count: int = 0
var checkpoint_id: StringName = &""
var checkpoint_position: Vector3 = Vector3.ZERO


func _ready() -> void:
	add_to_group(&"v2_mission")


func start_mission(new_player: FpsPlayer) -> void:
	player = new_player
	start_count += 1
	stats = {
		"mission_id": mission_id,
		"time": 0.0,
		"kills": 0,
		"melee_kills": 0,
		"damage_taken": 0.0,
		"armor_gained": 0.0,
		"peak_alive": 0,
		"seed": 1,
	}


func objective_info() -> Dictionary:
	return { "id": &"fixture", "text": "测试任务", "target": null, "progress": -1.0 }


func has_checkpoint() -> bool:
	return checkpoint_id != &""


func restore_checkpoint(new_player: FpsPlayer) -> void:
	restore_count += 1
	new_player.global_position = checkpoint_position


func reach_checkpoint(id: StringName, at: Vector3) -> void:
	checkpoint_id = id
	checkpoint_position = at
	checkpoint_reached.emit(id)


func win(time: float, kills: int, damage: float, extra: Dictionary = {}) -> void:
	stats["time"] = time
	stats["kills"] = kills
	stats["damage_taken"] = damage
	stats.merge(extra, true)
	completed.emit(stats.duplicate())


func fail(reason: String) -> void:
	stats["fail_reason"] = reason
	failed.emit(stats.duplicate())
