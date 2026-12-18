class_name FxExplosionFX
extends Node3D
## FX-03 power-cabinet explosion: blue-white electric flash + crackling arcs, faceted fireball,
## shockwave ring sized to the gameplay radius, flying sparks and debris, rising pixel smoke
## and a scorch mark on the floor. Driven by CombatEvents.explosion(position, radius) through
## EffectsDirector. Presentation only; the broken model and physics debris belong to gameplay.

## Concurrent explosions; the oldest is restarted beyond this.
@export_range(1, 6) var pool_size: int = 3
## Scorch marks kept on the floor (ring buffer, times budget_scale).
@export_range(1, 64) var max_scorches: int = 24
## Total duration of the fireball/ring sequence, seconds.
@export_range(0.3, 3.0, 0.05) var duration: float = 1.1
## Fireball peak radius as a share of the gameplay radius.
@export_range(0.1, 1.0, 0.05) var fireball_share: float = 0.34
## Scorch mark radius as a share of the gameplay radius.
@export_range(0.1, 1.0, 0.05) var scorch_share: float = 0.45
## Height above the explosion origin to search for the floor, and depth below.
@export_range(0.5, 6.0, 0.1) var floor_probe: float = 3.0
@export var scorch_material: Material
@export var scorch_mesh: Mesh

const BLAST_SCENE := preload("res://effects/explosion/ExplosionBlast.tscn")

var _director: Node = null
var _blasts: Array[Node3D] = []
var _next: int = 0
var _scorch: MultiMeshInstance3D = null
var _scorch_next: int = 0
var _scorch_count: int = 0
var _budget_scale: float = 1.0
var _clock: float = 0.0
var _hold_until_msec: int = 0
var _rng := RandomNumberGenerator.new()
var _played: int = 0


func _ready() -> void:
	_rng.randomize()
	for k in pool_size:
		var b := BLAST_SCENE.instantiate() as Node3D
		b.name = "Blast%d" % k
		add_child(b)
		_blasts.append(b)
	_scorch = MultiMeshInstance3D.new()
	_scorch.name = "Scorches"
	_scorch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = scorch_mesh
	mm.instance_count = max_scorches
	mm.visible_instance_count = 0
	_scorch.multimesh = mm
	_scorch.material_override = scorch_material
	add_child(_scorch)
	_scorch.top_level = true
	_scorch.global_transform = Transform3D.IDENTITY
	add_to_group(&"effects_module")
	var director: Node = get_tree().get_first_node_in_group(&"effects_director")
	if director != null:
		effects_director_ready(director)


func effects_director_ready(director: Node) -> void:
	if _director == director:
		return
	_director = director
	director.call(&"register_handler", &"explosion", _on_explosion)
	director.connect(&"quality_changed", _on_quality_changed)
	director.connect(&"cleared", clear)
	director.connect(&"hold_requested", hold)
	_budget_scale = float(director.get(&"budget_scale"))


## Plays one explosion at a world position with the gameplay radius (metres).
func play(pos: Vector3, radius: float) -> void:
	var r := maxf(radius, 0.5)
	var pool: Array[Node3D] = _pool()
	var blast: Node3D = pool[_next % pool.size()]
	_next = (_next + 1) % pool.size()
	blast.call(&"play", pos, r, duration, fireball_share, _rng.randi())
	_played += 1
	# The same terrain sample supplies the residue and the field rebound.
	var deck: float = _add_scorch(pos, r)
	if blast.has_method(&"set_deck"):
		blast.call(&"set_deck", deck)


## The Grey Line maps provide their own authored pool. Re-resolve for
## each event so no level-owned resource survives a return to the campaign.
func _greyline() -> Node3D:
	if _director != null:
		return _director.call_provider(&"greyline_blast_pool")
	return null


func _pool() -> Array[Node3D]:
	var field: Node3D = _greyline()
	return field.slots if field != null else _blasts


func clear() -> void:
	for b: Node3D in _blasts:
		b.call(&"stop")
	var field: Node3D = _greyline()
	if field != null:
		for jet: Node3D in field.slots:
			jet.call(&"stop")
	if _scorch.material_override != scorch_material:
		_scorch.material_override = scorch_material
	_scorch_count = 0
	_scorch_next = 0
	_scorch.multimesh.visible_instance_count = 0


func hold(seconds: float) -> void:
	_hold_until_msec = maxi(_hold_until_msec, Time.get_ticks_msec() + int(seconds * 1000.0))
	for b: Node3D in _pool():
		b.call(&"set_speed", 0.0)


func stats() -> Dictionary:
	var active := 0
	for b: Node3D in _pool():
		if bool(b.call(&"is_active")):
			active += 1
	return {"played": _played, "active": active, "scorches": _scorch_count}


func _on_explosion(pos: Vector3, radius: float) -> void:
	play(pos, radius)


func _on_quality_changed(_level: StringName, budget_scale: float) -> void:
	_budget_scale = budget_scale


func _process(delta: float) -> void:
	_clock += delta
	if _hold_until_msec > 0 and Time.get_ticks_msec() >= _hold_until_msec:
		_hold_until_msec = 0
		for b: Node3D in _blasts:
			b.call(&"set_speed", 1.0)
		var field: Node3D = _greyline()
		if field != null:
			for jet: Node3D in field.slots:
				jet.call(&"set_speed", 1.0)


func _add_scorch(pos: Vector3, radius: float) -> float:
	var space := get_world_3d().direct_space_state if is_inside_tree() else null
	var hit_pos := pos
	var normal := Vector3.UP
	if space != null:
		var q := PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 0.3, pos + Vector3.DOWN * floor_probe, 1)
		var hit := space.intersect_ray(q)
		if hit.is_empty() or not (hit.get("collider") is StaticBody3D):
			return -1.0
		hit_pos = hit["position"]
		normal = hit["normal"]
	var limit := clampi(int(round(max_scorches * _budget_scale)), 1, max_scorches)
	var s := radius * scorch_share * _rng.randf_range(0.9, 1.1)
	var field: Node3D = _greyline()
	if field != null:
		_scorch.material_override = field.residue
		s *= 0.74
	var up := Vector3.FORWARD if absf(normal.y) > 0.95 else Vector3.UP
	var b := Basis.looking_at(-normal, up).rotated(normal, _rng.randf_range(0.0, TAU))
	var idx := _scorch_next
	var mm := _scorch.multimesh
	mm.set_instance_transform(idx, Transform3D(b.scaled(Vector3(s * 2.0, s * 2.0, s * 2.0)), hit_pos + normal * (0.006 + 0.001 * float(idx % 5))))
	mm.set_instance_custom_data(idx, Color(_rng.randf(), 1.0, 0.0, 0.0))
	_scorch_next = (_scorch_next + 1) % limit
	_scorch_count = mini(_scorch_count + 1, limit)
	mm.visible_instance_count = _scorch_count
	return maxf(0.0, pos.y - hit_pos.y) if space != null and normal.y > 0.94 else -1.0
