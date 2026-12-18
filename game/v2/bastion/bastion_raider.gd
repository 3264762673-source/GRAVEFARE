class_name BastionRaider
extends XenoEnemy
## M3 terminal raider (docs/design_v2.md §15.4 segment 3): a V2 xeno that goes for the data terminal
## (`decoy`) instead of the marine while the upload runs. It turns on the marine only when he stands
## in its way (within `engage_radius`); next to the console it bites through decoy.take_bite (the
## terminal owns durability, the mission owns failure). Without a live decoy it is a plain xeno.

@export var engage_radius: float = 2.2
@export var bite_reach: float = 2.1
@export var bite_interval: float = 1.4
@export var bite_damage: float = 3.0

var decoy: Node3D
var _bite_left: float = 0.5


func set_decoy(node: Node3D) -> void:
	decoy = node
	add_to_group(&"v2b_raider")


func going_for_decoy() -> bool:
	return (
			decoy != null
			and is_instance_valid(decoy)
			and bool(decoy.call(&"accepts_bites"))
	)


func _chase(delta: float) -> Vector3:
	if not going_for_decoy():
		return super._chase(delta)
	if target != null and _target_distance() <= engage_radius:
		return super._chase(delta)
	var to := decoy.global_position - global_position
	to.y = 0.0
	if to.length() <= bite_reach:
		if to.length() > 0.01:
			_face_dir(to.normalized(), delta)
		_bite_left -= delta
		if _bite_left <= 0.0:
			_bite_left = bite_interval
			_play(&"slap", 2.0)
			decoy.call(&"take_bite", bite_damage, self)
		return Vector3.ZERO
	_repath -= delta
	if _repath <= 0.0:
		_repath = repath_interval
		agent.target_position = decoy.global_position
	var dir := agent.get_next_path_position() - global_position
	dir.y = 0.0
	if dir.length() < 0.05 or agent.is_navigation_finished():
		dir = to
	dir = dir.normalized()
	_face_dir(dir, delta)
	return dir * data.move_speed
