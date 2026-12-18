extends StaticBody3D
## Drop tile for ArenaCore (SQ-MAP34 finish). Keeps the contract SQ-ENEMY drives: group
## `arena_tile`, meta `ring` / `index`, warn(seconds) -> drop() -> restore(), is_dropped(), and the
## optional `tile_radius` (judgement + telegraph radius). Visual: the tile top (`Mesh`), a gold
## outer trim (`Trim`) and a red warning outline (`Warn`) that flashes while `warn` runs.
## The scene root stays fixed on the disc; only visibility and collision change.

@export var tile_radius: float = 4.0

var _dropped: bool = false
var _warn_left: float = 0.0

@onready var _mesh: MeshInstance3D = get_node_or_null(^"Mesh") as MeshInstance3D
@onready var _trim: MeshInstance3D = get_node_or_null(^"Trim") as MeshInstance3D
@onready var _warn: MeshInstance3D = get_node_or_null(^"Warn") as MeshInstance3D


func _ready() -> void:
	if _warn != null:
		_warn.visible = false


func warn(seconds: float) -> void:
	_warn_left = maxf(seconds, 0.0)
	if _warn != null:
		_warn.visible = _warn_left > 0.0


func drop() -> void:
	_dropped = true
	_warn_left = 0.0
	collision_layer = 0
	if _mesh != null:
		_mesh.visible = false
	if _trim != null:
		_trim.visible = false
	if _warn != null:
		_warn.visible = false


func restore() -> void:
	_dropped = false
	_warn_left = 0.0
	collision_layer = 1
	if _mesh != null:
		_mesh.visible = true
	if _trim != null:
		_trim.visible = true
	if _warn != null:
		_warn.visible = false


func is_dropped() -> bool:
	return _dropped


func _process(delta: float) -> void:
	if _warn_left > 0.0:
		_warn_left -= delta
		if _warn != null:
			_warn.visible = fmod(_warn_left, 0.3) > 0.15
		if _warn_left <= 0.0 and _warn != null:
			_warn.visible = false
