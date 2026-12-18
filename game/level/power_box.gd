class_name PowerBox
extends StaticBody3D
## Explosive power cabinet (design.md 规则与状态): explodes after 30 damage, or when an enemy that
## was kicked into flight hits it. Radius 4 m: 120 damage to enemies, 35 to the player, tier 4.
## The visual model swaps to its broken state and its loose panels fly out as capped rigid debris.
## In group `kickable` (plan.md M1 interface) and `damageable` (shared conventions).

signal exploded()

@export var health: float = 30.0
@export var radius: float = 4.0
@export var enemy_damage: float = 120.0
@export var player_damage: float = 35.0
## Enemies moving faster than this (m/s) when they touch the box count as "kicked into it".
@export var kicked_enemy_speed: float = 4.0
## Global cap for flying cabinet panels (design.md 同屏预算: 60 physics debris bodies).
@export var max_debris_bodies: int = 60
@export var debris_impulse: float = 7.5

var is_exploded: bool = false
var _damage_taken: float = 0.0
var _spark_clock: float = 0.0
var _spark_next: float = 0.12
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	add_to_group(&"kickable")
	add_to_group(&"power_box")
	add_to_group(&"damageable")
	_rng.seed = hash(name) ^ 0x5EED
	var sensor := get_node_or_null("KickSensor") as Area3D
	if sensor != null:
		sensor.body_entered.connect(_on_sensor_body)
	_prepare_model_wrapper()


## The chapter-2 variant instances the PROP-POWERBOX-C2 wrapper, whose own collision and lights
## must not duplicate this gameplay root.
func _prepare_model_wrapper() -> void:
	var wrapper := get_node_or_null("Model/Model") as Node3D
	if wrapper == null:
		return
	for path in ["Model/Collision", "Model/CollisionBroken"]:
		var body := get_node_or_null(path) as CollisionObject3D
		if body != null:
			body.collision_layer = 0
			body.collision_mask = 0
			for shape in body.find_children("*", "CollisionShape3D", true, false):
				(shape as CollisionShape3D).disabled = true
	for path in ["Model/SparkLight", "Model/BeaconLight"]:
		var lamp := get_node_or_null(path) as Light3D
		if lamp != null:
			lamp.visible = false


func _model_part(path: String) -> Node:
	var wrapper := get_node_or_null("Model/Model") as Node3D
	if wrapper != null:
		return wrapper.get_node_or_null(path)
	return get_node_or_null("Model/" + path)


func _process(delta: float) -> void:
	if is_exploded:
		# The broken arc keeps sputtering for a moment after the blast.
		_spark_clock += delta
		if _spark_clock >= _spark_next:
			_spark_clock = 0.0
			_spark_next = _rng.randf_range(0.12, 0.35)
			var broken_arc := _model_part("Broken/BrokenArc") as GeometryInstance3D
			if broken_arc != null:
				broken_arc.visible = not broken_arc.visible
		return
	# Intact cabinet: irregular electric arcs and a matching light flicker.
	_spark_clock += delta
	if _spark_clock >= _spark_next:
		_spark_clock = 0.0
		_spark_next = _rng.randf_range(0.05, 0.22)
		var arc := _model_part("Intact/SparkArc") as GeometryInstance3D
		if arc != null:
			arc.visible = _rng.randf() > 0.25
		var light := get_node_or_null("SparkLight") as Light3D
		if light != null:
			light.light_energy = _rng.randf_range(0.15, 1.4)


func aim_point() -> Vector3:
	return global_position + Vector3(0, 0.9, 0)


func is_hittable() -> bool:
	return not is_exploded


## Damage from bullets, melee or other explosions (via CombatRules.resolve).
func receive_hit(info: HitInfo) -> void:
	if is_exploded:
		return
	_damage_taken += info.damage
	if _damage_taken >= health:
		# Not a kill: the cabinet must not count toward kills or emit enemy_killed.
		explode.call_deferred(info.attacker)


## Kicking the cabinet itself only nudges it; enemies kicked into it make it blow (sensor).
func on_kicked(_direction: Vector3, kicker: Node3D) -> void:
	if is_exploded:
		return
	_damage_taken += 10.0
	if _damage_taken >= health:
		explode.call_deferred(kicker)


func _on_sensor_body(body: Node) -> void:
	if is_exploded or not body.is_in_group(&"enemy"):
		return
	var velocity_ref: Variant = body.get(&"velocity") if &"velocity" in body else null
	var v: Vector3 = velocity_ref if velocity_ref is Vector3 else Vector3.ZERO
	var kicked: bool = bool(body.get_meta(&"kicked", false)) or Vector3(v.x, 0, v.z).length() >= kicked_enemy_speed
	if kicked:
		var kicker: Node3D = body.get_meta(&"kicked_by") as Node3D if body.has_meta(&"kicked_by") else null
		explode.call_deferred(kicker)


