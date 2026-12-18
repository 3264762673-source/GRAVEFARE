class_name ArsenalProjectile
extends Node3D
## Player projectile for the D-29 arsenal (plasma bolt, rocket, grenade). Segment raycasts every
## physics tick prevent tunnelling. Damage always goes through WeaponSystem (CombatRules).

var system: WeaponSystem
var data: WeaponData
var velocity: Vector3 = Vector3.ZERO
var bounces_left: int = 0
var fuse_left: float = 0.0
var life: float = 6.0
var _done: bool = false
## Spin of the model about its travel axis (rockets roll, grenades tumble); presentation.
@export var roll_speed: float = 0.0
@export var tumble_speed: float = 0.0
@export var trail_color: Color = Color(1.0, 0.6, 0.2)


func configure(owner_system: WeaponSystem, weapon: WeaponData, dir: Vector3) -> void:
	system = owner_system
	data = weapon
	velocity = dir.normalized() * weapon.projectile_speed
	bounces_left = weapon.projectile_bounces
	fuse_left = weapon.projectile_fuse
	_face(velocity)


func _ready() -> void:
	add_to_group(&"arsenal_projectile")


func _face(dir: Vector3) -> void:
	if dir.length() < 0.01:
		return
	var up := Vector3.UP if absf(dir.normalized().y) < 0.95 else Vector3.RIGHT
	look_at(global_position + dir, up)


func _physics_process(delta: float) -> void:
	if _done:
		return
	if system == null or not is_instance_valid(system) or not is_instance_valid(system.player):
		queue_free()
		return
	if not system.player.alive:
		queue_free()
		return
	life -= delta
	if life <= 0.0:
		queue_free()
		return
	if data.projectile_fuse > 0.0:
		fuse_left -= delta
		if fuse_left <= 0.0:
			_explode(null)
			return
	if data.projectile_gravity != 0.0:
		velocity.y -= data.projectile_gravity * delta
	var from := global_position
	var to := from + velocity * delta
	var query := PhysicsRayQueryParameters3D.create(from, to, 1 | 8, [system.player.get_rid()])
	query.collide_with_areas = true
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		global_position = to
		if tumble_speed != 0.0:
			rotate_object_local(Vector3.RIGHT, tumble_speed * delta)
		else:
			_face(velocity)
			if roll_speed != 0.0:
				rotate_object_local(Vector3.FORWARD, roll_speed * delta)
		return
	var enemy := CombatRules.enemy_of(hit.collider)
	global_position = hit.position
	if enemy != null:
		_on_enemy_hit(enemy, hit)
		return
	_on_world_hit(hit)


func _on_enemy_hit(enemy: Node3D, hit: Dictionary) -> void:
	if data.blast_radius > 0.0:
		_explode(enemy)
		return
	# Plasma: direct damage, weak spots count, then the bolt splashes out.
	var weak: bool = (hit.collider as Node).is_in_group(&"weakpoint")
	var info_dir := velocity.normalized()
	_done = true
	system.projectile_direct_hit(data, enemy, hit.position, hit.normal, info_dir)
	if weak:
		pass
	system.arsenal_event.emit(&"impact", data.id, hit.position)
	queue_free()


func _on_world_hit(hit: Dictionary) -> void:
	if bounces_left > 0:
		bounces_left -= 1
		var normal: Vector3 = hit.normal
		velocity = velocity.bounce(normal) * 0.42
		global_position = hit.position + normal * 0.06
		system.arsenal_event.emit(&"bounce", data.id, hit.position)
		return
	if data.blast_radius > 0.0:
		_explode(null)
		return
	_done = true
	CombatEvents.surface_hit.emit(hit.position, hit.normal, data.id, hit.collider)
	system.arsenal_event.emit(&"impact", data.id, hit.position)
	queue_free()


func _explode(direct: Node3D) -> void:
	_done = true
	system.detonate(data, global_position, direct)
	queue_free()
