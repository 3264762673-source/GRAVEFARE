class_name GoreSprayPreset
extends Resource
## One configuration of a pooled blood emitter (CPUParticles3D, one-shot, world space).
## GoreFX applies it to a free pool slot; edit the .tres files in effects/gore/presets/.

enum Aim {
	ATTACK_DIRECTION, ## Along HitInfo.direction (exit spray, away from the attacker).
	SURFACE_NORMAL, ## Along HitInfo.normal (entry spray, back toward the attacker).
	UP, ## World up.
	SPHERE, ## No preferred direction (use with a large spread).
}

enum Shape {
	CUBE, ## Small cube: mist and droplets.
	STREAK, ## Elongated cube aligned to velocity: fast droplets and spurts.
	CHIP, ## Flat chip: chunky bits and glitch shards.
	CONFETTI, ## Camera-facing flat polygon with a pale rim (FXT-01 "confetti" blood).
}

enum ColorRole {
	BLOOD, ## Chapter blood colors (brighter variant during overclock).
	GLITCH, ## Chapter glitch-pixel colors (placeholder until FX-02 provides glitch_shards).
	CLOUD, ## Dark red kill puff (GorePalette.cloud_variation).
}

## Particles emitted per trigger.
@export_range(1, 256) var amount: int = 16
## Particle lifetime in seconds (game time; slow motion stretches it).
@export_range(0.05, 5.0, 0.01) var lifetime: float = 0.6
## 1 = all particles at once; lower values spread emission over (1 - value) * lifetime.
@export_range(0.0, 1.0, 0.01) var explosiveness: float = 1.0
@export_range(0.0, 1.0, 0.01) var lifetime_randomness: float = 0.3
@export var aim: Aim = Aim.ATTACK_DIRECTION
## World-up added to the aim direction before normalizing (positive arcs the spray upward).
@export_range(-2.0, 4.0, 0.05) var aim_up_bias: float = 0.0
## Cone half-angle around the aim direction, in degrees.
@export_range(0.0, 180.0, 0.5) var spread_degrees: float = 25.0
@export_range(0.0, 40.0, 0.1) var velocity_min: float = 1.0
@export_range(0.0, 40.0, 0.1) var velocity_max: float = 3.0
## Multiplier on world gravity (9.8 m/s² down).
@export_range(-1.0, 4.0, 0.05) var gravity_scale: float = 1.0
@export_range(0.0, 50.0, 0.1) var damping_min: float = 0.0
@export_range(0.0, 50.0, 0.1) var damping_max: float = 0.0
## Scale applied to the particle mesh (see GoreFX particle meshes for base sizes).
@export_range(0.05, 10.0, 0.05) var size_min: float = 0.6
@export_range(0.05, 10.0, 0.05) var size_max: float = 1.4
## Spawn particles inside a sphere of this radius (metres); 0 = a single point.
@export_range(0.0, 2.0, 0.01) var emission_radius: float = 0.0
@export var shape: Shape = Shape.CUBE
@export var color_role: ColorRole = ColorRole.BLOOD
## Particle scale over lifetime (null keeps a constant size).
@export var scale_curve: Curve
## Keep the emitter attached to the hit target while it emits (wound spurts).
@export var follow_target: bool = false
## Random spin around the particle Y axis (ignored for STREAK, which aligns to velocity).
@export var rotate_randomly: bool = true
## Scales amount and speed with the overclock (T5) multipliers in GoreFX.
@export var overclock_scales: bool = true


## Seconds this emitter stays busy after a trigger (emission window plus particle life).
func busy_seconds() -> float:
	return lifetime * (2.0 - explosiveness) + 0.05
