extends StaticBody3D
## Only the Registry mission knows when the freight car is safe to board.
## An open landing has no physical barrier. The slatted grille tucks inside
## the sill and comes up again after the car leaves the lower floor.

@export_range(0.08, 0.5, 0.01) var retract_seconds: float = 0.21
@export_range(2.4, 3.2, 0.05) var pocket: float = 2.65
var docked: bool = false
var _position: float = 0.0

@onready var _barrier: CollisionShape3D = $Barrier
@onready var _grille: MultiMeshInstance3D = $Grille


func _ready() -> void:
	set_physics_process(false)


func _physics_process(delta: float) -> void:
	_position = move_toward(_position, float(docked), delta / retract_seconds)
	_fit()
	if _position == float(docked):
		set_physics_process(false)


func set_docked(open: bool, snap: bool = false) -> void:
	if docked == open and not snap:
		return
	docked = open
	_barrier.set_deferred(&"disabled", open)
	if snap:
		_position = float(docked)
		_fit()
	set_physics_process(not snap)


func _fit() -> void:
	_grille.position.y = -pocket * smoothstep(0.0, 1.0, _position)
	_grille.visible = _position < 1.0
