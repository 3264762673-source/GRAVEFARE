extends RefCounted
## The Yard keeps its cast list on a plain RuntimeMonsterPrewarm node.
## First Light uses that same name for the actual offstage viewport.
## Subscribe only to an authored draw stage and never create a second one.


static func find(level: Node) -> Node3D:
	for path: NodePath in [^"MonsterPrewarm", ^"RuntimeMonsterPrewarm"]:
		var stage: Node3D = level.get_node_or_null(path) as Node3D
		if stage != null and stage.get_node_or_null(^"View/Camera") is Camera3D:
			return stage
	return null
