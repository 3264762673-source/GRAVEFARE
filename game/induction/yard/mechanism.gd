extends MeshInstance3D
## One local surface carries static and moving parts. The mesh owns no collision
## and never changes the player's inventory, hit count or world navigation.

enum Kind {
	FILAMENTS,
	CARGO,
	CHAIN,
	LAMP,
	VALVE,
	TREAD,
	RUNOFF,
	METER,
	DOCKETS,
	TURBINE,
	SEMAPHORE,
	BEACON,
	LOCK,
}

@export var kind: Kind
@export_range(0.2, 5.0) var radius: float = 2.0
@export_range(0.0, 2.5) var sight_height: float = 0.9
@export_range(0.1, 5.0) var recovery: float = 1.0
@export_range(0.05, 1.0) var response: float = 0.22

var broken: bool = false
var entries: int = 0
var strikes: int = 0
var inside: bool = false
var drive: float = 0.0
var _age: float = 10.0
var _spin: float = 0.0
var _stir: float = 0.0
var _delay: float = 0.0
var _test_wall: float = 0.0
var _lamp_energy: float = 0.0
var _resting: bool = true
var _side: float = 1.0

@onready var _surface: ShaderMaterial = material_override as ShaderMaterial
@onready var _audio: AudioStreamPlayer3D = $Cue
@onready var _light: OmniLight3D = get_node_or_null("Spill") as OmniLight3D
@onready var _smoke: MeshInstance3D = get_node_or_null("Steam") as MeshInstance3D


func _ready() -> void:
	if _light:
		_lamp_energy = _light.light_energy
	_send()


func _clear(observer: Vector3) -> bool:
	# Inspect only architectural solids. No second copy of the actor or of
	# moving collision geometry. This is evaluated on approach or on impact.
	var probe := PhysicsRayQueryParameters3D.create(
			observer + Vector3.UP * 1.04,
			global_position + Vector3.UP * sight_height,
			1
	)
	return get_world_3d().direct_space_state.intersect_ray(probe).is_empty()


func _contact(local: Vector3) -> bool:
	var margin: float = 0.22 if inside else 0.0
	if absf(local.y) > 0.55 + margin:
		return false
	if kind == Kind.TREAD:
		return absf(local.z) < 0.475 + margin and absf(local.x) < 1.01 + margin
	if kind == Kind.RUNOFF:
		var d := Vector2(local.x / 1.41, local.z / 0.89)
		return d.length_squared() <= 1.0 + margin
	return local.x * local.x + local.z * local.z <= (radius + margin) * (radius + margin)


func _excite(direction: Vector2, force: float) -> void:
	_age = 0.0
	_stir = force
	_side = -1.0 if direction.x < 0.0 else 1.0
	_delay = recovery
	_resting = false
	_surface.set_shader_parameter(&"force", direction)
	if _audio.stream != null:
		_audio.play()
	_send()


func swipe(observer: Vector3, aim: Vector3, reach: float, half_angle: float) -> bool:
	if kind not in [Kind.FILAMENTS, Kind.CARGO, Kind.CHAIN, Kind.DOCKETS] or broken:
		return false
	var to_prop: Vector3 = global_position - observer
	if absf(to_prop.y) > 0.88 or to_prop.length_squared() > reach * reach:
		return false
	var face := Vector2(aim.x, aim.z).normalized()
	var radial := Vector2(to_prop.x, to_prop.z)
	if (
			face.is_zero_approx()
			or (radial.length() > 0.15 and face.dot(radial.normalized()) < cos(half_angle))
	):
		return false
	if not _clear(observer):
		return false
	var local: Vector3 = global_basis.inverse() * aim
	strikes += 1
	if kind == Kind.CARGO:
		broken = true
		drive = 1.0
	_excite(Vector2(local.x, local.z).normalized(), 1.0)
	return true


func advance(observer: Vector3, dt: float) -> void:
	if not broken and kind != Kind.CARGO:
		_monitor(observer, dt)
	if _resting:
		return
	_age += dt
	_delay = maxf(0.0, _delay - dt)
	var requested: float = 1.0 if inside or broken else 0.0
	drive = move_toward(drive, requested, dt / response)
	if kind == Kind.TURBINE or kind == Kind.BEACON:
		_spin = fposmod(_spin + drive * dt * (7.2 if kind == Kind.TURBINE else 4.32), TAU)
	elif kind == Kind.CHAIN:
		_spin = _side * 0.34 * _stir * exp(-1.7 * _age) * sin(_age * 6.34)
	elif kind == Kind.VALVE:
		_spin = smoothstep(0.0, 0.59, _age) * TAU
	_send()
	var motor_running: bool = inside and (kind == Kind.TURBINE or kind == Kind.BEACON)
	_resting = not motor_running and _age > maxf(3.0, recovery) and drive == requested


func _monitor(observer: Vector3, dt: float) -> void:
	if not inside and global_position.distance_squared_to(observer) > 25.0:
		return
	var local: Vector3 = to_local(observer)
	var pass_by: bool = _contact(local)
	if not pass_by:
		if inside:
			_resting = false
		inside = false
		_test_wall = 0.0
		return
	if inside:
		return
	_test_wall -= dt
	if _test_wall > 0.0 or _delay > 0.0:
		return
	var underfoot: bool = kind == Kind.TREAD or kind == Kind.RUNOFF
	if not underfoot and not _clear(observer):
		_test_wall = 0.16
		return
	inside = true
	entries += 1
	var near := Vector2(local.x, local.z)
	var direction: Vector2 = near if kind == Kind.RUNOFF else -near.normalized()
	if kind == Kind.FILAMENTS and direction.is_zero_approx():
		direction = Vector2.RIGHT
	_excite(direction, 0.58)


func _send() -> void:
	var burst: float = exp(-2.75 * _age) * _stir
	if kind == Kind.LAMP:
		var sputter: float = sin(_age * 23.3) + 0.57 * sin(_age * 39.1 + 0.41)
		var contact: float = (1.0 - smoothstep(0.58, 1.42, _age)) * smoothstep(-0.5, 0.69, sputter)
		burst = 0.78 + 0.18 * drive - 0.71 * contact
		if _light:
			_light.light_energy = _lamp_energy * burst
	elif kind == Kind.DOCKETS:
		burst = _stir * (1.0 - smoothstep(1.22, 1.8, _age))
	elif kind == Kind.RUNOFF:
		burst = 1.0 - smoothstep(0.77, 1.39, _age)
	if _smoke:
		# The wheel cracks the seal before steam escapes.
		var vent_age: float = _age - 0.23
		_smoke.visible = vent_age >= 0.0 and vent_age < 1.3
		if _smoke.visible:
			(_smoke.material_override as ShaderMaterial).set_shader_parameter(&"age", vent_age)
	_surface.set_shader_parameter(
			&"motion",
			Vector4(smoothstep(0.0, 1.0, drive), minf(_age, 9.0), _spin, burst)
	)
