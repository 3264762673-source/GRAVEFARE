extends Node3D
## One dropped 修复芯 / 超频芯 core (D-36). Presentation and contact only: it pops from the kill
## point to the nearest standable ground below its landing spot, bobs and spins, blinks during
## its last `blink_seconds`, and asks SquadPushDrops (`drops`) whether a hero in reach takes it.
## The drops node decides, credits and emits every pickup_* signal; this node never heals.
## Both looks live in the scene (Model/Health, Model/Burst); `kind` picks the visible one.
## Blinking is a hard on/off rhythm that speeds up plus a scale pulse, so it reads without colour.

const SquadFx := preload("res://effects/squad/squad_fx_lib.gd")

## &"health" (修复芯) or &"burst" (超频芯).
@export_enum("health", "burst") var kind: String = "health"
## Seconds the core stays on the ground (SquadPushDrops sets push.core_lifetime).
@export var lifetime: float = 6.0
## Final seconds spent blinking before the core expires.
@export var blink_seconds: float = 1.5
## Blink rate (Hz) at the start and at the end of the blink window.
@export var blink_rate: Vector2 = Vector2(4.0, 10.0)
## Seconds of the pop arc from the kill point to the landing spot.
@export var pop_time: float = 0.45
## Apex of the pop arc above the higher end (m).
@export var pop_height: float = 1.2
## Height of the kill point the pop starts from, above the enemy origin (m).
@export var pop_start_lift: float = 0.8
## Model centre above the ground once landed (m).
@export var hover_height: float = 0.55
@export var bob_amplitude: float = 0.08
@export var bob_speed: float = 2.4
## The icon faces the active camera (a flat cross / bolt edge-on reads as a bar) and wobbles
## around that facing by `wobble_angle` radians at `spin_speed`.
@export var spin_speed: float = 1.8
@export var wobble_angle: float = 0.5
## A hero may take the core this many seconds after it spawned (not mid-pop at the kill point).
@export var arm_seconds: float = 0.15
## Largest height difference (m) between a hero's feet and the core's ground for contact.
@export var reach_height: float = 2.0
## Physics layers searched for ground below the landing spot.
@export_flags_3d_physics var ground_mask: int = 1
## Seconds the taken core lingers (hidden) while its pickup burst plays.
@export var taken_linger: float = 0.8
## Ground ring colour of a 超频芯 (the scene's ring material carries the 修复芯 mint).
@export var burst_ring_color: Color = Color(1.0, 0.84, 0.35)

var value: float = 8.0
var pickup_id: StringName = &""
## Why the core dropped: &"kill_small", &"kill_medium", &"kill_large" or &"boss_phase"
## (EncounterTrace writes it as pickup_spawn.source).
var source: StringName = &""
## SquadPushDrops that spawned the core (null in the editor or a bare preview).
var drops: Node
var land_position: Vector3 = Vector3.ZERO
## True when a ground hit was found below the landing spot (false = hovers at drop height).
var grounded: bool = false
var age: float = 0.0
var blinking: bool = false
var taken: bool = false
var expired: bool = false

var _from: Vector3 = Vector3.ZERO
var _launched: bool = false
var _linger: float = 0.0

@onready var _model: Node3D = $Model
@onready var _health_look: Node3D = $Model/Health
@onready var _burst_look: Node3D = $Model/Burst
@onready var _ring: Node3D = $GroundRing
@onready var _burst_fx: CPUParticles3D = $TakeBurst


func _enter_tree() -> void:
	add_to_group(&"push_core")


func _ready() -> void:
	_health_look.visible = kind == "health"
	_burst_look.visible = kind == "burst"
	_burst_fx.color = _kind_color()
	if kind == "burst":
		var ring_mat: ShaderMaterial = (
				(_ring as MeshInstance3D).mesh.surface_get_material(0) as ShaderMaterial
		)
		if ring_mat != null:
			ring_mat.set_shader_parameter(&"color", burst_ring_color)
	if not _launched:
		land_position = global_position
		grounded = true


## Start the pop from the current position (the kill point) toward `target` (flat landing spot).
func launch(target: Vector3) -> void:
	_launched = true
	_from = global_position + Vector3.UP * pop_start_lift
	land_position = target
	grounded = false
	if is_inside_tree():
		var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
		var top: Vector3 = Vector3(target.x, maxf(target.y, _from.y) + 1.0, target.z)
		var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
				top,
				top + Vector3.DOWN * 40.0,
				ground_mask
		)
		var hit: Dictionary = space.intersect_ray(query) if space != null else {}
		if not hit.is_empty():
			land_position = hit["position"] as Vector3
			grounded = true
	var radius: float = (
			float(drops.call(&"pickup_radius")) if drops != null and is_instance_valid(drops)
			else 1.3
	)
	_ring.scale = Vector3(radius, 1.0, radius)
	global_position = _from
	_ring.visible = false


