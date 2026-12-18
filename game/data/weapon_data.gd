class_name WeaponData
extends Resource
## One weapon's tuning (design.md 武器 v1). Live values in game/data/weapons/<id>.tres.

enum Kind { FIREARM, MELEE }
## RAY: instant hit-scan (pistols, rifles, shotguns, rail). PROJECTILE: travelling shot (plasma,
## rocket, grenade). SPINUP: hit-scan whose fire rate ramps while the trigger is held (chaingun).
enum FireMode { RAY, PROJECTILE, SPINUP }

@export var id: StringName = &""
@export var display_name: String = ""
@export var kind: Kind = Kind.FIREARM
## Weapon slot 1..6 (1 = melee, 2 = pistols, 3 = shotguns, 4 = rifles, 5 = energy, 6 = heavy).
## Pressing a slot key again cycles through the weapons that share the slot (Doom style).
@export var slot: int = 2
## Order inside a slot (0 = first).
@export var slot_rank: int = 0
## Build archetype for the flow chain: &"blood", &"marksman", &"barrage", &"demolition" (D-29).
@export var archetype: StringName = &""
## View model scene (assets/models/<ID>/<ID>.tscn); held in the right-hand grip.
@export var model_scene: PackedScene
@export var model_scale: float = 1.0
## Hand animation clips (HAND-* AnimationPlayer).
@export var idle_clip: StringName = &"idle_pistol"
@export var action_clip: StringName = &""
## Hand clip played (time-scaled) during a magazine reload; empty = procedural reload only.
@export var reload_clip: StringName = &""

@export_group("Damage")
@export var damage: float = 18.0
@export var weakpoint_multiplier: float = 2.0
@export var range: float = 80.0
## Pellets per shot (shotguns); 1 for rifles and pistols.
@export var pellets: int = 1
## Shotguns: when every pellet of one shot hits the same target within this distance (metres),
## the merged hit is pre-marked as overkill (design.md 碎尸判定). 0 disables.
@export var point_blank_range: float = 0.0

@export_group("Firing")
## Opt in to the field lesson's precision sight. Other modes use their original aiming rules.
@export var sniper_scope: bool = false
@export var automatic: bool = false
## Shots per minute.
@export var rpm: float = 400.0
## Hip-fire spread cone half-angle in degrees; aiming multiplies it by aim_spread_multiplier.
@export var spread_degrees: float = 1.2
@export var aim_spread_multiplier: float = 0.35
## Recoil: vertical kick (degrees per shot) and random horizontal range (+/- degrees).
@export var recoil_vertical: float = 1.4
@export var recoil_horizontal: float = 0.5
@export var recoil_recovery: float = 9.0
## Automatic fire: each consecutive shot of a burst kicks this much more (fraction), capped by
## recoil_climb_max, and the horizontal kick drifts left/right with this amplitude (degrees).
@export var recoil_climb: float = 0.0
@export var recoil_climb_max: float = 0.0
@export var recoil_sway: float = 0.0
## Aiming keeps this share of the recoil kick (design.md: ADS lowers recoil).
@export var aim_recoil_multiplier: float = 0.65
## Look sensitivity while aiming, as a share of the hip-fire value.
@export var aim_look_multiplier: float = 0.8
## Vertical FOV at the 1280x720 base while fully aimed (hip fire uses the camera base_fov).
@export var aim_fov_degrees: float = 55.0
## Seconds for the aim blend to reach the target; lower is a faster, handier weapon.
@export var aim_time: float = 0.18
## Pump action: seconds after a shot when the pump is worked (0 = no pump). The pump time is part
## of the 60/rpm cycle.
@export var pump_time: float = 0.0

@export_group("Ammo")
@export var caliber: StringName = &"9x19"
@export var magazine_size: int = 17
## Tarkov-style chamber: one extra round stays chambered during a tactical reload ("+1").
@export var chamber: bool = true
## Tactical reload (rounds left) keeps the chambered round; empty reload adds a bolt pull.
@export var tactical_reload_time: float = 1.6
@export var empty_reload_time: float = 2.2
## Rounds in the magazine at the start of a level.
@export var start_magazine: int = 17
## Tube-fed guns load one round at a time; fire during the reload interrupts it.
@export var reload_per_round: bool = false
## Per-round reload: lead-in before the first round, time per round, and the pump that chambers
## a round when the reload started from empty.
@export var reload_start_time: float = 0.3
@export var round_insert_time: float = 0.45
@export var reload_end_time: float = 0.45
## Fraction of a magazine reload when the new magazine seats (mag_in step).
@export var mag_in_fraction: float = 0.6
## Rounds added to this weapon's caliber pool by an execution (design.md 规则与状态).
@export var execution_ammo: int = 5

