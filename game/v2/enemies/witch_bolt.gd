extends Node3D
## M5 witch projectiles (docs/design_v2.md §18.3): the psychic bolt (`normal`, blockable) and the
## heavy blue spear (`parry`). Flies straight and sweeps a ray each physics step (world + player),
## like the spitter's acid. On the marine it goes through FpsPlayer.resolve_enemy_attack with the
## witch as the attacker, so her on_parried / on_blocked hooks run (a parried spear is reflected
## by the witch: 150 damage and a stagger). A dodge lets it fly on.

@export var lifetime: float = 3.0
@export var hit_radius: float = 0.55
@export var bolt_color: Color = Color(0.85, 0.3, 1.0)
@export var spear_color: Color = Color(0.3, 0.65, 1.0)

var shooter: Node3D
var target: Node3D
var velocity: Vector3 = Vector3.ZERO
var damage: float = 10.0
var kind: StringName = &"normal"
var heavy: bool = false
## Defence result against the marine (&"" until it reached the marine).
var last_result: StringName = &""
var _age: float = 0.0
var _ignore_player: bool = false
var _exclude: Array[RID] = []

@onready var _core: MeshInstance3D = $Core
@onready var _glow: OmniLight3D = $Glow


func launch(
		by: Node3D,
		at: Node3D,
		v: Vector3,
		dmg: float,
		attack_kind: StringName,
		is_heavy: bool
) -> void:
	shooter = by
	target = at
	velocity = v
	damage = dmg
	kind = attack_kind
	heavy = is_heavy
	if by is CollisionObject3D:
		_exclude.append((by as CollisionObject3D).get_rid())
	var color := spear_color if heavy else bolt_color
	var mat := (_core.material_override as StandardMaterial3D).duplicate() as StandardMaterial3D
	mat.albedo_color = color
	mat.emission = color
	_core.material_override = mat
	_glow.light_color = color
	if heavy:
		_core.scale = Vector3(1.2, 1.2, 3.2)
	if absf(v.normalized().dot(Vector3.UP)) < 0.99:
		look_at(global_position + v, Vector3.UP)


func _physics_process(delta: float) -> void:
	_age += delta
	if _age >= lifetime:
		queue_free()
		return
	var from := global_position
	var to := from + velocity * delta
	var player := get_tree().get_first_node_in_group(&"player") as FpsPlayer
	if player != null and player.alive and not _ignore_player:
		var chest := player.global_position + Vector3(0, 1.0, 0)
		if (
				Geometry3D.get_closest_point_to_segment(chest, from, to).distance_to(chest)
				<= hit_radius
		):
			var attacker: Node3D = (
					shooter if shooter != null and is_instance_valid(shooter)
					else self
			)
			if player.defence_enabled:
				last_result = player.resolve_enemy_attack(attacker, damage, kind, &"xeno_witch")
			else:
				player.take_damage(damage, from, &"xeno_witch")
				last_result = &"hit"
			if (
					last_result == &"dodged"
					or last_result == &"perfect_dodge"
					or last_result == &"immune"
			):
				_ignore_player = true
				_exclude.append(player.get_rid())
			else:
				queue_free()
				return
	var query := PhysicsRayQueryParameters3D.create(from, to, 1, _exclude)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		queue_free()
		return
	global_position = to
