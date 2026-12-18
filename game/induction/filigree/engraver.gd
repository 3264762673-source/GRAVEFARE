extends Node
## Only the field gauntlet owns this observer. Install the relief directly
## on each new matching prop so it inherits every pose, swap and teardown.

const PROP := "res://assets/models/V2-BOLTER/V2-BOLTER.tscn"
const RELIEF := preload("res://game/induction/filigree/Wing.tscn")


func _ready() -> void:
	get_parent().child_entered_tree.connect(_decorate)


func _decorate(prop: Node) -> void:
	if prop.scene_file_path == PROP and not prop.has_node(^"Wing"):
		prop.ready.connect(_stamp.bind(prop), CONNECT_ONE_SHOT)


func _stamp(prop: Node) -> void:
	prop.add_child(RELIEF.instantiate())
