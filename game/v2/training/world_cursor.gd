extends Node3D
## World cursor of the training room (docs/design_v2.md §13.3 "光标引导"): a glowing arrow above the
## current target plus a pulsing ring on the floor under it. Presentation only: the training
## controller calls `point_at()` every frame with the target of its current objective (the same
## objective_info() the HUD line, marker and edge arrow read). The node's own position is the target
## position on the floor; the arrow hangs above it.

@export var arrow_height: float = 2.6
@export var bob_height: float = 0.18
@export var bob_speed: float = 4.0
@export var ring_pulse: float = 0.12

var target: Node3D
var _t: float = 0.0

@onready var arrow: Node3D = $Arrow
@onready var ring: Node3D = $Ring


func _ready() -> void:
	visible = false


## Follow `node` (null hides the cursor). `height` overrides the arrow height for this target;
## `ring_scale` sizes the floor ring (move goal ring vs. enemy footprint).
func point_at(node: Node3D, height: float = -1.0, ring_scale: float = 1.0) -> void:
	target = node if node != null and is_instance_valid(node) and node.is_inside_tree() else null
	visible = target != null
	if target == null:
		return
	var at := target.global_position
	global_position = at
	var h := arrow_height if height < 0.0 else height
	arrow.position.y = h + sin(_t * bob_speed) * bob_height
	ring.scale = Vector3.ONE * ring_scale * (1.0 + sin(_t * 5.0) * ring_pulse)


func _process(delta: float) -> void:
	_t += delta
	arrow.rotation.y = _t * 1.6
