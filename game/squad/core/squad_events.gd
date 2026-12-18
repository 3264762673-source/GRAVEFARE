extends Node
## Squad-mode event bus (Autoload "SquadEvents"). Signals only; holds no state.
## Judgement code (heroes, enemies, run flow) emits. Presentation (HUD, effects, audio, camera,
## portraits) subscribes and never changes gameplay state in response.
## Contract: docs/plan.md "D-34 技术方案". Changes go through the lead agent first.
## The frozen CombatEvents bus keeps carrying hits, kills, weapon shots, reloads and explosions.

# Run flow
signal run_started(hero_ids: Array[StringName], difficulty: StringName)
signal map_started(index: int, map_id: StringName)
signal map_cleared(index: int)
signal run_failed(stats: Dictionary)
signal run_won(stats: Dictionary)
signal threat_changed(tier: int, coeff: float)

# Economy and upgrades
signal coins_changed(total: int, delta: int)
signal chest_opened(chest: Node3D, upgrade_id: StringName)
signal upgrade_gained(upgrade_id: StringName, stacks: int)
signal level_up(level: int)

# Objectives and teleporter
signal objective_changed(step: StringName, target: Node3D)
signal teleporter_activated(tp: Node3D)
signal teleporter_progress(ratio: float, inside: bool)
signal teleporter_charged(tp: Node3D)
signal boss_spawned(boss: Node3D)
signal boss_phase(boss: Node3D, phase: int)
signal boss_defeated(boss: Node3D)

# Heroes
signal hero_damaged(hero: Node3D, amount: float, from_position: Vector3)
signal hero_healed(hero: Node3D, amount: float)
signal hero_downed(hero: Node3D)
## `by` is the reviving hero, or null for revive_full() (teleport) and scripted revives.
signal hero_revived(hero: Node3D, by: Node3D)
signal hero_died(hero: Node3D)
## slot: &"primary", &"secondary", &"mobility", &"utility", &"burst". skill_id e.g. &"root_slash".
signal skill_used(hero: Node3D, slot: StringName, skill_id: StringName)
signal skill_ready(hero: Node3D, slot: StringName)
signal burst_changed(hero: Node3D, value: float)
signal burst_started(hero: Node3D)
signal burst_ended(hero: Node3D)
## PATCH weapon form: &"spell" or &"hammer".
signal form_changed(hero: Node3D, form: StringName)

# Enemy presentation
signal telegraph(enemy: Node3D, kind: StringName, position: Vector3, radius: float, duration: float)
signal enemy_spawned(enemy: Node3D)

# Push-forward pickups (D-36). Judgement code (game/squad/run/push_*) emits; trace, HUD, effects
# and audio subscribe. pickup_id is "<run_id>:p<n>", unique within a run attempt, never reused.
## kind: &"health" (修复芯) or &"burst" (超频芯). value: size units the pickup carries.
signal pickup_spawned(pickup: Node3D, pickup_id: StringName, kind: StringName, value: float, position: Vector3)
## credited: amount actually applied after caps (health points or burst points; 0 when full).
## mode: &"contact" (walked over it) or &"auto" (push.auto_credit control condition).
signal pickup_taken(pickup_id: StringName, kind: StringName, hero: Node3D, credited: float, mode: StringName)
signal pickup_expired(pickup_id: StringName, kind: StringName, position: Vector3)

# Encounter pacing (D-36). phase: &"build", &"peak", &"relax" (spawn pulse), &"charge"
# (teleporter charging), &"arena" (final arena), &"idle" (director inactive). intensity 0..1.
signal pace_changed(phase: StringName, intensity: float)

# Attempts (D-36). Emitted once before a same-hero same-difficulty retry starts; a fresh run_id
# follows in the next run_started.
signal run_restarted(old_run_id: StringName)
