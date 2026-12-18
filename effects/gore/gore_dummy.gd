extends StaticBody3D
## Capsule target for GoreDemo. Stands in for an enemy (group "enemy") so GoreFX bleeds it.
## knock_down() hides it after a kill (the gibs or the pool remain); stand_up() restores it.

@onready var _mesh: Node3D = $Mesh as Node3D


func _ready() -> void:
	add_to_group(&"enemy")


func knock_down(info: HitInfo) -> void:
	if info.overkill or info.tier >= HitInfo.TIER_EXECUTION:
		_mesh.visible = false
	else:
		# Simple fallen pose for T3: the body tips over along the attack direction.
		_mesh.rotation = Vector3(deg_to_rad(-86.0), atan2(-info.direction.x, -info.direction.z), 0.0)
		_mesh.position = Vector3(0.0, 0.38, 0.0)


func stand_up() -> void:
	_mesh.visible = true
	_mesh.rotation = Vector3.ZERO
	_mesh.position = Vector3.ZERO