## Blow up: damage everything in the radius through CombatRules (tier 4), announce the explosion
## and swap to the broken model with flying debris.
func explode(instigator: Node3D = null) -> void:
	if is_exploded:
		return
	is_exploded = true
	var center := aim_point()
	_show_broken()
	_spawn_debris(center)
	CombatEvents.explosion.emit(center, radius)
	var player := get_tree().get_first_node_in_group(&"player") as Node3D
	for enemy in get_tree().get_nodes_in_group(&"enemy"):
		var e := enemy as Node3D
		if not bool(e.call(&"is_alive")):
			continue
		var target_point: Vector3 = e.call(&"aim_point")
		var dist := target_point.distance_to(center)
		if dist > radius or not _line_clear(center, target_point, e):
			continue
		var info := HitInfo.new()
		info.attacker = player if instigator == null or not is_instance_valid(instigator) else instigator
		info.target = e
		info.position = target_point
		info.direction = (target_point - center).normalized()
		info.normal = -info.direction
		info.weapon_id = &"explosion"
		info.damage = enemy_damage
		info.distance = dist
		info.region = &"torso"
		CombatRules.resolve(info, true, false)
	for box in get_tree().get_nodes_in_group(&"power_box"):
		if box != self and not bool(box.get(&"is_exploded")) and (box as Node3D).global_position.distance_to(global_position) <= radius:
			box.call_deferred(&"explode", instigator)
	if player != null and player.has_method(&"take_damage"):
		var pd := (player as Node3D).global_position.distance_to(global_position)
		if pd <= radius and _line_clear(center, player.call(&"eye_position"), player):
			player.call(&"take_damage", player_damage, center, &"power_box")
	exploded.emit()


func _line_clear(from: Vector3, to: Vector3, target: Node3D) -> bool:
	var query := PhysicsRayQueryParameters3D.create(from, to, 1, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return true
	var node := hit.collider as Node
	return node == target or (node != null and target.is_ancestor_of(node))


func _show_broken() -> void:
	var intact := get_node_or_null("Intact") as Node3D
	var broken := get_node_or_null("Broken") as Node3D
	if intact != null:
		intact.visible = false
	if broken != null:
		broken.visible = true
	var model_intact := _model_part("Intact") as Node3D
	var model_broken := _model_part("Broken") as Node3D
	if model_intact != null:
		model_intact.visible = false
	if model_broken != null:
		model_broken.visible = true
	var shape := get_node_or_null("Shape") as CollisionShape3D
	if shape != null:
		shape.set_deferred(&"disabled", true)
	var spark := get_node_or_null("SparkLight") as Light3D
	if spark != null:
		spark.light_energy = 0.0
	var arc := _model_part("Intact/SparkArc") as GeometryInstance3D
	if arc != null:
		arc.visible = false


## Detach the model's loose panel meshes into capped rigid bodies (layer 6, mask 1). The bodies
## freeze once they have been still for a moment; only the newest 60 debris bodies are kept.
func _spawn_debris(center: Vector3) -> void:
	var container := get_parent()
	if container == null:
		return
	var debris_names: Array[String] = ["DebrisDoor", "DebrisRoof", "DebrisPanel", "DebrisBreaker"]
	var existing: Array[Node] = get_tree().get_nodes_in_group(&"debris")
	var overflow: int = existing.size() + debris_names.size() - max_debris_bodies
	for i in maxi(overflow, 0):
		if i < existing.size() and is_instance_valid(existing[i]):
			existing[i].queue_free()
	for debris_name in debris_names:
		var mesh := _model_part("Broken/" + debris_name) as MeshInstance3D
		if mesh == null:
			continue
		var xf := mesh.global_transform
		mesh.get_parent().remove_child(mesh)
		var body := RigidBody3D.new()
		body.name = "Debris_%s_%s" % [name, debris_name]
		body.collision_layer = 32
		body.collision_mask = 1
		body.mass = 2.5
		body.continuous_cd = true
		body.add_to_group(&"debris")
		var script: Script = load("res://game/level/debris_body.gd") as Script
		body.set_script(script)
		container.add_child(body)
		body.global_transform = xf
		mesh.transform = Transform3D.IDENTITY
		mesh.visible = true
		body.add_child(mesh)
		var aabb := mesh.get_aabb()
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = aabb.size.max(Vector3(0.08, 0.08, 0.08))
		shape.shape = box
		shape.position = aabb.get_center()
		body.add_child(shape)
		var dir := (mesh.global_position - center).normalized()
		if dir.length_squared() < 0.01:
			dir = Vector3.UP
		dir = (dir + Vector3.UP * 0.55).normalized()
		body.linear_velocity = dir * debris_impulse * _rng.randf_range(0.8, 1.25)
		body.angular_velocity = Vector3(
			_rng.randf_range(-5.0, 5.0),
			_rng.randf_range(-5.0, 5.0),
			_rng.randf_range(-5.0, 5.0))
