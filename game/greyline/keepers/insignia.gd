extends MeshInstance3D
## The mission chooses the station. Only this surface and the spent casting
## change here. The collision, body, mask and attack warnings remain shared.

const LINK: NodePath = ^"Model/MantleAnchor/Mantle/Insignia"
const ORDER: Array[StringName] = [
	&"field_belfry",
	&"field_foundry",
	&"field_railyard",
	&"field_reliquary",
	&"field_dawn",
]

@export var stations: Array[ArrayMesh] = []


func _ready() -> void:
	var actor: Node3D = get_node(^"../../../..")
	if actor is RigidBody3D:
		return
	var source: Node = actor.get_parent()
	while source != null and not source is GameLevel:
		source = source.get_parent()
	if source != null:
		var index: int = ORDER.find((source as GameLevel).level_id)
		if index == ORDER.size() - 1 and actor.get_meta(&"segment", &"") != &"lever":
			index += 1
		if index >= 0 and index < stations.size():
			mesh = stations[index]
	if actor.has_signal(&"corpse_launched"):
		actor.connect(&"corpse_launched", _carry_over)


func _carry_over(body: Node3D) -> void:
	var clasp: MeshInstance3D = body.get_node_or_null(LINK) as MeshInstance3D
	if clasp != null:
		clasp.mesh = mesh
