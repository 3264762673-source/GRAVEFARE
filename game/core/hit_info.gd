class_name HitInfo
extends RefCounted
## One resolved hit, computed by gameplay code and carried by CombatEvents.
## Presentation (effects, audio, portrait, HUD, camera) reads it and never writes back.
## Field meanings are the shared contract in docs/design.md "共享约定".

const TIER_LIGHT := 1 ## Single automatic/pistol hit: freeze only the target ~30 ms.
const TIER_HEAVY := 2 ## Shotgun close, melee, weak point: target + effects freeze 60-90 ms.
const TIER_KILL := 3 ## Any killing blow.
const TIER_EXECUTION := 4 ## Execution, point-blank shotgun kill, explosion overkill.
const TIER_OVERCLOCK := 5 ## Overclock start and kills during overclock.

var attacker: Node3D
var target: Node3D
## World position of the impact.
var position: Vector3 = Vector3.ZERO
## Surface normal at the impact.
var normal: Vector3 = Vector3.UP
## Normalized travel direction of the attack (attacker to target).
var direction: Vector3 = Vector3.FORWARD
var damage: float = 0.0
## &"axe", &"laser_axe", &"glock17", &"ak74n", &"mp133", &"kick", &"explosion", or an enemy attack id.
var weapon_id: StringName = &""
var tier: int = TIER_LIGHT
var is_weakpoint: bool = false
var is_melee: bool = false
var killed: bool = false
## True when the kill should burst the body into gibs instead of a ragdoll.
var overkill: bool = false
## Distance in metres between attacker and impact.
var distance: float = 0.0
## Optional hit region: &"head", &"torso", &"arm_l", &"arm_r", &"leg_l", &"leg_r", &"backpack".
var region: StringName = &""
