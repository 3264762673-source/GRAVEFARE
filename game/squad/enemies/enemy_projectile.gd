extends CharacterBody3D
## Enemy projectile (collision layer 8 "enemy_projectile"; mask world 1, heroes 2, hero cover 9).
## Flies straight or homes on a hero, damages the hero it touches through take_damage() and
## disappears on the first solid contact. With `blast_radius` > 0 it explodes on contact and
## damages every hero inside that radius (bosses telegraph the same radius).

signal impacted(position: Vector3)

@export var life: float = 6.0
## Degrees per second a homing projectile turns towards its target.
@export var homing_turn: float = 70.0
@export var blast_radius: float = 0.0
## Roll speed of the visual around the travel axis (rad/s).
@export var spin_speed: float = 6.0

var shooter: Node3D
var direction: Vector3 = Vector3.FORWARD
var speed: float = 8.0
var damage: float = 10.0
var source_id: StringName = &"enemy"
## Attack id of the shooter's move (judgment log for telegraph = judgment checks).
var attack_id: StringName = &""
var homing_target: Node3D
var _done: bool = false


func _ready() -> void:
	add_to_group(&"enemy_projectile")


func launch(from: Node3D, dir: Vector3, travel_speed: float, hit_damage: float, source: StringName,
		homing: Node3D = null) -> void:
	shooter = from
	direction = dir.normalized()
	speed = travel_speed
	damage = hit_damage
	source_id = source
	homing_target = homing
	if shooter is PhysicsBody3D:
		add_collision_exception_with(shooter as PhysicsBody3D)
	_orient()


## Long shapes (laser bolts, missiles) are authored along -Z.
func _orient() -> void:
	if direction.length() < 0.001 or not is_inside_tree():
		return
	var up: Vector3 = Vector3.UP if absf(direction.dot(Vector3.UP)) < 0.98 else Vector3.RIGHT
	global_basis = Basis.looking_at(direction, up)


func _physics_process(delta: float) -> void:
	if _done:
		return
	life -= delta
	if life <= 0.0:
		_explode(global_position, null)
		return
	if homing_target != null and is_instance_valid(homing_target) and homing_target.is_inside_tree():
		var aim: Vector3 = homing_target.global_position + Vector3.UP * 1.0
		if homing_target.has_method(&"aim_origin"):
			aim = homing_target.call(&"aim_origin")
		var want: Vector3 = (aim - global_position).normalized()
		var max_turn: float = deg_to_rad(homing_turn) * delta
		var angle: float = direction.angle_to(want)
		if angle > 0.0001:
			direction = direction.slerp(want, minf(1.0, max_turn / angle)).normalized()
		_orient()
	if spin_speed != 0.0:
		rotate_object_local(Vector3.FORWARD, spin_speed * delta)
	var collision: KinematicCollision3D = move_and_collide(direction * speed * delta)
	if collision == null:
		return
	_explode(collision.get_position(), collision.get_collider() as Node)


func _explode(at: Vector3, body: Node) -> void:
	_done = true
	if blast_radius > 0.0:
		if shooter != null and is_instance_valid(shooter) and shooter.has_method(&"log_judgment"):
			shooter.call(&"log_judgment", attack_id, blast_radius)
		for node: Node in get_tree().get_nodes_in_group(&"squad_hero"):
			var hero: Node3D = node as Node3D
			if hero == null:
				continue
			var off: Vector3 = hero.global_position - at
			var vertical: float = absf(off.y)
			off.y = 0.0
			# Same rule as SquadEnemy.damage_heroes_in_radius: hero origin within the radius.
			if off.length() <= blast_radius and vertical <= 3.0:
				_damage(hero)
	elif body != null and body.is_in_group(&"squad_hero"):
		_damage(body as Node3D)
	impacted.emit(at)
	queue_free()


func _damage(hero: Node3D) -> void:
	if hero == null or not hero.has_method(&"take_damage"):
		return
	if hero.has_method(&"is_downed") and bool(hero.call(&"is_downed")):
		return
	var from: Vector3 = shooter.global_position if shooter != null and is_instance_valid(shooter) else global_position
	hero.call(&"take_damage", damage, from, source_id)
