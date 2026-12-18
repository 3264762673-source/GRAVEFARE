class_name SquadDataChunk
extends RigidBody3D
## One piece of cartoon "data" debris (SQ-FX-A): a coloured block (confetti cube), a broken
## character glyph or a coin-like shard. It flies with simple physics, freezes once it settles and
## dissolves. Presentation only: it carries no gameplay state and never deals damage.
## Squad mode never uses realistic blood (design.md §9 降级 4).

signal expired(chunk: SquadDataChunk)

enum Kind { BLOCK, GLYPH, COIN }

## project.godot layer 6 = "6 碎块"; world only (the debris must not block heroes or enemies).
const COLLISION_LAYER: int = 32
const COLLISION_MASK: int = 1

@export var block_mesh: Mesh
@export var glyph_mesh: Mesh
@export var coin_mesh: Mesh

@onready var _mesh: MeshInstance3D = $Mesh
@onready var _shape: CollisionShape3D = $Shape

var kind: int = Kind.BLOCK

var _material: ShaderMaterial
var _life: float = 2.0
var _fade_time: float = 0.6
var _t: float = 0.0
var _active: bool = false
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	collision_layer = COLLISION_LAYER
	collision_mask = COLLISION_MASK
	contact_monitor = false
	freeze = true
	if _mesh.material_override is ShaderMaterial:
		_material = (_mesh.material_override as ShaderMaterial).duplicate() as ShaderMaterial
		_mesh.material_override = _material
	if _shape.shape != null:
		_shape.shape = _shape.shape.duplicate()
	visible = false
	set_process(false)


func is_active() -> bool:
	return _active


## Launches one fragment. `dir` is the scatter direction (world space); `seed` makes the shape and
## colours reproducible for checks.
func launch(chunk_kind: int, color: Color, size_m: float, pos: Vector3, dir: Vector3,
		speed: float, spin: float, life: float, fade_time: float, seed: int) -> void:
	kind = chunk_kind
	_rng.seed = seed
	global_position = pos
	_life = maxf(life, 0.25)
	_fade_time = clampf(fade_time, 0.05, _life)
	_t = 0.0
	_active = true
	freeze = false
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	_apply_kind(color, size_m, seed)
	var d: Vector3 = dir.normalized() if dir.length() > 0.0001 else Vector3.UP
	var jitter := Vector3(_rng.randf_range(-0.45, 0.45), _rng.randf_range(0.1, 0.7),
		_rng.randf_range(-0.45, 0.45))
	var v: Vector3 = (d + jitter).normalized() * speed * _rng.randf_range(0.8, 1.3)
	apply_central_impulse(v * mass)
	angular_velocity = Vector3(_rng.randf_range(-1.0, 1.0), _rng.randf_range(-1.0, 1.0),
		_rng.randf_range(-1.0, 1.0)).normalized() * spin
	if _material != null:
		_material.set_shader_parameter(&"fade", 0.0)
	visible = true
	set_process(true)


func kill() -> void:
	_active = false
	set_process(false)
	if is_inside_tree():
		expired.emit(self)
	queue_free()


func _apply_kind(color: Color, size_m: float, seed: int) -> void:
	var s: float = maxf(size_m, 0.04)
	var base: Mesh = block_mesh
	var is_glyph: bool = false
	match kind:
		Kind.GLYPH:
			base = glyph_mesh
			is_glyph = true
		Kind.COIN:
			base = coin_mesh
	if base != null:
		var m: Mesh = base.duplicate()
		if m is BoxMesh:
			(m as BoxMesh).size = Vector3(s, s, s)
		elif m is QuadMesh:
			(m as QuadMesh).size = Vector2(s, s)
		elif m is CylinderMesh:
			var cyl: CylinderMesh = m as CylinderMesh
			cyl.height = s * 0.16
			cyl.top_radius = s * 0.5
			cyl.bottom_radius = s * 0.5
		_mesh.mesh = m
	if _shape.shape is BoxShape3D:
		(_shape.shape as BoxShape3D).size = Vector3(s, s, maxf(s, s * 0.2))
		_shape.rotation_degrees = Vector3(0.0, 0.0, 0.0) if not is_glyph else Vector3(0.0, 0.0, 0.0)
	if _material != null:
		_material.set_shader_parameter(&"color", color)
		_material.set_shader_parameter(&"color_edge", Color(
			lerpf(color.r, 1.0, 0.6), lerpf(color.g, 1.0, 0.6), lerpf(color.b, 1.0, 0.6), 1.0))
		_material.set_shader_parameter(&"seed", float(seed % 997) / 997.0)
		_material.set_shader_parameter(&"glyph", 1.0 if is_glyph else 0.0)


func _process(delta: float) -> void:
	if not _active:
		return
	_t += delta
	if _t >= _life:
		kill()
		return
	if _t >= _life - _fade_time:
		freeze = true
		if _material != null:
			_material.set_shader_parameter(&"fade", (_t - (_life - _fade_time)) / _fade_time)
