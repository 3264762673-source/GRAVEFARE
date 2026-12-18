extends Node3D
## PATCH's light-leap trail: a segment from `start` to this node's position that heals allies
## standing on it by `heal_per_second` of max health, in `tick` steps, for `lifetime` seconds.

const Combat := preload("res://game/squad/heroes/squad_combat.gd")

@export var lifetime: float = 3.0
@export var width: float = 1.5
@export var heal_per_second: float = 0.05
@export var tick: float = 0.5
@export var skill_id: StringName = &"patch_leap"

var start: Vector3 = Vector3.ZERO
var finish: Vector3 = Vector3.ZERO
var _age: float = 0.0
var _next: float = 0.0


func setup(from: Vector3, to: Vector3) -> void:
	start = from
	finish = to
	global_position = (from + to) * 0.5
	var seg := Vector3(to.x - from.x, 0.0, to.z - from.z)
	if seg.length() > 0.01:
		global_basis = Basis.looking_at(seg.normalized(), Vector3.UP)
	var mesh: Node3D = get_node_or_null(^"Mesh") as Node3D
	if mesh != null:
		mesh.scale = Vector3(1.0, 1.0, maxf(seg.length(), 0.5))
	_next = 0.0


func _physics_process(delta: float) -> void:
	_age += delta
	if _age >= lifetime:
		queue_free()
		return
	_next -= delta
	if _next > 0.0:
		return
	_next += tick
	for node in get_tree().get_nodes_in_group(&"squad_hero"):
		var h := node as SquadHero
		if h == null or not h.is_alive() or h.is_downed():
			continue
		if _distance_to_segment(h.global_position) <= width:
			h.heal(h.max_health() * heal_per_second * tick, skill_id)


func _distance_to_segment(p: Vector3) -> float:
	var a := Vector2(start.x, start.z)
	var b := Vector2(finish.x, finish.z)
	var q := Vector2(p.x, p.z)
	var ab: Vector2 = b - a
	var t: float = 0.0
	if ab.length_squared() > 0.0001:
		t = clampf((q - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
	return q.distance_to(a + ab * t)
