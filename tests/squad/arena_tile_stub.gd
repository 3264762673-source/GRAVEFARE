extends StaticBody3D
## Stand-in for an ArenaCore tile (SQ-VIS delivers the real one). Contract used by the
## Algorithm boss: group `arena_tile`, warn(seconds), drop(), restore(), is_dropped(),
## `tile_radius`. Records call times (game time from physics frames, so fixed-fps checks
## measure warn -> drop like a real-time run would).

@export var tile_radius: float = 3.75

var warned_at: float = -1.0
var dropped_at: float = -1.0
var restored_at: float = -1.0
var warn_seconds: float = 0.0
var _dropped: bool = false
var _warn_left: float = 0.0

@onready var _mesh: MeshInstance3D = $Mesh
@onready var _warn_mesh: MeshInstance3D = $Warn


func _ready() -> void:
	add_to_group(&"arena_tile")


func _now() -> float:
	return float(Engine.get_physics_frames()) / float(Engine.physics_ticks_per_second)


func warn(seconds: float) -> void:
	warned_at = _now()
	warn_seconds = seconds
	_warn_left = seconds
	_warn_mesh.visible = true


func drop() -> void:
	dropped_at = _now()
	_dropped = true
	_warn_mesh.visible = false
	_mesh.visible = false
	collision_layer = 0


func restore() -> void:
	restored_at = _now()
	_dropped = false
	_mesh.visible = true
	collision_layer = 1


func is_dropped() -> bool:
	return _dropped


func _process(delta: float) -> void:
	if _warn_left > 0.0:
		_warn_left -= delta
		_warn_mesh.visible = fmod(_warn_left, 0.3) > 0.15
		if _warn_left <= 0.0:
			_warn_mesh.visible = false
