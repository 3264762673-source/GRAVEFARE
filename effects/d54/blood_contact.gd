class_name D54BloodContact
extends Node3D
## D54-VFX close-range blood at one contact point (BloodContact.tscn). Three textured layers, all
## CPUParticles3D on PNG atlases (effects/d54/textures/), placed by GoreFX from a pool:
##   Spray    - a small directional spray: the 4-frame flipbook blood_splash_seq.png, rooted at the
##              contact and stretched along the spray direction (0.24 s);
##   Burst    - one centred splash silhouette (blood_splash_var.png) at the contact, 0.16 s;
##   Droplets - small droplets (blood_drops.png) thrown along the force direction with gravity;
##   Mist     - two faint mist sprites (blood_mist.png).
## Surface residue is left by GoreFX's decal rays. Every material fades particles closer than
## ~0.8 m to the camera. Code only places, orients, scales and recycles; the look is the textures
## and the particle nodes in the scene.

## Monotonic serial of the last play (the pool recycles the lowest).
var serial: int = 0

var _busy_until_msec: int = 0
var _base_amount: Dictionary = {}

@onready var spray: CPUParticles3D = $Spray
@onready var burst: CPUParticles3D = $Burst
@onready var droplets: CPUParticles3D = $Droplets
@onready var mist: CPUParticles3D = $Mist


func _ready() -> void:
	top_level = true
	for p: CPUParticles3D in _layers():
		_base_amount[p.name] = p.amount
		p.emitting = false
	visible = false


## Plays the contact at `pos`. spray_dir: direction the spray leaves the wound; drop_dir: the force
## direction the droplets follow. strength 0..1 scales size and droplet count; budget 0..1 is the
## effect quality scale (EffectsDirector.budget_scale).
func play(pos: Vector3, spray_dir: Vector3, drop_dir: Vector3, strength: float, budget: float,
		play_serial: int) -> void:
	serial = play_serial
	var s: float = clampf(strength, 0.2, 1.4)
	global_transform = Transform3D(Basis.IDENTITY, pos)
	visible = true
	_aim(spray, spray_dir)
	_aim(burst, spray_dir)
	_aim(mist, spray_dir)
	_aim(droplets, drop_dir)
	spray.scale_amount_min = 0.28 * lerpf(0.75, 1.0, s)
	spray.scale_amount_max = 0.42 * lerpf(0.75, 1.1, s)
	burst.scale_amount_min = 0.16 * lerpf(0.8, 1.0, s)
	burst.scale_amount_max = 0.22 * lerpf(0.8, 1.1, s)
	var keep: float = clampf(budget, 0.25, 1.0)
	spray.amount = maxi(1, int(round(float(_base_amount["Spray"]) * (1.0 if s >= 0.5 else 0.67))))
	droplets.amount = maxi(3, int(round(float(_base_amount["Droplets"]) * lerpf(0.5, 1.0, s) * lerpf(0.5, 1.0, keep))))
	mist.amount = maxi(1, int(round(float(_base_amount["Mist"]) * keep)))
	burst.amount = int(_base_amount["Burst"])
	var longest: float = 0.0
	for p: CPUParticles3D in _layers():
		p.restart()
		p.emitting = true
		longest = maxf(longest, p.lifetime * (1.0 + p.lifetime_randomness))
	_busy_until_msec = Time.get_ticks_msec() + int(longest * 1000.0 / maxf(Engine.time_scale, 0.05)) + 60


## True while particles of the last play may still be visible.
func is_active() -> bool:
	return visible and Time.get_ticks_msec() < _busy_until_msec


func kill() -> void:
	for p: CPUParticles3D in _layers():
		p.emitting = false
		p.restart()
		p.emitting = false
	visible = false
	_busy_until_msec = 0


## Presentation hold (T2 effects freeze): stops particle motion without ending it.
func set_held(value: bool) -> void:
	for p: CPUParticles3D in _layers():
		p.speed_scale = 0.0 if value else 1.0


## Live particle counts for checks: {"spray": n, "droplets": n, ...} of the last play.
func layer_amounts() -> Dictionary:
	return {"spray": spray.amount, "burst": burst.amount, "droplets": droplets.amount, "mist": mist.amount}


func _layers() -> Array[CPUParticles3D]:
	return [spray, burst, droplets, mist]


## Each layer emits along its local -Z (direction (0, 0, -1)); point it along `dir`.
func _aim(p: CPUParticles3D, dir: Vector3) -> void:
	var d: Vector3 = dir.normalized() if dir.length_squared() > 0.0001 else Vector3.FORWARD
	var up: Vector3 = Vector3.UP if absf(d.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	p.global_basis = Basis.looking_at(d, up)
