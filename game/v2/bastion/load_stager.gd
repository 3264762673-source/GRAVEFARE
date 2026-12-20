extends Node
## Spreads the first-frame cost of entering M3 (performance.md 加载实测): the mission calls begin()
## from start_mission, which hides the listed groups before the first rendered frame and shows them
## back one per rendered frame, so first-use material / shader compilation and the first draw of
## the backdrop are split across frames instead of landing in one spike. Collisions and gameplay
## are unaffected (visibility only). Outside a mission (editor, surface checks) nothing is hidden.

## Node paths relative to the level root, revealed in this order (one per frame).
@export var stages: Array[NodePath] = []
## Rendered frames to wait before the first reveal.
@export var first_delay_frames: int = 1

var _pending: Array[Node3D] = []
var _wait: int = 0


func _ready() -> void:
	set_process(false)


func begin() -> void:
	_pending.clear()
	var level := get_parent()
	for path in stages:
		var node := level.get_node_or_null(path) as Node3D
		if node != null and node.visible:
			node.visible = false
			_pending.append(node)
	_wait = first_delay_frames
	set_process(not _pending.is_empty())


func is_done() -> bool:
	return _pending.is_empty()


func _process(_delta: float) -> void:
	if _wait > 0:
		_wait -= 1
		return
	if _pending.is_empty():
		set_process(false)
		return
	# A staged prop can leave the tree while the player is already moving.
	# Validate before casting, since a freed object cannot become a Node3D.
	var node: Variant = _pending.pop_front()
	if is_instance_valid(node):
		node.visible = true
