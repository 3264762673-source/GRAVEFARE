extends Node
## Global combat event bus (Autoload "CombatEvents"). Signals only; holds no state.
## Gameplay code emits. Presentation subscribes and must not change gameplay state
## (damage, health, ammo, cooldowns, hit results) in response.
## Contract: docs/design.md "共享约定". Changes go through the lead agent first.

# Level flow
signal level_started(level_id: StringName, chapter: int)
signal level_finished(stats: Dictionary)

# Hits and kills
signal hit_landed(info: HitInfo)
signal enemy_killed(enemy: Node3D, info: HitInfo)
signal execution_started(enemy: Node3D)
signal execution_finished(enemy: Node3D)
signal explosion(position: Vector3, radius: float)

# Enemy presentation cues: state is one of idle, alert, chase, windup, attack,
# stagger, wounded, executable, stunned, dead.
signal enemy_state_changed(enemy: Node3D, state: StringName)
signal enemy_attack(enemy: Node3D, attack_id: StringName)
# One-off enemy presentation cues that are neither states nor attacks: heavy_step (colossus
# footfall), wall_impact (charge hits a wall), keyboard_broken, pack_broken (server pack destroyed).
signal enemy_cue(enemy: Node3D, cue: StringName)

# Player weapons
signal weapon_fired(weapon_id: StringName, muzzle: Transform3D)
# A player bullet/pellet or melee swing that struck world geometry or a non-bleeding object
# instead of an enemy (sparks, bullet holes, ricochet sounds). One emit per pellet.
signal surface_hit(position: Vector3, normal: Vector3, weapon_id: StringName, collider: Object)
signal melee_swung(weapon_id: StringName)
signal kicked(hit: bool)
signal reload_started(weapon_id: StringName, empty: bool)
signal reload_step(weapon_id: StringName, step: StringName) ## mag_out, mag_in, bolt, shell_in, pump
signal reload_finished(weapon_id: StringName)
signal weapon_switched(weapon_id: StringName)
signal dry_fire(weapon_id: StringName)

# Player body
signal player_damaged(amount: float, from_direction: Vector3, source_id: StringName)
signal player_healed(amount: float, source: StringName)
signal player_died(killer_id: StringName)
signal player_footstep(surface: StringName)
signal player_landed(impact: float)

# Overclock
signal overclock_changed(value: float)
signal overclock_started()
signal overclock_ended()

# World
signal pickup_collected(kind: StringName, amount: int)
signal door_opened(door: Node3D)
signal secret_found(index: int)