## Still on the ground and armed: a hero in reach may take it.
func is_available() -> bool:
	return not taken and not expired and age >= arm_seconds and is_inside_tree()


func is_landed() -> bool:
	return not _launched or age >= pop_time


## Seconds until the core expires.
func time_left() -> float:
	return maxf(lifetime - age, 0.0)


## Remove without pickup_expired (map change, end of run; see SquadPushDrops.clear_cores()).
func retire() -> void:
	expired = true
	remove_from_group(&"push_core")
	queue_free()


func _physics_process(delta: float) -> void:
	if taken:
		_linger -= delta
		if _linger <= 0.0:
			queue_free()
		return
	if expired:
		return
	age += delta
	_animate()
	if age >= lifetime:
		_expire()
		return
	if drops != null and is_instance_valid(drops) and is_available():
		_check_contact()


func _animate() -> void:
	var t: float = age
	if _launched and t < pop_time:
		var k: float = t / maxf(pop_time, 0.01)
		var p: Vector3 = _from.lerp(land_position + Vector3.UP * hover_height, k)
		p.y += 4.0 * pop_height * k * (1.0 - k)
		global_position = p - Vector3.UP * hover_height
		_model.position = Vector3.UP * hover_height
	else:
		global_position = land_position
		_ring.visible = true
		_model.position = Vector3.UP * (hover_height + sin(t * bob_speed) * bob_amplitude)
	_model.rotation.y = _camera_yaw() + sin(age * spin_speed) * wobble_angle
	var blink_start: float = lifetime - blink_seconds
	blinking = age >= blink_start
	if blinking:
		var k2: float = clampf((age - blink_start) / maxf(blink_seconds, 0.01), 0.0, 1.0)
		var rate: float = lerpf(blink_rate.x, blink_rate.y, k2)
		var phase: float = fmod((age - blink_start) * rate, 1.0)
		_model.visible = phase < 0.6
		_ring.visible = phase < 0.6
		_model.scale = Vector3.ONE * (1.0 + 0.18 * sin(phase * TAU))
	else:
		_model.visible = true
		_model.scale = Vector3.ONE


func _check_contact() -> void:
	var radius: float = float(drops.call(&"pickup_radius"))
	var r2: float = radius * radius
	for node in get_tree().get_nodes_in_group(&"squad_hero"):
		var hero: Node3D = node as Node3D
		if hero == null:
			continue
		var d: Vector3 = hero.global_position - land_position
		if absf(d.y) > reach_height or d.x * d.x + d.z * d.z > r2:
			continue
		if bool(drops.call(&"try_take", self, hero)):
			_on_taken(hero)
			return


## Yaw that turns the model's +Z toward the active camera (0 without one).
func _camera_yaw() -> float:
	var cam: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam == null:
		return 0.0
	var to_cam: Vector3 = cam.global_position - _model.global_position
	return atan2(to_cam.x, to_cam.z)


func _on_taken(hero: Node3D) -> void:
	taken = true
	remove_from_group(&"push_core")
	_linger = taken_linger
	_model.visible = false
	_ring.visible = false
	# Short rising burst at the hero plus a quick ring at the feet (presentation only).
	_burst_fx.global_position = hero.global_position + Vector3.UP * 0.4
	_burst_fx.restart()
	var c: Color = _kind_color()
	var world: Node3D = get_parent() as Node3D
	if world != null:
		SquadFx.disc(
				world,
				{
					"pos": hero.global_position + Vector3.UP * 0.05,
					"radius": 0.9,
					"life": 0.35,
					"grow": 0.6,
					"hold": 0.2,
					"fade_in": 0.02,
					"color": c,
					"color2": SquadFx.WHITE,
					"inner": 0.78,
					"outer": 1.0,
					"energy": 1.8,
					"pixels": 24.0,
				}
		)
		SquadFx.flash(
				world,
				{
					"pos": hero.global_position + Vector3.UP * 1.1,
					"size": 0.5,
					"life": 0.12,
					"color_core": SquadFx.WHITE,
					"color_edge": c,
					"energy": 2.0,
				}
		)


func _expire() -> void:
	expired = true
	remove_from_group(&"push_core")
	if drops != null and is_instance_valid(drops):
		drops.call(&"core_expired", self)
	queue_free()


func _kind_color() -> Color:
	return Color(1.0, 0.8, 0.22) if kind == "burst" else Color(0.42, 1.0, 0.68)
