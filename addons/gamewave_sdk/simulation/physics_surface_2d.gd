@tool
class_name PhysicsSurface2D
extends Resource

## @experimental: Opt-in typed simulation API. Default games use MoveSync _move_* callbacks.
## Game-defined meanings. Author as metadata/gamewave_surface on a 2D collider.
## Empty id uses the collider's scene path and native shape index instead.
@export var id: StringName
@export_flags_2d_physics var flags: int = 0
@export_flags_2d_physics var contents: int = 0


func is_valid() -> bool:
	return id.length() <= 128 and flags >= 0 and flags <= 4294967295 \
		and contents >= 0 and contents <= 4294967295