@export_group("Melee")
## Seconds per swing.
@export var swing_time: float = 0.55
## Moment within the swing when the hit is resolved.
@export var hit_time: float = 0.22
@export var melee_range: float = 2.4
## Half-angle of the horizontal sweep in degrees.
@export var melee_arc_degrees: float = 55.0
## Hits at most this many enemies per swing (0 = unlimited).
@export var max_targets: int = 3
## Every hit of this melee weapon is pre-marked overkill (laser axe: cuts targets apart).
@export var melee_overkill: bool = false

@export_group("Melee calibration")
## Seconds for the R energy calibration. 0 = this melee weapon has no calibration.
@export var calibration_time: float = 0.0
## Fraction of the calibration (0..1) at which its single step event fires.
@export var calibration_step_fraction: float = 0.55

@export_group("View model recoil (spring)")
## First-person gun recoil, driven by a damped spring per shot (research.md §2.6). Not affected by
## the camera feedback setting.
@export var vm_kick_back: float = 0.035
@export var vm_kick_pitch_degrees: float = 4.0
@export var vm_kick_yaw_degrees: float = 0.8
@export var vm_kick_roll_degrees: float = 1.0
@export var vm_spring_stiffness: float = 220.0
@export var vm_spring_damping: float = 20.0
## Slide / charging handle travel per shot (metres, along +Z).
@export var vm_slide_travel: float = 0.045
## Pump stroke (metres along +Z) and how far the gun dips while pumping.
@export var vm_pump_travel: float = 0.09
@export var vm_pump_dip: float = 0.03

@export_group("Camera recoil (spring)")
## Presentation camera kick per shot or swing in degrees (scaled by the camera feedback setting).
@export var cam_kick_pitch_degrees: float = 0.5
@export var cam_kick_yaw_degrees: float = 0.15
@export var cam_spring_stiffness: float = 180.0
@export var cam_spring_damping: float = 18.0

@export_group("Arsenal (D-29)")
@export var fire_mode: FireMode = FireMode.RAY
## Enemies a ray passes through (1 = stops at the first). Each further target takes
## pierce_falloff of the previous damage. World geometry always stops the ray.
@export var pierce_count: int = 1
@export_range(0.1, 1.0, 0.05) var pierce_falloff: float = 1.0
## Rounds one trigger pull uses (double barrel: 2). With fewer rounds left the shot is scaled down.
@export var ammo_per_shot: int = 1
## Horizontal shove (m/s) on a surviving enemy hit by this weapon.
@export var knockback: float = 0.0
## Marksman: a weak-point kill puts one round back in the magazine.
@export var refund_on_weakpoint_kill: bool = false
@export_subgroup("Projectile")
@export var projectile_scene: PackedScene
@export var projectile_speed: float = 30.0
## Downward acceleration of the projectile (grenades).
@export var projectile_gravity: float = 0.0
@export var projectile_bounces: int = 0
## Seconds before the projectile detonates by itself (0 = only on impact).
@export var projectile_fuse: float = 0.0
@export_subgroup("Blast")
@export var blast_radius: float = 0.0
@export var blast_damage: float = 0.0
## Damage the shooter takes at the centre of their own blast (scaled by distance).
@export var self_damage: float = 0.0
@export_subgroup("Spin-up")
@export var spinup_time: float = 0.0
## Rounds per minute right after the barrels start turning; rpm is the full-speed rate.
@export var spin_min_rpm: float = 180.0
## Spin (0..1) needed before the first round leaves the barrels.
@export_range(0.0, 1.0, 0.05) var spin_fire_threshold: float = 0.2
@export_subgroup("Continuous melee")
## Melee weapon that keeps cutting while the trigger is held (chainsaw).
@export var continuous: bool = false
@export var tick_interval: float = 0.11
@export_subgroup("Pickup")
## Rounds added to the caliber pool when the weapon is first picked up.
@export var pickup_reserve: int = 0
## Rounds one universal ammo box adds when this weapon is held (0 = one magazine).
@export var ammo_box: int = 0
