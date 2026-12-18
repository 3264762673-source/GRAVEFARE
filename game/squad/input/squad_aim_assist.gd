class_name SquadAimAssist
extends RefCounted
## Touch aim assist (design.md §3): the crosshair ray is pulled gently toward the nearest visible
## enemy inside a 6-degree cone. Keyboard and mouse never use it.

const Combat := preload("res://game/squad/heroes/squad_combat.gd")


## Returns the assisted aim point for a crosshair ray (`origin` = camera, `aim` = ray hit).
## `strength` 0..1 is how far the point moves toward the enemy (1 = snap).
static func assist(tree: SceneTree, space: PhysicsDirectSpaceState3D, origin: Vector3, aim: Vector3, cone_deg: float = 6.0, reach: float = 60.0, strength: float = 0.6) -> Vector3:
	var dir: Vector3 = aim - origin
	if dir.length() < 0.01:
		return aim
	dir = dir.normalized()
	var cos_half: float = cos(deg_to_rad(cone_deg))
	var best: Node3D = null
	var best_d: float = INF
	for e in Combat.enemies(tree):
		var p: Vector3 = Combat.enemy_point(e)
		var to: Vector3 = p - origin
		var d: float = to.length()
		if d > reach or d < 0.5 or to.normalized().dot(dir) < cos_half:
			continue
		if not Combat.line_clear(space, origin, p):
			continue
		if d < best_d:
			best_d = d
			best = e
	if best == null:
		return aim
	var target: Vector3 = Combat.enemy_point(best)
	var assisted: Vector3 = dir.slerp((target - origin).normalized(), strength)
	return origin + assisted * best_d
