class_name GoreGib
extends RigidBody3D
## One pooled low-poly gib (chunk, limb or torso). Physics decides its flight; it
## collides with the world layer only (design: layer 6 vs layer 1), reports its first
## hard landing for a blood splat, and freezes after resting (design: 4 s).
## GoreFX launches and recycles gibs from _process, never inside physics callbacks.

## First hard world contact: global position, surface normal, splat size hint.
signal landed(gib: GoreGib, position: Vector3, normal: Vector3, size_m: float)

## Seconds of near-zero speed before the body freezes in place.
@export var rest_freeze_seconds: float = 4.0
## Speed below which the gib counts as resting (m/s).
@export var rest_speed: float = 0.25
## Minimum impact speed that leaves a splat (m/s).
@export var splat_speed: float = 2.0
## Freeze even without resting after this many seconds (safety net).
@export var max_awake_seconds: float = 12.0

@onready var mesh_instance: MeshInstance3D = $Mesh
@onready var collision: CollisionShape3D = $Shape

## Monotonic serial of the last launch; GoreFX recycles the lowest (oldest) one.
var serial: int = 0
## Splat size passed to landed (metres).
var splat_size: float = 0.3
## Whether this gib may report a landing splat.
var wants_splat: bool = false

var _active: bool = false
var _resting: float = 0.0
var _awake: float = 0.0
var _contact_done: bool = true
var _home: Transform3D = Transform3D.IDENTITY


func _ready() -> void:
	_home = global_transform
	contact_monitor = true
	max_contacts_reported = 1
	continuous_cd = true
	can_sleep = true
	_park()


## True while launched and not recycled (simulating or frozen as residue).
func is_in_use() -> bool:
	return _active


## True while launched and still simulated by physics.
func is_simulating() -> bool:
	return _active and not freeze


## Places and launches the gib. All values are global.
func launch(mesh: Mesh, shape: Shape3D, material: Material, xform: Transform3D,
		linear: Vector3, angular: Vector3, launch_serial: int, splat_m: float, splat: bool) -> void:
	serial = launch_serial
	_active = true
	_resting = 0.0
	_awake = 0.0
	_contact_done = false
	splat_size = splat_m
	wants_splat = splat
	mesh_instance.mesh = mesh
	mesh_instance.material_override = material
	collision.shape = shape
	collision.disabled = false
	visible = true
	freeze = false
	global_transform = xform
	linear_velocity = linear
	angular_velocity = angular
	sleeping = false
	set_physics_process(true)


## Wakes a launched gib and pushes it (explosions). Frozen residue starts simulating again.
func push(impulse: Vector3, spin: Vector3) -> void:
	if not _active:
		return
	freeze = false
	sleeping = false
	_resting = 0.0
	_awake = minf(_awake, max_awake_seconds * 0.5)
	apply_central_impulse(impulse)
	angular_velocity += spin
	set_physics_process(true)


## Returns the gib to the pool: hidden, no collision, parked at its home transform.
func recycle() -> void:
	_park()


## Stops simulating and leaves the gib where it lies as residue.
func freeze_in_place() -> void:
	if not _active or freeze:
		return
	freeze = true
	set_physics_process(false)


func _park() -> void:
	_active = false
	_contact_done = true
	set_physics_process(false)
	visible = false
	freeze = true
	collision.disabled = true
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	global_transform = _home


func _physics_process(delta: float) -> void:
	if not _active or freeze:
		return
	_awake += delta
	if sleeping or linear_velocity.length() < rest_speed:
		_resting += delta
	else:
		_resting = 0.0
	if _resting >= rest_freeze_seconds or _awake >= max_awake_seconds:
		freeze_in_place()


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if _contact_done or state.get_contact_count() == 0:
		return
	_contact_done = true
	if not wants_splat or state.linear_velocity.length() < splat_speed:
		return
	if GoreDecals.is_protected_surface(state.get_contact_collider_object(0)):
		return
	var normal: Vector3 = state.get_contact_local_normal(0)
	if normal.length_squared() < 0.01:
		normal = Vector3.UP
	landed.emit.call_deferred(self, state.get_contact_local_position(0), normal.normalized(), splat_size)
